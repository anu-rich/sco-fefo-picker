#!/usr/bin/env python3
"""Generate the despatch advices of FEFO Picker's own dataset (data/own/despatch-advices/).

One OASIS UBL 2.1 DespatchAdvice (an advance ship notice) for every supply shipment of the contest dataset
that is still in transit on the snapshot date (status Shipped, no delivery date): 110 documents. Supplier,
shipment, purchase orders, order lines, products, quantities and the despatch, estimated, requested and
committed dates come from the contest files. What the contest data does not have is generated here: the lots,
with lot numbers, manufacture dates and expiry dates, one despatch line per lot.

Rules (deterministic: every choice comes from a SHA-256 of the shipment id, the line and a purpose, so the
same input always gives the same bytes):
  * an order line of 120 units or more is split into two lots in 2 of 5 cases (40 to 70 percent in the first);
  * a lot is made 1 to 7 days before the despatch date and expires after the product's shelf life
    (SHELF_LIFE_DAYS, plus or minus 10 percent);
  * some lots are deliberately short-dated, with an expiry date counted from the estimated time of arrival:
    'short' lots expire 6 to 20 days after it (they can never ship to a store under the 21-day rule) and
    'tight' lots 23 to 32 days after it (they can ship, but only for a few days). Goods with a shelf life of
    120 days or less get one of the two in about 1 lot in 5, the others in about 1 in 25.

Element names, order and namespaces follow the UBL 2.1 schemas (OASIS Standard, 04 November 2013:
https://docs.oasis-open.org/ubl/os-UBL-2.1/UBL-2.1.html, section 3.1.16 Despatch Advice, schema
xsd/maindoc/UBL-DespatchAdvice-2.1.xsd); tests/py/test_ubl_schema.py validates every document against them.
Standard library only.

    python3 tests/py/contest_data.py                      download the contest CSV files first
    python3 data/own/generate_despatch_advices.py         write data/own/despatch-advices/*.xml
    python3 data/own/generate_despatch_advices.py --check compare with the committed files instead
"""
import argparse
import csv
import datetime
import hashlib
import os
import sys
import uuid
from xml.sax.saxutils import escape, quoteattr

HERE = os.path.dirname(os.path.abspath(__file__))
CONTEST = os.path.normpath(os.path.join(HERE, '..', 'contest'))
OUT = os.path.join(HERE, 'despatch-advices')

NS_DOC = 'urn:oasis:names:specification:ubl:schema:xsd:DespatchAdvice-2'
NS_CAC = 'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2'
NS_CBC = 'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2'

# Days from manufacture to expiry; assumptions for generated test data, not facts about real products.
SHELF_LIFE_DAYS = {
    'PART001': 540,  # Candy Canes
    'PART002': 150,  # Peppermint Bark
    'PART003': 56,   # Butter Sugar Cookies
    'PART004': 56,   # Gingerbread Cookies
    'PART005': 90,   # Gingerbread House Kit
    'PART006': 120,  # Shortbread Tin
    'PART007': 60,   # Milk Chocolate Truffles
    'PART008': 180,  # Dark Chocolate Santas
    'PART009': 365,  # Hot Cocoa Mix
    'PART010': 180,  # Roasted Cinnamon Almonds
    'PART011': 180,  # Honey Roasted Cashews
    'PART012': 180,  # Mixed Holiday Nuts
    'PART013': 120,  # Caramel Popcorn Tin
    'PART014': 180,  # Cranberry Granola Bars
    'PART015': 120,  # Chocolate Covered Pretzels
    'PART016': 730,  # Gift Basket & Wrap Set
}
DEFAULT_SHELF_LIFE_DAYS = 180
COUNTRY_CODES = {'USA': 'US', 'United States': 'US'}
NOTE = ('Generated test data for FEFO Picker: shipment, orders, products and quantities come from the contest '
        'dataset; lot numbers, manufacture and expiry dates are synthetic.')


def rows(folder, name):
    with open(os.path.join(folder, name), encoding='utf-8-sig', newline='') as f:
        return [r for r in csv.DictReader(f) if any((v or '').strip() for v in r.values())]


