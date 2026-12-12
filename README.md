# FEFO Picker

A first-expired-first-out (FEFO) toolkit for InterSystems Supply Chain Orchestrator (SCO): a reusable,
contract-first REST API and IPM module that a warehouse system can adopt, with a complete reference
application for Sam's expiring-stock problem, from the shelf to the truck at the dock.

## TL;DR

- A FEFO toolkit for SCO (a reusable REST API and IPM module) with a complete reference application for Sam's expiring stock: handheld picker, expiry risk, goods in, SCO issues, KPIs and a dashboard.
- Pick: get the in-stock lot to pick next, never one that is expired or inside the 21-day shipping window: Butter Sugar Cookies, 300 units, take 300 from lot 111f92ef (expires Jan 11, 31 days left); `POST /pick-plans` splits orders across lots and explodes gift baskets through the BOM.
- Plan: an Embedded Python simulation runs the basket demand plan day by day over the stock and the lots on the way; every lot that will expire before it is used becomes an SCO issue with a suggested action.
- Goods in: suppliers' OASIS UBL 2.1 despatch advices are read in IRIS and checked lot by lot before the truck is unloaded; a lot that would arrive with 21 days or fewer left becomes an SCO issue to refuse it at the dock, and an overdue truck's lots are judged on the day they can still arrive.
- `docker compose up -d --build --wait`, then http://localhost:52773/fefo/ui/ (user `superuser`, password `SYS`); CI installs it on a clean machine and checks every number against oracles computed from the raw files.
- Demo video (2:52, recorded automatically from the running application, captions, no voice-over): https://youtu.be/ZNR-mIFSY28
- Online demo, nothing to install and no login: https://fefo-picker.developer.iris-cloud.app/ (InterSystems Developer Cloud; changes to the data are switched off, so every visitor sees the same data).

## Contents

