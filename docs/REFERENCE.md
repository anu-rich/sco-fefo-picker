# FEFO Picker: reference

The details behind the [README](../README.md): every address, the API, the rules, the dataset, the install step, the tests
and the sources.

- [All addresses](#all-addresses)
- [The API](#the-api)
- [The rules](#the-rules)
- [How the expiry risk is computed](#how-the-expiry-risk-is-computed)
- [UBL despatch advices](#ubl-despatch-advices)
- [The own dataset](#the-own-dataset)
- [Automatic API documentation](#automatic-api-documentation)
- [Architecture](#architecture)
- [The as-of date](#the-as-of-date)
- [The install step by step](#the-install-step-by-step)
- [IPM details](#ipm-details)
- [The tests](#the-tests)
- [More troubleshooting](#more-troubleshooting)
- [SCO's own REST classes](#scos-own-rest-classes)
- [Project layout](#project-layout)
- [Sources in full](#sources-in-full)

## All addresses

The README lists the pages. These are the rest; CI checks that every one answers.

<!-- ci:urls -->
| What | URL |
|---|---|
| API console, a page of the application | http://localhost:52773/fefo/ui/api.html |
| Today's four answers as JSON | http://localhost:52773/fefo/api/v1/today |
| Suppliers: on time, past the promised date, lots to refuse | http://localhost:52773/fefo/api/v1/suppliers |
| Lots at expiry risk | http://localhost:52773/fefo/api/v1/expiry-risk |
| Despatch advices with a lot to refuse | http://localhost:52773/fefo/api/v1/despatch-advices?verdict=refuse |
| One despatch advice as received (UBL 2.1 XML) | http://localhost:52773/fefo/api/v1/despatch-advices/DA-20261210-f4d42743/document |
| The OpenAPI 2.0 contract | http://localhost:52773/fefo/api/v1/openapi.json |
| State of the application | http://localhost:52773/fefo/api/v1/health |
| SCO Business KPI: share of units expiring within 21 days | http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOExpiringUnitsPct |
| SCO Business KPI: units at risk | http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOUnitsAtRisk |
| SCO Business KPI: units fine today but not used in time | http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOUnitsNotUsedInTime |
| SCO issues for lots at risk | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=FEFOExpiryRisk&status=open |
| Management Portal | http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC |
<!-- /ci:urls -->

Short links for handhelds: `/fefo/pick`, `/fefo/risk`, `/fefo/goods-in`, `/fefo/api`. The pages and the API share one login.
A link can open the picker with an answer: `/fefo/ui/picker.html?product=popcorn&quantity=300`.

## The API

Base URL `http://localhost:52773/fefo/api/v1`, Basic authentication, JSON in and out except where noted. The contract is
[`FEFO.API.spec`](../src/FEFO/API/spec.cls) and `GET /openapi.json`: 23 operations. The reading endpoints accept `asOf`
(YYYY-MM-DD or `today`) for a one-off date.

| Method and path | Returns |
|---|---|
| `GET /today` | the four answers of the home page: lots to refuse, expired lots to pull, lots on their last days, the part to order; each with a title, a line of figures and the page that shows the lots |
| `GET /items/{id}/next-lot` | the lot to pick next; 404 `item_not_found` or `no_eligible_lot` (with the reasons) |
| `POST /pick-plans` | a quantity per line split across lots in FEFO order; kits exploded; shortages; 409 with `allowPartial: false` |
| `GET /expiry-risk` | summary and the lots at risk, most urgent first, with severity, suggested action and SCO issue uid; filters `productId`, `reason`; what-ifs `minShelfLifeDays`, `demandFactor`, `incoming` |
| `GET /expiry-risk/products` | the simulation per part: demand, used, shortage (in all and within 14 days) and its first day, units at risk, units on the way and their first arrival, reorder point |
| `POST /expiry-risk/issues` | brings the SCO issues for lots at risk and lots to refuse in line now (`dryRun=true` only reports) |
| `GET /issues/{uid}` | one SCO issue that this application raised, as SCO has it now |
| `POST /despatch-advices` | receives a UBL 2.x DespatchAdvice (`application/xml`) and answers its goods-in check; `dryRun=true` only checks; 400 `invalid_ubl` with element paths |
| `GET /despatch-advices`, `GET /despatch-advices/{id}` | the received despatch advices, checked for the as-of date: expected arrival, days past the ETA and past the promised date, verdict and value per lot, the SCO issue of each lot to refuse, what the plan does with each accepted lot; filters `verdict`, `supplierId` |
| `GET /despatch-advices/{id}/document`, `DELETE /despatch-advices/{id}` | the document as received (`application/xml`); remove it |
| `GET /suppliers` | per supplier and in total: deliveries on time against the promised date; shipments on the way, those past their ETA and those past the promised date; lots to refuse with units and value |
| `GET /items`, `GET /items/{id}`, `GET /items/{id}/lots` | items with stock by status, next lot, kit components and buildable kits, thresholds; lots in FEFO order with why each cannot be picked |
| `GET /inventory/expiry` | lots and units by expiry status with percentages |
| `GET /health`, `GET`/`PUT /as-of`, `GET /dataset`, `GET /python`, `GET /openapi.json` | application state, the as-of date, row counts and the dataset's source commit and checksums, Embedded Python, the contract |

Lists take `limit` (1 to 500, default 50) and `offset`, and answer with a `page` object (`limit`, `offset`, `total`,
`nextOffset`) and a `Link: <...>; rel="next"` header. Errors have one shape everywhere:
`{"error":{"status":400,"code":"invalid_parameter","message":"...","details":[...]}}`; the problems of a UBL document come in
the same shape, with element paths.

[`FEFO.API.DispatchBase`](../src/FEFO/API/DispatchBase.cls), the parent of the class that IRIS generates, checks every request
against the contract first: unknown routes (404), methods (405 with `Allow`), the `Accept` header (406), every parameter's
type, range, pattern, enum and date, parameters the contract does not know, the content type (415), and a JSON body against its
schema with a JSON pointer per problem.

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

A Bruno collection with these and the error cases is in [`bruno/`](../bruno); CI runs it against the installed application
(`cd bruno && npx @usebruno/cli@4.3.0 run --env local`).

<img src="api-console.png" alt="API documentation page: GET /items/PART003/next-lot answered 200 with lot 111f92ef and the matching curl command" width="760">

## The rules

- Days left are calendar days from the as-of date to the date of the expiration timestamp.
- A lot can be picked with available stock (quantity minus quantityReserved) and more days left than `minShelfLifeDays`, 21 by
  default: the contest's "too soon to ship within the next 3 weeks". Its last pick day is its expiration date minus 22 days.
- FEFO order is expiration timestamp, then lot id; lots without a date come last.
- Order lines are allocated from one shared pool, so two lines never get the same units. Kits are exploded through the BOM
  (effective dates and alternates respected). `allowPartial: false` turns a short plan into `409 insufficient_stock` with the
  plan that would have been possible.
- A truck arrives on its estimated delivery date (ETA), or on the as-of date once that has passed without delivery: it can
  arrive any time now. A lot with 21 days or fewer left at arrival is refused.
- Past the ETA and past the promised date are kept apart: `overdueDays` counts from the ETA, `daysPastPromised` from the date
  the supplier promised. On Dec 11, 48 trucks are past their ETA and 22 past the promised date, 20 of them both.
- The value of a lot on a truck is its quantity at the purchase price: value / quantity of its purchase order line in SCO.
- A delivery is late when it arrived more than 8 hours after the time the supplier promised, the limit SCO's own
  `SupplyShipmentCube` uses. In the contest's data every difference is a whole number of days.
- The contest data has no lot numbers, so a lot in stock is SCO's ProductInventory uid; pages show its first 8 characters. Lots
  on the way carry the supplier's lot number.

## How the expiry risk is computed

[`python/fefo_risk.py`](../python/fefo_risk.py), plain Python without an IRIS import, run by
[`FEFO.Risk.Simulation`](../src/FEFO/Risk/Simulation.cls):

1. The basket demand plan (`SC_Data.DemandPlan`, weekly, monthly and one 90-day row) is spread evenly over each period in whole
   baskets; days before the as-of date do not count.
2. Baskets are exploded into parts through the BOM.
3. The accepted lots of the despatch advices of shipments still in transit join the lots in stock from their arrival day.
4. For every site and part, each day's demand takes from the lots that can be picked that day, oldest expiry first.
5. A lot in stock is at risk if it is expired, already too close to expiry to ship, or still holds stock after its last pick
   day within the plan; a lot on the way if it still holds stock after its last pick day. Severity: 1 when it must be handled
   today (expired, 7 days or fewer left, or the last pick day within 2 days), 2 this week, 3 later. The action: write off,
   donate, markdown, or promote the baskets that use the part.

Open purchase orders that no despatch advice announces yet are not counted, so the shortage figures are an upper bound. For the
part that runs short first, the home page names the units missing within 14 days and by the end of the plan, and the units on open
orders for both: those asked for by then, and all of them.

Leaving the trucks out gives 105,721 units at risk instead of 106,808: fewer, because an incoming lot that expires earlier than
one in stock is picked first once it arrives. Twice the demand gives 96,987.

## UBL despatch advices

Universal Business Language Version 2.1, OASIS Standard, 04 November 2013
([UBL-2.1](https://docs.oasis-open.org/ubl/os-UBL-2.1/UBL-2.1.html)): section 3.1.16 Despatch Advice, "a document used to
describe the despatch or delivery of goods and services", schema `xsd/maindoc/UBL-DespatchAdvice-2.1.xsd`; section 2.7.1 allows
one order line to be delivered as several despatch lines, which is how a line delivered in two lots is sent.

What is read, by the schema's element names (`cac` = CommonAggregateComponents-2, `cbc` = CommonBasicComponents-2):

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

- [`FEFO.Inbound.UBL`](../src/FEFO/Inbound/UBL.cls) reads the document with `%XML.TextReader`, matching elements by namespace and
  local name (any prefixes work). It refuses a document that is not a UBL 2.x DespatchAdvice or lacks what the check needs, with
  one problem per element path, for example
  `/DespatchAdvice/cac:DespatchLine[2]/cac:Item/cac:ItemInstance/cac:LotIdentification/cbc:ExpiryDate`. Documents with a DOCTYPE
  are refused, so no external entity is ever resolved.
- [`FEFO.Inbound.GoodsIn`](../src/FEFO/Inbound/GoodsIn.cls) stores the documents as received and checks them for the as-of date.
  Each document is matched with SCO's supply shipment and its lines (supplier, product, quantity), and the as-of date is
  compared with the ETA and the promised date, the arrival with the requested date.
- [`FEFO.Inbound.Issues`](../src/FEFO/Inbound/Issues.cls) keeps one open SCO issue per lot to refuse (Data API, `triggerObjectId`
  FEFODespatchAdvice, impacted object the supply shipment; severity 1 when the truck arrives within two days or is past its ETA, 2
  within a week, 3 later), and closes it when the lot is no longer refused.
- [`FEFO.Inbound.Suppliers`](../src/FEFO/Inbound/Suppliers.cls) adds the lots up per supplier, next to the deliveries on time.

Not covered: other UBL documents (a ReceiptAdvice back to the supplier, Order, Invoice), UBL extensions and signatures, and
transport over AS2 or Peppol. Documents arrive over the REST API or, for the dataset, from the image at install. The application
checks what goods in needs; full validation against the OASIS schemas runs in the tests.

## The own dataset

`data/own/despatch-advices/`: 110 OASIS UBL 2.1 DespatchAdvice documents, one per supply shipment that is still in transit on
the snapshot date (status Shipped, no delivery date), with 244 lots and 48,855 units. Supplier, shipment, purchase orders and
lines, products, quantities, carrier, and the despatch, estimated, requested and committed dates come from the contest dataset.
The lots are generated: lot numbers, manufacture dates and expiry dates, one despatch line per lot.

How it was made ([`data/own/generate_despatch_advices.py`](../data/own/generate_despatch_advices.py), standard library only,
deterministic: every choice comes from a SHA-256 of the shipment id, the line and a purpose, so it writes the same bytes every
time):

- an order line of 120 units or more is split into two lots in 2 of 5 cases (40 to 70 percent in the first);
- a lot is made 1 to 7 days before the despatch date and expires after the product's shelf life (assumed per product in the
  generator, for example 56 days for Butter Sugar Cookies and 180 for Dark Chocolate Santas, plus or minus 10 percent);
- some lots get other dates on purpose, counted from the estimated arrival: "short" lots expire 6 to 20 days after it, too soon
  to ship; "tight" lots 23 to 32 days after it, just long enough. Goods with a shelf life of 120 days or less get one of the two
  in about 1 lot in 5, the others in about 1 in 25. The result: 213 fresh, 16 short and 15 tight lots.

The install receives every document through the same code as `POST /despatch-advices`. On Dec 11, 17 lots are refused: the 16
short ones and one tight lot whose truck is a week past its ETA. To write the documents again: `python3 tests/py/contest_data.py`
(downloads the contest dataset), then `python3 data/own/generate_despatch_advices.py`.

## Automatic API documentation

`FEFO.API.DispatchBase` serves spec-first IRIS REST APIs: an API whose OpenAPI 2.0 document names it in
`info.x-ISC_DispatchParent` gets, with no code of its own, `GET <base>/docs` (a console built in the browser from the API's own
document, the one IRIS generates the API from), `GET <base>/openapi.json` (unless the document defines that path itself, as FEFO
Picker's does) and the contract checks. The unit tests show it on a second API:
[`tests/FEFO/Test/DocsDemo/`](../tests/FEFO/Test/DocsDemo) holds a one-operation document with no `/openapi.json` path and an
implementation with no documentation code; the test gives that API a web application of its own and checks through the Web Gateway
that `/docs`, `/openapi.json` and the contract checks (400, 404, 405) answer for it.

Not covered: hand-written `%CSP.REST` classes (without an OpenAPI document). The console's assets and example values (PART003 for
a parameter named `id`, the demo login in its curl commands) come from this module.

## Architecture

```
 handheld / browser / WMS / EDI gateway / curl          GitHub Actions (tests)
              |                                                  |
              v                                                  v
 webgateway  (Apache + InterSystems Web Gateway, port 52773)
              |
              v
 sco  (SCO Community Edition 2026.1-1.7.3, namespace SC)
   /fefo/ui/ ............ pages (web/): today, goods in, picker, expiry at risk, API console
   /fefo/api/v1/ ........ FEFO.API.disp  <- generated from FEFO.API.spec (OpenAPI 2.0)
        |                   extends FEFO.API.DispatchBase: contract checks (FEFO.API.Contract)
        v
      FEFO.API.impl ...... one method per operationId
        |-- FEFO.Core.Today ............................ what to do today, in four answers
        |-- FEFO.Core.Inventory / Items / Allocator .... lots, FEFO order, pick plans (ObjectScript)
        |-- FEFO.Inbound.UBL / GoodsIn / Suppliers ..... UBL despatch advices, goods-in check, suppliers (ObjectScript)
        |-- FEFO.Risk.Simulation ....................... demand simulation (Embedded Python, python/fefo_risk.py)
        '-- FEFO.Risk.Issues, FEFO.Inbound.Issues ...... SCO issues through /api/SC/scdata/v1/issues
   SC_Data.ProductInventory, DemandPlan, BOM, InventoryThreshold, Product, Supplier,
           PurchaseOrder, PurchaseOrderLine, SupplyShipment, SupplyShipmentLine .... (SCO data model)
   FEFO_Data.DespatchAdvice, DespatchLot .. the received documents and their lots
   FEFOLotExpiry ........ IRIS BI cube, expiry status as of the as-of date
   FEFOLotRisk .......... IRIS BI cube on FEFO.Data.LotRisk, the simulation result per lot
   FEFOExpiringUnitsPct, FEFOExpiredUnits, FEFOLotsTooSoonToShip ... SCO Business KPIs on FEFOLotExpiry
   FEFOUnitsAtRisk, FEFOUnitsNotUsedInTime ......................... SCO Business KPIs on FEFOLotRisk
   FEFOSupplierLatePromisedPct ..................................... SCO Business KPI on SCO's SupplyShipmentCube
   FEFO/Expiry at risk .. IRIS BI dashboard (src/dfi/)
```

- `FEFO.Setup`: install step (called by IPM), container start hook, unit test runner, checks.
- `FEFO.Data.Contest` downloads the contest dataset at install (pinned commit, SHA-256 checked); `FEFO.Data.Loader` loads it.
- `FEFO.AsOf`: the as-of date, day arithmetic, cube refresh. `FEFO.KPI.Deploy` validates and deploys `kpi/*.json` through
  `/api/SC/scbi/v1/kpi/definitions`.
- `docker/Installer.cls`: the image build step; `docker/after-start.sh`: the start hook.
- SCO issues: 98 for lots in stock (uid `FEFO-<lot>-<n>`) and 17 for lots on the way (uid
  `FEFO-IN-<despatch advice>-L<line>-<n>`); the description is the suggested action. The sync runs at every start, after every
  change of the as-of date, after a despatch advice is received or removed, and every night. It brings both cubes in line too, so
  the KPI values and the dashboard agree with the issues at once. SCO's own per-minute task synchronizes SCO's cubes only: after
  another change of the stock, the pages show it at once, the KPIs and the dashboard with the next sync
  (`POST /fefo/api/v1/expiry-risk/issues` runs it).

<img src="dashboard.png" alt="IRIS BI dashboard FEFO/Expiry at risk: units by expiry status, product and days left; units at risk by reason and product" width="860">

## The as-of date

The contest data is a snapshot taken on Friday, 2026-12-11, so every "today" uses one as-of date, 2026-12-11 by default. Set
`AS_OF_DATE=2026-12-18` (or `today`) in the environment or a `.env` file before starting, or `PUT /fefo/api/v1/as-of` with
`{"value":"2026-12-18"}` while it runs: the cube is rebuilt, the KPIs follow, and the SCO issues are brought in line for the new
date; trucks whose estimated arrival has passed by then are treated as arriving on that date. With `today` the cube is refreshed
every night at 00:05. SCO's own built-in cubes, such as `ProductInventoryCube`, use the clock and are not affected.

## The install step by step

`docker compose up -d --build --wait` un-expires the Community Edition's default passwords, installs IPM, and loads this module
with `zpm "load"`. That compiles the code, generates the REST API from its OpenAPI document, downloads the contest dataset from
the pinned commit and checks each file's SHA-256, loads it, receives the despatch advices of `data/own/` and loads the IRIS BI
dashboard. The cubes are built once that install is committed. If the dataset cannot be downloaded, the build stops and says
which file, from where and why. Each container start applies the as-of date, deploys the Business KPIs through SCO's Analytics
API and brings the SCO issues in line.

Python 3 is needed only to run the API tests. The SCO image is published for linux/amd64 and linux/arm64; CI tests amd64. To keep
changes between runs, use `docker compose stop` and `docker compose start`.

## IPM details

`module.xml` makes the application an IPM module: the classes in `src/`, the unit tests in `tests/`, and an install step
(`FEFO.Setup.Activate`) that copies `web/`, `python/`, `kpi/`, `data/own/` and the dataset manifest, creates the web application,
downloads and loads the contest dataset, receives the despatch advices and loads the dashboard. The module holds no copy of the
contest dataset.

`FEFO.Setup.AfterStart` does the work of the container start hook. It calls SCO's REST API, at `http://webgateway` as
`superuser`/`SYS` unless `SCO_REST_BASE`, `SCO_API_USER` and `SCO_API_PASSWORD` say otherwise, so the predefined passwords must
not be expired. The install step downloads the contest dataset from GitHub.

The `ipm-registry` workflow installs the published package from the community registry into a fresh SCO container and then runs the
README's checks; it is started by hand after a release. `ipm-package` does the same with the package built from the commit, on
every push to `main`.

To install from a folder instead, load the IPM installer in `%SYS`, then enable IPM and load the module in `SC`:

```
%SYS> do $system.OBJ.Load("/path/to/ipm-installer.xml", "c")
SC>   zpm "enable -community"
SC>   zpm "load /path/to/sco-fefo-picker"
```

If SC_Data already holds that instance's own products or inventory, the install step leaves the demo data out (no contest dataset,
no despatch advices of `data/own/`), and the API, the pages, the issues and the KPIs work on the instance's own data; CI tests only
the path with an empty instance.

Observed in this repository's CI builds on SCO Community Edition 2026.1-1.7.3: with IPM installed the default way, straight into
`SC`, every `zpm "load"` ended in `ERROR #5770`, after `SQLCODE -30` errors (an IPM table not found) from IPM's own embedded SQL;
with the same IPM version installed in `%SYS` and enabled in `SC`, the module loads. If IPM cannot be downloaded or `zpm "load"`
fails, the build compiles the sources directly so that the application still works, prints a warning that the module is NOT
registered with IPM, and the IPM unit test (`FEFO.Test.IPMTest`) fails.

## The tests

- The ObjectScript `%UnitTest` classes in `tests/FEFO/Test/` run inside the container: the as-of rules, the dataset and its
  checksums, the cube against SQL and after a change of the stock, the next lot and pick plans, the contract checks and the generated API, the documentation and
  checks of a second API built on the same base class, the UBL reader, the goods-in check and the suppliers, today's answers, the
  simulation, the SCO issues, IPM, and one run of SCO's per-minute task chain (`SC.Tasks.MasterTask`) that must finish without an
  error.
- The Python tests in `tests/py/` call the API, SCO's Data and Analytics APIs and the IRIS BI REST API through the Web Gateway and
  compare the answers with two oracles, which compute them from the contest CSV files and the despatch advices: every part's next
  lot on 4 dates under 3 shelf-life rules, 28 pick plans, the simulation on 5 what-ifs, every lot and despatch advice, every
  supplier for 3 combinations of date and rule, and today's answers on 4 dates. 25 answers (19 of the 23 operations) and 8 error
  answers are also checked against the schemas of the contract.
- `test_z_at_once.py` changes things and puts them back: a new as-of date, a despatch advice removed and received again, a lot
  that leaves the stock and whose issue is closed. It reads five KPIs and two pivots of the dashboard before each change and right
  after it, because IRIS BI answers a question it has answered before from its result cache.
- Some need no server: the oracles, the simulation model (against the oracle on 66 what-ifs), the dataset mapping, the despatch
  advice generator (the documents are exactly what it writes, and every unit of every shipment line in transit is in one), and the
  figures and links of the README.
- The UBL schema test validates every document against the OASIS UBL 2.1 schemas. It needs lxml
  (`python3 -m pip install lxml`) and downloads the schemas; without them it is skipped. CI installs lxml and does not allow the
  skip.

The tests download the contest dataset into `data/contest/` the first time (same pinned commit and checksums). `BASE_URL`,
`IRIS_USER` and `IRIS_PASSWORD` point them elsewhere.

## More troubleshooting

| Symptom | What to do |
|---|---|
| The build stops with `Image build step failed` | The lines above it name the failing step. |
| The build log shows `WARNING: ... NOT registered with IPM` | IPM could not be downloaded or `zpm "load"` failed, so the sources were compiled directly: the application works, but `zpm "list"` does not show the module. Check access to pm.community.intersystems.com and rebuild. |
| 401 Unauthorized | Use `superuser` / `SYS`. If you changed the password in the portal, use the new one; the start hook reads `SCO_API_USER` and `SCO_API_PASSWORD`. |
| No SCO issues | `GET /fefo/api/v1/health` shows the last issue syncs; `POST /fefo/api/v1/expiry-risk/issues` runs them again. |
| `POST /despatch-advices` answers 415 | Send the document with `Content-Type: application/xml` (or `text/xml`). |
| The BI portal answers 403 | Analytics is off on `/csp/sc`; the install step turns it on. Rebuild: `docker compose up -d --build --wait`. |
| Windows: `/bin/sh^M` or similar errors | The files were checked out with CRLF line endings. `.gitattributes` prevents this for new clones; otherwise run `git config --global core.autocrlf false` and clone again. |
| Start from scratch | `docker compose down`, then `docker compose up -d --build --wait`. |

## SCO's own REST classes

Your editor does not show `scbiAPI.disp` or `SC.Core.Analytics.SAM.samAPI.disp`? SCO's REST applications (`/api/SC/scdata/v1`,
`/api/SC/scbi/v1`, `/api/SC/scsam/v1` and the others in the Management Portal's web application list) belong to Supply Chain
Orchestrator, not to this module, so their dispatch classes are not in this repository. IRIS generated them from the API
specifications (`scbiAPI.spec`, `SC.Core.Analytics.SAM.samAPI.spec`), and its class list leaves generated classes out by default.
`write ##class(%Dictionary.CompiledClass).%ExistsId("scbiAPI.disp")` in the `SC` namespace prints 1 on a plain SCO container.

This module only calls those APIs over HTTP: the KPIs through `scbi`, the issues through `scdata` (and `scbi` to close them); it
does not use `scsam`. To check the KPIs after the install:
`curl -u superuser:SYS http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOExpiringUnitsPct`.

## Project layout

```
docker-compose.yml     the two services, settings and healthchecks
Dockerfile             SCO image + this application, installed at build time
docker/                build step, start hook, Web Gateway image and configuration
module.xml             IPM module
src/FEFO/API/          the OpenAPI document (spec), contract checks, implementation, web application
src/FEFO/Core/         today's answers, lots, items and FEFO allocation (ObjectScript)
src/FEFO/Inbound/      UBL despatch advices: reader, goods-in check, suppliers, SCO issues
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
docs/                  this file, the logo, and the pictures taken by CI (.github/workflows/screenshots.yml)
tests/FEFO/Test/       ObjectScript unit tests; DocsDemo/ is a second API built on FEFO.API.DispatchBase
tests/py/              Python tests, the oracles, the HTTP and contract helpers
.github/               CI: follows the README on a clean runner; the IPM package; pictures; the demo video
```

## Sources in full

- The contest dataset is not in this repository: the install step downloads it from
  [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup) (the repository the
  contest's Open Exchange listing links), commit `90f15b9`, folder `dataset/`, and checks each file against the SHA-256 sums in
  `data/contest/manifest.json`; MIT licence (Copyright (c) 2026 InterSystems Corporation), reproduced in `data/contest/LICENSE`.
  The application reads only SCO's SC_Data tables loaded from it and the despatch advices; its only outgoing calls are these
  downloads at install.
- `data/own/despatch-advices/`: generated for this repository by `data/own/generate_despatch_advices.py` from the contest dataset
  (shipments, orders, products, quantities and dates; MIT, see above); the lots are synthetic. The documents follow the OASIS UBL
  2.1 schemas (Universal Business Language Version 2.1, OASIS Standard, 04 November 2013); no file of the OASIS distribution is in
  this repository: the schema test downloads the runtime schemas from docs.oasis-open.org and checks their SHA-256 sums.
- `docker/webgateway/CSP.conf` and `CSP.ini`: copied unchanged (byte for byte) from folder `webgateway/` of
  [intersystems-community/sco-community-setup-example](https://github.com/intersystems-community/sco-community-setup-example),
  commit `6e01194`, MIT licence, Copyright (c) 2026 InterSystems Developer Community; the licence text is in
  `docker/webgateway/LICENSE`. They make the Web Gateway pass every path to IRIS on `sco:1972`; the build of the Web Gateway image
  removes their CR line endings. The compose layout follows the same example.
- The dataset loader, `python/fefo_dataset.py` and `src/FEFO/Data/Loader.cls`: adapted from
  [intersystems-community/sco-workbench](https://github.com/intersystems-community/sco-workbench), commit `552b3cc`, files
  `backend/src/util/sc-data-mapping.ts` and `backend/src/iris/sc-data-load-ops.ts`, MIT licence, Copyright (c) 2026 InterSystems
  Corporation; the licence text is in `python/LICENSE-sco-workbench`. Adapted: the name normalization, the singular rule, finding a
  file's table by its name, the key headers, the writable-column rule, matching headers to columns, the foreign-key load order, the
  INFORMATION_SCHEMA queries and the `LOAD DATA` staging and statement; the header comment of each file lists them. Written for this
  application: the alias table for the contest's headers and the conversions it needs.
- Images: `containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3` and
  `containers.intersystems.com/intersystems/webgateway:2026.1`, used as published.
- IPM 0.10.10 is downloaded from the community registry (pm.community.intersystems.com) during the build.
- No third-party JavaScript, CSS or fonts: the pages, the API console and the logo are plain HTML, CSS, JavaScript and SVG made for
  this repository. The pictures in `docs/` show the pages in the Inter font of the CI runner (SIL Open Font License).
- Everything else in this repository was written for it, apart from the files listed above.
- SCO is used through its REST APIs, its data model tables (SC_Data), its cube `SupplyShipmentCube` and two of its task classes:
  `SC.Core.Tasks.BuildCubes`, run once by the install step to build SCO's cubes, and `SC.Tasks.MasterTask`, run once by a unit test;
  these task classes are not part of SCO's public documentation.
