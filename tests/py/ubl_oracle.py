"""Independent oracle for the goods-in check: reads the UBL despatch advices in data/own/despatch-advices/ with
xml.etree (not the application's ObjectScript parser) and the contest CSV files, and works out what the
application should answer. Standard library only; nothing here imports or calls the application.

Rules, as docs/REFERENCE.md states them:
* the expected arrival of a shipment still in transit is its estimated delivery date (ETA), or the as-of date when
  that date has passed (the shipment can come any time now);
* a shipment in transit is past its ETA when that date is before the as-of date, and past the promised date when the
  CommittedDeliveryDate of the contest's file is;
* days left at arrival = expiry date - expected arrival, in calendar days;
* a lot is refused when it has the minimum shelf life (21 days) or fewer left at arrival, because no store
  shipment could take it; every other lot is accepted and becomes incoming supply on its arrival day;
* a lot's value is its quantity times value / quantity of its purchase order line;
* a delivery is late when it arrived more than 8 hours after the date the supplier promised (CommittedDeliveryDate).
"""
import datetime
import os
import xml.etree.ElementTree as ET

import fefo_oracle

FOLDER = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'data', 'own', 'despatch-advices'))
NS = {
    'da': 'urn:oasis:names:specification:ubl:schema:xsd:DespatchAdvice-2',
    'cac': 'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2',
    'cbc': 'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2',
}
MIN_SHELF_LIFE_DAYS = 21
TOLERANCE = datetime.timedelta(hours=8)


def _text(node, path):
    found = node.find(path, NS)
    return found.text.strip() if found is not None and found.text else None


def _date(text):
    return datetime.date.fromisoformat(text[:10]) if text else None


def read(path):
    """One despatch advice as a dict with its lines (one lot each)."""
    root = ET.parse(path).getroot()
    delivery = 'cac:Shipment/cac:Delivery/'
    advice = {
        'file': os.path.basename(path),
        'id': _text(root, 'cbc:ID'),
        'uuid': _text(root, 'cbc:UUID'),
        'issueDate': _text(root, 'cbc:IssueDate'),
        'supplierId': _text(root, 'cac:DespatchSupplierParty/cac:Party/cac:PartyIdentification/cbc:ID'),
        'supplierName': _text(root, 'cac:DespatchSupplierParty/cac:Party/cac:PartyName/cbc:Name'),
        'site': _text(root, 'cac:DeliveryCustomerParty/cac:Party/cac:PartyIdentification/cbc:ID'),
        'shipmentId': _text(root, 'cac:Shipment/cbc:ID'),
        'estimatedArrival': _date(_text(root, delivery + 'cac:EstimatedDeliveryPeriod/cbc:EndDate')),
        'requestedDelivery': _date(_text(root, delivery + 'cac:RequestedDeliveryPeriod/cbc:EndDate')),
        'promisedDelivery': _date(_text(root, delivery + 'cac:PromisedDeliveryPeriod/cbc:EndDate')),
        'lines': [],
    }
    for line in root.findall('cac:DespatchLine', NS):
        lot = 'cac:Item/cac:ItemInstance/cac:LotIdentification/'
        advice['lines'].append({
            'lineId': _text(line, 'cbc:ID'),
            'quantity': float(_text(line, 'cbc:DeliveredQuantity')),
            'orderId': _text(line, 'cac:OrderLineReference/cac:OrderReference/cbc:ID'),
            'orderLineId': _text(line, 'cac:OrderLineReference/cbc:LineID'),
            'productId': _text(line, 'cac:Item/cac:BuyersItemIdentification/cbc:ID'),
            'lotNumber': _text(line, lot + 'cbc:LotNumberID'),
            'expiryDate': _date(_text(line, lot + 'cbc:ExpiryDate')),
        })
    return advice


def advices():
    """Every despatch advice of the dataset, in file name order."""
    return [read(os.path.join(FOLDER, name)) for name in sorted(os.listdir(FOLDER)) if name.endswith('.xml')]


