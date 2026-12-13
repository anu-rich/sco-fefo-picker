"""FEFO Picker through its REST API, as a client would use it, against the oracle (tests/py/fefo_oracle.py and
tests/py/ubl_oracle.py), which computes the same answers straight from the contest CSV files and the despatch
advices of data/own/.

    python3 -m unittest discover -s tests/py -v
"""
import unittest
import urllib.parse

import fefo_oracle as oracle
import ubl_oracle
from fefo_client import API, APP, SCO, all_pages, call, document, get, problems, response_schema

AS_OF = '2026-12-11'
DATES = ('2026-12-11', '2026-12-01', '2026-12-20', '2027-01-10')
PARTS = sorted({lot['product'] for lot in oracle.lots()})


def risk_lots(as_of, min_days=21, factor=1.0):
    """{lot id: oracle entry} for the lots in stock at risk, the accepted lots on the way counted as supply."""
    result = oracle.simulate(as_of, min_days, None, factor, ubl_oracle.incoming(as_of, min_days))
    return {k: v for k, v in result['lots'].items() if v['reason']}, result


class NextLotTest(unittest.TestCase):

    def test_butter_sugar_cookies_next_lot_is_111f92ef_with_31_days_left(self):
        status, _, body = get('/items/PART003/next-lot')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['asOf'], AS_OF)
        self.assertEqual(body['item'], {'productId': 'PART003', 'name': 'Butter Sugar Cookies (12 ct)'})
        lot = body['lot']
        self.assertEqual((lot['lot'], lot['available'], lot['expirationDate'], lot['daysLeft']), ('111f92ef', 2960, '2027-01-11', 31))
        self.assertEqual(body['instruction'], 'Take from lot 111f92ef (expires Jan 11, 31 days left)')
        older = [x for x in oracle.lots() if x['product'] == 'PART003' and x['quantity'] > 0 and oracle.days_left(x, AS_OF) <= 21]
        self.assertEqual(body['skipped'], {'lots': len(older), 'units': sum(x['quantity'] for x in older), 'expired': 0, 'tooSoonToShip': 5})

    def test_a_date_more_than_300_days_away_has_its_year(self):
        lot = oracle.next_lot('PART001', AS_OF)
        self.assertEqual((lot['expiryDate'].isoformat(), oracle.days_left(lot, AS_OF)), ('2028-01-14', 399))
        status, _, body = get('/items/PART001/next-lot')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['instruction'], 'Take from lot ' + lot['id'][:8] + ' (expires Jan 14, 2028, 399 days left)')

    def test_every_part_on_several_dates_and_rules(self):
        for as_of in DATES:
            for min_days in (21, 7, 0):
                for part in PARTS:
                    with self.subTest(part=part, as_of=as_of, min_days=min_days):
                        expected = oracle.next_lot(part, as_of, min_days)
                        status, _, body = get(f'/items/{part}/next-lot', asOf=as_of, minShelfLifeDays=min_days)
                        if expected is None:
                            self.assertEqual(status, 404, body)
                            self.assertEqual(body['error']['code'], 'no_eligible_lot')
                        else:
                            self.assertEqual(status, 200, body)
                            self.assertEqual(body['lot']['lotId'], expected['id'])
                            self.assertEqual(body['lot']['available'], expected['quantity'])
                            self.assertEqual(body['lot']['daysLeft'], oracle.days_left(expected, as_of))

    def test_ids_are_case_insensitive(self):
        status, _, body = get('/items/part003/next-lot')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['item']['productId'], 'PART003')

    def test_unknown_item_and_kit(self):
        status, _, body = get('/items/NOPE42/next-lot')
        self.assertEqual(status, 404)
        self.assertEqual(body['error']['code'], 'item_not_found')
        status, _, body = get('/items/PROD001/next-lot')
        self.assertEqual(status, 404)
        self.assertEqual(body['error']['code'], 'no_eligible_lot')
        self.assertIn('kit', body['error']['message'])


