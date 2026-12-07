"""Goods in through the REST API: the despatch advices of data/own/despatch-advices as the application received
them, checked against tests/py/ubl_oracle.py, which reads the same UBL documents with xml.etree and the contest
CSV files.

    python3 -m unittest discover -s tests/py -v
"""
import datetime
import os
import unittest

import fefo_oracle
import ubl_oracle
from fefo_client import API, SCO, all_pages, call, document, get, problems, response_schema

AS_OF = '2026-12-11'


def file_bytes(name):
    with open(os.path.join(ubl_oracle.FOLDER, name), 'rb') as f:
        return f.read()


def post_document(data, **params):
    query = '&'.join(f'{k}={v}' for k, v in params.items())
    return call('POST', API + '/despatch-advices' + ('?' + query if query else ''), raw=data,
                headers={'Content-Type': 'application/xml'})


class DespatchAdvicesTest(unittest.TestCase):

    def test_every_document_and_lot_matches_the_oracle(self):
        items, first = all_pages('/despatch-advices')
        expected = ubl_oracle.check(AS_OF)
        self.assertEqual(len(items), len(expected))
        got = {advice['id']: advice for advice in items}
        for advice, lots in expected:
            with self.subTest(advice=advice['id']):
                answer = got[advice['id']]
                self.assertEqual((answer['shipmentId'], answer['supplier']['id']), (advice['shipmentId'], advice['supplierId']))
                self.assertEqual(answer['expectedArrival'], lots[0]['arrival'].isoformat())
                self.assertEqual([(l['lineId'], l['lotNumber'], l['productId'], l['quantity'], l['expiryDate'], l['daysLeftAtArrival'], l['verdict'])
                                  for l in answer['lots']],
                                 [(l['lineId'], l['lotNumber'], l['productId'], l['quantity'], l['expiryDate'].isoformat(), l['daysLeftAtArrival'], l['verdict'])
                                  for l in lots])
                self.assertTrue(answer['incoming'])
                self.assertEqual(answer['warnings'], [], 'the documents agree with SCO')
        summary = first['summary']
        refused = ubl_oracle.refused(AS_OF)
        self.assertEqual((summary['advices'], summary['shipmentsInTransit'], summary['lots'], summary['refusedLots'], summary['refusedUnits']),
                         (110, 110, 244, len(refused), sum(lot['quantity'] for lot in refused.values())))
        self.assertEqual((len(refused), summary['refusedUnits']), (17, 3004))

    def test_late_and_early_against_the_requested_date(self):
        items, _ = all_pages('/despatch-advices')
        day = datetime.date.fromisoformat(AS_OF)
        got = {advice['id']: advice for advice in items}
        overdue = 0
        for advice, lots in ubl_oracle.check(AS_OF):
            answer = got[advice['id']]
            arrival = lots[0]['arrival']
            self.assertEqual(answer['overdueDays'], max(0, (day - advice['estimatedArrival']).days), advice['id'])
            self.assertEqual(answer['daysVersusRequested'], (arrival - advice['requestedDelivery']).days, advice['id'])
            overdue += answer['overdueDays'] > 0
        self.assertEqual(overdue, 48, 'shipments whose estimated arrival passed before Dec 11')

    def test_other_dates_and_rules(self):
        for as_of, min_days in (('2026-12-20', 21), ('2026-12-11', 7)):
            with self.subTest(as_of=as_of, min_days=min_days):
                items, _ = all_pages('/despatch-advices', asOf=as_of, minShelfLifeDays=min_days, verdict='refuse')
                refused = {f"{a['id']}/{l['lineId']}" for a in items for l in a['lots'] if l['verdict'] == 'refuse'}
                self.assertEqual(refused, set(ubl_oracle.refused(as_of, min_days)))

    def test_the_plan_for_the_accepted_lots(self):
        expected = fefo_oracle.simulate(AS_OF, incoming=ubl_oracle.incoming(AS_OF))['incoming']
        items, _ = all_pages('/despatch-advices')
        seen = 0
        for advice in items:
            for lot in advice['lots']:
                key = f"{advice['id']}/{lot['lineId']}"
                if lot['verdict'] == 'refuse':
                    self.assertIsNone(lot['plan'], key)
                    continue
                want = expected[key]
                self.assertEqual((lot['plan']['usedByPlan'], lot['plan']['atRisk']), (want['used'], want['atRisk']), key)
                seen += 1
        self.assertEqual(seen, 227)

    def test_one_open_sco_issue_per_lot_to_refuse(self):
        status, _, issues = call('GET', f'{SCO}/scdata/v1/issues?triggerObjectId=FEFODespatchAdvice&status=open&pageSize=1000')
        self.assertEqual(status, 200, issues)
        refused = ubl_oracle.refused(AS_OF)
        self.assertEqual(len(issues), len(refused))
        by_uid = {issue['uid']: issue for issue in issues}
        items, _ = all_pages('/despatch-advices', verdict='refuse')
        for advice in items:
            for lot in advice['lots']:
                if lot['verdict'] != 'refuse':
                    continue
                issue = by_uid[lot['issueUid']]
                self.assertEqual((issue['impactedObjectType'], issue['impactedObjectId']), ('SupplyShipment', advice['shipmentId']))
                self.assertTrue(issue['description'].startswith('Refuse lot ' + lot['lotNumber'] + ' '), issue['description'])
                self.assertLessEqual(len(issue['description']), 128)

    def test_the_document_as_received(self):
        name = sorted(n for n in os.listdir(ubl_oracle.FOLDER) if n.endswith('.xml'))[0]
        status, headers, body = call('GET', API + '/despatch-advices/' + name[:-4] + '/document', headers={'Accept': 'application/xml'})
        self.assertEqual(status, 200, body)
        self.assertIn('application/xml', headers.get('Content-Type', ''))
        self.assertEqual(body, file_bytes(name).decode('utf-8'))
        status, _, body = call('GET', API + '/despatch-advices/' + name[:-4] + '/document', headers={'Accept': 'application/json'})
        self.assertEqual((status, body['error']['code']), (406, 'not_acceptable'))

    def test_a_dry_run_checks_without_storing(self):
        name = sorted(n for n in os.listdir(ubl_oracle.FOLDER) if n.endswith('.xml'))[-1]
        status, _, body = post_document(file_bytes(name), dryRun='true')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['received'], 'checked')
        stored = get('/despatch-advices/' + name[:-4])[2]
        self.assertEqual([(l['lotNumber'], l['verdict']) for l in body['lots']], [(l['lotNumber'], l['verdict']) for l in stored['lots']])
        self.assertEqual(problems(document(), response_schema(document(), 'POST', '/despatch-advices', 200), body), [])

    def test_problems_are_named_by_element(self):
        name = sorted(n for n in os.listdir(ubl_oracle.FOLDER) if n.endswith('.xml'))[0]
        text = file_bytes(name).decode('utf-8')
        start = text.index('<cbc:LotNumberID>')
        broken = text[:start] + text[text.index('</cbc:LotNumberID>') + len('</cbc:LotNumberID>'):]
        status, _, body = post_document(broken.encode('utf-8'), dryRun='true')
        self.assertEqual((status, body['error']['code']), (400, 'invalid_ubl'), body)
        self.assertIn('/DespatchAdvice/cac:DespatchLine[1]/cac:Item/cac:ItemInstance/cac:LotIdentification/cbc:LotNumberID',
                      [d['pointer'] for d in body['error']['details']])
        status, _, body = call('POST', API + '/despatch-advices', {'lines': []})
        self.assertEqual((status, body['error']['code']), (415, 'unsupported_media_type'))
        status, _, body = get('/despatch-advices/DA-NOPE')
        self.assertEqual((status, body['error']['code']), (404, 'despatch_advice_not_found'))

    def test_answers_follow_the_contract(self):
        doc = document()
        items, first = all_pages('/despatch-advices', limit=20)
        self.assertEqual(problems(doc, response_schema(doc, 'GET', '/despatch-advices', 200), first), [])
        status, _, one = get('/despatch-advices/' + items[0]['id'])
        self.assertEqual(problems(doc, response_schema(doc, 'GET', '/despatch-advices/{id}', 200), one), [])