- [What this is](#what-this-is)
- [Install](#install)
- [Open](#open)
- [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes)
- [Goods in: UBL despatch advices](#goods-in-ubl-despatch-advices)
- [The own dataset](#the-own-dataset)
- [Automatic API documentation](#automatic-api-documentation)
- [What is technically interesting](#what-is-technically-interesting)
- [Bonus table](#bonus-table)
- [Architecture](#architecture)
- [The API](#the-api)
- [How the expiry risk is computed](#how-the-expiry-risk-is-computed)
- [The as-of date](#the-as-of-date)
- [IPM](#ipm)
- [Run the tests](#run-the-tests)
- [Troubleshooting](#troubleshooting)
- [Project layout](#project-layout)
- [Data sources and licences](#data-sources-and-licences)
- [How this was built](#how-this-was-built)

## What this is

- **A toolkit.** The REST API `/fefo/api/v1` (20 operations, written first as an OpenAPI 2.0 contract and
  checked against it on every request), the IPM module `sco-fefo-picker`, the UBL despatch advice reader,
  the simulation model (`python/fefo_risk.py`, plain Python with no IRIS import) and a Bruno collection.
  A warehouse system, a handheld app or an EDI gateway calls the API; the module installs into an SCO
  instance (see [IPM](#ipm)).
- **A complete reference application for one of Sam's problems, expiring stock**: the picker page for the
  shelf, Sam's "expiry at risk" and "goods in" pages, SCO issues for every lot to act on, Business KPIs and
  an IRIS BI dashboard, on the contest dataset and on a dataset of suppliers' despatch advices built for it.
- **Where it touches Sam's other problems.** Late or early supplier deliveries change which lots arrive and
  when: goods in compares every truck on the way with its requested delivery date, judges an overdue
  truck's lots on the day they can still arrive, and the simulation counts the accepted lots from that
  day. Humidity is not covered: nothing in the data ties humidity to a lot's shelf life.

## Install

Requirements: Docker with Docker Compose v2.1.1 or later (`up --wait` first appeared in Compose v2.1.1) and
internet access for the first build: the images come from the InterSystems Container Registry without a
login, the build downloads the InterSystems Package Manager and the contest dataset (from GitHub, see below);
Python 3 only to run the API tests. Tested on GitHub's hosted ubuntu-24.04 runner with Docker 28.0.4,
Compose v2.38.2 and Python 3.12. The SCO image is published for linux/amd64 and linux/arm64 (1.6 GB to
download, 3.9 GB unpacked). Docker Desktop on Windows and macOS was not tested.

<!-- ci:install -->
```bash
git clone https://github.com/anu-rich/sco-fefo-picker.git
cd sco-fefo-picker
docker compose up -d --build --wait
```
<!-- /ci:install -->

The last command returns when everything is ready. On the GitHub runner it took about 2.5 to 3.5 minutes: 1 to
1.5 minutes to download the SCO image, about as long to build, and up to half a minute to start. A
slower connection takes longer for the first pull of the 3.9 GB image (1.6 GB to download); later starts
take seconds. On the way, the image build un-expires the Community Edition's default passwords, installs
IPM, loads this module with `zpm "load"` (which compiles the code, generates the REST API from its OpenAPI
document, downloads the contest dataset from a pinned commit of the contest setup repository and checks
each file's SHA-256, loads it, receives the despatch advices of `data/own/` and loads the IRIS BI
dashboard), then builds the cubes once that install is committed (`zpm` runs it inside a transaction, and
SCO's per-minute task can keep a cube locked over uncommitted rows). If the dataset cannot be downloaded,
the build stops and says which file, from where and why. Each container start applies the as-of date,
deploys the Business KPIs through SCO's Analytics API and raises the SCO issues for lots at expiry risk and
for lots on the way to refuse.

To stop: `docker compose down` (the next start is fresh again). To keep changes between runs, use
`docker compose stop` and `docker compose start`.

## Open

<!-- ci:urls -->
| What | URL |
|---|---|
| Home: the expiring inventory tiles | http://localhost:52773/fefo/ui/ |
| Picker (handheld page) | http://localhost:52773/fefo/ui/picker.html |
| Expiry at risk (Sam's page) | http://localhost:52773/fefo/ui/risk.html |
| Goods in: the trucks on the way and the lots to refuse (Sam's page) | http://localhost:52773/fefo/ui/goods-in.html |
| API console, built from the contract | http://localhost:52773/fefo/ui/api.html |
| Interactive API documentation, served by the API itself | http://localhost:52773/fefo/api/v1/docs |
| Next lot for Butter Sugar Cookies | http://localhost:52773/fefo/api/v1/items/PART003/next-lot |
| Lots at expiry risk | http://localhost:52773/fefo/api/v1/expiry-risk |
| Despatch advices with a lot to refuse | http://localhost:52773/fefo/api/v1/despatch-advices?verdict=refuse |
| One despatch advice as received (UBL 2.1 XML) | http://localhost:52773/fefo/api/v1/despatch-advices/DA-20261210-f4d42743/document |
| The OpenAPI 2.0 contract | http://localhost:52773/fefo/api/v1/openapi.json |
| SCO Business KPI: share of units expiring within 21 days | http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOExpiringUnitsPct |
| SCO Business KPI: units fine today but not used in time | http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOUnitsNotUsedInTime |
| SCO issues raised for lots at risk | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=FEFOExpiryRisk&status=open |
| SCO issues raised for lots on the way to refuse | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=FEFODespatchAdvice&status=open |
| IRIS BI dashboard | http://localhost:52773/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=FEFO/Expiry%20at%20risk.dashboard |
| Management Portal | http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC |
<!-- /ci:urls -->

Log in as `superuser` with password `SYS`, the Community Edition's default. The pages and the API share one
login; the browser asks for it once. Short links for handhelds: `/fefo/pick`, `/fefo/risk`, `/fefo/goods-in`,
`/fefo/api`.

<img src="docs/home.png" alt="Home page: 52.59 % of units expire within 21 days, 4.15 % expired, 86.99 % will not be used before expiry, 17 lots on the way to refuse" width="760">

## Sam's Monday in 5 minutes

The contest data is a snapshot of Friday, 2026-12-11; every number below is for that as-of date.

1. **8:00, at the shelf.** The picker opens http://localhost:52773/fefo/pick on a handheld, types `butter`
   (or scans the label) and `300`. The answer: **Take 300 from lot 111f92ef (expires Jan 11, 31 days left)**.
   Under it, "5 older lots of Butter Sugar Cookies not picked": they expire between Dec 14 and Dec 27, inside
   the 21-day window, so they are never offered for shipping.
2. **A basket order.** `PROD001` and `50`: the Classic Holiday Cookie Basket is built from five parts, and the
   page lists one pick per part (100 Butter Sugar Cookies from lot 111f92ef, 50 Gingerbread Cookies from lot
   7c6c1fec, ...). Ask for 1,000 Gingerbread Cookies instead and it says plainly: only 233 can be picked, 767
   short.
3. **8:05, Sam's expiry page.** http://localhost:52773/fefo/risk: of 122,783 units in stock, **106,808
   (86.99 %) will not be used before they expire**: 5,091 are already expired (write off), 64,569 are too
   close to expiry to ship (markdown, outlet or donation), and **37,148 sit in 36 lots that are fine today**
   but that the demand plan, exploded through the BOM and served from the stock and the lots on the way, will
   not reach before they leave the shipping window. Example: lot 111f92ef still holds 1,450 units on Dec 20,
   its last pick day: "Promote PROD001, PROD007, PROD008 or sell elsewhere." The per-part table shows where
   demand outruns the stock and the deliveries: Gingerbread Cookies run short from Dec 26, and would from
   Dec 12 without the trucks on the way.
4. **8:10, goods in.** http://localhost:52773/fefo/goods-in: 110 supply shipments are on the way, 48 of them
   overdue, and their suppliers' UBL despatch advices announce 244 lots. **17 lots (3,004 units) arrive with
   21 days or fewer left and can never ship to a store: refuse them at the dock**; each one is an open SCO
   issue. Example: Cocoa Ridge Chocolatiers' truck due Dec 14 carries lot CRC26120373, 235 Milk Chocolate
   Truffles that expire Dec 28: 14 days left at arrival. A late truck costs shelf life: Golden Oven Bakery's
   shipment b6eae122 was due Dec 4 and has not arrived; its lot GOB26112815 of Honey Roasted Cashews would
   have had 25 days left, and now has at most 18. Of the 227 accepted lots, 35 (4,940 units) will not be
   used before their last pick day: promote them or ask the supplier for later lots.
5. **What if.** Switch "Shelf life needed to ship" to 14 days (a store that sells faster) and simulate:
   101,768 units at risk; at 7 days, 96,760. Double the demand: 96,987. Leave the lots on the way out:
   105,721, fewer, because an incoming lot that expires earlier than one in stock is picked first once it
   arrives. The answer comes back in under a second.
6. **In SCO.** Every lot at risk is an open SCO issue: 98 for lots in stock (uid `FEFO-<lot>-<n>`, severity 1
   act today, 2 this week, 3 plan ahead, the description is the suggested action) and 17 for lots on the way
   (uid `FEFO-IN-<despatch advice>-L<line>-<n>`, impacted object the supply shipment). The issue sync (at every
   start, after every change of the as-of date, after a despatch advice is received or removed, and every
   night) updates them and closes the ones no longer at risk. The SCO Business KPI `FEFOExpiringUnitsPct`
   reads 53 (SCO rounds percentage KPIs up; the home page shows the exact 52.59 %); `FEFOUnitsNotUsedInTime`
   reads 37,148 and `FEFOUnitsAtRisk` 106,808, both broken down by product; the IRIS BI dashboard
   "FEFO/Expiry at risk" shows the units by status, product and days left, and the units at risk by reason
   and product.

| The handheld picker | A basket order | Sam's "expiry at risk" page |
|:---:|:---:|:---:|
| <img src="docs/picker.png" alt="Picker page: take 300 from lot 111f92ef, expires Jan 11, 31 days left" width="200"> | <img src="docs/picker-kit.png" alt="Picker page for 50 Classic Holiday Cookie Baskets: one pick per part" width="200"> | <img src="docs/risk.png" alt="Expiry at risk page: units at risk by reason, what-if controls, lots by urgency with suggested action and SCO issue" width="440"> |

<img src="docs/goods-in.png" alt="Goods in page: 110 shipments on the way, 48 overdue; 17 lots to refuse at the dock, 227 accepted, 35 accepted but not used in time; the lots to refuse with their arrival, days left at arrival and SCO issue" width="860">

<img src="docs/dashboard.png" alt="IRIS BI dashboard FEFO/Expiry at risk: units by expiry status, product and days left; units at risk by reason and product" width="860">

(Screenshots taken by CI with headless Chromium on the installed application: `.github/workflows/screenshots.yml`.)

For the warehouse system team: open the API console (http://localhost:52773/fefo/api), or

```bash
curl -u superuser:SYS http://localhost:52773/fefo/api/v1/items/PART003/next-lot
curl -u superuser:SYS -H 'Content-Type: application/json' \
  -d '{"lines":[{"productId":"PROD001","quantity":50},{"productId":"PART003","quantity":300}]}' \
  http://localhost:52773/fefo/api/v1/pick-plans
curl -u superuser:SYS 'http://localhost:52773/fefo/api/v1/expiry-risk?minShelfLifeDays=14&limit=10'
curl -u superuser:SYS -H 'Content-Type: application/xml' \
  --data-binary @data/own/despatch-advices/DA-20261210-f4d42743.xml \
  'http://localhost:52773/fefo/api/v1/despatch-advices?dryRun=true'
```

A Bruno collection with these and the error cases is in [`bruno/`](bruno/); CI runs it against the installed
application (`cd bruno && npx @usebruno/cli@4.3.0 run --env local`).

## Goods in: UBL despatch advices

This implements the InterSystems Community Idea
[DP-I-165 "OASIS UBL integration example"](https://ideas.intersystems.com/ideas/DP-I-165): an integration
example for OASIS Universal Business Language (UBL) documents, here the despatch advice, the advance ship
notice a supplier sends when goods leave.

**How it helps Sam.** A lot that arrives with 21 days or fewer of shelf life can never ship to a store, so it
only becomes a write-off on Sam's shelf. The suppliers' despatch advices name every lot and its expiry date
before the truck arrives, so goods in can refuse those lots at the dock instead of unloading them, and the
expiry plan can count the accepted lots from the day they arrive.

**The standard.** Universal Business Language Version 2.1, OASIS Standard, 04 November 2013
([UBL-2.1](https://docs.oasis-open.org/ubl/os-UBL-2.1/UBL-2.1.html)): section 3.1.16 Despatch Advice, "a
document used to describe the despatch or delivery of goods and services", schema
`xsd/maindoc/UBL-DespatchAdvice-2.1.xsd`; section 2.7.1 allows one order line to be delivered as several
despatch lines, which is how a line delivered in two lots is sent. What FEFO Picker reads, by the
schema's element names (`cac` = CommonAggregateComponents-2, `cbc` = CommonBasicComponents-2):

| Element | Used as |
|---|---|
| `cbc:ID`, `cbc:UUID`, `cbc:IssueDate` | the despatch advice |
| `cac:DespatchSupplierParty/cac:Party/cac:PartyIdentification/cbc:ID` and `cac:PartyName/cbc:Name` | the SCO supplier |
| `cac:DeliveryCustomerParty/cac:Party/cac:PartyIdentification/cbc:ID` | the receiving site, an SCO location |
| `cac:Shipment/cbc:ID` | the SCO supply shipment |
| `cac:Shipment/cac:Delivery/cac:EstimatedDeliveryPeriod/cbc:EndDate` | the expected arrival |
| `cac:Shipment/cac:Delivery/cac:RequestedDeliveryPeriod/cbc:EndDate`, `cac:PromisedDeliveryPeriod` | requested and committed delivery |
| `cac:Shipment/cac:Delivery/cac:CarrierParty`, `cac:Despatch/cbc:ActualDespatchDate` | carrier and despatch date |
| `cac:DespatchLine/cbc:ID`, `cbc:DeliveredQuantity` (`unitCode`) | one lot |
| `cac:DespatchLine/cac:OrderLineReference/cbc:LineID`, `cac:OrderReference/cbc:ID` | the purchase order line |
| `cac:DespatchLine/cac:Item/cac:BuyersItemIdentification/cbc:ID`, `cbc:Name` | the SCO product |
| `cac:DespatchLine/cac:Item/cac:ItemInstance/cac:LotIdentification/cbc:LotNumberID`, `cbc:ExpiryDate` | lot number and expiry date |

**What was built.**

- `FEFO.Inbound.UBL` reads a DespatchAdvice in IRIS with `%XML.TextReader`, matching elements by namespace
  and local name (any prefixes work), and refuses a document that is not a UBL 2.x DespatchAdvice or lacks
  what the check needs, with one problem per element path, for example
  `/DespatchAdvice/cac:DespatchLine[2]/cac:Item/cac:ItemInstance/cac:LotIdentification/cbc:ExpiryDate`.
  Documents with a DOCTYPE are refused, so no external entity is ever resolved.
- `FEFO.Inbound.GoodsIn` stores the documents as received (`FEFO.Data.DespatchAdvice`, `FEFO.Data.DespatchLot`)
  and checks them for the as-of date: the expected arrival is the estimated delivery date, or the as-of date
  once that date has passed without delivery (an overdue truck can arrive any time now); days left at arrival =
  expiry date minus expected arrival; **a lot with 21 days or fewer left at arrival is refused**, every other
  lot is accepted and can be picked from its arrival to its last pick day. Each document is matched with SCO's
  supply shipment and its lines (supplier, product, quantity), and the arrival is compared with the requested
  delivery date (days late or early).
- `FEFO.Inbound.Issues` keeps one open SCO issue per lot to refuse (Data API, `triggerObjectId`
  FEFODespatchAdvice, `impactedObjectType` SupplyShipment, `impactedObjectId` the shipment uid; severity 1 when
  the truck arrives within two days or is overdue, 2 within a week, 3 later), and closes it when the lot is no
  longer refused.
- The accepted lots of the shipments still in transit are incoming supply of the expiry simulation from their
  arrival day (`GET /expiry-risk?incoming=false` leaves them out), and every despatch advice shows what the
  demand plan does with each accepted lot.
- API: `POST /despatch-advices` (the UBL document as `application/xml`; `dryRun=true` only checks it),
  `GET /despatch-advices`, `GET /despatch-advices/{id}`, `GET /despatch-advices/{id}/document` (the XML as
  received), `DELETE /despatch-advices/{id}`; the page http://localhost:52773/fefo/goods-in, where a document
  can also be pasted or uploaded and checked.

**Try it.** Open the goods-in page, or check a document without storing it:

```bash
curl -u superuser:SYS -H 'Content-Type: application/xml' \
  --data-binary @data/own/despatch-advices/DA-20261210-f4d42743.xml \
  'http://localhost:52773/fefo/api/v1/despatch-advices?dryRun=true'
```

The answer for this one: lot CRC26120373, 235 Milk Chocolate Truffles, expires Dec 28, expected Dec 14,
14 days left at arrival, verdict `refuse`.

**Not covered.** Other UBL documents (a ReceiptAdvice back to the supplier, Order, Invoice), UBL extensions and
signatures, and transport over AS2 or Peppol: documents arrive over the REST API or, for the dataset, from the
image at install. The application checks what goods in needs; full validation against the OASIS schemas runs
in the tests (below).

## The own dataset

`data/own/despatch-advices/`: 110 OASIS UBL 2.1 DespatchAdvice documents, one per supply shipment that is still
in transit on the snapshot date (status Shipped, no delivery date), with 244 lots and 48,855 units. Supplier,
shipment, purchase orders and lines, products, quantities, carrier, and the despatch, estimated, requested and
committed dates come from the contest dataset; the lots are generated: lot numbers, manufacture dates and
expiry dates, one despatch line per lot.

How it was made (`data/own/generate_despatch_advices.py`, standard library only, deterministic: every choice
comes from a SHA-256 of the shipment id, the line and a purpose, so it writes the same bytes every time):

- an order line of 120 units or more is split into two lots in 2 of 5 cases (40 to 70 percent in the first);
- a lot is made 1 to 7 days before the despatch date and expires after the product's shelf life (assumed per
  product in the generator, for example 56 days for Butter Sugar Cookies and 180 for Dark Chocolate Santas,
  plus or minus 10 percent);
- some lots are deliberately short-dated, counted from the estimated arrival: "short" lots expire 6 to 20 days
  after it, "tight" lots 23 to 32 days after it. Goods with a shelf life of 120 days or less get one of the
  two in about 1 lot in 5, the others in about 1 in 25. The result: 213 fresh, 16 short and 15 tight lots.

The install receives every document of the folder through the same code as `POST /despatch-advices`
(`FEFO.Inbound.GoodsIn.ReceiveFolder`). On Dec 11, 17 lots are refused: the 16 short ones and one tight lot
whose truck is a week overdue. Checked by the tests: the documents are exactly what the generator writes from
the contest dataset (`tests/py/test_generator.py`), every unit of every shipment line in transit is in a
document, lot numbers are unique, every document is valid against the OASIS UBL 2.1 schemas
(`tests/py/test_ubl_schema.py`), and the goods-in check of the API matches an independent reading of the same
files (`tests/py/ubl_oracle.py`). To write them again: `python3 tests/py/contest_data.py` (downloads the
contest dataset), then `python3 data/own/generate_despatch_advices.py`.

## Automatic API documentation

A second InterSystems Community Idea,
[DPI-I-767 "Automatically Expose Interactive API Documentation"](https://ideas.intersystems.com/ideas/DPI-I-767),
asks that a REST service get an interactive documentation page by itself, always in step with the code.
`FEFO.API.DispatchBase` does that for spec-first IRIS REST APIs: an API whose OpenAPI 2.0 document names it in
`info.x-ISC_DispatchParent` gets, with no code of its own, `GET <base>/docs` (a console built in the browser
from the API's own document, the one IRIS generates the API from), `GET <base>/openapi.json` (unless the
document defines that path itself, as FEFO Picker's does) and the contract checks described below. FEFO
Picker's API is one: http://localhost:52773/fefo/api/v1/docs. The unit tests show it on a second one:
`tests/FEFO/Test/DocsDemo/` holds a one-operation document with no `/openapi.json` path and an implementation
with no documentation code; the test gives that API a web application of its own and checks through the Web
Gateway that `/docs`, `/openapi.json` and the contract checks (400, 404, 405) answer for it. How it helps Sam:
the warehouse system team and the scanner vendor try "which lot next" and the goods-in calls in a browser,
without a separate tool, when a picker or a supplier reports a problem. Not covered: hand-written `%CSP.REST`
classes (without an OpenAPI document); the console's assets and example values (PART003 for a parameter named
`id`, the demo login in its curl commands) come from this module.

## What is technically interesting

- **An executable contract.** The API is written first as an OpenAPI 2.0 document (`FEFO.API.spec`); IRIS
  generates the dispatch class from it, and `info.x-ISC_DispatchParent` makes that generated class extend
  `FEFO.API.DispatchBase`, which serves `/docs` (and `/openapi.json` to APIs that do not define it) and checks every request against the same
  document before the implementation runs: unknown routes (404), methods (405 with `Allow`), the `Accept` header against what the operation
  produces (406), every parameter's type, range, pattern, enum and date, unknown query parameters (so
  `minShelfLife=7` cannot silently fall back to 21), the content type against what it consumes (415), and a
  JSON body against its schema with a JSON pointer per problem. The API console page and the Python tests read
  the same document: the tests check 21 answers (16 of the 20 operations, a 404 and a 409 among them) and 8
  error answers against the schemas it declares.
- **One error shape everywhere**: the contract checks answer before the generated class would, and the
  implementation overrides `%ReportRESTError` for what is left:
  `{"error":{"status":400,"code":"invalid_parameter","message":"...","details":[...]}}`; a UBL document's
  problems come in the same shape, with element paths.
- **FEFO allocation that holds up in a warehouse**: lines are allocated from one shared pool, so two lines
  never get the same units; kits are exploded through the BOM (effective dates and alternates respected) and
  report how many complete kits the picks make; `quantityReserved` is not available; shortages are reported
  per line and component, and `allowPartial: false` turns a short plan into `409 insufficient_stock` with the
  plan that would have been possible.
- **Demand-aware expiry risk in Embedded Python.** A day-by-day FEFO simulation of the basket demand plan over
  the stock and the lots on the way, with the shipping rule applied on every day ("last pick day" = expiration
  date minus 22 days), what-if parameters for the rule, the demand and the deliveries, and a severity and
  suggested action for each lot.
- **Goods in on a standard.** UBL 2.1 despatch advices read in IRIS, matched with SCO's supply shipments, and
  validated against the OASIS schemas in CI.
- **SCO all the way.** Data from SC_Data only; one SCO issue per lot at risk and per lot to refuse through
  SCO's Issue API, kept in line by an idempotent sync (open, update, close, each close read back); Business
  KPIs on an IRIS BI cube that follows the as-of date (SCO's own inventory cube uses the wall clock), and the
  simulation itself as Business KPIs (`FEFOUnitsAtRisk`, `FEFOUnitsNotUsedInTime`, by product and reason)
  through a second cube refreshed with each sync; an IRIS BI dashboard shipped as DFI; CI runs SCO's
  per-minute task chain (`SC.Tasks.MasterTask`) with all of it installed and fails on any error.
- **Numbers that do not drift and are checked.** Everything uses one as-of date. Independent oracles
  (`tests/py/fefo_oracle.py`, `tests/py/ubl_oracle.py`) recompute next lots, pick plans, the goods-in check
  and the whole simulation from the raw files; CI compares the API with them (every part's next lot on 4 dates
  under 3 shelf-life rules, 28 pick plans, the simulation on 5 what-ifs, every lot, every despatch advice) and
  the simulation model alone on 66 what-ifs.

## Bonus table

The technology bonuses this entry claims, in the Bonus Table template the organizers posted in the
comments to the contest's [technology bonus post](https://community.intersystems.com/post/technology-bonuses-intersystems-programming-contest-holiday-rush-supply-chain): a + in *Added* marks a claimed bonus,
and *Proof* says where to see it.

| Bonus Title | Proof | Added |
|---|---|:---:|
| Build Your Own Dataset | `data/own/`: 110 UBL 2.1 despatch advices with 244 lots, lot numbers and expiry dates, generated from the contest's in-transit shipments by `data/own/generate_despatch_advices.py` and received by the install; see [The own dataset](#the-own-dataset) | + |
| Business Intelligence Visualization |  |  |
| Embedded Python | `python/fefo_risk.py` run by `FEFO.Risk.Simulation` (the expiry risk simulation); also `python/fefo_dataset.py` run by `FEFO.Data.Loader` (the dataset mapping, adapted from sco-workbench, see [Data sources and licences](#data-sources-and-licences)) | + |
| Docker Container Usage | `docker-compose.yml`, `Dockerfile`, `docker/`; the commands are in [Install](#install), and [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes) walks through a warehouse task | + |
| IPM Package Deployment | `zpm "install sco-fefo-picker"` from the community IPM registry (version 1.1.0), then `do ##class(FEFO.Setup).AfterStart()`; installed into a fresh SCO container and checked by the `ipm-registry` workflow ([run 48264639087](https://github.com/anu-rich/sco-fefo-picker/actions/runs/48264639087)); see [IPM](#ipm) | + |
| Online Demo | https://fefo-picker.developer.iris-cloud.app/ on InterSystems Developer Cloud, no login: the application's pages and REST API; the IRIS BI dashboard is shown as a picture, and changes to the data are switched off so that every visitor sees the same data | + |
| Implement an InterSystems Community Idea | [DP-I-165 OASIS UBL integration example](https://ideas.intersystems.com/ideas/DP-I-165): suppliers' UBL despatch advices read in IRIS (`FEFO.Inbound.UBL`), checked at goods in (`FEFO.Inbound.GoodsIn`), lots to refuse raised as SCO issues (`FEFO.Inbound.Issues`); see [Goods in: UBL despatch advices](#goods-in-ubl-despatch-advices). Also [DPI-I-767 Automatically Expose Interactive API Documentation](https://ideas.intersystems.com/ideas/DPI-I-767): `FEFO.API.DispatchBase` serves `/docs` (and `/openapi.json` when the document lacks it) for spec-first APIs that name it as `x-ISC_DispatchParent`, shown on this API and, in the unit tests, on a second API without its own `/openapi.json`; see [Automatic API documentation](#automatic-api-documentation) | + |
| Find a Bug in Supply Chain Orchestrator | reported by this entry's author, each with steps to reproduce: first, [sco-bug-reports#50](https://github.com/intersystems-community/sco-bug-reports/issues/50) (POST to the shipment and order paths silently drops fields it does not know, including names from SCO's own OpenAPI spec); second, [sco-bug-reports#47](https://github.com/intersystems-community/sco-bug-reports/issues/47) (a custom object named BillOfMaterial takes over the list, search and create calls of the built-in /billofmaterials path) | + |
| Complete the Survey | the contest's participant questionnaire, answered for this project on 2026-12-09 | + |
| First Article on Developer Community |  |  |
| Second Article on Developer Community |  |  |
| Video | [demo of Sam's Monday morning on YouTube](https://youtu.be/ZNR-mIFSY28), 2:52, recorded from the running application | + |

Total: 23 points (Build Your Own Dataset 3, Embedded Python 3, Docker Container Usage 2, IPM Package Deployment 2, Online Demo 2, Implement an InterSystems Community Idea 4, Find a Bug in Supply Chain Orchestrator 3, Complete the Survey 1, Video 3).

## Architecture

```
 handheld / browser / WMS / EDI gateway / curl          GitHub Actions (tests)
              |                                                  |
              v                                                  v
 webgateway  (Apache + InterSystems Web Gateway, port 52773)
              |
              v
 sco  (SCO Community Edition 2026.1-1.7.3, namespace SC)
   /fefo/ui/ ............ pages (web/): home, picker, expiry at risk, goods in, API console
   /fefo/api/v1/ ........ FEFO.API.disp  <- generated from FEFO.API.spec (OpenAPI 2.0)
        |                   extends FEFO.API.DispatchBase: contract checks (FEFO.API.Contract)
        v
      FEFO.API.impl ...... one method per operationId
        |-- FEFO.Core.Inventory / Items / Allocator .... lots, FEFO order, pick plans (ObjectScript)
        |-- FEFO.Inbound.UBL / GoodsIn ................. UBL despatch advices, goods-in check (ObjectScript)
        |-- FEFO.Risk.Simulation ....................... demand simulation (Embedded Python, python/fefo_risk.py)
        '-- FEFO.Risk.Issues, FEFO.Inbound.Issues ...... SCO issues through /api/SC/scdata/v1/issues
   SC_Data.ProductInventory, DemandPlan, BOM, InventoryThreshold, Product,
           SupplyShipment, SupplyShipmentLine ...................... (SCO data model)
   FEFO_Data.DespatchAdvice, DespatchLot .. the received documents and their lots
   FEFOLotExpiry ........ IRIS BI cube, expiry status as of the as-of date
   FEFOLotRisk .......... IRIS BI cube on FEFO.Data.LotRisk, the simulation result per lot
   FEFOExpiringUnitsPct, FEFOExpiredUnits, FEFOLotsTooSoonToShip ... SCO Business KPIs on FEFOLotExpiry
   FEFOUnitsAtRisk, FEFOUnitsNotUsedInTime ......................... SCO Business KPIs on FEFOLotRisk
   FEFO/Expiry at risk .. IRIS BI dashboard (src/dfi/)
```

- `FEFO.Setup`: install step (called by IPM), container start hook, unit test runner, checks.
- `FEFO.Data.Contest`: downloads the contest dataset at install (pinned commit, SHA-256 checked);
  `FEFO.Data.Loader` loads it.
- `FEFO.AsOf`: the as-of date, day arithmetic, cube refresh. `FEFO.KPI.Deploy`: validates and deploys
  `kpi/*.json` through `/api/SC/scbi/v1/kpi/definitions`.
- SCO's own REST applications (`/api/SC/scdata/v1`, `/api/SC/scbi/v1`, `/api/SC/scsam/v1` and the others in
  the Management Portal's web application list) belong to Supply Chain Orchestrator, not to this module.
  Their dispatch classes, such as `scbiAPI.disp` and `SC.Core.Analytics.SAM.samAPI.disp`, come with SCO, so
  they are not in this repository. IRIS generated them from the API specifications (`scbiAPI.spec`,
  `SC.Core.Analytics.SAM.samAPI.spec`), and its class list leaves generated classes out by default, which is
  why an editor may not show them; `write ##class(%Dictionary.CompiledClass).%ExistsId("scbiAPI.disp")` in
  the `SC` namespace prints 1 on a plain SCO container. This module only calls those APIs over HTTP: the KPIs
  through `scbi`, the issues through `scdata` (and `scbi` to close them); it does not use `scsam`. To check the
  KPIs after the install, log in as `superuser`/`SYS` and open
  http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOExpiringUnitsPct, or run
  `curl -u superuser:SYS http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOExpiringUnitsPct`.
- `docker/Installer.cls`: the image build step; `docker/after-start.sh`: the start hook.

## The API

Base URL `http://localhost:52773/fefo/api/v1`, Basic authentication, JSON in and out except where noted. The
contract is `GET /openapi.json`; the reading endpoints accept `asOf` (YYYY-MM-DD or `today`) for a one-off date.

| Method and path | Returns |
|---|---|
| `GET /items/{id}/next-lot` | the lot to pick next; 404 `item_not_found` or `no_eligible_lot` (with the reasons) |
| `POST /pick-plans` | a quantity per line split across lots in FEFO order; kits exploded; shortages; 409 with `allowPartial: false` |
| `GET /expiry-risk` | summary and the lots at risk, most urgent first, with severity, suggested action and SCO issue uid; filters `productId`, `reason`; what-ifs `minShelfLifeDays`, `demandFactor`, `incoming` |
| `GET /expiry-risk/products` | the simulation per part: demand, used, shortage and its first day, units at risk, units on the way and their first arrival, reorder point |
| `POST /expiry-risk/issues` | brings the SCO issues for lots at risk and lots to refuse in line now (`dryRun=true` only reports) |
| `POST /despatch-advices` | receives a UBL 2.x DespatchAdvice (`application/xml`) and answers its goods-in check; `dryRun=true` only checks; 400 `invalid_ubl` with element paths |
| `GET /despatch-advices`, `GET /despatch-advices/{id}` | the received despatch advices, checked for the as-of date: expected arrival, days late or early, verdict per lot, the SCO issue of each lot to refuse, what the plan does with each accepted lot; filters `verdict`, `supplierId` |
| `GET /despatch-advices/{id}/document`, `DELETE /despatch-advices/{id}` | the document as received (`application/xml`); remove it |
| `GET /items`, `GET /items/{id}`, `GET /items/{id}/lots` | items with stock by status, next lot, kit components and buildable kits, thresholds; lots in FEFO order with why each cannot be picked |
| `GET /inventory/expiry` | lots and units by expiry status with exact percentages (the "% expiring inventory" tile) |
| `GET /health`, `GET`/`PUT /as-of`, `GET /dataset`, `GET /python`, `GET /openapi.json` | application state, the as-of date, row counts and the dataset's source commit and checksums, Embedded Python, the contract |

Lists take `limit` (1 to 500, default 50) and `offset`, and answer with a `page` object
(`limit`, `offset`, `total`, `nextOffset`) and a `Link: <...>; rel="next"` header. Rules: days left are
calendar days from the as-of date to the date of the expiration timestamp; a lot can be picked with available
stock (quantity minus quantityReserved) and more days left than `minShelfLifeDays` (21 by default); FEFO order
is expiration timestamp, then lot id, lots without a date last. The contest data has no lot numbers, so a lot
in stock is SCO's ProductInventory uid; pages and instructions show its first 8 characters. Lots on the way
carry the supplier's lot number from the despatch advice.

<img src="docs/api-console.png" alt="API console page: GET /items/PART003/next-lot answered 200 with lot 111f92ef and the matching curl command" width="760">

## How the expiry risk is computed

1. The basket demand plan (`SC_Data.DemandPlan`, weekly, monthly and one 90-day row) is spread evenly over each
   period in whole baskets; days before the as-of date do not count.
2. Baskets are exploded into parts through the BOM.
3. The accepted lots of the despatch advices of shipments still in transit join the lots in stock from their
   expected arrival day (see [Goods in](#goods-in-ubl-despatch-advices)).
4. For every site and part, each day's demand takes from the lots that can be picked that day, oldest expiry
   first. A lot can be picked while it has more than 21 days left, so its last pick day is its expiration date
   minus 22 days.
5. A lot in stock is at risk if it is expired, already too close to expiry to ship, or still holds stock after
   its last pick day within the plan; a lot on the way if it still holds stock after its last pick day.
   Severity: 1 when it must be handled today (expired, 7 days or fewer left, or the last pick day within 2
   days), 2 this week, 3 later. The action: write off, donate, markdown, or promote the baskets that use the
   part.

Supply that no despatch advice announces yet (open purchase orders) is not counted, so the shortage figures
are an upper bound.

## The as-of date

The contest data is a snapshot taken on Friday, 2026-12-11, so every "today" uses one as-of date, 2026-12-11 by
default. Set `AS_OF_DATE=2026-12-18` (or `today`) in the environment or a `.env` file before starting, or
`PUT /fefo/api/v1/as-of` with `{"value":"2026-12-18"}` while it runs: the cube is rebuilt, the KPIs follow, and
the SCO issues are brought in line for the new date; trucks whose estimated arrival has passed by then are
treated as arriving on that date. With `today` the cube is refreshed every night at 00:05. SCO's own built-in
cubes, such as `ProductInventoryCube`, use the clock and are not affected.

## IPM

Version 1.1.0 is on the community IPM registry (pm.community.intersystems.com). In the `SC` namespace of an SCO 2026.1 instance, with IPM installed in `%SYS` and `zpm "enable -community"` run in `SC`:

```
SC> zpm "install sco-fefo-picker"
SC> do ##class(FEFO.Setup).AfterStart()
```

`AfterStart` is the work of the container start hook; it calls SCO's REST API, at `http://webgateway` as `superuser`/`SYS` unless `SCO_REST_BASE`, `SCO_API_USER` and `SCO_API_PASSWORD` say otherwise, so the predefined passwords must not be expired. The install step downloads the contest dataset from GitHub. The `ipm-registry` workflow does exactly this in a fresh SCO container and then runs the README's checks ([run 48264639087](https://github.com/anu-rich/sco-fefo-picker/actions/runs/48264639087)); `ipm-package` checks the package on every push.

`module.xml` makes the application an IPM module: the classes in `src/`, the unit tests in `tests/`, and an
install step (`FEFO.Setup.Activate`) that copies `web/`, `python/`, `kpi/`, `data/own/` and the dataset
manifest, creates the web application, downloads and loads the contest dataset, receives the despatch advices
and loads the dashboard. The module holds no copy of the contest dataset. The Docker build installs it with
`zpm "load"`. To install it into another SCO instance, load the IPM installer in `%SYS`, then enable IPM and
load the module in `SC`:

```
%SYS> do $system.OBJ.Load("/path/to/ipm-installer.xml", "c")
SC>   zpm "enable -community"
SC>   zpm "load /path/to/sco-fefo-picker"
```

If SC_Data already holds that instance's own products or inventory, the install step leaves the demo data
out (no contest dataset, no despatch advices of `data/own/`), and the API, the pages, the issues and the KPIs
work on the instance's own data; CI tests only the path with an empty instance.

Observed in this repository's CI builds on SCO Community Edition 2026.1-1.7.3: with IPM installed the default way, straight into
`SC`, every `zpm "load"` ended in `ERROR #5770`, after `SQLCODE -30` errors (an IPM table not found) from
IPM's own embedded SQL; with the same IPM version installed in `%SYS` and enabled in `SC`, the module loads.
If IPM cannot be downloaded or `zpm "load"` fails, the build compiles the sources directly so that the
application still works, prints a warning that the module is NOT registered with IPM, and the IPM unit test
(`FEFO.Test.IPMTest`) fails.

## Run the tests

<!-- ci:test -->
```bash
docker compose exec -T sco iris session IRIS -U SC "##class(FEFO.Setup).RunTests()"
python3 -m unittest discover -s tests/py -v
```
<!-- /ci:test -->

- The first command runs the ObjectScript `%UnitTest` classes in `tests/FEFO/Test/` inside the container and
  exits with status 1 if any test fails: the as-of rules, the dataset and its checksums, the cube against SQL,
  the next lot and pick plans, the contract checks and the generated API, the documentation and checks of a
  second API built on the same base class, the UBL reader and the goods-in check, the simulation, the SCO
  issues, IPM, and one run of SCO's per-minute task chain
  (`SC.Tasks.MasterTask`) that must finish without an error.
- The second command runs the Python tests in `tests/py/`: they call the API, SCO's Data and Analytics APIs and
  the IRIS BI REST API through the Web Gateway and compare the answers with `tests/py/fefo_oracle.py` and
  `tests/py/ubl_oracle.py`, which compute them from the contest CSV files and the despatch advices directly; 21
  answers and 8 error answers are also checked against the schemas of the contract. They download the contest
  dataset into `data/contest/` the first time (same pinned commit and checksums). Some tests need no server:
  the oracles, the simulation model (against the oracle on 66 what-ifs), the dataset mapping and the despatch
  advice generator. The UBL schema test needs lxml (`python3 -m pip install lxml`) and downloads the OASIS UBL
  2.1 schemas; without them it is skipped (CI installs lxml and does not allow the skip). Use `BASE_URL`,
  `IRIS_USER` and `IRIS_PASSWORD` to point the tests elsewhere.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Bind for 0.0.0.0:52773 failed: port is already allocated` | Another IRIS or SCO container uses the port. Stop it, or choose other ports: `WEB_PORT=52780 SUPERSERVER_PORT=1980 docker compose up -d --wait`, then use port 52780 in the URLs. |
| `unknown flag: --wait` | Docker Compose is older than v2.1.1. Update Docker, or run `docker compose up -d --build` and wait until `docker compose ps` shows `healthy`. |
| `--wait` ends with `container ... is unhealthy` | The start hook did not finish. Its log: `docker compose exec sco cat /tmp/fefo-after-start.log`. IRIS's log: `docker compose logs sco`. |
| The build stops with `Contest dataset download failed` | The build could not download a file of the contest dataset from raw.githubusercontent.com, or its SHA-256 did not match; the message names the file and the reason. Check the network or proxy and run `docker compose up -d --build --wait` again. |
| The build stops with `Image build step failed` | The lines above it name the failing step. |
| The build log shows `WARNING: ... NOT registered with IPM` | IPM could not be downloaded or `zpm "load"` failed, so the sources were compiled directly: the application works, but `zpm "list"` does not show the module and `FEFO.Test.IPMTest` fails. Check access to pm.community.intersystems.com and rebuild. |
| 401 Unauthorized | Use `superuser` / `SYS`. If you changed the password in the portal, use the new one; the start hook reads `SCO_API_USER` and `SCO_API_PASSWORD`. |
| No SCO issues | `GET /fefo/api/v1/health` shows the last issue syncs; `POST /fefo/api/v1/expiry-risk/issues` runs them again. |
| `POST /despatch-advices` answers 415 | Send the document with `Content-Type: application/xml` (or `text/xml`). |
| The BI portal answers 403 | Analytics is off on `/csp/sc`; the install step turns it on. Rebuild: `docker compose up -d --build --wait`. |
| Windows: `/bin/sh^M` or similar errors | The files were checked out with CRLF line endings. `.gitattributes` prevents this for new clones; otherwise run `git config core.autocrlf false` and clone again. |
| Start from scratch | `docker compose down`, then `docker compose up -d --build --wait`. |

## Project layout

```
docker-compose.yml     the two services, settings and healthchecks
Dockerfile             SCO image + this application, installed at build time
docker/                build step, start hook, Web Gateway image and configuration
module.xml             IPM module
src/FEFO/API/          the OpenAPI document (spec), contract checks, implementation, web application
src/FEFO/Core/         lots, items and FEFO allocation (ObjectScript)
src/FEFO/Inbound/      UBL despatch advices: reader, goods-in check, SCO issues
src/FEFO/Risk/         expiry risk simulation (Embedded Python) and SCO issue sync
src/FEFO/Data/         dataset download and loader, stored despatch advices, the risk table
src/FEFO/              as-of date, setup, cubes, KPI deployment
src/dfi/               IRIS BI pivots and dashboard (DFI)
python/                Python code run by IRIS: the risk model, the dataset mapping
kpi/                   SCO Business KPI definitions (JSON)
data/contest/          the contest dataset's manifest (pinned commit, SHA-256 sums) and licence; no data
data/own/              the despatch advices (UBL 2.1) and their generator
web/                   the pages
bruno/                 Bruno collection for the API
docs/                  screenshots taken by CI (.github/workflows/screenshots.yml)
tests/FEFO/Test/       ObjectScript unit tests; DocsDemo/ is a second API built on FEFO.API.DispatchBase
tests/py/              Python tests, the oracles, the HTTP and contract helpers
.github/               CI: follows this README on a clean runner; screenshots; the demo video
```

## Data sources and licences

- The contest dataset is not in this repository: the install step downloads it from
  [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup)
  (the repository the contest's Open Exchange listing links), commit `90f15b9`, folder `dataset/`, and checks
  each file against the SHA-256 sums in `data/contest/manifest.json`; MIT licence (Copyright (c) 2026
  InterSystems Corporation), reproduced in `data/contest/LICENSE`. The application reads only SCO's SC_Data
  tables loaded from it and the despatch advices; its only outgoing calls are these downloads at install.
- `data/own/despatch-advices/`: generated for this repository by `data/own/generate_despatch_advices.py` from the
  contest dataset (shipments, orders, products, quantities and dates; MIT, see above); the lots are synthetic.
  The documents follow the OASIS UBL 2.1 schemas (Universal Business Language Version 2.1, OASIS Standard,
  04 November 2013); no file of the OASIS distribution is in this repository: the schema test downloads the
  runtime schemas from docs.oasis-open.org and checks their SHA-256 sums.
- `docker/webgateway/CSP.conf` and `CSP.ini`: copied unchanged (byte for byte) from folder `webgateway/` of
  [intersystems-community/sco-community-setup-example](https://github.com/intersystems-community/sco-community-setup-example),
  commit `6e01194`, MIT licence, Copyright (c) 2026 InterSystems Developer Community; the licence text is in
  `docker/webgateway/LICENSE`. They make the Web Gateway pass every path to IRIS on `sco:1972`; the build of
  the Web Gateway image removes their CR line endings. The compose layout follows the same example.
- The dataset loader, `python/fefo_dataset.py` and `src/FEFO/Data/Loader.cls`: adapted from
  [intersystems-community/sco-workbench](https://github.com/intersystems-community/sco-workbench), commit
  `552b3cc`, files `backend/src/util/sc-data-mapping.ts` and `backend/src/iris/sc-data-load-ops.ts`, MIT
  licence, Copyright (c) 2026 InterSystems Corporation; the licence text is in `python/LICENSE-sco-workbench`.
  Adapted: the name normalization, the singular rule, finding a file's table by its name, the key headers,
  the writable-column rule, matching headers to columns, the foreign-key load order, the INFORMATION_SCHEMA
  queries and the `LOAD DATA` staging and statement; the header comment of each file lists them. Written for
  this application: the alias table for the contest's headers and the conversions it needs.
- Images: `containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3` and
  `containers.intersystems.com/intersystems/webgateway:2026.1`, used as published.
- IPM 0.10.10 is downloaded from the community registry (pm.community.intersystems.com) during the build.
- No third-party JavaScript or CSS: the pages and the API console are plain HTML, CSS and JavaScript written
  for this repository.
- Everything else in this repository was written for it, apart from the files listed above.
- SCO is used through its REST APIs, its data model tables (SC_Data) and two of its task classes:
  `SC.Core.Tasks.BuildCubes`, run once by the install step to build SCO's cubes, and `SC.Tasks.MasterTask`,
  run once by a unit test; these task classes are not part of SCO's public documentation.

## How this was built

The code, tests and documentation in this repository were written by AI coding agents (Claude, Anthropic) at the request of the repository owner.

## License

MIT, see [LICENSE](LICENSE). The contest dataset keeps its own MIT licence (`data/contest/LICENSE`).
