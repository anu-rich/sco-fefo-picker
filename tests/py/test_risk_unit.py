"""Unit tests of the expiry risk model (python/fefo_risk.py) without IRIS: the published facts of the
contest data, agreement with the independent oracle on a grid of what-ifs, and small made-up cases."""
import csv
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'python'))
import fefo_risk  # noqa: E402
import fefo_oracle as oracle  # noqa: E402
import ubl_oracle  # noqa: E402


def rows(name):
    with open(os.path.join(oracle.DATA, name), encoding='utf-8-sig', newline='') as f:
        return list(csv.DictReader(f))


def contest_rows():
    """The contest files shaped like the SQL rows IRIS passes to fefo_risk.run."""
    lots = [[r['id'], r['LocationId'], r['ProductId'], r['Quantity'], None, r['ExpirationDate']] for r in rows('productInventory.csv')]
    plan = [[r['Location'], r['Product'], r['StartDate'], r['PeriodLength'], r['Quantity']] for r in rows('demandPlan.csv')]
    bom = [[r['ProductId'], r['ItemId'], r['Quantity'], 0 if r['Is Alternate'].upper() == 'NO' else 1, None, None, r['bomid']] for r in rows('BOM.csv')]
    products = [[r['ID'], r['Name']] for r in rows('products.csv')]
    thresholds = [[r['LocationId'], r['ProductId'], r['LowerThreshold'], r['UpperThreshold']] for r in rows('inventoryThresholds.csv')]
    return lots, plan, bom, products, thresholds


class ContestDataTest(unittest.TestCase):

    def test_facts_as_of_the_snapshot(self):
        result = fefo_risk.run(*contest_rows(), '2026-12-11')
        summary = result['summary']
        self.assertEqual((summary['lotsInStock'], summary['unitsInStock']), (119, 122783))
        self.assertEqual(summary['byReason']['expired'], {'lots': 8, 'units': 5091})
        self.assertEqual(summary['byReason']['tooSoonToShip'], {'lots': 54, 'units': 64569})
        self.assertEqual(summary['byReason']['notUsedInTime'], {'lots': 35, 'units': 36061})
        self.assertEqual(result['horizon'], {'from': '2026-12-11', 'to': '2027-03-12', 'days': 92, 'next14DaysTo': '2026-12-24'})

    def test_agrees_with_the_oracle(self):
        data = contest_rows()
        for as_of in ('2026-12-11', '2026-12-01', '2026-12-20', '2027-01-10'):
            for min_days in (21, 14, 7, 0):
                for factor in (1.0, 0.5, 2.0):
                    with self.subTest(as_of=as_of, min_days=min_days, factor=factor):
                        app = fefo_risk.run(*data, as_of, min_days, None, factor)
                        want = oracle.simulate(as_of, min_days, None, factor)
                        got = {lot['lotId']: lot for lot in app['lots']}
                        for lot_id, w in want['lots'].items():
                            g = got[lot_id]
                            self.assertEqual((g['reason'], g['atRisk'], g['usedByPlan']), (w['reason'], w['atRisk'], w['used']), lot_id)
                        for part, w in want['products'].items():
                            g = next(p for p in app['products'] if p['productId'] == part)
                            first = w['firstShortageDate'].isoformat() if w['firstShortageDate'] else None
                            self.assertEqual((g['demand'], g['shortage'], g['shortageNext14Days'], g['firstShortageDate']),
                                             (w['demand'], w['shortage'], w['shortageNext14Days'], first), part)

    def test_agrees_with_the_oracle_with_incoming_supply(self):
        """The accepted lots of the despatch advices (as the oracle reads them) as incoming supply."""
        data = contest_rows()
        for as_of in ('2026-12-11', '2026-12-01', '2026-12-20'):
            for min_days in (21, 14, 7):
                for factor in (1.0, 2.0):
                    with self.subTest(as_of=as_of, min_days=min_days, factor=factor):
                        arriving = ubl_oracle.incoming(as_of, min_days)
                        rows = [[lot['id'], lot['site'], lot['product'], lot['quantity'], lot['expires'],
                                 lot['arrival'].isoformat(), 'L', 'A'] for lot in arriving]
                        app = fefo_risk.run(*data, as_of, min_days, None, factor, rows)
                        want = oracle.simulate(as_of, min_days, None, factor, arriving)
                        got = {lot['lotId']: lot for lot in app['lots']}
                        for lot_id, w in want['lots'].items():
                            g = got[lot_id]
                            self.assertEqual((g['reason'], g['atRisk'], g['usedByPlan']), (w['reason'], w['atRisk'], w['used']), lot_id)
                        got = {lot['key']: lot for lot in app['incoming']}
                        self.assertEqual(set(got), set(want['incoming']))
                        for key, w in want['incoming'].items():
                            g = got[key]
                            self.assertEqual((g['reason'], g['atRisk'], g['usedByPlan'], g['arrivalDate']),
                                             (w['reason'], w['atRisk'], w['used'], w['arrival'].isoformat()), key)
                        for part, w in want['products'].items():
                            g = next(p for p in app['products'] if p['productId'] == part)
                            first = w['firstShortageDate'].isoformat() if w['firstShortageDate'] else None
                            self.assertEqual((g['demand'], g['shortage'], g['shortageNext14Days'], g['firstShortageDate'], g['incomingUnits']),
                                             (w['demand'], w['shortage'], w['shortageNext14Days'], first, w['incoming']), part)

    def test_suggestions_fit_an_sco_issue(self):
        for min_days in (21, 7):
            result = fefo_risk.run(*contest_rows(), '2026-12-11', min_days)
            for lot in result['lots']:
                if lot['reason']:
                    self.assertLessEqual(len(lot['suggestedAction']), 128, lot['suggestedAction'])
                    self.assertTrue(lot['suggestedAction'].startswith('Lot ' + lot['lot'] + ' '), lot['suggestedAction'])