class ExpiryRiskWithIncomingSupplyTest(unittest.TestCase):

    def test_the_lots_on_the_way_count_from_their_arrival(self):
        status, _, body = get('/expiry-risk', limit=1)
        self.assertEqual(status, 200, body)
        result = fefo_oracle.simulate(AS_OF, incoming=ubl_oracle.incoming(AS_OF))
        incoming = body['summary']['incoming']
        self.assertTrue(body['incoming'])
        self.assertEqual((incoming['lots'], incoming['units']), (227, 45851))
        self.assertEqual((incoming['lotsAtRisk'], incoming['unitsAtRisk']),
                         (sum(1 for v in result['incoming'].values() if v['reason']), sum(v['atRisk'] for v in result['incoming'].values())))
        self.assertEqual(body['summary']['shortageUnits'], sum(p['shortage'] for p in result['products'].values()))

    def test_without_the_lots_on_the_way(self):
        status, _, body = get('/expiry-risk', limit=1, incoming='false')
        self.assertEqual(status, 200, body)
        self.assertFalse(body['incoming'])
        self.assertEqual((body['summary']['lotsAtRisk'], body['summary']['unitsAtRisk'], body['summary']['incoming']['lots']), (97, 105721, 0))
        result = fefo_oracle.simulate(AS_OF)
        self.assertEqual(body['summary']['shortageUnits'], sum(p['shortage'] for p in result['products'].values()))


