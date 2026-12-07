"""The oracle itself reproduces the facts published about the contest data (no IRIS needed)."""
import unittest

import fefo_oracle as oracle


class OracleTest(unittest.TestCase):

    def test_lots_and_units_by_status_on_the_snapshot_date(self):
        summary = oracle.expiry_summary('2026-12-11')
        self.assertEqual(summary['lots'], {'Expired': 8, 'TooSoonToShip': 54, 'OkToShip': 57})
        self.assertEqual(summary['units'], {'Expired': 5091, 'TooSoonToShip': 64569, 'OkToShip': 53123})
        self.assertEqual(round(summary['expiringPercent'], 1), 52.6)
        self.assertEqual(len(oracle.lots()), 120)
        self.assertEqual(sum(1 for lot in oracle.lots() if lot['quantity'] <= 0), 1)

    def test_butter_sugar_cookies_next_lot_and_plan(self):
        lot = oracle.next_lot('PART003', '2026-12-11')
        self.assertEqual(oracle.products()['PART003'], 'Butter Sugar Cookies (12 ct)')
        self.assertEqual((lot['id'][:8], lot['quantity'], lot['expiryDate'].isoformat()), ('111f92ef', 2960, '2027-01-11'))
        self.assertEqual(oracle.days_left(lot, '2026-12-11'), 31)
        plan = oracle.pick_plan([('PART003', 300)], '2026-12-11')
        self.assertEqual(plan['picks'], [(1, 'PART003', lot['id'], 300)])

    def test_bom_and_demand(self):
        kits = oracle.bom()
        self.assertEqual(len(kits), 8)
        self.assertEqual(kits['PROD001'][0], ('PART003', 2))
        demand = oracle.daily_demand('2026-12-11')
        # PROD001 week of Dec 7 (120 baskets): Dec 11..13 get 17 + 17 + 18 baskets, 2 cookies packs each
        self.assertEqual(sum(units for day, parts in demand.items() for (site, part), units in parts.items()
                             if part == 'PART003' and day.isoformat() == '2026-12-11') > 0, True)


if __name__ == '__main__':
    unittest.main()
