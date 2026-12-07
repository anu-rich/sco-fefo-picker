"""Independent oracle for the goods-in check: reads the UBL despatch advices in data/own/despatch-advices/ with
xml.etree (not the application's ObjectScript parser) and the contest CSV files, and works out what the
application should answer. Standard library only; nothing here imports or calls the application.

Rules, as the README states them:
* the expected arrival of a shipment still in transit is its estimated delivery date, or the as-of date when
  that date has passed (an overdue shipment can come any time now);
* days left at arrival = expiry date - expected arrival, in calendar days;
* a lot is refused when it has the minimum shelf life (21 days) or fewer left at arrival, because no store
  shipment could take it; every other lot is accepted and becomes incoming supply on its arrival day.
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


def check(as_of, min_days=MIN_SHELF_LIFE_DAYS):
    """[(advice, [lot with arrival, daysLeftAtArrival, verdict])] for the advices of shipments in transit."""
    day = datetime.date.fromisoformat(as_of)
    open_shipments = in_transit_shipments()
    out = []
    for advice in advices():
        if advice['shipmentId'] not in open_shipments:
            continue
        arrival = max(advice['estimatedArrival'], day)
        lots = []
        for line in advice['lines']:
            left = (line['expiryDate'] - arrival).days
            lots.append(dict(line, arrival=arrival, daysLeftAtArrival=left,
                             verdict='refuse' if left <= min_days else 'accept',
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
