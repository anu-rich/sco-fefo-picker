"""A change is seen at once: in SCO's Business KPIs and in the pivots behind the IRIS BI dashboard.

IRIS BI answers a question it has answered before from its result cache. So every figure is read before a change, which
puts it into the cache, and again right after it, and both answers are compared with the oracles. The tests change the
running application and put everything back; they run last.

    python3 -m unittest discover -s tests/py -v
"""
import os
import unittest
from unittest import mock

import fefo_oracle
import ubl_oracle
from fefo_client import API, SCO, call, get

AS_OF = '2026-12-11'
DEEPSEE = SCO.replace('/api/SC', '/api/deepsee/v3/SC')
KPIS = ('FEFOExpiringUnitsPct', 'FEFOExpiredUnits', 'FEFOLotsTooSoonToShip', 'FEFOUnitsAtRisk', 'FEFOUnitsNotUsedInTime')
PIVOTS = ('FEFO/Units by expiry status.pivot', 'FEFO/Units at risk by reason.pivot')


def cells(reply):
    """The CellData entries of a DeepSee REST answer, wherever they sit."""
    if isinstance(reply, dict):
        if isinstance(reply.get('CellData'), list):
            return reply['CellData']
        for value in reply.values():
            found = cells(value)
            if found:
                return found
    return []


def figures():
    """{KPI or pivot: what SCO's Analytics API or IRIS BI says now}"""
    out = {}
    for name in KPIS:
        status, _, body = call('GET', f'{SCO}/scbi/v1/kpi/values/{name}')
        assert status == 200, (name, status, body)
        value = body['values'][0]
        # SCO rounds a percentage up to a whole percent; the exact figures are in the details
        out[name] = (value['details']['rawValue'], value['details']['baseValue']) if name.endswith('Pct') else value['value'] or 0
    for name in PIVOTS:
        status, _, body = call('POST', DEEPSEE + '/Data/PivotExecute', {'PIVOT': name})
        assert status == 200, (name, status, body)
        out[name] = sorted(round(float(c['ValueLogical'])) for c in cells(body) if c.get('ValueLogical') not in (None, ''))
    return out


def expected(as_of, without_lot=None, without_advice=None):
    """The same figures from the raw files, for a date, without one lot of the stock or one delivery note."""
    every_lot = fefo_oracle.lots
    with mock.patch.object(fefo_oracle, 'lots', lambda: [lot for lot in every_lot() if lot['id'] != without_lot]):
        stock = fefo_oracle.expiry_summary(as_of)
        incoming = [lot for lot in ubl_oracle.incoming(as_of) if not lot['id'].startswith(f'{without_advice}/')]
        risk = [lot for lot in fefo_oracle.simulate(as_of, incoming=incoming)['lots'].values() if lot['reason']]
    by_reason = {}
    for lot in risk:
        by_reason[lot['reason']] = by_reason.get(lot['reason'], 0) + lot['atRisk']
    return {
        'FEFOExpiringUnitsPct': (stock['units']['TooSoonToShip'], stock['unitsInStock']),
        'FEFOExpiredUnits': stock['units']['Expired'],
        'FEFOLotsTooSoonToShip': stock['lots']['TooSoonToShip'],
        'FEFOUnitsAtRisk': sum(by_reason.values()),
        'FEFOUnitsNotUsedInTime': by_reason['notUsedInTime'],
        'FEFO/Units by expiry status.pivot': sorted(int(units) for units in stock['units'].values()),
        'FEFO/Units at risk by reason.pivot': sorted(int(units) for units in by_reason.values()),
    }


class AtOnceTest(unittest.TestCase):

    def check(self, when, want):
        got = figures()
        for name in want:
            with self.subTest(when=when, figure=name):
                self.assertEqual(got[name], want[name])

    def test_after_a_change_of_the_as_of_date(self):
        self.check('before', expected(AS_OF))
        try:
            status, _, body = call('PUT', API + '/as-of', {'value': '2026-12-20'})
            self.assertEqual(status, 200, body)
            self.check('after the change', expected('2026-12-20'))
        finally:
            status, _, body = call('PUT', API + '/as-of', {'value': AS_OF})
        self.assertEqual(status, 200, body)
        self.check('after the change back', expected(AS_OF))

    def test_after_a_delivery_note_is_removed_and_received(self):
        advice = 'DA-20261210-eaeee8d5'  # the one whose lots change the units at risk the most
        with open(os.path.join(ubl_oracle.FOLDER, advice + '.xml'), 'rb') as f:
            document = f.read()
        self.check('before', expected(AS_OF))
        try:
            status, _, body = call('DELETE', API + '/despatch-advices/' + advice)
            self.assertEqual(status, 200, body)
            self.check('after it is removed', expected(AS_OF, without_advice=advice))
        finally:
            status, _, body = call('POST', API + '/despatch-advices', raw=document, headers={'Content-Type': 'application/xml'})
        self.assertEqual(status, 201, body)
        self.check('after it is received again', expected(AS_OF))

    def test_after_a_lot_leaves_the_stock_and_its_issue_is_closed(self):
        lot = next(lot for lot in get('/expiry-risk', reason='expired')[2]['items'])
        record = f"{SCO}/scdata/v1/productinventories/{lot['lotId']}"
        self.check('before', expected(AS_OF))
        try:
            status, _, body = call('PATCH', record, {'quantity': 0})
            self.assertEqual(status, 200, body)
            status, _, body = call('POST', API + '/expiry-risk/issues')
            self.assertEqual((status, body['closed'], body['failed']), (200, 1, 0), body)
            self.assertEqual(get('/issues/' + lot['issueUid'])[2]['status'], 'closed')
            self.assertEqual(get('/today')[2]['answers'][1]['title'], 'Pull 7 expired lots')
            self.check('after the sync closed its issue', expected(AS_OF, without_lot=lot['lotId']))
        finally:
            call('PATCH', record, {'quantity': lot['quantity']})
            status, _, body = call('POST', API + '/expiry-risk/issues')
        self.assertEqual((status, body['opened'], body['failed']), (200, 1, 0), body)
        self.check('after the lot is back', expected(AS_OF))


if __name__ == '__main__':
    unittest.main()