def unit(*parts):
    """A number in [0, 1) from a SHA-256 of the parts: the generator's only source of variation."""
    digest = hashlib.sha256(':'.join(str(p) for p in parts).encode('utf-8')).hexdigest()
    return int(digest[:12], 16) / float(1 << 48)


def pick(low, high, *parts):
    """A whole number from low to high (both included)."""
    return low + int(unit(*parts) * (high - low + 1))


def timestamp(text):
    return datetime.datetime.fromisoformat(text.strip()) if text and text.strip() else None


def supplier_code(name):
    """'Golden Oven Bakery' -> 'GOB'."""
    letters = [w[0] for w in name.replace('&', ' ').replace('.', ' ').split() if w[0].isalpha()]
    return ''.join(letters[:3]).upper() or 'SUP'


class Xml:
    """A small writer for indented XML with the namespace prefixes UBL documents use."""

    def __init__(self):
        self.lines = ['<?xml version="1.0" encoding="UTF-8"?>']
        self.depth = 0

    def open(self, name, attributes=''):
        self.lines.append('  ' * self.depth + '<' + name + attributes + '>')
        self.depth += 1

    def close(self, name):
        self.depth -= 1
        self.lines.append('  ' * self.depth + '</' + name + '>')

    def leaf(self, name, value, **attributes):
        if value is None or value == '':
            return
        extra = ''.join(' {}={}'.format(k, quoteattr(str(v))) for k, v in attributes.items())
        self.lines.append('  ' * self.depth + '<{}{}>{}</{}>'.format(name, extra, escape(str(value)), name))

    def text(self):
        return '\n'.join(self.lines) + '\n'


def party(x, wrapper, uid, name, address=None):
    x.open(wrapper)
    x.open('cac:Party')
    x.open('cac:PartyIdentification')
    x.leaf('cbc:ID', uid)
    x.close('cac:PartyIdentification')
    x.open('cac:PartyName')
    x.leaf('cbc:Name', name)
    x.close('cac:PartyName')
    if address:
        x.open('cac:PostalAddress')
        x.leaf('cbc:StreetName', address.get('Street'))
        x.leaf('cbc:CityName', address.get('City'))
        x.leaf('cbc:PostalZone', address.get('Zip'))
        x.leaf('cbc:CountrySubentity', address.get('State'))
        code = COUNTRY_CODES.get((address.get('Country') or '').strip())
        if code:
            x.open('cac:Country')
            x.leaf('cbc:IdentificationCode', code)
            x.close('cac:Country')
        x.close('cac:PostalAddress')
    x.close('cac:Party')
    x.close(wrapper)


def period(x, name, moment):
    if moment is None:
        return
    x.open(name)
    x.leaf('cbc:EndDate', moment.date().isoformat())
    x.leaf('cbc:EndTime', moment.time().isoformat())
    x.close(name)


def lots_for_line(shipment, line, product, despatched, eta, used_numbers, code):
    """The lots of one shipment line: [(quantity, lot number, manufacture date, expiry date, kind)]."""
    quantity = int(float(line['Quantity']))
    key = (shipment['ID'], line['lineNumber'])
    shares = [quantity]
    if quantity >= 120 and unit(*key, 'split') < 0.4:
        first = max(1, min(quantity - 1, round(quantity * (0.4 + 0.3 * unit(*key, 'share')))))
        shares = [first, quantity - first]
    shelf = SHELF_LIFE_DAYS.get(product, DEFAULT_SHELF_LIFE_DAYS)
    odds = 0.2 if shelf <= 120 else 0.04
    out = []
    for index, amount in enumerate(shares):
        lot_key = key + (index,)
        made = despatched.date() - datetime.timedelta(days=pick(1, 7, *lot_key, 'made'))
        draw = unit(*lot_key, 'dated')
        if draw < odds / 2:
            kind, expiry = 'short', eta.date() + datetime.timedelta(days=pick(6, 20, *lot_key, 'days'))
        elif draw < odds:
            kind, expiry = 'tight', eta.date() + datetime.timedelta(days=pick(23, 32, *lot_key, 'days'))
        else:
            life = round(shelf * (0.9 + 0.2 * unit(*lot_key, 'life')))
            kind, expiry = 'fresh', made + datetime.timedelta(days=life)
        made = min(made, expiry - datetime.timedelta(days=1))
        batch = pick(1, 89, *lot_key, 'batch')
        number = '{}{}{:02d}'.format(code, made.strftime('%y%m%d'), batch)
        while number in used_numbers:
            batch = batch % 99 + 1
            number = '{}{}{:02d}'.format(code, made.strftime('%y%m%d'), batch)
        used_numbers.add(number)
        out.append((amount, number, made, expiry, kind))
    return out


