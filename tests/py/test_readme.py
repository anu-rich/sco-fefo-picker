"""The README keeps its word: its figures are recomputed from the contest CSV files and the despatch advices, its links
and anchors lead somewhere, and the version is the same everywhere. No IRIS needed."""
import datetime
import os
import re
import unittest
import urllib.parse

import fefo_oracle
import ubl_oracle

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
DOCUMENTS = ('README.md', os.path.join('docs', 'REFERENCE.md'))
AS_OF = '2026-12-11'


def text_of(name):
    with open(os.path.join(ROOT, name), encoding='utf-8') as f:
        return f.read()


def units(value):
    return f'{int(value + 0.5):,}'


class FiguresTest(unittest.TestCase):

    def check(self, document, phrases):
        """Every phrase is in the document, line breaks aside."""
        text = ' '.join(text_of(document).split())
        for phrase in phrases:
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, text)

    def test_goods_in(self):
        checks = ubl_oracle.check(AS_OF)
        refused = ubl_oracle.refused(AS_OF)
        suppliers = ubl_oracle.suppliers(AS_OF)
        total = suppliers.pop(None)
        most = max(suppliers.values(), key=lambda s: s['refusedValue'])
        late = max(suppliers.values(), key=lambda s: s['pastPromisedShipments'])
        today = sum(1 for lot in refused.values() if lot['arrival'].isoformat() == AS_OF)
        truffles = next(lot for lot in refused.values() if lot['lotNumber'] == 'CRC26120373')
        cashews = next(lot for lot in refused.values() if lot['lotNumber'] == 'GOB26112815')
        eta = next(advice for advice, _ in checks if advice['id'] == cashews['adviceId'])['estimatedArrival']
        lots = sum(len(lots) for _, lots in checks)
        short = sum(1 for advice, lots in checks for lot in lots if (lot['expiryDate'] - advice['estimatedArrival']).days <= 21)
        day = datetime.date.fromisoformat(AS_OF)
        both = sum(1 for advice, _ in checks if advice['estimatedArrival'] < day and advice['promisedDelivery'] < day)
        self.check('README.md', [
            f'{len(checks)} generated delivery notes in the OASIS UBL format, {short} of the {lots} lots short-dated on purpose',
            f"{len(refused)} lots on the road to CrunchCo's warehouse, worth USD {units(total['refusedValue'])}, will arrive too old to ship",
            f'refuse {len(refused)} lots at the dock',
            f'{today} are on trucks expected today or already past their ETA',
            f"{total['shipmentsInTransit']} trucks are on the way with {lots} lots",
            f"The {len(refused)} lots to refuse ({units(total['refusedUnits'])} units)",
            f"{truffles['quantity']:.0f} Milk Chocolate Truffles, {truffles['daysLeftAtArrival']} days left on arrival, refuse",
            f"was expected {eta:%b} {eta.day}; its lot {cashews['lotNumber']} would have had {(cashews['expiryDate'] - eta).days} days left, and now has {cashews['daysLeftAtArrival']} at most",
            f"{total['overdueShipments']} trucks are past their ETA, but only {total['pastPromisedShipments']} are past the date the supplier promised",
            f"{late['name']} leads with {late['pastPromisedShipments']} of its {late['shipmentsInTransit']} trucks",
            f"in {100 * total['onTime'] / total['deliveries']:.1f}% of {units(total['deliveries'])} deliveries",
            f"{most['name']} has the most to refuse: {most['refusedLots']} lots, {units(most['refusedUnits'])} units, USD {units(most['refusedValue'])}",
            f"SCO rounds a percentage KPI up to a whole percent: {100 * total['late'] / total['deliveries']:.1f} becomes",
        ])
        self.check('docs/REFERENCE.md', [
            f"{total['overdueShipments']} trucks are past their ETA and {total['pastPromisedShipments']} past the promised date, {both} of them both"])
        self.check('web/goods-in.html', [f'{len(checks)} generated delivery notes, {short} of the {lots} lots short-dated on purpose'])

    def test_the_shelf(self):
        part = next(key for key, name in fefo_oracle.products().items() if 'popcorn' in name.lower())
        lot = fefo_oracle.next_lot(part, AS_OF)
        older = [x for x in fefo_oracle.lots() if x['product'] == part and x['quantity'] > 0 and x['expires'] < lot['expires']]
        expired = [x for x in older if fefo_oracle.status(x, AS_OF) == 'Expired']
        self.assertGreaterEqual(lot['quantity'], 300)
        self.assertEqual((len(older), len(expired)), (5, 2))
        self.check('README.md', [f"take 300 from lot {lot['id'][:8]}. Five older lots are skipped: two have expired, three are too old to ship"])

    def test_what_we_will_lose(self):
        at_risk = {}
        for min_days in (21, 14, 7):
            result = fefo_oracle.simulate(AS_OF, min_days, incoming=ubl_oracle.incoming(AS_OF, min_days))
            at_risk[min_days] = sum(lot['atRisk'] for lot in result['lots'].values())
            if min_days == 21:
                lots = [lot for lot in result['lots'].values() if lot['reason']]
                stock = sum(lot['quantity'] for lot in result['lots'].values())
                can_ship = sum(lot['quantity'] for lot in result['lots'].values() if lot['daysLeft'] >= 22)
        by_reason = {reason: [lot for lot in lots if lot['reason'] == reason] for reason in ('expired', 'tooSoonToShip', 'notUsedInTime')}
        sums = {reason: units(sum(lot['atRisk'] for lot in chosen)) for reason, chosen in by_reason.items()}
        self.check('README.md', [
            f"{units(at_risk[21])} of {units(stock)} units in stock ({100 * at_risk[21] / stock:.1f}%) get too old to ship before the demand plan uses them",
            f"{sums['expired']} have expired, {sums['tooSoonToShip']} can no longer ship, and {sums['notUsedInTime']} sit in {len(by_reason['notUsedInTime'])} lots that are fine today",
            f"pull {len(by_reason['expired'])} expired lots",
            f"{units(at_risk[14])} units at risk instead of {units(at_risk[21])}",
            f"If stores took goods with 7 days left, it would be {units(at_risk[7])}",
            f"{len(lots)} in stock, {len(ubl_oracle.refused(AS_OF))} on the trucks",
            f'only the bars from 22 days on can still go to a store, {units(can_ship)} of {units(stock)} units',
        ])
        without = fefo_oracle.simulate(AS_OF)['lots'].values()
        double = fefo_oracle.simulate(AS_OF, factor=2, incoming=ubl_oracle.incoming(AS_OF))['lots'].values()
        self.check('docs/REFERENCE.md', [
            f"gives {units(sum(lot['atRisk'] for lot in without))} units at risk instead of {units(at_risk[21])}",
            f"Twice the demand gives {units(sum(lot['atRisk'] for lot in double))}",
        ])