class PickPlanTest(unittest.TestCase):
    CASES = [
        [('PART003', 300)],
        [('PART003', 2900), ('PART003', 100)],
        [('PROD001', 50)],
        [('PROD008', 40), ('PROD001', 30), ('PART016', 500)],
        [('PART004', 1000)],
        [('PART013', 5000)],
        [('PROD004', 200), ('PART005', 100)],
    ]

    def plan(self, lines, **extra):
        body = {'lines': [{'productId': p, 'quantity': q} for p, q in lines]}
        body.update(extra)
        return call('POST', API + '/pick-plans', body)

    def test_300_butter_sugar_cookies_come_from_lot_111f92ef(self):
        status, _, body = self.plan([('PART003', 300)])
        self.assertEqual(status, 200, body)
        self.assertEqual(body['status'], 'complete')
        self.assertEqual(len(body['picks']), 1)
        self.assertEqual(body['picks'][0]['instruction'], 'Take 300 from lot 111f92ef (expires Jan 11, 31 days left)')

    def test_plans_match_the_oracle(self):
        for lines in self.CASES:
            for as_of in ('2026-12-11', '2026-12-20'):
                for min_days in (21, 7):
                    with self.subTest(lines=lines, as_of=as_of, min_days=min_days):
                        expected = oracle.pick_plan(lines, as_of, min_days)
                        status, _, body = self.plan(lines, asOf=as_of, minShelfLifeDays=min_days)
                        self.assertEqual(status, 200, body)
                        picks = [(p['line'], p['productId'], p['lotId'], p['quantity']) for p in body['picks']]
                        self.assertEqual(picks, expected['picks'])
                        for got, want in zip(body['lines'], expected['lines']):
                            self.assertEqual([(c['productId'], c['required'], c['allocated'], c['short']) for c in got['components']],
                                             [(c['product'], c['required'], c['allocated'], c['short']) for c in want['components']])
                        short = sum(c['short'] for line in expected['lines'] for c in line['components'])
                        self.assertEqual(body['totals']['shortUnits'], short)
                        self.assertEqual(body['status'] == 'complete', short == 0)

    def test_refused_when_partial_is_not_allowed(self):
        status, _, body = self.plan([('PART004', 1000)], allowPartial=False)
        self.assertEqual(status, 409, body)
        self.assertEqual(body['error']['code'], 'insufficient_stock')
        self.assertEqual(body['error']['plan']['status'], 'partial')
        self.assertEqual(body['error']['plan']['totals']['shortUnits'], 767)

    def test_unknown_product(self):
        status, _, body = self.plan([('PART003', 1), ('NOPE42', 1)])
        self.assertEqual(status, 422, body)
        self.assertEqual(body['error']['code'], 'unknown_product')
        self.assertEqual(body['error']['details'][0]['pointer'], '/lines/1/productId')

    def test_the_body_is_checked_against_the_contract(self):
        cases = [
            ({'lines': [{'productId': 'PART003', 'quantity': 0}]}, '/lines/0/quantity'),
            ({'lines': [{'productId': 'PART003', 'quantity': 1.5}]}, '/lines/0/quantity'),
            ({'lines': []}, '/lines'),
            ({}, '/lines'),
            ({'lines': [{'productId': 'PART003', 'quantity': 1}], 'colour': 'red'}, '/colour'),
            ({'lines': [{'productId': 'PART003', 'quantity': 1}], 'minShelfLifeDays': 400}, '/minShelfLifeDays'),
            ({'lines': [{'productId': 'PART003', 'quantity': 1}], 'asOf': '2026-02-30'}, '/asOf'),
        ]
        for body, pointer in cases:
            with self.subTest(body=body):
                status, _, reply = call('POST', API + '/pick-plans', body)
                self.assertEqual(status, 400, reply)
                self.assertEqual(reply['error']['code'], 'invalid_body')
                self.assertIn(pointer, [d.get('pointer') for d in reply['error']['details']])
        status, _, reply = call('POST', API + '/pick-plans', raw=b'{"lines": [')
        self.assertEqual((status, reply['error']['code']), (400, 'invalid_json'))
        status, _, reply = call('POST', API + '/pick-plans', raw=b'lines=1', headers={'Content-Type': 'text/plain'})
        self.assertEqual((status, reply['error']['code']), (415, 'unsupported_media_type'))