class ModelTest(unittest.TestCase):
    PRODUCTS = [['P1', 'Part one'], ['K1', 'Kit one']]

    def test_spread_adds_up(self):
        for quantity in (0, 1, 7, 120, 401):
            for days in (1, 7, 30, 90):
                parts = fefo_risk.spread(quantity, days)
                self.assertEqual(sum(parts), quantity)
                self.assertLessEqual(max(parts) - min(parts), 1)

    def test_fefo_and_lots_without_a_date(self):
        lots = [['b', 'S1', 'P1', 10, None, ''], ['a', 'S1', 'P1', 10, None, '2027-03-01 08:00:00'], ['c', 'S1', 'P1', 10, None, '2027-02-01 08:00:00']]
        plan = [['S1', 'P1', '2027-01-01 09:00:00', 1, 15]]
        result = fefo_risk.run(lots, plan, [], self.PRODUCTS, [], '2027-01-01')
        used = {lot['lotId']: lot['usedByPlan'] for lot in result['lots']}
        self.assertEqual(used, {'c': 10, 'a': 5, 'b': 0}, 'earliest expiry first, the undated lot last')
        self.assertIsNone(next(lot for lot in result['lots'] if lot['lotId'] == 'b')['reason'])

    def test_sites_do_not_share_stock(self):
        lots = [['a', 'S1', 'P1', 10, None, '2027-06-01'], ['b', 'S2', 'P1', 10, None, '2027-06-01']]
        plan = [['S2', 'P1', '2027-01-01', 1, 4]]
        result = fefo_risk.run(lots, plan, [], self.PRODUCTS, [], '2027-01-01')
        used = {lot['lotId']: lot['usedByPlan'] for lot in result['lots']}
        self.assertEqual(used, {'a': 0, 'b': 4})
        only = fefo_risk.run(lots, plan, [], self.PRODUCTS, [], '2027-01-01', site='s1')
        self.assertEqual([lot['lotId'] for lot in only['lots']], ['a'])

    def test_reserved_units_are_not_available(self):
        lots = [['a', 'S1', 'P1', 10, 10, '2027-06-01'], ['b', 'S1', 'P1', 10, 4, '2027-07-01']]
        result = fefo_risk.run(lots, [['S1', 'P1', '2027-01-01', 1, 3]], [], self.PRODUCTS, [], '2027-01-01')
        self.assertEqual([(lot['lotId'], lot['quantity'], lot['usedByPlan']) for lot in result['lots']], [('b', 6, 3)])

    def test_kits_are_exploded_and_the_last_pick_day(self):
        lots = [['a', 'S1', 'P1', 100, None, '2027-01-30 10:00:00']]
        bom = [['K1', 'P1', 2, 0, None, None, 'B1'], ['K1', 'P2', 1, 1, None, None, 'B2']]
        plan = [['S1', 'K1', '2027-01-01 09:00:00', 10, 20]]
        result = fefo_risk.run(lots, plan, bom, self.PRODUCTS, [], '2027-01-01', min_days=21)
        lot = result['lots'][0]
        # last pick day = Jan 30 - 22 days = Jan 8: the plan uses 2 kits x 2 parts on Jan 1..8
        self.assertEqual(lot['lastPickDate'], '2027-01-08')
        self.assertEqual(lot['usedByPlan'], 32)
        self.assertEqual((lot['reason'], lot['atRisk']), ('notUsedInTime', 68))
        self.assertEqual(lot['kits'], ['K1'])
        self.assertNotIn('P2', [p['productId'] for p in result['products']], 'alternate BOM lines are left out')

    def test_incoming_lots_count_from_their_arrival_day(self):
        lots = [['a', 'S1', 'P1', 10, None, '2027-06-01']]
        plan = [['S1', 'P1', '2027-01-01', 4, 40]]
        incoming = [['in-1', 'S1', 'P1', 15, '2027-03-01', '2027-01-03', 'L1', 'DA-1']]
        result = fefo_risk.run(lots, plan, [], self.PRODUCTS, [], '2027-01-01', incoming_rows=incoming)
        arriving = result['incoming'][0]
        # 10 a day: day 1 takes lot a, day 2 is short, from day 3 on the incoming lot (earlier expiry) goes first
        self.assertEqual((arriving['usedByPlan'], arriving['arrivalDate'], arriving['daysLeftAtArrival']), (15, '2027-01-03', 57))
        self.assertEqual(next(lot for lot in result['lots'] if lot['lotId'] == 'a')['usedByPlan'], 10)
        product = result['products'][0]
        self.assertEqual((product['shortage'], product['firstShortageDate'], product['incomingUnits']), (15, '2027-01-02', 15))
        self.assertEqual(result['summary']['incoming'], {'lots': 1, 'units': 15, 'usedUnits': 15, 'lotsAtRisk': 0, 'unitsAtRisk': 0})

    def test_the_shortage_of_the_next_14_days(self):
        plan = [['S1', 'P1', '2027-01-01', 20, 200]]
        product = fefo_risk.run([['a', 'S1', 'P1', 125, None, '2027-06-01']], plan, [], self.PRODUCTS, [], '2027-01-01')['products'][0]
        # 10 a day: 125 last until day 13 (5 short); day 14 is the last of the 14 days, 10 more; 6 more days to the end of the plan
        self.assertEqual((product['firstShortageDate'], product['shortageNext14Days'], product['shortage']), ('2027-01-13', 15, 75))

    def test_an_incoming_lot_not_used_before_its_last_pick_day(self):
        plan = [['S1', 'P1', '2027-01-01', 10, 10]]
        incoming = [['in-1', 'S1', 'P1', 50, '2027-01-30', '2027-01-02', 'L1', 'DA-1']]
        result = fefo_risk.run([], plan, [], self.PRODUCTS, [], '2027-01-01', min_days=21, incoming_rows=incoming)
        lot = result['incoming'][0]
        # last pick day Jan 8: the plan takes 1 a day from Jan 2 to Jan 8
        self.assertEqual((lot['lastPickDate'], lot['usedByPlan'], lot['reason'], lot['atRisk']), ('2027-01-08', 7, 'notUsedInTime', 43))
        self.assertEqual(result['summary']['lotsInStock'], 0, 'incoming lots are not stock')

    def test_a_date_more_than_300_days_away_has_its_year(self):
        lot = {'id': '12345678-aaaa', 'name': 'Fruit cake', 'daysLeft': -400, 'expiry': fefo_risk._date('2025-11-06'), 'lastPick': None}
        text = fefo_risk.advise(lot, 'expired', 5, fefo_risk._date('2026-12-11'), [])[2]
        self.assertEqual(text, 'Lot 12345678 Fruit cake: 5 units expired Nov 6, 2025. Quarantine and write off.')

    def test_advice_is_short_even_for_long_names(self):
        lot = {'id': '12345678-aaaa', 'name': 'A very long product name that goes on and on (24 ct, family pack)',
               'daysLeft': 3, 'expiry': fefo_risk._date('2026-12-14'), 'lastPick': None}
        severity, action, text = fefo_risk.advise(lot, 'tooSoonToShip', 123456, fefo_risk._date('2026-12-11'), [])
        self.assertEqual((severity, action), (1, 'donate'))
        self.assertLessEqual(len(text), 128)
        self.assertTrue(text.startswith('Lot 12345678 '))


if __name__ == '__main__':
    unittest.main()