def advice(shipment, lines, data, used_numbers):
    """(file name, XML text, lot kinds) of the despatch advice for one shipment."""
    supplier = data['suppliers'][shipment['SupplierId']]
    destination = data['locations'].get(shipment['DestinationId'], {'Name': shipment['DestinationId']})
    carrier = data['carriers'].get(shipment['CarrierID'])
    despatched = timestamp(shipment['ShipDate'])
    eta = timestamp(shipment['ETA'])
    code = supplier_code(supplier['Name'])
    advice_id = 'DA-{}-{}'.format(despatched.strftime('%Y%m%d'), shipment['ID'][:8])
    orders = []
    for line in lines:
        if line['OrderId'] not in orders:
            orders.append(line['OrderId'])
    despatch_lines, kinds = [], []
    for line in lines:
        product = line['ProductId']
        for amount, number, made, expiry, kind in lots_for_line(shipment, line, product, despatched, eta, used_numbers, code):
            despatch_lines.append((line, product, amount, number, made, expiry))
            kinds.append(kind)

    x = Xml()
    x.open('DespatchAdvice', ' xmlns={} xmlns:cac={} xmlns:cbc={}'.format(quoteattr(NS_DOC), quoteattr(NS_CAC), quoteattr(NS_CBC)))
    x.leaf('cbc:UBLVersionID', '2.1')
    x.leaf('cbc:ID', advice_id)
    x.leaf('cbc:UUID', str(uuid.uuid5(uuid.NAMESPACE_URL, 'urn:sco-fefo-picker:despatch-advice:' + shipment['ID'])))
    x.leaf('cbc:IssueDate', despatched.date().isoformat())
    x.leaf('cbc:IssueTime', despatched.time().isoformat())
    x.leaf('cbc:Note', NOTE)
    x.leaf('cbc:LineCountNumeric', len(despatch_lines))
    for order in orders:
        x.open('cac:OrderReference')
        x.leaf('cbc:ID', order)
        x.close('cac:OrderReference')
    party(x, 'cac:DespatchSupplierParty', supplier['ID'], supplier['Name'])
    party(x, 'cac:DeliveryCustomerParty', shipment['DestinationId'], destination.get('Name'), destination)
    x.open('cac:Shipment')
    x.leaf('cbc:ID', shipment['ID'])
    x.open('cac:Delivery')
    period(x, 'cac:RequestedDeliveryPeriod', timestamp(shipment['RequestedDeliveryDate']))
    period(x, 'cac:PromisedDeliveryPeriod', timestamp(shipment['CommittedDeliveryDate']))
    period(x, 'cac:EstimatedDeliveryPeriod', eta)
    if carrier:
        x.open('cac:CarrierParty')
        x.open('cac:PartyIdentification')
        x.leaf('cbc:ID', carrier['ID'])
        x.close('cac:PartyIdentification')
        x.open('cac:PartyName')
        x.leaf('cbc:Name', carrier['Name'])
        x.close('cac:PartyName')
        x.close('cac:CarrierParty')
    x.open('cac:Despatch')
    x.leaf('cbc:ActualDespatchDate', despatched.date().isoformat())
    x.leaf('cbc:ActualDespatchTime', despatched.time().isoformat())
    x.close('cac:Despatch')
    x.close('cac:Delivery')
    x.close('cac:Shipment')
    for number, (line, product, amount, lot, made, expiry) in enumerate(despatch_lines, 1):
        x.open('cac:DespatchLine')
        x.leaf('cbc:ID', number)
        x.leaf('cbc:DeliveredQuantity', amount, unitCode='EA')
        x.open('cac:OrderLineReference')
        x.leaf('cbc:LineID', line['OrderLineNumber'])
        x.open('cac:OrderReference')
        x.leaf('cbc:ID', line['OrderId'])
        x.close('cac:OrderReference')
        x.close('cac:OrderLineReference')
        x.open('cac:Item')
        x.leaf('cbc:Name', data['products'].get(product, product))
        x.open('cac:BuyersItemIdentification')
        x.leaf('cbc:ID', product)
        x.close('cac:BuyersItemIdentification')
        x.open('cac:ItemInstance')
        x.leaf('cbc:ManufactureDate', made.isoformat())
        x.open('cac:LotIdentification')
        x.leaf('cbc:LotNumberID', lot)
        x.leaf('cbc:ExpiryDate', expiry.isoformat())
        x.close('cac:LotIdentification')
        x.close('cac:ItemInstance')
        x.close('cac:Item')
        x.close('cac:DespatchLine')
    x.close('DespatchAdvice')
    return advice_id + '.xml', x.text(), kinds