class ExpiryRiskTest(unittest.TestCase):
    COMBINATIONS = [('2026-12-11', 21, 1), ('2026-12-11', 7, 1), ('2026-12-11', 21, 2), ('2026-12-20', 14, 0.5), ('2027-01-10', 21, 1)]

    def test_lots_and_summary_match_the_oracle(self):
        for as_of, min_days, factor in self.COMBINATIONS:
            with self.subTest(as_of=as_of, min_days=min_days, factor=factor):
                expected, result = risk_lots(as_of, min_days, factor)
                items, first = all_pages('/expiry-risk', asOf=as_of, minShelfLifeDays=min_days, demandFactor=factor)
                got = {lot['lotId']: lot for lot in items}
                self.assertEqual(set(got), set(expected))
                for lot_id, want in expected.items():
                    lot = got[lot_id]
                    self.assertEqual((lot['reason'], lot['atRisk'], lot['usedByPlan']), (want['reason'], want['atRisk'], want['used']), lot_id)
                    if want['reason'] == 'notUsedInTime':
                        self.assertEqual(lot['lastPickDate'], want['lastPickDate'].isoformat())
                summary = first['summary']
                for reason in ('expired', 'tooSoonToShip', 'notUsedInTime'):
                    chosen = [v for v in expected.values() if v['reason'] == reason]
                    self.assertEqual(summary['byReason'][reason], {'lots': len(chosen), 'units': sum(v['atRisk'] for v in chosen)})
                self.assertEqual(summary['shortageUnits'], sum(p['shortage'] for p in result['products'].values()))
                self.assertEqual(first['horizon']['to'], result['horizonEnd'].isoformat())

    def test_products_match_the_oracle(self):
        _, result = risk_lots(AS_OF)
        items, _ = all_pages('/expiry-risk/products')
        got = {p['productId']: p for p in items}
        self.assertEqual(set(got), set(result['products']))
        for part, want in result['products'].items():
            first = want['firstShortageDate'].isoformat() if want['firstShortageDate'] else None
            self.assertEqual((got[part]['demand'], got[part]['shortage'], got[part]['shortageNext14Days'], got[part]['firstShortageDate'], got[part]['atRisk']),
                             (want['demand'], want['shortage'], want['shortageNext14Days'], first, want['atRisk']), part)
            self.assertEqual((got[part]['incomingUnits'], got[part]['incomingAtRisk']), (want['incoming'], want['incomingAtRisk']), part)

    def test_the_numbers_sam_sees(self):
        status, _, body = get('/expiry-risk', limit=1)
        self.assertEqual(status, 200, body)
        summary = body['summary']
        self.assertEqual((summary['lotsAtRisk'], summary['unitsAtRisk']), (98, 106808))
        self.assertEqual(summary['byReason']['notUsedInTime'], {'lots': 36, 'units': 37148})

    def test_pagination(self):
        status, headers, body = get('/expiry-risk', limit=10)
        self.assertEqual(status, 200, body)
        self.assertEqual(len(body['items']), 10)
        self.assertEqual(body['page'], {'limit': 10, 'offset': 0, 'total': 98, 'nextOffset': 10})
        link = headers.get('Link') or ''
        self.assertIn('rel="next"', link)
        self.assertIn('offset=10', link)
        status, headers, body = get('/expiry-risk', limit=10, offset=90)
        self.assertEqual(len(body['items']), 8)
        self.assertIsNone(body['page']['nextOffset'])
        self.assertIsNone(headers.get('Link'))

    def test_filters_and_order(self):
        items, _ = all_pages('/expiry-risk', reason='expired')
        self.assertEqual(len(items), 8)
        items, _ = all_pages('/expiry-risk', productId='part003')
        expected, _ = risk_lots(AS_OF)
        self.assertEqual(len(items), sum(1 for v in expected.values() if v['product'] == 'PART003'))
        items, _ = all_pages('/expiry-risk')
        severities = [lot['severity'] for lot in items]
        self.assertEqual(severities, sorted(severities), 'most urgent first')
        self.assertTrue(all(len(lot['suggestedAction']) <= 128 for lot in items))


