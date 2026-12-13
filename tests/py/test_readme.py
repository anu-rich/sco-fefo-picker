"""The README and the documents keep their word: their figures are recomputed from the contest CSV files and the despatch
advices, their links and anchors lead somewhere, every address they name is one that CI asks, and the version is the same
everywhere. No IRIS needed."""
import datetime
import glob
import os
import re
import unittest
import urllib.parse

import fefo_oracle
import ubl_oracle

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
DOCUMENTS = ['README.md', 'powerbi/README.md', 'data/own/README.md', 'data/contest/README.md'] + sorted(
    'docs/' + os.path.basename(path) for path in glob.glob(os.path.join(ROOT, 'docs', '*.md')))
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
            with self.subTest(document=document, phrase=phrase):
                self.assertIn(phrase, text)

    def test_the_opening(self):
        """The stock that no store takes any more: the first paragraph of the README, the first line of the home page as
        docs/TOUR.md quotes it (screenshots.py compares that with the page itself), and the cover."""
        stock = fefo_oracle.expiry_summary(AS_OF)
        (currency,), count, lots = stock['currencies'], stock['units'], stock['lots']
        rest = (f"worth {currency} {units(stock['value']['TooSoonToShip'])}, are too old to ship to a store. "
                f"{units(count['Expired'])} more have expired.")
        of = f"{units(count['TooSoonToShip'])} of the {units(stock['unitsInStock'])} units"
        self.assertEqual(' '.join(text_of('README.md').split('\n\n')[1].split()), f"{of} on CrunchCo's shelves, {rest}")
        self.check('docs/TOUR.md', [f'"{of} on the shelf, {rest}"', f"These are {lots['TooSoonToShip']} lots with 1 to 21 days left and {lots['Expired']} expired lots"])
        self.check('.github/scripts/cover.html', [f"<b>{units(count['TooSoonToShip'])} units</b> on the shelf are too old to ship"])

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
        example = f"{truffles['quantity']:.0f} Milk Chocolate Truffles, {truffles['daysLeftAtArrival']} days left on arrival, refuse"
        self.check('README.md', [
            f'{len(checks)} generated delivery notes in the OASIS UBL format, {short} of the {lots} lots short-dated on purpose',
            f"the {len(refused)} lots to refuse and their USD {units(total['refusedValue'])}",
            f'refuse {len(refused)} lots at the dock',
            f'{today} are on trucks expected today or already past their ETA',
            f"{late['name']}: {late['pastPromisedShipments']} of its {late['shipmentsInTransit']} trucks are past the date it promised",
            example,
        ])
        self.check('docs/TOUR.md', [
            f'refuse {len(refused)} lots at the dock',
            f"{total['shipmentsInTransit']} trucks are on the way with {lots} lots",
            f'{short} of the lots are short-dated on purpose',
            f"The {len(refused)} lots to refuse ({units(total['refusedUnits'])} units, USD {units(total['refusedValue'])})",
            f"was expected {eta:%b} {eta.day}; its lot {cashews['lotNumber']} would have had {(cashews['expiryDate'] - eta).days} days left, and now has {cashews['daysLeftAtArrival']} at most",
            f"{total['overdueShipments']} trucks are past their ETA, but only {total['pastPromisedShipments']} are past the date the supplier promised",
            f"{late['name']} leads with {late['pastPromisedShipments']} of its {late['shipmentsInTransit']} trucks",
            f"in {100 * total['onTime'] / total['deliveries']:.1f}% of {units(total['deliveries'])} deliveries",
            f"{most['name']} has the most to refuse: {most['refusedLots']} lots, {units(most['refusedUnits'])} units, USD {units(most['refusedValue'])}",
            example,
        ])
        self.check('docs/REFERENCE.md', [
            f"{total['overdueShipments']} trucks are past their ETA and {total['pastPromisedShipments']} past the promised date, {both} of them both"])
        self.check('docs/BUILD-NOTES.md', [
            f'Version 1.2 opened with {len(refused)} lots on the road', f'{short} of the lots short-dated on purpose',
            f"SCO rounds a percentage KPI up to a whole percent: {100 * total['late'] / total['deliveries']:.1f} becomes"])
        self.check('web/goods-in.html', [f'{len(checks)} generated delivery notes, {short} of the {lots} lots short-dated on purpose'])

    def test_the_shelf(self):
        part = next(key for key, name in fefo_oracle.products().items() if 'popcorn' in name.lower())
        lot = fefo_oracle.next_lot(part, AS_OF)
        older = [x for x in fefo_oracle.lots() if x['product'] == part and x['quantity'] > 0 and x['expires'] < lot['expires']]
        expired = [x for x in older if fefo_oracle.status(x, AS_OF) == 'Expired']
        self.assertGreaterEqual(lot['quantity'], 300)
        self.assertEqual((len(older), len(expired)), (5, 2))
        self.check('README.md', [f"take 300 from lot {lot['id'][:8]}. Five older lots are skipped: two have expired, three are too old to ship"])
        self.check('docs/TOUR.md', [f"300 from {lot['id'][:8]}, and shows the five older ones that stay, each with the reason: two have expired, three are too old to ship"])

    def test_what_we_will_lose(self):
        at_risk = {}
        for min_days in (21, 14, 7, 0):
            result = fefo_oracle.simulate(AS_OF, min_days, incoming=ubl_oracle.incoming(AS_OF, min_days))
            at_risk[min_days] = sum(lot['atRisk'] for lot in result['lots'].values())
            if min_days == 21:
                parts = result['products']
                lots = [lot for lot in result['lots'].values() if lot['reason']]
                stock = sum(lot['quantity'] for lot in result['lots'].values())
                can_ship = sum(lot['quantity'] for lot in result['lots'].values() if lot['daysLeft'] >= 22)
        by_reason = {reason: [lot for lot in lots if lot['reason'] == reason] for reason in ('expired', 'tooSoonToShip', 'notUsedInTime')}
        sums = {reason: units(sum(lot['atRisk'] for lot in chosen)) for reason, chosen in by_reason.items()}
        soon = datetime.date.fromisoformat(AS_OF) + datetime.timedelta(days=1)
        last = [lot for lot in by_reason['notUsedInTime'] if lot['lastPickDate'] <= soon]
        short = fefo_oracle.products()[min((p['firstShortageDate'], -p['shortage'], part) for part, p in parts.items() if p['firstShortageDate'])[2]]
        share = f'{units(at_risk[21])} of {units(stock)} units in stock ({100 * at_risk[21] / stock:.1f}%) get too old to ship before the'
        today = f"pull {len(by_reason['expired'])} expired lots, ship or promote {len(last)} lots by tomorrow, order {short}"
        self.check('README.md', [
            today,
            f"{share} plan uses them; {sums['notUsedInTime']} of them sit in {len(by_reason['notUsedInTime'])} lots that are fine today",
            f'{units(at_risk[0])} would still be lost',
        ])
        self.check('docs/TOUR.md', [
            today,
            f"{share} demand plan uses them: {sums['expired']} have expired, {sums['tooSoonToShip']} can no longer ship, and {sums['notUsedInTime']} sit in {len(by_reason['notUsedInTime'])} lots that are fine today",
            f'With 14 days left instead of 21 it would be {units(at_risk[14])}',
            f'If stores took goods with 7 days left, it would be {units(at_risk[7])}; if they took everything until its last day, still {units(at_risk[0])}',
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

    # Open Exchange shows a copy of the README and puts the address of the repository before every relative link, as plain text, wherever
    # the same words stand: the README has only full links. They are checked here against the files of this copy.
    OURS = 'https://github.com/anu-rich/sco-fefo-picker/blob/main/'
    RAW = 'https://github.com/anu-rich/sco-fefo-picker/raw/main/'

    @staticmethod
    def anchors(text):
        """The anchors GitHub gives the headings of a document."""
        text = re.sub(r'^```.*?^```', '', text, flags=re.S | re.M)
        headings = re.findall(r'^#+ +(.+)$', text, flags=re.M)
        return {re.sub(r'[^\w\- ]', '', re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', heading)).strip().lower().replace(' ', '-') for heading in headings}

    def test_relative_links_and_anchors(self):
        checked = 0
        for name in DOCUMENTS:
            text = text_of(name)
            for target in re.findall(r'\]\(([^)\s]+)\)', text) + re.findall(r'src="([^"]+)"', text):
                target = target.replace(self.RAW, self.OURS)
                if re.match(r'https?://', target) and not target.startswith(self.OURS):
                    continue
                with self.subTest(document=name, link=target):
                    path, _, anchor = target.removeprefix(self.OURS).partition('#')
                    folder = '' if target.startswith(self.OURS) else os.path.dirname(name)
                    file = os.path.normpath(os.path.join(ROOT, folder, urllib.parse.unquote(path))) if path else os.path.join(ROOT, name)
                    self.assertTrue(os.path.exists(file), 'no such file')
                    if anchor:
                        self.assertIn(anchor, self.anchors(text_of(os.path.relpath(file, ROOT))))
                checked += 1
        self.assertGreater(checked, 80)

    def test_no_relative_link_in_the_readme(self):
        for target in re.findall(r'\]\(([^)\s]+)\)', text_of('README.md')):
            with self.subTest(link=target):
                self.assertRegex(target, r'^(https?://|#)', 'Open Exchange would put the address before it everywhere in the text: write it in full')


class AddressesTest(unittest.TestCase):
    """CI asks every address between <!-- ci:urls --> and <!-- /ci:urls --> in README.md and docs/INSTALL.md
    (.github/scripts/readme-steps.sh). The README's are a part of the whole list in docs/INSTALL.md."""

    ADDRESS = r'http://localhost:[^\s|)<>`\']*'
    # the base of the API, and requests of the examples that CI makes in other ways (POST, a what-if)
    OTHERS = {'http://localhost:52773' + path for path in (
        '', '/fefo/api/v1', '/fefo/api/v1/pick-plans', '/fefo/api/v1/expiry-risk?minShelfLifeDays=14&limit=10', '/fefo/api/v1/despatch-advices?dryRun=true')}

    def asked(self, name):
        table = re.search(r'<!-- ci:urls -->(.*?)<!-- /ci:urls -->', text_of(name), re.S).group(1)
        return set(re.findall(self.ADDRESS, table))

    def test_every_address_is_one_that_ci_asks(self):
        every = self.asked('docs/INSTALL.md')
        self.assertIn(f'asks all [{len(every)} addresses]({LinksTest.OURS}docs/INSTALL.md#all-addresses)', ' '.join(text_of('README.md').split()))
        self.assertIn(f'-ge {len(every)} ]', text_of('.github/scripts/readme-steps.sh'))
        self.assertLessEqual(self.asked('README.md'), every)
        for name in DOCUMENTS:
            for address in re.findall(self.ADDRESS, text_of(name)):
                with self.subTest(document=name, address=address):
                    self.assertIn(address.rstrip('.,;'), every | self.OTHERS)


class VersionTest(unittest.TestCase):

    def test_one_version_everywhere(self):
        module = re.search(r'<Version>([^<]+)</Version>', text_of('module.xml')).group(1)
        setup = re.search(r'Parameter VERSION = "([^"]+)"', text_of('src/FEFO/Setup.cls')).group(1)
        contract = re.search(r'"version": "([^"]+)"', text_of('src/FEFO/API/spec.cls')).group(1)
        self.assertEqual((setup, contract), (module, module))


if __name__ == '__main__':
    unittest.main()
