# Despatch advices (FEFO Picker's own dataset)

`despatch-advices/` holds 110 OASIS UBL 2.1 DespatchAdvice documents (advance ship notices), one per supply
shipment of the contest dataset that is still in transit on the snapshot date, 2026-12-11 (status Shipped,
no delivery date): 244 lots, 48,855 units.

- From the contest dataset: supplier, shipment, purchase orders and order lines, products, quantities,
  carrier, and the despatch, estimated, requested and committed delivery dates.
- Generated: the lots, one despatch line per lot, with lot number, manufacture date and expiry date
  (213 fresh lots, 16 short-dated and 15 tight ones, see the rules in the generator's header).

`generate_despatch_advices.py` writes them (standard library only, deterministic):

```bash
python3 tests/py/contest_data.py                        # downloads the contest dataset into data/contest/
python3 data/own/generate_despatch_advices.py           # writes despatch-advices/*.xml
python3 data/own/generate_despatch_advices.py --check   # or only compares
```

The element names, their order and the namespaces follow the UBL 2.1 schemas (Universal Business Language
Version 2.1, OASIS Standard, 04 November 2013, https://docs.oasis-open.org/ubl/os-UBL-2.1/UBL-2.1.html,
section 3.1.16 Despatch Advice); `tests/py/test_ubl_schema.py` validates every document against them. The
application receives every document at install (`FEFO.Inbound.GoodsIn.ReceiveFolder`), through the same code
as `POST /fefo/api/v1/despatch-advices`. Lot numbers and dates are synthetic test data. The documents are
derived from the contest dataset, MIT licence, Copyright (c) 2026 InterSystems Corporation (see
`../contest/LICENSE`).