class InventoryTest(unittest.TestCase):

    def test_expiring_inventory_tile(self):
        status, _, body = get('/inventory/expiry')
        self.assertEqual(status, 200, body)
        expected = oracle.expiry_summary(AS_OF)
        self.assertEqual(body['percent']['TooSoonToShip'], round(expected['expiringPercent'], 2))
        self.assertEqual(body['percent']['Expired'], round(expected['expiredPercent'], 2))
        self.assertEqual(body['percent']['TooSoonToShip'], 52.59)
        self.assertEqual(body['unitsInStock'], expected['unitsInStock'])

    def test_the_value_of_the_stock(self):
        """At the purchase price, like the lots on the trucks: the line under the title of the home page."""
        for as_of in (AS_OF, '2026-12-01', '2026-12-20', '2027-01-10'):
            with self.subTest(as_of=as_of):
                status, _, body = get('/inventory/expiry', asOf=as_of)
                self.assertEqual(status, 200, body)
                expected = oracle.expiry_summary(as_of)
                self.assertEqual({key: amount for key, amount in body['value'].items() if amount}, expected['value'])
                self.assertEqual({body['currency']}, expected['currencies'])
        status, _, body = get('/inventory/expiry')
        self.assertEqual((body['units']['TooSoonToShip'], body['value']['TooSoonToShip'], body['currency']), (64569, 344561, 'USD'))

    def test_items_match_the_oracle(self):
        items, first = all_pages('/items')
        self.assertEqual(len(items), len(oracle.products()))
        kits = oracle.bom()
        pickable = {part: sum(x['quantity'] for x in oracle.eligible_lots(part, AS_OF)) for part in PARTS}
        for item in items:
            pid = item['productId']
            with self.subTest(item=pid):
                if pid in kits:
                    self.assertEqual(item['kind'], 'kit')
                    self.assertEqual(item['buildable'], min(int(pickable.get(p, 0) // per) for p, per in kits[pid]))
                else:
                    self.assertEqual(item['kind'], 'part')
                    in_stock = [x for x in oracle.lots() if x['product'] == pid and x['quantity'] > 0]
                    self.assertEqual(item['stock']['units'], sum(x['quantity'] for x in in_stock))
                    self.assertEqual(item['stock']['pickableUnits'], pickable[pid])
                    nxt = oracle.next_lot(pid, AS_OF)
                    self.assertEqual(item.get('nextLot', {}).get('lotId'), nxt['id'] if nxt else None)

    def test_search_and_lots(self):
        status, _, body = get('/items', q='cookie')
        self.assertEqual(sorted(i['productId'] for i in body['items']), ['PART003', 'PART004', 'PROD001'])
        items, first = all_pages('/items/PART003/lots')
        expected = sorted([x for x in oracle.lots() if x['product'] == 'PART003'], key=oracle.fefo_key)
        self.assertEqual([lot['lotId'] for lot in items], [x['id'] for x in expected])
        items, _ = all_pages('/items/PART003/lots', pickable='yes')
        self.assertEqual([lot['lotId'] for lot in items], [x['id'] for x in oracle.eligible_lots('PART003', AS_OF)])


class ErrorsTest(unittest.TestCase):

    def check(self, status, body, expected_status, code):
        self.assertEqual(status, expected_status, body)
        self.assertEqual(body['error']['code'], code)
        self.assertEqual(body['error']['status'], expected_status)
        self.assertEqual(problems(document(), {'$ref': '#/definitions/Error'}, body), [])

    def test_routes_methods_and_parameters(self):
        status, _, body = call('GET', API + '/no-such-thing')
        self.check(status, body, 404, 'not_found')
        status, headers, body = call('DELETE', API + '/items/PART003')
        self.check(status, body, 405, 'method_not_allowed')
        self.assertEqual(headers.get('Allow'), 'GET')
        status, _, body = get('/expiry-risk', limit=0)
        self.check(status, body, 400, 'invalid_parameter')
        self.assertEqual(body['error']['details'][0]['name'], 'limit')
        status, _, body = get('/items/PART003/next-lot', minShelfLife=7)
        self.check(status, body, 400, 'invalid_parameter')
        self.assertIn('not a parameter', body['error']['details'][0]['message'])
        status, _, body = get('/inventory/expiry', asOf='2026-02-30')
        self.check(status, body, 400, 'invalid_parameter')
        status, _, body = get('/expiry-risk', reason='bored')
        self.check(status, body, 400, 'invalid_parameter')
        status, _, body = call('GET', API + '/health', headers={'Accept': 'text/html'})
        self.check(status, body, 406, 'not_acceptable')

    def test_login(self):
        status, headers, body = call('GET', API + '/items', auth=False)
        self.check(status, body, 401, 'unauthorized')
        self.assertIn('basic', (headers.get('WWW-Authenticate') or '').lower())


class ContractTest(unittest.TestCase):

    def test_document(self):
        doc = document()
        self.assertEqual(doc['swagger'], '2.0')
        self.assertEqual(doc['basePath'], '/fefo/api/v1')
        operations = [(p, m) for p, item in doc['paths'].items() for m in item]
        self.assertEqual(len(operations), 23)
        self.assertNotIn('x-ISC_DispatchParent', doc['info'])
        status, _, health = get('/health')
        self.assertEqual(doc['info']['version'], health['version'], 'the contract and the module carry one version')

    def test_answers_follow_the_contract(self):
        doc = document()
        requests = [
            ('GET', '/today', '/today', None, 200),
            ('GET', '/items', '/items?limit=5', None, 200),
            ('GET', '/items/{id}', '/items/PROD001', None, 200),
            ('GET', '/items/{id}', '/items/PART003', None, 200),
            ('GET', '/items/{id}/lots', '/items/PART003/lots', None, 200),
            ('GET', '/items/{id}/next-lot', '/items/PART003/next-lot', None, 200),
            ('GET', '/items/{id}/next-lot', '/items/PROD001/next-lot', None, 404),
            ('POST', '/pick-plans', '/pick-plans', {'lines': [{'productId': 'PROD008', 'quantity': 100}]}, 200),
            ('POST', '/pick-plans', '/pick-plans', {'lines': [{'productId': 'PART004', 'quantity': 999}], 'allowPartial': False}, 409),
            ('GET', '/expiry-risk', '/expiry-risk?limit=500', None, 200),
            ('GET', '/expiry-risk/products', '/expiry-risk/products', None, 200),
            ('POST', '/expiry-risk/issues', '/expiry-risk/issues?dryRun=true', None, 200),
            ('GET', '/issues/{uid}', '/issues/FEFO-364c0237-1', None, 200),
            ('GET', '/inventory/expiry', '/inventory/expiry', None, 200),
            ('GET', '/health', '/health', None, 200),
            ('GET', '/as-of', '/as-of', None, 200),
            ('GET', '/dataset', '/dataset', None, 200),
            ('GET', '/python', '/python', None, 200),
            ('GET', '/despatch-advices', '/despatch-advices?verdict=refuse', None, 200),
            ('GET', '/suppliers', '/suppliers?limit=3', None, 200),
            ('GET', '/expiry-risk', '/expiry-risk?incoming=false&limit=5', None, 200),
        ]
        for method, template, path, body, expected in requests:
            with self.subTest(path=path):
                status, _, reply = call(method, API + path, body)
                self.assertEqual(status, expected, reply)
                self.assertEqual(problems(doc, response_schema(doc, method, template, status), reply), [])


class SCOTest(unittest.TestCase):

    @staticmethod
    def records(changes):
        """SCO's own record of each issue named in a list of changes, for failure messages."""
        out = []
        for change in changes:
            status, _, issue = call('GET', f"{SCO}/scdata/v1/issues/{change['uid']}")
            keep = ('uid', 'status', 'resolutionType', 'severity', 'recordCreatedTime', 'lastUpdatedTime', 'closeTime')
            out.append({k: issue.get(k) for k in keep} if isinstance(issue, dict) else {'uid': change['uid'], 'http': status})
        return out

    def test_as_of_round_trip_keeps_the_issues_in_line(self):
        status, _, before = call('GET', API + '/as-of')
        original = before['setting']
        try:
            status, _, body = call('PUT', API + '/as-of', {'value': '2026-12-20'})
            self.assertEqual(status, 200, body)
            self.assertEqual(body['issues'].get('failed'), 0, body['issues'])
            self.assertGreater(body['issues']['opened'] + body['issues']['updated'] + body['issues']['closed'], 0)
        finally:
            status, _, body = call('PUT', API + '/as-of', {'value': original})
        self.assertEqual(status, 200, body)
        self.assertEqual(body['issues'].get('failed'), 0, body['issues'])
        status, _, dry = call('POST', API + '/expiry-risk/issues?dryRun=true')
        self.assertEqual((dry['opened'], dry['updated'], dry['closed']), (0, 0, 0), self.records(dry['changes']))

    def kpi(self, name):
        status, _, body = call('GET', f'{SCO}/scbi/v1/kpi/values/{name}')
        self.assertEqual(status, 200, body)
        return body['values'][0]

    def test_business_kpis_on_the_as_of_cube(self):
        expected = oracle.expiry_summary(AS_OF)
        pct = self.kpi('FEFOExpiringUnitsPct')
        # SCO rounds percentage KPIs up to a whole percent (52.59 -> 53); the exact ratio is in details
        self.assertEqual(pct['value'], 53)
        self.assertEqual(pct['details']['rawValue'], expected['units']['TooSoonToShip'])
        self.assertEqual(pct['details']['baseValue'], expected['unitsInStock'])
        self.assertEqual(self.kpi('FEFOExpiredUnits')['value'], expected['units']['Expired'])
        self.assertEqual(self.kpi('FEFOLotsTooSoonToShip')['value'], expected['lots']['TooSoonToShip'])

    def test_business_kpis_on_the_simulation(self):
        expected, _ = risk_lots(AS_OF)
        self.assertEqual(self.kpi('FEFOUnitsAtRisk')['value'], sum(v['atRisk'] for v in expected.values()))
        self.assertEqual(self.kpi('FEFOUnitsNotUsedInTime')['value'],
                         sum(v['atRisk'] for v in expected.values() if v['reason'] == 'notUsedInTime'))

    def test_one_open_issue_per_lot_at_risk(self):
        expected, _ = risk_lots(AS_OF)
        status, _, issues = call('GET', f'{SCO}/scdata/v1/issues?triggerObjectId=FEFOExpiryRisk&status=open&pageSize=1000')
        self.assertEqual(status, 200, issues)
        by_lot = {i['impactedObjectId']: i for i in issues}
        extra = [{'uid': by_lot[k]['uid']} for k in set(by_lot) - set(expected)]
        self.assertEqual(set(by_lot), set(expected), self.records(extra))
        items, _ = all_pages('/expiry-risk')
        for lot in items:
            issue = by_lot[lot['lotId']]
            self.assertEqual(issue['description'], lot['suggestedAction'])
            self.assertEqual(issue['severity'], lot['severity'])
            self.assertEqual(issue['impactedObjectType'], 'ProductInventory')
            self.assertEqual(issue['uid'], lot['issueUid'])

    def test_one_issue_as_sco_has_it(self):
        for lot in get('/expiry-risk', limit=2)[2]['items']:
            status, _, body = get('/issues/' + lot['issueUid'])
            self.assertEqual(status, 200, body)
            self.assertEqual((body['uid'], body['status'], body['severity'], body['description'], body['impactedObjectId']),
                             (lot['issueUid'], 'open', lot['severity'], lot['suggestedAction'], lot['lotId']))
        for uid in ('FEFO-nolot-1', 'OTHER-1'):
            status, _, body = get('/issues/' + uid)
            self.assertEqual((status, body['error']['code']), (404, 'issue_not_found'), body)

    def test_issue_sync_changes_nothing_when_run_again(self):
        status, _, body = call('POST', API + '/expiry-risk/issues?dryRun=true')
        self.assertEqual(status, 200, body)
        self.assertEqual((body['opened'], body['updated'], body['closed']), (0, 0, 0), self.records(body['changes']))

    def test_iris_bi_pivots(self):
        expected = oracle.expiry_summary(AS_OF)
        status, _, body = call('POST', BASE_DEEPSEE + '/Data/PivotExecute', {'PIVOT': 'FEFO/Units by expiry status.pivot'})
        self.assertEqual(status, 200, body)
        values = sorted(round(float(c['ValueLogical'])) for c in cells(body) if c.get('ValueLogical') not in (None, ''))
        self.assertEqual(values, sorted(int(expected['units'][s]) for s in ('Expired', 'TooSoonToShip', 'OkToShip')))
        status, _, body = call('POST', BASE_DEEPSEE + '/Data/PivotExecute', {'PIVOT': 'FEFO/Too soon to ship by product.pivot'})
        self.assertEqual(status, 200, body)
        expected_risk, _ = risk_lots(AS_OF)
        status, _, body = call('POST', BASE_DEEPSEE + '/Data/PivotExecute', {'PIVOT': 'FEFO/Units at risk by reason.pivot'})
        self.assertEqual(status, 200, body)
        values = sorted(round(float(c['ValueLogical'])) for c in cells(body) if c.get('ValueLogical') not in (None, ''))
        by_reason = {}
        for v in expected_risk.values():
            by_reason[v['reason']] = by_reason.get(v['reason'], 0) + v['atRisk']
        self.assertEqual(values, sorted(by_reason.values()))
        status, _, text = call('GET', BASE_DEEPSEE + '/Info/Dashboards')
        self.assertEqual(status, 200, text)
        self.assertIn('Expiry at risk', str(text))


BASE_DEEPSEE = SCO.replace('/api/SC', '/api/deepsee/v3/SC')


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


class InstallTest(unittest.TestCase):

    def test_the_module_is_registered_with_ipm(self):
        status, _, body = get('/health')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['ipm'], {'module': 'sco-fefo-picker', 'registered': True},
                         'the image build compiled the sources directly; IPM does not know the module')


class PagesTest(unittest.TestCase):

    def test_pages(self):
        for name in ('', 'index.html', 'picker.html', 'risk.html', 'goods-in.html', 'api.html', 'app.js', 'home.js', 'picker.js', 'risk.js',
                     'goods-in.js', 'api.js', 'style.css', 'favicon.svg', 'despatch-advice-example.xml'):
            with self.subTest(page=name):
                status, headers, body = call('GET', APP + '/ui/' + name)
                self.assertEqual(status, 200)
                if name.endswith('.html') or not name:
                    self.assertIn('text/html', headers.get('Content-Type', ''))
                    self.assertIn('<title>', body)
                if name.endswith('.svg'):
                    self.assertIn('image/svg+xml', headers.get('Content-Type', ''))

    def test_automatic_api_documentation(self):
        for path in ('/docs', '/docs/'):
            status, headers, body = call('GET', API + path, headers={'Accept': 'text/html'})
            self.assertEqual(status, 200, body)
            self.assertIn('text/html', headers.get('Content-Type', ''))
            self.assertIn('window.FEFO_SPEC_URL = "/fefo/api/v1/openapi.json"', body)
            self.assertIn('<title>FEFO Picker API: API documentation</title>', body)

    def test_short_links(self):
        for short, target in (('pick', 'ui/picker.html'), ('risk', 'ui/risk.html'), ('goods-in', 'ui/goods-in.html'), ('api', 'ui/api.html')):
            status, headers, _ = call('GET', APP + '/' + short, follow=False)
            self.assertEqual(status, 302)
            self.assertTrue(urllib.parse.urlparse(headers.get('Location')).path.endswith(target), headers.get('Location'))


if __name__ == '__main__':
    unittest.main()
