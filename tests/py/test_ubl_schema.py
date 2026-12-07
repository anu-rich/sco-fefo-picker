"""Every despatch advice of data/own/despatch-advices is valid against the OASIS UBL 2.1 schemas.

The schemas are the runtime schemas (xsdrt) of Universal Business Language Version 2.1, OASIS Standard,
04 November 2013 (https://docs.oasis-open.org/ubl/os-UBL-2.1/), downloaded into tests/py/.ubl-2.1/ (ignored by
git) and checked against the SHA-256 sums below before use. Validating needs lxml
(python3 -m pip install lxml). Without lxml or network the tests are skipped, unless REQUIRE_UBL_SCHEMA=1, when
they fail instead; CI sets it.
"""
import hashlib
import os
import unittest
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, '.ubl-2.1')
DOCUMENTS = os.path.normpath(os.path.join(HERE, '..', '..', 'data', 'own', 'despatch-advices'))
BASE = 'https://docs.oasis-open.org/ubl/os-UBL-2.1/xsdrt/'
REQUIRED = os.environ.get('REQUIRE_UBL_SCHEMA') == '1'

# path below xsdrt/ -> SHA-256
SCHEMAS = {
    'maindoc/UBL-DespatchAdvice-2.1.xsd': '0910ea3205c29801f92a15dc12cac3c51cb04c0cc7e27387e3bb16911f593fbf',
    'common/CCTS_CCT_SchemaModule-2.1.xsd': 'dd546e4809df86b6445589f69f0d6c9df162840ae386574ddfc1da7638103e15',
    'common/UBL-CommonAggregateComponents-2.1.xsd': '580b5af6f68f7f556bd15945ba0e819cbf561442c81694f9b9468036ebedec4d',
    'common/UBL-CommonBasicComponents-2.1.xsd': 'a3b349bf92e5cff26e303d2f05b7e00c884dcafcfd9e12755fb80289abf5e22e',
    'common/UBL-CommonExtensionComponents-2.1.xsd': 'ad7a4e490978adfbcfc5ec0bb20941cf11ac960ccf0c4de8791a7c731a8dbe87',
    'common/UBL-CommonSignatureComponents-2.1.xsd': '4fa9e2370100040fe14c43e135ef77e2eb66b21cb8dbfc2ffb8d82ae991fe92e',
    'common/UBL-CoreComponentParameters-2.1.xsd': '8be3379dbdcbcc7802fafdd16bac72c48fff1c0bb364213a31a17911dd06100b',
    'common/UBL-ExtensionContentDataType-2.1.xsd': 'fcee77a11870208e6377ea6311b9f2a050bca24bdad8606ea02d71e9f9e72f8d',
    'common/UBL-QualifiedDataTypes-2.1.xsd': '7dcb156e610239c97ae70940cf4653b88e48c3595bf5f56a2204a32e2893e6cf',
    'common/UBL-SignatureAggregateComponents-2.1.xsd': '9234c2ca48dbfa9a22a786112bb075c5922a305170920eaab1e3c04fa0b7344b',
    'common/UBL-SignatureBasicComponents-2.1.xsd': '0fbe2d7afff0c1e11164b8ec83e13f18801021c3c87e390a9d76f9cf862f6a64',
    'common/UBL-UnqualifiedDataTypes-2.1.xsd': '09052d406b4293e2a5f9c2bfee6df10ad4d8d5f0b36e24a6349d7f7936d89eb6',
    'common/UBL-XAdESv132-2.1.xsd': 'a4f726bcf8cc3f7d9ffa4dab99e005535a8e8b60dced1e5d94578d2e05afa96e',
    'common/UBL-XAdESv141-2.1.xsd': '1fa4625e9cefcb7a9abb5ac1b64315547450031eece8a55bd584e4ba4b79dbc1',
    'common/UBL-xmldsig-core-schema-2.1.xsd': '101909c9f06456d61ddcc4fb982f1d40dc357b439f393b1a2eb46e42acd60809',
}

try:
    from lxml import etree
except ImportError:  # the tests say so below
    etree = None


def unavailable(reason):
    if REQUIRED:
        raise AssertionError(reason)
    raise unittest.SkipTest(reason)


def fetch_schemas():
    """Download the schemas that are missing and check every one; returns the DespatchAdvice schema path."""
    unknown = []
    for path, expected in SCHEMAS.items():
        target = os.path.join(CACHE, *path.split('/'))
        if not os.path.exists(target):
            os.makedirs(os.path.dirname(target), exist_ok=True)
            request = urllib.request.Request(BASE + path, headers={'User-Agent': 'sco-fefo-picker-tests'})
            with urllib.request.urlopen(request, timeout=120) as response:
                data = response.read()
            with open(target + '.part', 'wb') as f:
                f.write(data)
            os.replace(target + '.part', target)
        with open(target, 'rb') as f:
            digest = hashlib.sha256(f.read()).hexdigest()
        if expected is None:
            unknown.append(f"    '{path}': '{digest}',")
        elif digest != expected:
            raise AssertionError(f'{path}: SHA-256 {digest} differs from the pinned {expected}')
    if unknown:
        raise AssertionError('Pin these SHA-256 sums in SCHEMAS:\n' + '\n'.join(unknown))
    return os.path.join(CACHE, 'maindoc', 'UBL-DespatchAdvice-2.1.xsd')


class UBLSchemaTest(unittest.TestCase):
    schema = None

    @classmethod
    def setUpClass(cls):
        if etree is None:
            unavailable('lxml is not installed (python3 -m pip install lxml)')
        try:
            path = fetch_schemas()
        except OSError as error:
            unavailable(f'the UBL 2.1 schemas could not be downloaded: {error}')
        cls.schema = etree.XMLSchema(etree.parse(path))

    def test_every_document_is_valid(self):
        names = sorted(n for n in os.listdir(DOCUMENTS) if n.endswith('.xml'))
        self.assertEqual(len(names), 110)
        for name in names:
            with self.subTest(document=name):
                document = etree.parse(os.path.join(DOCUMENTS, name))
                valid = self.schema.validate(document)
                self.assertTrue(valid, '\n'.join(str(e) for e in self.schema.error_log))

    def test_the_schema_catches_mistakes(self):
        name = sorted(n for n in os.listdir(DOCUMENTS) if n.endswith('.xml'))[0]
        with open(os.path.join(DOCUMENTS, name), encoding='utf-8') as f:
            text = f.read()
        # UBLVersionID comes first in a DespatchAdvice; moved after UUID it breaks the element order
        swapped = text.replace('<cbc:UBLVersionID>2.1</cbc:UBLVersionID>', '', 1)
        swapped = swapped.replace('</cbc:UUID>', '</cbc:UUID>\n  <cbc:UBLVersionID>2.1</cbc:UBLVersionID>', 1)
        self.assertFalse(self.schema.validate(etree.fromstring(swapped.encode('utf-8'))), 'element order is checked')
        bad_date = text.replace('<cbc:IssueDate>', '<cbc:IssueDate>x', 1)
        self.assertFalse(self.schema.validate(etree.fromstring(bad_date.encode('utf-8'))), 'xsd:date is checked')
        no_lines = text[:text.index('<cac:DespatchLine>')] + '</DespatchAdvice>\n'
        self.assertFalse(self.schema.validate(etree.fromstring(no_lines.encode('utf-8'))), 'a DespatchLine is required')


if __name__ == '__main__':
    unittest.main()
