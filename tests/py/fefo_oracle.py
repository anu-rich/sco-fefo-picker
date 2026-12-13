"""Independent oracle for FEFO Picker, computed straight from the contest CSV files.

Standard library only, and nothing here imports or calls the application: the tests compare what the
running application answers with what this module computes from data/contest/*.csv. The rules are the
ones docs/REFERENCE.md states:

* days left = calendar days from the as-of date to the date part of the expiration timestamp;
* a lot can be picked when it has stock and more days left than the minimum shelf life (21 by default,
  the contest's "too soon to ship within the next 3 weeks"); expired lots (0 days left or fewer) never;
* FEFO order = expiration timestamp, then lot id;
* a lot in stock is worth its quantity at the purchase price of its product, the value / quantity of the product's
  purchase order lines, which is the same in every one of them;
* the demand plan is spread over each period, day i of an N-day period getting
  floor((i+1)*Q/N) - floor(i*Q/N) baskets, and only days on or after the as-of date count;
* baskets are exploded through the BOM (alternate lines ignored); each day, each part's demand is
  filled FEFO from the lots that can be picked that day; demand that cannot be filled is a shortage, counted for
  the whole plan and for its first 14 days, the as-of date included;
* a lot's last pick day is its expiration date minus (minimum shelf life + 1) days; whatever is left in
  a lot after that day, or was never pickable, is at risk;
* incoming lots (the accepted lots of the despatch advices, see ubl_oracle.py) join the same FEFO order from
  their arrival day on; whatever is left in one after its last pick day within the plan is at risk too.
"""
import csv
import datetime
import os
from collections import OrderedDict, defaultdict

import contest_data

DATA = contest_data.ensure()
MIN_SHELF_LIFE_DAYS = 21


def _rows(name):
    with open(os.path.join(DATA, name), encoding='utf-8-sig', newline='') as f:
        return [r for r in csv.DictReader(f) if any((v or '').strip() for v in r.values())]


def _date(text):
    return datetime.date.fromisoformat(text.strip()[:10])


def _number(text):
    value = float((text or '0').strip() or 0)
    return int(value) if value == int(value) else value


def products():
    """{product id: name}"""
    return OrderedDict((r['ID'], r['Name']) for r in _rows('products.csv'))


def lots():
    """Every inventory row as a dict, in file order."""
    out = []
    for r in _rows('productInventory.csv'):
        out.append({
            'id': r['id'],
            'site': r['LocationId'],
            'product': r['ProductId'],
            'quantity': _number(r['Quantity']),
            'expires': r['ExpirationDate'].strip(),
            'expiryDate': _date(r['ExpirationDate']) if r['ExpirationDate'].strip() else None,
        })
    return out


def bom():
    """{basket id: [(part id, quantity per basket), ...]} in BOM file order, alternates left out."""
    out = defaultdict(list)
    for r in sorted(_rows('BOM.csv'), key=lambda r: r['bomid']):
        if r['Is Alternate'].strip().upper() in ('YES', 'Y', 'TRUE', '1'):
            continue
        out[r['ProductId']].append((r['ItemId'], _number(r['Quantity'])))
    return dict(out)


def thresholds():
    """{(site, product): (lower, upper)}"""
    return {(r['LocationId'], r['ProductId']): (_number(r['LowerThreshold']), _number(r['UpperThreshold']))
            for r in _rows('inventoryThresholds.csv')}


def purchase_prices():
    """{product id: (price per unit, currency)}. Fails when two order lines of a product have different prices: then a lot
    in stock, which names no order line, would have no single value."""
    out = {}
    for r in _rows('purchaseOrderLines.csv'):
        price = (float(r['Value']) / float(r['Quantity']), r['Currency'])
        assert out.setdefault(r['ProductId'], price) == price, (r['ID'], price, out[r['ProductId']])
    return out


def days_left(lot, as_of):
    if lot['expiryDate'] is None:
        return None
    return (lot['expiryDate'] - datetime.date.fromisoformat(as_of)).days


def status(lot, as_of, min_days=MIN_SHELF_LIFE_DAYS):
    left = days_left(lot, as_of)
    if left is None:
        return 'NoExpiryDate'
    if left <= 0:
        return 'Expired'
    if left <= min_days:
        return 'TooSoonToShip'
    return 'OkToShip'