class ZReceiveAndRemoveTest(unittest.TestCase):
    """Receives a corrected despatch advice through the API and removes it again; runs after the read-only tests."""

    def test_receive_then_remove(self):
        name = sorted(n for n in os.listdir(ubl_oracle.FOLDER) if n.endswith('.xml'))[-1]
        text = file_bytes(name).decode('utf-8')
        advice_id = name[:-4]
        test_id = 'DA-TEST-' + advice_id[-8:]
        changed = text.replace('<cbc:ID>' + advice_id + '</cbc:ID>', '<cbc:ID>' + test_id + '</cbc:ID>', 1)
        start = changed.index('<cbc:ExpiryDate>') + len('<cbc:ExpiryDate>')
        changed = changed[:start] + '2026-12-25' + changed[start + 10:]
        try:
            status, _, body = post_document(changed.encode('utf-8'))
            self.assertEqual(status, 201, body)
            self.assertEqual((body['received'], body['lots'][0]['verdict']), ('created', 'refuse'))
            self.assertEqual(body['issues']['incoming'].get('failed'), 0, body['issues'])
            self.assertGreaterEqual(body['issues']['incoming']['opened'], 1, body['issues'])
            status, _, again = post_document(changed.encode('utf-8'))
            self.assertEqual((status, again['received']), (200, 'unchanged'))
            status, _, one = get('/despatch-advices/' + test_id)
            self.assertEqual((status, one['source']), (200, 'api'))
            self.assertIsNotNone(one['lots'][0]['issueUid'])
        finally:
            status, _, body = call('DELETE', API + '/despatch-advices/' + test_id)
        self.assertEqual(status, 200, body)
        self.assertTrue(body['deleted'])
        self.assertEqual(body['issues']['incoming'].get('failed'), 0, body['issues'])
        status, _, dry = call('POST', API + '/expiry-risk/issues?dryRun=true')
        self.assertEqual(status, 200, dry)
        self.assertEqual((dry['opened'], dry['updated'], dry['closed']), (0, 0, 0))
        self.assertEqual((dry['incoming']['opened'], dry['incoming']['updated'], dry['incoming']['closed']), (0, 0, 0))
        status, _, body = get('/despatch-advices/' + test_id)
        self.assertEqual(status, 404)


if __name__ == '__main__':
    unittest.main()