class LinksTest(unittest.TestCase):

    @staticmethod
    def anchors(text):
        """The anchors GitHub gives the headings of a document."""
        text = re.sub(r'^```.*?^```', '', text, flags=re.S | re.M)
        headings = re.findall(r'^#+ +(.+)$', text, flags=re.M)
        return {re.sub(r'[^\w\- ]', '', re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', heading)).strip().lower().replace(' ', '-') for heading in headings}

    def test_relative_links_and_anchors(self):
        for name in DOCUMENTS:
            text = text_of(name)
            targets = re.findall(r'\]\(([^)\s]+)\)', text) + re.findall(r'src="([^"]+)"', text)
            self.assertGreater(len(targets), 10)
            for target in targets:
                if re.match(r'https?://', target):
                    continue
                with self.subTest(document=name, link=target):
                    path, _, anchor = target.partition('#')
                    file = os.path.normpath(os.path.join(ROOT, os.path.dirname(name), urllib.parse.unquote(path))) if path else os.path.join(ROOT, name)
                    self.assertTrue(os.path.exists(file), 'no such file')
                    if anchor:
                        self.assertIn(anchor, self.anchors(text_of(os.path.relpath(file, ROOT))))


class VersionTest(unittest.TestCase):

    def test_one_version_everywhere(self):
        module = re.search(r'<Version>([^<]+)</Version>', text_of('module.xml')).group(1)
        setup = re.search(r'Parameter VERSION = "([^"]+)"', text_of('src/FEFO/Setup.cls')).group(1)
        contract = re.search(r'"version": "([^"]+)"', text_of('src/FEFO/API/spec.cls')).group(1)
        badge = re.search(r'badge/IPM-([0-9.]+)-', text_of('README.md')).group(1)
        self.assertEqual((setup, contract, badge), (module, module, module))


if __name__ == '__main__':
    unittest.main()