def fefo_key(lot):
    """Earliest expiration first; lots without an expiration date last; then lot id."""
    return (lot['expires'] == '', lot['expires'], lot['id'])


def eligible_lots(product, as_of, min_days=MIN_SHELF_LIFE_DAYS, site=None):
    """Lots of a product that can be picked on as_of, in FEFO order."""
    out = [lot for lot in lots()
           if lot['product'] == product and lot['quantity'] > 0
           and (site is None or lot['site'] == site)
           and (lot['expiryDate'] is None or days_left(lot, as_of) > min_days)]
    return sorted(out, key=fefo_key)


def next_lot(product, as_of, min_days=MIN_SHELF_LIFE_DAYS, site=None):
    """The lot to pick next, or None."""
    found = eligible_lots(product, as_of, min_days, site)
    return found[0] if found else None


def expiry_summary(as_of, min_days=MIN_SHELF_LIFE_DAYS):
    """Lots, units and value in stock by status, plus the share of units expiring within the window."""
    prices = purchase_prices()
    count = defaultdict(int)
    units = defaultdict(float)
    value = defaultdict(float)
    for lot in lots():
        if lot['quantity'] <= 0:
            continue
        s = status(lot, as_of, min_days)
        count[s] += 1
        units[s] += lot['quantity']
        value[s] += lot['quantity'] * prices[lot['product']][0]
    total = sum(units.values())
    return {
        'lots': dict(count),
        'units': dict(units),
        'value': {s: round(amount, 2) for s, amount in value.items()},
        'currencies': {currency for _, currency in prices.values()},
        'unitsInStock': total,
        'expiringPercent': 100.0 * units['TooSoonToShip'] / total if total else 0.0,
        'expiredPercent': 100.0 * units['Expired'] / total if total else 0.0,
    }


def pick_plan(lines, as_of, min_days=MIN_SHELF_LIFE_DAYS, site=None):
    """Allocate request lines [(product, quantity), ...] FEFO from one shared pool.

    Baskets (products with a BOM) are exploded into their parts. Returns
    {'lines': [{'product', 'quantity', 'components': [{'product', 'required', 'allocated', 'short'}]}],
     'picks': [(line number, product, lot id, quantity), ...]}.
    """
    kits = bom()
    remaining = {}
    picks = []
    out_lines = []
    for number, (product, quantity) in enumerate(lines, 1):
        parts = kits.get(product) or [(product, 1)]
        components = []
        for part, factor in parts:
            need = quantity * factor
            allocated = 0
            for lot in eligible_lots(part, as_of, min_days, site):
                left = remaining.get(lot['id'], lot['quantity'])
                if left <= 0 or allocated == need:
                    continue
                take = min(left, need - allocated)
                remaining[lot['id']] = left - take
                allocated += take
                picks.append((number, part, lot['id'], take))
            components.append({'product': part, 'required': need, 'allocated': allocated,
                               'short': need - allocated})
        out_lines.append({'product': product, 'quantity': quantity, 'components': components})
    return {'lines': out_lines, 'picks': picks}


def daily_demand(as_of, site=None, factor=1.0):
    """{date: {(site, part): units}} from the demand plan, exploded through the BOM, from as_of on."""
    start_day = datetime.date.fromisoformat(as_of)
    kits = bom()
    demand = defaultdict(lambda: defaultdict(int))
    for r in _rows('demandPlan.csv'):
        if site is not None and r['Location'] != site:
            continue
        first = _date(r['StartDate'])
        length = int(_number(r['PeriodLength']))
        quantity = int(round(_number(r['Quantity']) * factor))
        if length <= 0 or quantity <= 0:
            continue
        for i in range(length):
            day = first + datetime.timedelta(days=i)
            if day < start_day:
                continue
            baskets = (i + 1) * quantity // length - i * quantity // length
            if baskets == 0:
                continue
            for part, per in kits.get(r['Product']) or [(r['Product'], 1)]:
                demand[day][(r['Location'], part)] += baskets * per
    return demand


