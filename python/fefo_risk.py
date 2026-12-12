"""Expiry risk for FEFO Picker: a first-expired-first-out simulation of the demand plan.

IRIS runs this module as Embedded Python (class FEFO.Risk.Simulation), passing rows it read from SCO's
SC_Data tables. There is no IRIS import here, so the module can be tested on its own.

The model, in plain words:

1. Demand. Each DemandPlan row (a quantity of gift baskets for a period of N days) is spread over its
   days as whole baskets: day i of the period gets floor((i+1)*Q/N) - floor(i*Q/N). Days before the
   as-of date are in the past and do not count. A what-if factor scales every quantity first.
2. Parts. Baskets are exploded into parts through the BOM (lines in effect on the as-of date,
   alternates left out). A product without BOM lines is its own part.
3. Picking. For every site and part, the days with demand are walked in order. A lot can be picked on a
   day while it has more days left than the minimum shelf life, so its last pick day is its expiration
   date minus (minimum shelf life + 1) days. Each day's demand takes from the pickable lots in FEFO order
   (expiration timestamp, lots without a date last, then lot id). Demand that no lot can cover is a
   shortage; per part it is counted for the whole plan and for the next 14 days, the as-of date included.
4. Incoming supply. Lots on the way (the accepted lots of the suppliers' despatch advices) join the same
   FEFO order from their arrival day on. IRIS decides which lots are accepted and when they arrive
   (FEFO.Inbound.GoodsIn); this module only uses them.
5. Risk. A lot in stock is at risk when it is already expired, already too close to expiry to ship, or
   still holds stock after its last pick day although that day falls inside the plan; an incoming lot
   when it still holds stock after its last pick day inside the plan. Lots whose last pick day is after
   the end of the plan are not judged.

Each lot at risk gets a severity (1 act today, 2 this week, 3 plan ahead), an action and a one-line
suggestion that also serves as the SCO issue description (at most 128 characters).
"""
import datetime
from collections import defaultdict

DESCRIPTION_LIMIT = 128  # SC.Data.Issue.description holds 128 characters
REASONS = ('expired', 'tooSoonToShip', 'notUsedInTime')
SOON_DAYS = 14  # the days of shortageNext14Days, the as-of date included


def _number(value):
    if value is None or value == '':
        return 0.0
    return float(value)


def _whole(value):
    """2960.0 -> 2960, so that JSON shows whole numbers as whole numbers."""
    value = float(value)
    return int(value) if value.is_integer() else round(value, 3)


def _date(text):
    text = (text or '').strip()
    return datetime.date.fromisoformat(text[:10]) if text else None


def _iso(day):
    return day.isoformat() if day else None


def _month_day(day, as_of_day):
    """Jan 11, or Jan 14, 2028 for a day more than 300 days from the as-of date (as FEFO.Core.Text writes dates)."""
    text = '{} {}'.format(day.strftime('%b'), day.day)
    return '{}, {}'.format(text, day.year) if abs((day - as_of_day).days) > 300 else text


def _units(value):
    value = float(value)
    return '{:,.0f}'.format(value) if value.is_integer() else '{:,}'.format(round(value, 3))


