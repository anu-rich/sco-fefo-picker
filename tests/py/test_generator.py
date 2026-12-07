"""The own dataset: data/own/despatch-advices is exactly what data/own/generate_despatch_advices.py writes from
the contest dataset, and it holds what its README says. No IRIS needed."""
import collections
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'data', 'own'))
import contest_data  # noqa: E402
import generate_despatch_advices as generator  # noqa: E402
import ubl_oracle  # noqa: E402


class GeneratorTest(unittest.TestCase):

    def test_the_committed_documents_are_what_the_generator_writes(self):
        documents, kinds = generator.generate(contest_data.ensure())
        present = sorted(n for n in os.listdir(ubl_oracle.FOLDER) if n.endswith('.xml'))
        self.assertEqual(sorted(documents), present)
        for name in present:
            with open(os.path.join(ubl_oracle.FOLDER, name), encoding='utf-8', newline='') as f:
                self.assertEqual(f.read(), documents[name], name)
        self.assertEqual(kinds, {'fresh': 213, 'short': 16, 'tight': 15})

    def test_one_document_per_shipment_in_transit_with_every_unit(self):
        advices = ubl_oracle.advices()
        shipments = [r for r in generator.rows(contest_data.ensure(), 'supplyShipments.csv') if r['Status'] == 'Shipped']
        self.assertEqual(sorted(a['shipmentId'] for a in advices), sorted(s['ID'] for s in shipments))
        lines = collections.defaultdict(float)
        for line in generator.rows(contest_data.ensure(), 'supplyShipmentLines.csv'):
            lines[(line['ShipmentId'], line['OrderId'], line['OrderLineNumber'])] += float(line['Quantity'])
        sent = collections.defaultdict(float)
        for advice in advices:
            for lot in advice['lines']:
                sent[(advice['shipmentId'], lot['orderId'], lot['orderLineId'])] += lot['quantity']
        in_transit = {s['ID'] for s in shipments}
        self.assertEqual(dict(sent), {k: v for k, v in lines.items() if k[0] in in_transit}, 'every unit of every line in transit')
        self.assertEqual(sum(sent.values()), 48855)
        numbers = [lot['lotNumber'] for a in advices for lot in a['lines']]
        self.assertEqual(len(numbers), len(set(numbers)), 'lot numbers are unique')

    def test_the_example_of_the_pages_is_one_of_the_documents(self):
        web = os.path.join(HERE, '..', '..', 'web', 'despatch-advice-example.xml')
        with open(web, 'rb') as a, open(os.path.join(ubl_oracle.FOLDER, 'DA-20261210-f4d42743.xml'), 'rb') as b:
            self.assertEqual(a.read(), b.read())


if __name__ == '__main__':
    unittest.main()