def generate(contest=CONTEST):
    """{file name: XML text} for every supply shipment in transit, plus counts of the lot kinds."""
    data = {
        'suppliers': {r['ID']: r for r in rows(contest, 'suppliers.csv')},
        'locations': {r['ID']: r for r in rows(contest, 'locations.csv')},
        'carriers': {r['ID']: r for r in rows(contest, 'carriers.csv')},
        'products': {r['ID']: r['Name'] for r in rows(contest, 'products.csv')},
    }
    lines = {}
    for line in rows(contest, 'supplyShipmentLines.csv'):
        lines.setdefault(line['ShipmentId'], []).append(line)
    in_transit = [s for s in rows(contest, 'supplyShipments.csv')
                  if s['Status'].strip() == 'Shipped' and not s['DeliveryDate'].strip()]
    in_transit.sort(key=lambda s: (s['ShipDate'], s['ID']))
    documents, kinds, used_numbers = {}, {}, set()
    for shipment in in_transit:
        mine = sorted(lines.get(shipment['ID'], []), key=lambda l: int(float(l['lineNumber'])))
        if not mine:
            continue
        name, text, lot_kinds = advice(shipment, mine, data, used_numbers)
        documents[name] = text
        for kind in lot_kinds:
            kinds[kind] = kinds.get(kind, 0) + 1
    return documents, kinds


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--contest', default=CONTEST, help='folder with the contest CSV files')
    parser.add_argument('--out', default=OUT, help='folder for the XML files')
    parser.add_argument('--check', action='store_true', help='compare with the files in --out instead of writing')
    args = parser.parse_args()
    if not os.path.exists(os.path.join(args.contest, 'supplyShipments.csv')):
        sys.exit('The contest CSV files are not in {}; run python3 tests/py/contest_data.py first.'.format(args.contest))
    documents, kinds = generate(args.contest)
    if args.check:
        present = sorted(n for n in os.listdir(args.out) if n.endswith('.xml'))
        different = [n for n in documents if not os.path.exists(os.path.join(args.out, n))
                     or open(os.path.join(args.out, n), encoding='utf-8', newline='').read() != documents[n]]
        extra = sorted(set(present) - set(documents))
        if different or extra:
            sys.exit('differs: {} documents, extra files: {}'.format(len(different), extra))
        print('{} documents match'.format(len(documents)))
        return
    os.makedirs(args.out, exist_ok=True)
    for name in os.listdir(args.out):
        if name.endswith('.xml') and name not in documents:
            os.remove(os.path.join(args.out, name))
    for name, text in documents.items():
        with open(os.path.join(args.out, name), 'w', encoding='utf-8', newline='\n') as f:
            f.write(text)
    print('{} despatch advices, lots: {}'.format(len(documents), ', '.join('{} {}'.format(v, k) for k, v in sorted(kinds.items()))))


if __name__ == '__main__':
    main()
