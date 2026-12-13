"""The four answers of the home page (GET /today), recomputed from the contest CSV files and the despatch advices by
fefo_oracle.py and ubl_oracle.py.

    python3 -m unittest discover -s tests/py -v
"""
import collections
import datetime
import unittest

import fefo_oracle
import ubl_oracle
from fefo_client import get

AS_OF = '2026-12-11'


def on_order(part, by=datetime.date.max):
    """Units of a part on purchase orders that are not closed and ask for delivery by a date, less what their shipments
    carry."""
    orders = {r['ID']: r for r in fefo_oracle._rows('purchaseOrders.csv')}
    shipped = collections.Counter()
    for r in fefo_oracle._rows('supplyShipmentLines.csv'):
        shipped[r['OrderLineId']] += float(r['Quantity'])
    return sum(max(0, float(r['Quantity']) - shipped[r['ID']]) for r in fefo_oracle._rows('purchaseOrderLines.csv')
               if r['ProductId'] == part and orders[r['OrderId']]['Status'] != 'Closed'
               and fefo_oracle._date(orders[r['OrderId']]['RequestedDeliveryDate']) <= by)


def expected(as_of):
    """{answer id: its figures}"""
    day = datetime.date.fromisoformat(as_of)
    refused = list(ubl_oracle.refused(as_of).values())
    result = fefo_oracle.simulate(as_of, incoming=ubl_oracle.incoming(as_of))
    expired = [lot for lot in result['lots'].values() if lot['reason'] == 'expired']
    last = [lot for lot in result['lots'].values() if lot['reason'] == 'notUsedInTime' and (lot['lastPickDate'] - day).days <= 1]
    out = {
        'refuse': {'lots': len(refused), 'units': sum(lot['quantity'] for lot in refused), 'refusedValue': round(sum(lot['value'] for lot in refused), 2),
                   'arrivingToday': sum(1 for lot in refused if lot['arrival'] == day)},
        'pull': {'lots': len(expired), 'units': sum(lot['atRisk'] for lot in expired)},
        'lastDays': {'lots': len(last), 'units': sum(lot['atRisk'] for lot in last)},
        'order': {'units': 0},
    }
    short = [(p['firstShortageDate'], -p['shortage'], part) for part, p in result['products'].items() if p['firstShortageDate']]
    if short:
        first, units, part = min(short)
        soon = day + datetime.timedelta(days=13)
        out['order'] = {'units': -units, 'productId': part, 'firstShortageDate': first.isoformat(), 'onOrderUnits': on_order(part),
                        'next14Days': {'to': soon.isoformat(), 'units': result['products'][part]['shortageNext14Days'],
                                       'onOrderUnits': on_order(part, soon)}}
    return out


class TodayTest(unittest.TestCase):

    def test_the_figures_match_the_oracle(self):
        for as_of in (AS_OF, '2026-12-01', '2026-12-20', '2027-01-10'):
            with self.subTest(as_of=as_of):
                status, _, body = get('/today', asOf=as_of)
                self.assertEqual(status, 200, body)
                self.assertEqual((body['asOf'], body['minShelfLifeDays']), (as_of, 21))
                self.assertEqual([a['id'] for a in body['answers']], ['refuse', 'pull', 'lastDays', 'order'])
                for answer in body['answers']:
                    want = expected(as_of)[answer['id']]
                    self.assertEqual({key: answer.get(key) for key in want}, want, answer)

    def test_the_words_on_the_home_page(self):
        status, _, body = get('/today')
        self.assertEqual(status, 200, body)
        self.assertEqual([(a['title'], a['detail']) for a in body['answers']], [
            ('Refuse 17 lots at the dock',
             '3,004 units, USD 20,706 at purchase price, would arrive too old to ship. 8 of the lots are on trucks expected today or already past their ETA. '
             "The delivery notes are this entry's own examples."),
            ('Pull 8 expired lots', '5,091 units past their date, still in stock.'),
            ('Ship or promote 2 lots by tomorrow',
             'Peppermint Bark: 1,503 units, last day today. Roasted Cinnamon Almonds: 1,804 units, last day tomorrow. After that no store takes them.'),
            ('Order Dark Chocolate Santas',
             'The demand plan runs short on Dec 18, even with the trucks on the way: 1,973 units missing by Dec 24. '
             'Open orders should bring 1,632 by then. By Mar 12: 16,512 missing, 5,372 on order.'),
        ])


if __name__ == '__main__':
    unittest.main()