def simulate(as_of, min_days=MIN_SHELF_LIFE_DAYS, site=None, factor=1.0, incoming=None):
    """Day-by-day FEFO consumption of the BOM-exploded demand plan; demand at a location uses the
    lots at that site, and incoming lots (dicts with id, site, product, quantity, expiryDate, expires and
    arrival) from their arrival day on.

    Returns {'horizonEnd': date or None, 'lots': {lot id: {...}}, 'incoming': {lot id: {...}},
    'products': {part: {...}}}.
    """
    day0 = datetime.date.fromisoformat(as_of)
    demand = daily_demand(as_of, site, factor)
    horizon_end = max(demand) if demand else None
    stock = [lot for lot in lots() if lot['quantity'] > 0 and (site is None or lot['site'] == site)]
    arriving = [dict(lot) for lot in (incoming or []) if site is None or lot['site'] == site]
    by_key = defaultdict(list)
    for lot in stock + arriving:
        by_key[(lot['site'], lot['product'])].append(lot)
    for key in by_key:
        by_key[key].sort(key=fefo_key)
    left = {lot['id']: lot['quantity'] for lot in stock + arriving}
    used = defaultdict(float)
    demand_total = defaultdict(int)
    short = defaultdict(int)
    short_by_day = defaultdict(int)
    first_short = {}
    day = day0
    while horizon_end is not None and day <= horizon_end:
        for key, need in sorted(demand.get(day, {}).items()):
            part = key[1]
            demand_total[part] += need
            for lot in by_key.get(key, []):
                if need == 0:
                    break
                if lot.get('arrival') is not None and lot['arrival'] > day:
                    continue
                if lot['expiryDate'] is not None and (lot['expiryDate'] - day).days <= min_days:
                    continue
                take = min(left[lot['id']], need)
                if take <= 0:
                    continue
                left[lot['id']] -= take
                used[lot['id']] += take
                need -= take
            if need > 0:
                short[part] += need
                short_by_day[part, day] += need
                first_short.setdefault(part, day)
        day += datetime.timedelta(days=1)

    result = {}
    for lot in stock:
        start_left = days_left(lot, as_of)
        last_pick = lot['expiryDate'] - datetime.timedelta(days=min_days + 1) if lot['expiryDate'] else None
        remaining = left[lot['id']]
        if remaining <= 0:
            reason = None
        elif start_left is not None and start_left <= 0:
            reason = 'expired'
        elif start_left is not None and start_left <= min_days:
            reason = 'tooSoonToShip'
        elif horizon_end is not None and last_pick is not None and last_pick <= horizon_end:
            reason = 'notUsedInTime'
        else:
            reason = None
        result[lot['id']] = {
            'product': lot['product'],
            'quantity': lot['quantity'],
            'used': used[lot['id']],
            'atRisk': remaining if reason else 0,
            'reason': reason,
            'lastPickDate': last_pick,
            'daysLeft': start_left,
            'leftAtHorizon': remaining if not reason else 0,
        }
    arrived = {}
    for lot in arriving:
        last_pick = lot['expiryDate'] - datetime.timedelta(days=min_days + 1)
        remaining = left[lot['id']]
        reason = 'notUsedInTime' if remaining > 0 and horizon_end is not None and last_pick <= horizon_end else None
        arrived[lot['id']] = {
            'product': lot['product'],
            'quantity': lot['quantity'],
            'arrival': lot['arrival'],
            'used': used[lot['id']],
            'atRisk': remaining if reason else 0,
            'reason': reason,
            'lastPickDate': last_pick,
            'leftAtHorizon': remaining if not reason else 0,
        }
    parts = sorted({k[1] for k in by_key} | set(demand_total))
    per_product = {}
    for part in parts:
        per_product[part] = {
            'demand': demand_total[part],
            'shortage': short[part],
            'shortageNext14Days': sum(short_by_day[part, day0 + datetime.timedelta(days=i)] for i in range(14)),
            'firstShortageDate': first_short.get(part),
            'atRisk': sum(v['atRisk'] for v in result.values() if v['product'] == part),
            'used': sum(v['used'] for v in result.values() if v['product'] == part)
            + sum(v['used'] for v in arrived.values() if v['product'] == part),
            'incoming': sum(v['quantity'] for v in arrived.values() if v['product'] == part),
            'incomingAtRisk': sum(v['atRisk'] for v in arrived.values() if v['product'] == part),
        }
    return {'horizonEnd': horizon_end, 'lots': result, 'incoming': arrived, 'products': per_product}
