# Architecture

- [The parts](#the-parts)
- [What is technically interesting](#what-is-technically-interesting)
- [The contest's tasks and the SCO features behind them](#the-contests-tasks-and-the-sco-features-behind-them)
- [Where to look](#where-to-look)
- [Project layout](#project-layout)

## The parts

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

## What is technically interesting

- **Delivery notes on a standard.** Suppliers' UBL 2.1 despatch advices are read in IRIS, matched with SCO's shipments and
  purchase orders, and judged lot by lot for the day the truck can arrive. A bad document is refused with the element path of
  every problem. CI validates all 110 against the OASIS schemas.
- **A simulation in Embedded Python.** Gift baskets are split into parts through the BOM, and each day's demand takes from the
  oldest lot that can still ship, from the stock and from the trucks once they arrive. A lot that expires earlier than one in
  stock goes first, even if it comes later.
- **An executable contract.** The API is written as an OpenAPI document, and IRIS generates the dispatch class from it. Its
  parent class checks every request against that document: a mistyped `minShelfLife=7` is an error, not a silent 21.
- **Documentation by itself.** The same parent class gives every API built on it a `/docs` page, always in step with the code.
- **SCO from end to end.** One issue per lot through SCO's issue API, opened, updated and closed by a sync that changes nothing
  when run twice; six Business KPIs, on two cubes made for them and on SCO's shipment cube; CI runs SCO's per-minute task with
  all of it installed and fails on any error.

## The contest's tasks and the SCO features behind them

| Problem, and the contest's task | What Sam gets here, live in the demo | SCO features |
|---|---|---|
| Late suppliers. Task 1, Supplier Performance KPI | [the share of late deliveries by supplier](https://fefo-picker.developer.iris-cloud.app/api/SC/scbi/v1/kpi/values/FEFOSupplierLatePromisedPct?expandDimension=supplier), an SCO KPI; [whom to call](https://fefo-picker.developer.iris-cloud.app/fefo/ui/goods-in.html): the trucks past the promised date, the lots to refuse, the message to send | SCO's shipment cube, Business KPI, supply shipments, purchase orders |
| Expiring stock. Task 2, Next-Expiring Lot API | [the next lot of Caramel Popcorn](https://fefo-picker.developer.iris-cloud.app/fefo/api/v1/items/PART013/next-lot) from the API, or [on the handheld page](https://fefo-picker.developer.iris-cloud.app/fefo/ui/picker.html?product=popcorn&quantity=300); [the lots that will not be used in time](https://fefo-picker.developer.iris-cloud.app/fefo/ui/risk.html) | inventory data, IRIS REST, Issue Management, Business KPIs on two new cubes |
| Damp air. Task 3, Humidity Alerts | not here: [Humidity Guard](https://github.com/anu-rich/sco-humidity-guard) is built for it | |
| One screen. Task 4, Warehouse Dashboard | [today's four answers](https://fefo-picker.developer.iris-cloud.app/), and [the stock in IRIS BI](https://fefo-picker.developer.iris-cloud.app/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=FEFO/Expiry%20at%20risk.dashboard) (a picture in the demo) | cubes, Business KPIs, dashboard |

## Where to look

| What | Where |
|---|---|
| The most logic | [`FEFO.Inbound.UBL`](../src/FEFO/Inbound/UBL.cls) and [`GoodsIn`](../src/FEFO/Inbound/GoodsIn.cls): standard delivery notes checked against SCO's shipments; [`python/fefo_risk.py`](../python/fefo_risk.py): the day-by-day simulation in Embedded Python |
| The install, checked | [Install](../README.md#install): three commands; [CI](https://github.com/anu-rich/sco-fefo-picker/actions/workflows/ci.yml) runs exactly these on a clean machine with every push to `main` |
| For other developers | [the contract](../src/FEFO/API/spec.cls), one error shape, a [Bruno collection](../bruno), `zpm "install sco-fefo-picker"`; [`DispatchBase`](../src/FEFO/API/DispatchBase.cls) gives any spec-first API its documentation page |
| The figures, checked | they are recomputed from the raw files by separate programs in [`tests/py`](../tests/py) |
| The pages | the [demo](https://fefo-picker.developer.iris-cloud.app/), also on a phone: the picker page is made for a handheld, and the [screenshot run](../.github/scripts/screenshots.py) checks that every page fits 390 px |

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
powerbi/               the Power BI report: the .pbix, and the same report as text (PBIP)
docs/                  the documents, the logo, and the pictures taken by CI (.github/workflows/screenshots.yml)
tests/FEFO/Test/       ObjectScript unit tests; DocsDemo/ is a second API built on FEFO.API.DispatchBase
tests/py/              Python tests, the oracles, the HTTP and contract helpers
.github/               CI: follows the README on a clean runner; the IPM package; the Power BI report; pictures; the video
```