def spread(quantity, days):
    """Whole units of quantity over days; the parts add up to quantity exactly."""
    return [((i + 1) * quantity) // days - (i * quantity) // days for i in range(days)]


def bill_of_materials(bom_rows, as_of_day):
    """bom_rows: [kit, part, quantity, isAlternate, from, to, uid]. Returns ({kit: [(part, per kit)]},
    {part: [kits]}), lines in uid order."""
    kits = defaultdict(list)
    used_in = defaultdict(list)
    for kit, part, quantity, alternate, start, end, uid in sorted(bom_rows, key=lambda r: str(r[6])):
        if alternate not in (None, '', 0, '0', False):
            continue
        first, last = _date(start), _date(end)
        if (first and first > as_of_day) or (last and last < as_of_day):
            continue
        per = _number(quantity)
        if not part or per <= 0:
            continue
        kits[kit].append((part, per))
        if kit not in used_in[part]:
            used_in[part].append(kit)
    return dict(kits), {part: sorted(names) for part, names in used_in.items()}


def _fefo_key(lot):
    return (lot['expires'] == '', lot['expires'], lot['id'])


def advise(lot, reason, at_risk, as_of_day, kits):
    """(severity, action, suggestion) for a lot at risk; the suggestion fits in DESCRIPTION_LIMIT."""
    units = _units(at_risk)
    if reason == 'expired':
        severity, action = 1, 'writeOff'
        tail = '{} units expired {}. Quarantine and write off.'.format(units, _month_day(lot['expiry'], as_of_day))
    elif reason == 'tooSoonToShip':
        if lot['daysLeft'] <= 7:
            severity, action = 1, 'donate'
            tail = '{} units expire {}. Donate or sell to staff now.'.format(units, _month_day(lot['expiry'], as_of_day))
        else:
            severity, action = 2, 'markdown'
            tail = '{} units expire {}, too soon to ship. Sell at markdown or outlet.'.format(
                units, _month_day(lot['expiry'], as_of_day))
    else:
        to_go = (lot['lastPick'] - as_of_day).days
        severity = 1 if to_go <= 2 else (2 if to_go <= 7 else 3)
        action = 'pullForward'
        if kits:
            who = ', '.join(kits) if len(kits) <= 3 else '{}, {} and {} more'.format(kits[0], kits[1], len(kits) - 2)
            how = 'Promote {} or sell elsewhere.'.format(who)
        else:
            how = 'Sell elsewhere or move it.'
        tail = '{} units will not ship by {}. {}'.format(units, _month_day(lot['lastPick'], as_of_day), how)
    name = lot['name']
    short_name = name.split(' (')[0]
    for label in (name, short_name, short_name[:24].rstrip()):
        text = 'Lot {} {}: {}'.format(lot['id'][:8], label, tail)
        if len(text) <= DESCRIPTION_LIMIT:
            return severity, action, text
    return severity, action, text[:DESCRIPTION_LIMIT]


def run(lot_rows, plan_rows, bom_rows, product_rows, threshold_rows, as_of, min_days=21, site=None, factor=1.0,
        incoming_rows=None):
    """Simulate and classify.

    lot_rows:       [uid, site, product, quantity, quantityReserved, expiration timestamp text]
    plan_rows:      [location, product, start timestamp text, period days, quantity]
    bom_rows:       [kit, part, quantity, isAlternate, effective from, effective to, uid]
    product_rows:   [uid, name]
    threshold_rows: [site, product, lower, upper]
    incoming_rows:  [key, site, product, quantity, expiration date text, arrival date text, lot number,
                     despatch advice id]: accepted lots on the way
    Returns a dict ready for JSON: asOf, minShelfLifeDays, demandFactor, site, horizon, summary, lots
    (every lot in stock, the lots at risk first), incoming (every incoming lot, in arrival order) and
    products (every part with stock, incoming supply or demand).
    """
    day0 = datetime.date.fromisoformat(as_of)
    wanted_site = site.upper() if site else None
    names = {str(uid): (name or str(uid)) for uid, name in product_rows}
    kits, used_in = bill_of_materials(bom_rows, day0)

    # lots in stock, per (site, part), in FEFO order
    queues = defaultdict(list)
    for uid, lot_site, part, quantity, reserved, expires in lot_rows:
        if wanted_site and str(lot_site).upper() != wanted_site:
            continue
        available = _number(quantity) - _number(reserved)
        if available <= 0:
            continue
        expires = (expires or '').split('.')[0].strip()
        expiry = _date(expires)
        queues[(lot_site, part)].append({
            'id': str(uid), 'site': lot_site, 'part': part, 'name': names.get(part, part),
            'available': available, 'left': available, 'used': 0.0,
            'expires': expires, 'expiry': expiry,
            'daysLeft': (expiry - day0).days if expiry else None,
            'lastPick': expiry - datetime.timedelta(days=min_days + 1) if expiry else None,
        })
    arriving = []
    for key, lot_site, part, quantity, expires, arrival, number, advice in (incoming_rows or []):
        if wanted_site and str(lot_site).upper() != wanted_site:
            continue
        available = _number(quantity)
        expiry, arrives = _date(expires), _date(arrival)
        if available <= 0 or arrives is None:
            continue
        lot = {
            'id': str(key), 'site': lot_site, 'part': part, 'name': names.get(part, part),
            'available': available, 'left': available, 'used': 0.0,
            'expires': (expires or '').strip()[:10], 'expiry': expiry, 'arrival': arrives,
            'daysLeft': (expiry - arrives).days if expiry else None,
            'lastPick': expiry - datetime.timedelta(days=min_days + 1) if expiry else None,
            'lotNumber': number, 'adviceId': advice,
        }
        arriving.append(lot)
        queues[(lot_site, part)].append(lot)
    for queue in queues.values():
        queue.sort(key=_fefo_key)

    # demand per (site, part) per day, from the as-of date on
    demand = defaultdict(lambda: defaultdict(int))
    for location, product, start, days, quantity in plan_rows:
        if wanted_site and str(location).upper() != wanted_site:
            continue
        days, baskets = int(_number(days)), int(round(_number(quantity) * factor))
        first = _date(start)
        if days <= 0 or baskets <= 0 or first is None:
            continue
        parts = kits.get(product) or [(product, 1)]
        for offset, count in enumerate(spread(baskets, days)):
            day = first + datetime.timedelta(days=offset)
            if count and day >= day0:
                for part, per in parts:
                    demand[(location, part)][day] += count * per
    horizon_end = max((day for per_day in demand.values() for day in per_day), default=None)

    # walk each (site, part): a pointer skips lots whose last pick day has passed
    shortage = defaultdict(float)
    shortage_soon = defaultdict(float)
    soon_ends = day0 + datetime.timedelta(days=SOON_DAYS)
    first_short = {}
    demand_total = defaultdict(float)
    for key, per_day in demand.items():
        queue = queues.get(key, [])
        start = 0
        for day in sorted(per_day):
            need = per_day[day]
            demand_total[key[1]] += need
            while start < len(queue) and queue[start]['lastPick'] is not None and queue[start]['lastPick'] < day:
                start += 1
            index = start
            while need > 0 and index < len(queue):
                lot = queue[index]
                if lot['left'] > 0 and lot.get('arrival', day0) <= day and (lot['lastPick'] is None or lot['lastPick'] >= day):
                    take = min(lot['left'], need)
                    lot['left'] -= take
                    lot['used'] += take
                    need -= take
                index += 1
            if need > 0:
                shortage[key[1]] += need
                if day < soon_ends:
                    shortage_soon[key[1]] += need
                if key[1] not in first_short or day < first_short[key[1]]:
                    first_short[key[1]] = day

    # classify every lot in stock
    lots = []
    for queue in queues.values():
        for lot in queue:
            if 'arrival' in lot:
                continue
            reason = None
            if lot['left'] > 0:
                if lot['daysLeft'] is not None and lot['daysLeft'] <= 0:
                    reason = 'expired'
                elif lot['daysLeft'] is not None and lot['daysLeft'] <= min_days:
                    reason = 'tooSoonToShip'
                elif horizon_end and lot['lastPick'] is not None and lot['lastPick'] <= horizon_end:
                    reason = 'notUsedInTime'
            at_risk = lot['left'] if reason else 0.0
            if lot['daysLeft'] is None:
                status = 'NoExpiryDate'
            elif lot['daysLeft'] <= 0:
                status = 'Expired'
            elif lot['daysLeft'] <= min_days:
                status = 'TooSoonToShip'
            else:
                status = 'OkToShip'
            part_kits = used_in.get(lot['part'], [])
            severity = action = suggestion = None
            if reason:
                severity, action, suggestion = advise(lot, reason, at_risk, day0, part_kits)
            last_pick = lot['lastPick'] if status == 'OkToShip' else None
            lots.append({
                'lotId': lot['id'], 'lot': lot['id'][:8], 'productId': lot['part'], 'name': lot['name'],
                'site': lot['site'], 'quantity': _whole(lot['available']),
                'expirationDate': _iso(lot['expiry']), 'daysLeft': lot['daysLeft'], 'status': status,
                'lastPickDate': _iso(last_pick), 'usedByPlan': _whole(lot['used']), 'atRisk': _whole(at_risk),
                'reason': reason, 'severity': severity, 'action': action, 'suggestedAction': suggestion,
                'kits': part_kits, 'leftAtHorizon': _whole(0 if reason else lot['left']),
            })

    def risk_order(item):
        when = item['lastPickDate'] if item['reason'] == 'notUsedInTime' else item['expirationDate']
        return (item['reason'] is None, item['severity'] or 9, when or '9999-12-31', -item['atRisk'], item['lotId'])
    lots.sort(key=risk_order)

    # the incoming lots, in arrival order
    incoming = []
    for lot in sorted(arriving, key=lambda x: (x['arrival'], _fefo_key(x))):
        late = lot['left'] > 0 and horizon_end is not None and lot['lastPick'] is not None and lot['lastPick'] <= horizon_end
        incoming.append({
            'key': lot['id'], 'lotNumber': lot['lotNumber'], 'despatchAdviceId': lot['adviceId'],
            'productId': lot['part'], 'name': lot['name'], 'site': lot['site'], 'quantity': _whole(lot['available']),
            'arrivalDate': _iso(lot['arrival']), 'expirationDate': _iso(lot['expiry']),
            'daysLeftAtArrival': lot['daysLeft'], 'lastPickDate': _iso(lot['lastPick']),
            'usedByPlan': _whole(lot['used']), 'atRisk': _whole(lot['left'] if late else 0),
            'reason': 'notUsedInTime' if late else None,
            'leftAtHorizon': _whole(0 if late else lot['left']),
            'kits': used_in.get(lot['part'], []),
        })

    # per part
    thresholds = defaultdict(lambda: [0.0, 0.0, 0])
    for t_site, part, lower, upper in threshold_rows:
        if wanted_site and str(t_site).upper() != wanted_site:
            continue
        entry = thresholds[part]
        entry[0] += _number(lower)
        entry[1] += _number(upper)
        entry[2] += 1
    parts = sorted({key[1] for key in queues} | set(demand_total))
    products = []
    for part in parts:
        mine = [lot for lot in lots if lot['productId'] == part]
        coming = [lot for lot in incoming if lot['productId'] == part]
        pickable_now = sum(lot['quantity'] for lot in mine if lot['status'] in ('OkToShip', 'NoExpiryDate'))
        entry = thresholds.get(part)
        lower = entry[0] if entry and entry[2] else None
        products.append({
            'productId': part, 'name': names.get(part, part),
            'lots': len(mine), 'units': _whole(sum(lot['quantity'] for lot in mine)),
            'pickableUnitsNow': _whole(pickable_now),
            'incomingLots': len(coming), 'incomingUnits': _whole(sum(lot['quantity'] for lot in coming)),
            'firstArrivalDate': min((lot['arrivalDate'] for lot in coming), default=None),
            'incomingAtRisk': _whole(sum(lot['atRisk'] for lot in coming)),
            'demand': _whole(demand_total.get(part, 0)),
            'used': _whole(sum(lot['usedByPlan'] for lot in mine) + sum(lot['usedByPlan'] for lot in coming)),
            'shortage': _whole(shortage.get(part, 0)), 'shortageNext14Days': _whole(shortage_soon.get(part, 0)),
            'firstShortageDate': _iso(first_short.get(part)),
            'atRisk': _whole(sum(lot['atRisk'] for lot in mine)),
            'lotsAtRisk': sum(1 for lot in mine if lot['reason']),
            'lowerThreshold': _whole(lower) if lower is not None else None,
            'upperThreshold': _whole(entry[1]) if entry and entry[2] else None,
            'belowLowerThreshold': bool(lower is not None and pickable_now < lower),
            'kits': used_in.get(part, []),
        })

    units_in_stock = sum(lot['quantity'] for lot in lots)
    at_risk_lots = [lot for lot in lots if lot['reason']]
    units_at_risk = sum(lot['atRisk'] for lot in at_risk_lots)
    by_reason = {}
    for reason in REASONS:
        chosen = [lot for lot in at_risk_lots if lot['reason'] == reason]
        by_reason[reason] = {'lots': len(chosen), 'units': _whole(sum(lot['atRisk'] for lot in chosen))}
    demand_units = sum(demand_total.values())
    shortage_units = sum(shortage.values())
    summary = {
        'lotsInStock': len(lots), 'unitsInStock': _whole(units_in_stock),
        'lotsAtRisk': len(at_risk_lots), 'unitsAtRisk': _whole(units_at_risk),
        'unitsAtRiskPercent': round(100.0 * units_at_risk / units_in_stock, 2) if units_in_stock else 0.0,
        'byReason': by_reason,
        'demandUnits': _whole(demand_units), 'usedUnits': _whole(demand_units - shortage_units),
        'shortageUnits': _whole(shortage_units),
        'incoming': {
            'lots': len(incoming), 'units': _whole(sum(lot['quantity'] for lot in incoming)),
            'usedUnits': _whole(sum(lot['usedByPlan'] for lot in incoming)),
            'lotsAtRisk': sum(1 for lot in incoming if lot['reason']),
            'unitsAtRisk': _whole(sum(lot['atRisk'] for lot in incoming)),
        },
    }
    horizon = {'from': as_of, 'to': _iso(horizon_end),
               'days': (horizon_end - day0).days + 1 if horizon_end else 0,
               'next14DaysTo': _iso(soon_ends - datetime.timedelta(days=1))}
    return {
        'asOf': as_of, 'minShelfLifeDays': min_days, 'demandFactor': factor, 'site': site or None,
        'horizon': horizon, 'summary': summary, 'lots': lots, 'incoming': incoming, 'products': products,
    }