def in_transit_shipments():
    """Ids of the contest's supply shipments that have not been delivered."""
    return {r['ID'] for r in fefo_oracle._rows('supplyShipments.csv') if not r['DeliveryDate'].strip()}


def prices():
    """{(purchase order id, line number): (price per unit, currency)}"""
    return {(r['OrderId'], r['lineNumber']): (float(r['Value']) / float(r['Quantity']), r['Currency'])
            for r in fefo_oracle._rows('purchaseOrderLines.csv')}


def check(as_of, min_days=MIN_SHELF_LIFE_DAYS):
    """[(advice, [lot with arrival, daysLeftAtArrival, verdict, value, currency])] for the advices of shipments in
    transit."""
    day = datetime.date.fromisoformat(as_of)
    open_shipments = in_transit_shipments()
    price = prices()
    out = []
    for advice in advices():
        if advice['shipmentId'] not in open_shipments:
            continue
        arrival = max(advice['estimatedArrival'], day)
        lots = []
        for line in advice['lines']:
            left = (line['expiryDate'] - arrival).days
            unit_price, currency = price[(line['orderId'], line['orderLineId'])]
            lots.append(dict(line, arrival=arrival, daysLeftAtArrival=left,
                             verdict='refuse' if left <= min_days else 'accept',
                             value=round(unit_price * line['quantity'], 2), currency=currency,
                             key='{}/{}'.format(advice['id'], line['lineId'])))
        out.append((advice, lots))
    return out


def incoming(as_of, min_days=MIN_SHELF_LIFE_DAYS):
    """The accepted lots as incoming supply for fefo_oracle.simulate."""
    return [{'id': lot['key'], 'site': advice['site'], 'product': lot['productId'], 'quantity': lot['quantity'],
             'expiryDate': lot['expiryDate'], 'expires': lot['expiryDate'].isoformat(), 'arrival': lot['arrival']}
            for advice, lots in check(as_of, min_days) for lot in lots if lot['verdict'] == 'accept']


def refused(as_of, min_days=MIN_SHELF_LIFE_DAYS):
    """{lot key: lot} of the refused lots."""
    return {lot['key']: dict(lot, shipmentId=advice['shipmentId'], adviceId=advice['id'])
            for advice, lots in check(as_of, min_days) for lot in lots if lot['verdict'] == 'refuse'}


def suppliers(as_of, min_days=MIN_SHELF_LIFE_DAYS):
    """{supplier id: figures} for every supplier, and under None the same for all of them together."""
    names = {r['ID']: r['Name'] for r in fefo_oracle._rows('suppliers.csv')}
    fields = ('deliveries', 'onTime', 'late', 'shipmentsInTransit', 'overdueShipments', 'pastPromisedShipments', 'refusedLots', 'refusedUnits', 'refusedValue')
    out = {key: dict.fromkeys(fields, 0) for key in [None, *names]}
    for key, name in names.items():
        out[key]['name'] = name
    day = datetime.date.fromisoformat(as_of)
    for r in fefo_oracle._rows('supplyShipments.csv'):
        if not r['DeliveryDate'].strip():
            for row in (out[None], out[r['SupplierId']]):
                row['pastPromisedShipments'] += _date(r['CommittedDeliveryDate']) < day
            continue
        late = (datetime.datetime.fromisoformat(r['DeliveryDate']) - datetime.datetime.fromisoformat(r['CommittedDeliveryDate'])) > TOLERANCE
        for row in (out[None], out[r['SupplierId']]):
            row['deliveries'] += 1
            row['late' if late else 'onTime'] += 1
    for advice, lots in check(as_of, min_days):
        refused_lots = [lot for lot in lots if lot['verdict'] == 'refuse']
        for row in (out[None], out[advice['supplierId']]):
            row['shipmentsInTransit'] += 1
            row['overdueShipments'] += advice['estimatedArrival'] < day
            row['refusedLots'] += len(refused_lots)
            row['refusedUnits'] += sum(lot['quantity'] for lot in refused_lots)
            row['refusedValue'] = round(row['refusedValue'] + sum(lot['value'] for lot in refused_lots), 2)
    return out
