"""Tests against the running application, through the web server, as a client would use it.

    python3 -m unittest discover -s tests/py -v

Settings: BASE_URL (default http://localhost:52773), IRIS_USER (superuser), IRIS_PASSWORD (SYS).
Expected numbers come from tests/py/oracle.py, which reads the contest CSV files directly.
"""
import base64
import json
import os
import unittest
import urllib.error
import urllib.request

import oracle

BASE = os.environ.get('BASE_URL', 'http://localhost:52773').rstrip('/')
USER = os.environ.get('IRIS_USER', 'superuser')
PASSWORD = os.environ.get('IRIS_PASSWORD', 'SYS')
APP = BASE + '/fefo'
API = APP + '/api/v1'
SCO = BASE + '/api/SC'
KPI = 'FEFOLotsTooSoonToShip'


def call(method, url, body=None, auth=True):
    """Return (status, headers, parsed JSON or text)."""
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        request.add_header('Content-Type', 'application/json')
    if auth:
        token = base64.b64encode(f'{USER}:{PASSWORD}'.encode()).decode()
        request.add_header('Authorization', 'Basic ' + token)
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            status, headers, raw = response.status, response.headers, response.read()
    except urllib.error.HTTPError as error:
        status, headers, raw = error.code, error.headers, error.read()
    text = raw.decode('utf-8', 'replace')
    try:
        return status, headers, json.loads(text)
    except ValueError:
        return status, headers, text


def kpi_value(name):
    status, _, body = call('GET', f'{SCO}/scbi/v1/kpi/values/{name}')
    assert status == 200, (status, body)
    return body['values'][0]['value']


class ApplicationTest(unittest.TestCase):

    def test_health(self):
        status, _, body = call('GET', API + '/health')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['status'], 'ok')
        self.assertEqual(body['namespace'], 'SC')
        self.assertTrue(body['startup']['ready'], body)
        self.assertTrue(body['dataset']['loaded'], body)

    def test_login_is_required_and_browsers_are_asked_for_it(self):
        for url in (API + '/health', APP + '/', APP + '/ui/index.html'):
            status, headers, _ = call('GET', url, auth=False)
            self.assertEqual(status, 401, url)
            self.assertIn('basic', (headers.get('WWW-Authenticate') or '').lower(), url)

    def test_wrong_password_is_refused(self):
        global PASSWORD
        saved, PASSWORD = PASSWORD, PASSWORD + '-wrong'
        try:
            status, _, _ = call('GET', API + '/health')
        finally:
            PASSWORD = saved
        self.assertEqual(status, 401)

    def test_status_page(self):
        status, headers, body = call('GET', APP + '/ui/')
        self.assertEqual(status, 200)
        self.assertIn('text/html', headers.get('Content-Type', ''))
        self.assertIn('<title>', body)
        status, _, _ = call('GET', APP + '/ui/app.js')
        self.assertEqual(status, 200)
        status, _, _ = call('GET', APP + '/ui/..%2Fpython%2Ffefo_dataset.py')
        self.assertEqual(status, 404)

    def test_dataset_matches_the_csv_files(self):
        status, _, body = call('GET', API + '/dataset')
        self.assertEqual(status, 200, body)
        expected = oracle.row_counts()
        self.assertEqual(sum(expected.values()), 30938)
        by_file = {t['file']: t for t in body['tables']}
        self.assertEqual(set(by_file), set(expected))
        for name, count in expected.items():
            self.assertEqual(by_file[name]['rows'], count, name)
        self.assertEqual(body['rows'], 30938)

    def test_sco_data_api_answers_with_the_documented_account(self):
        status, _, body = call('GET', SCO + '/scdata/v1/backend-version')
        self.assertEqual(status, 200, body)
        self.assertEqual(str(body).strip(), '1.7.3')

    def test_default_as_of_date(self):
        status, _, body = call('GET', API + '/as-of')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['date'], '2026-12-11')
        self.assertEqual(body['shipWindowDays'], 21)

    def test_expiry_summary_matches_oracle(self):
        for as_of in ('2026-12-11', '2026-12-01', '2027-01-10'):
            status, _, body = call('GET', API + '/inventory/expiry?asOf=' + as_of)
            self.assertEqual(status, 200, body)
            lots, units = oracle.expiry(as_of)
            self.assertEqual(body['asOf'], as_of)
            for key in ('Expired', 'TooSoonToShip', 'OkToShip'):
                self.assertEqual(body['lots'][key], lots[key], f'{as_of} {key} lots')
                self.assertAlmostEqual(body['units'][key], units[key], places=3, msg=f'{as_of} {key} units')

    def test_bad_as_of_is_rejected(self):
        status, _, body = call('GET', API + '/inventory/expiry?asOf=2026-13-01')
        self.assertEqual(status, 400, body)
        status, _, body = call('PUT', API + '/as-of', {'value': 'yesterday'})
        self.assertEqual(status, 400, body)

    def test_kpi_on_the_as_of_cube(self):
        lots, _ = oracle.expiry('2026-12-11')
        self.assertEqual(kpi_value(KPI), lots['TooSoonToShip'])

    def test_embedded_python(self):
        status, _, body = call('GET', API + '/python?asOf=2026-12-11')
        self.assertEqual(status, 200, body)
        self.assertTrue(body['python'].startswith('3.'), body)
        lots, _ = oracle.expiry('2026-12-11')
        self.assertEqual(body['lotsInStock'], sum(lots.values()))
        self.assertEqual(body['lotsPastWindow'], lots['OkToShip'])

    def test_bi_portal_is_enabled(self):
        status, _, _ = call('GET', BASE + '/csp/sc/_DeepSee.UserPortal.Home.zen')
        self.assertEqual(status, 200)


class ZChangeAsOfTest(unittest.TestCase):
    """Changes the as-of setting through the API and puts it back. Runs after the read-only tests."""

    def setUp(self):
        status, _, body = call('GET', API + '/as-of')
        self.assertEqual(status, 200, body)
        self.original = body['setting']

    def tearDown(self):
        call('PUT', API + '/as-of', {'value': self.original})

    def test_cube_and_kpi_follow_the_as_of_date(self):
        status, _, body = call('PUT', API + '/as-of', {'value': '2026-12-20'})
        self.assertEqual(status, 200, body)
        self.assertEqual(body['date'], '2026-12-20')
        self.assertIn('FEFOLotExpiry', body['rebuiltCubes'])
        lots, _ = oracle.expiry('2026-12-20')
        self.assertEqual(kpi_value(KPI), lots['TooSoonToShip'])
        status, _, body = call('GET', API + '/inventory/expiry')
        self.assertEqual(body['lots']['TooSoonToShip'], lots['TooSoonToShip'])
        status, _, body = call('PUT', API + '/as-of', {'value': self.original})
        self.assertEqual(status, 200, body)
        lots, _ = oracle.expiry(body['date'])
        self.assertEqual(kpi_value(KPI), lots['TooSoonToShip'])


if __name__ == '__main__':
    unittest.main()
