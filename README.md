# FEFO Picker

First-expired-first-out picking for InterSystems Supply Chain Orchestrator (SCO): a next-expiring lot API a
warehouse system can adopt, FEFO pick plans, and a demand-aware view of the stock that will expire before it
is used, raised as SCO issues.

## TL;DR

- Ask for an item and get the in-stock lot to pick next, never one that is expired or expires within the 21-day shipping window: Butter Sugar Cookies, 300 units, take 300 from lot 111f92ef (expires Jan 11, 31 days left).
- `POST /pick-plans` splits any quantity across lots in FEFO order, explodes gift baskets into their parts through the BOM, and says clearly what is short.
- An Embedded Python simulation runs the basket demand plan day by day and finds the lots that will not be used before they expire; each one becomes an SCO issue with a suggested action.
- Spec-first IRIS REST API (OpenAPI 2.0): routes are generated from the contract, and every request is checked against it; SCO Business KPIs on an as-of lot expiry cube and on the simulation; an IRIS BI dashboard; a handheld picker page and Sam's "expiry at risk" page.
- `docker compose up -d --build --wait`, then open http://localhost:52773/fefo/ui/ (user `superuser`, password `SYS`); CI installs it on a clean machine and checks every number against an oracle computed from the raw CSV files.

## Contents

- [Install](#install)
- [Open](#open)
- [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes)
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

## Install

Requirements: Docker with Docker Compose v2.1.1 or later (`up --wait` first appeared in Compose v2.1.1) and
internet access for the first build (the images come from the InterSystems Container Registry without a
login, and the build downloads the InterSystems Package Manager); Python 3 only to run the API tests. Tested
on GitHub's hosted ubuntu-24.04 runner with Docker 28.0.4, Compose v2.38.2 and Python 3.12. The SCO image is
published for linux/amd64 and linux/arm64 (1.6 GB to download, 3.9 GB unpacked). Docker Desktop on Windows
and macOS was not tested.

<!-- ci:install -->
```bash
git clone https://github.com/anu-rich/sco-fefo-picker.git
cd sco-fefo-picker
docker compose up -d --build --wait
```
<!-- /ci:install -->

The last command returns when everything is ready. On the GitHub runner it took about 2 minutes 15 seconds:
about 50 seconds to download the SCO image, about 70 seconds to build and about 10 seconds to start. A
slower connection takes longer for the first pull of the 3.9 GB image (1.6 GB to download); later starts
take seconds. On the way, the image build un-expires the Community Edition's default
passwords, installs IPM, loads this module with `zpm "load"` (which compiles the code, generates the REST API
from its OpenAPI document and loads the contest dataset and the IRIS BI dashboard), then builds the cubes once
that install is committed (`zpm` runs it inside a transaction, and SCO's per-minute task can keep a cube
locked over uncommitted rows). Each container start applies the as-of date, deploys the Business KPIs through
SCO's Analytics API and raises the SCO issues for lots at expiry risk.

To stop: `docker compose down` (the next start is fresh again). To keep changes between runs, use
`docker compose stop` and `docker compose start`.

## Open

<!-- ci:urls -->
| What | URL |
|---|---|
| Home: the expiring inventory tiles | http://localhost:52773/fefo/ui/ |
| Picker (handheld page) | http://localhost:52773/fefo/ui/picker.html |
| Expiry at risk (Sam's page) | http://localhost:52773/fefo/ui/risk.html |
| API console, built from the contract | http://localhost:52773/fefo/ui/api.html |
| Next lot for Butter Sugar Cookies | http://localhost:52773/fefo/api/v1/items/PART003/next-lot |
| Lots at expiry risk | http://localhost:52773/fefo/api/v1/expiry-risk |
| The OpenAPI 2.0 contract | http://localhost:52773/fefo/api/v1/openapi.json |
| SCO Business KPI: share of units expiring within 21 days | http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOExpiringUnitsPct |
| SCO Business KPI: units fine today but not used in time | http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOUnitsNotUsedInTime |
| SCO issues raised for lots at risk | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=FEFOExpiryRisk&status=open |
| IRIS BI dashboard | http://localhost:52773/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=FEFO/Expiry%20at%20risk.dashboard |
| Management Portal | http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC |
<!-- /ci:urls -->

Log in as `superuser` with password `SYS`, the Community Edition's default. The pages and the API share one
login; the browser asks for it once. Short links for handhelds: `/fefo/pick`, `/fefo/risk`, `/fefo/api`.

<img src="docs/home.png" alt="Home page: 52.59 % of units expire within 21 days, 4.15 % expired, 86.10 % will not be used before expiry" width="760">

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
3. **8:05, Sam's page.** http://localhost:52773/fefo/risk: of 122,783 units in stock, **105,721 (86.1 %) will
   not be used before they expire**: 5,091 are already expired (write off), 64,569 are too close to expiry to
   ship (markdown, outlet or donation), and **36,061 sit in 35 lots that are fine today** but that the demand
   plan, exploded through the BOM, will not reach before they leave the shipping window. Example: lot 111f92ef
   still holds 1,240 units on Dec 20, its last pick day: "Promote PROD001, PROD007, PROD008 or sell elsewhere."
   The per-part table shows where demand outruns pickable stock and from which day.
4. **What if.** Switch "Shelf life needed to ship" to 14 days (a store that sells faster) and simulate: 99,935
   units at risk; at 7 days, 94,020. Double the demand: 95,832. The answer comes back in under a second.
5. **In SCO.** Every lot at risk is an open SCO issue (97 of them, uid `FEFO-<lot>-<n>`, severity 1 act today,
   2 this week, 3 plan ahead) whose description is the suggested action; the issue sync (at every start, after
   every change of the as-of date and every night) updates them and closes the ones whose lot is no longer at
   risk. The SCO Business KPI `FEFOExpiringUnitsPct` reads 53 (SCO rounds percentage KPIs up; the
   home page shows the exact 52.59 %); `FEFOUnitsNotUsedInTime` reads 36,061 and `FEFOUnitsAtRisk` 105,721,
   both broken down by product; the IRIS BI dashboard "FEFO/Expiry at risk" shows the units by status,
   product and days left, and the units at risk by reason and product.

| The handheld picker | A basket order | Sam's "expiry at risk" page |
|:---:|:---:|:---:|
| <img src="docs/picker.png" alt="Picker page: take 300 from lot 111f92ef, expires Jan 11, 31 days left" width="200"> | <img src="docs/picker-kit.png" alt="Picker page for 50 Classic Holiday Cookie Baskets: one pick per part" width="200"> | <img src="docs/risk.png" alt="Expiry at risk page: units at risk by reason, what-if controls, lots by urgency with suggested action and SCO issue" width="440"> |

<img src="docs/dashboard.png" alt="IRIS BI dashboard FEFO/Expiry at risk: units by expiry status, product and days left; units at risk by reason and product" width="860">

(Screenshots taken by CI with headless Chromium on the installed application: `.github/workflows/screenshots.yml`.)

For the warehouse system team: open the API console (http://localhost:52773/fefo/api), or

```bash
curl -u superuser:SYS http://localhost:52773/fefo/api/v1/items/PART003/next-lot
curl -u superuser:SYS -H 'Content-Type: application/json' \
  -d '{"lines":[{"productId":"PROD001","quantity":50},{"productId":"PART003","quantity":300}]}' \
  http://localhost:52773/fefo/api/v1/pick-plans
curl -u superuser:SYS 'http://localhost:52773/fefo/api/v1/expiry-risk?minShelfLifeDays=14&limit=10'
```

A Bruno collection with these and the error cases is in [`bruno/`](bruno/); CI runs it against the installed
application (`cd bruno && npx @usebruno/cli@4.3.0 run --env local`).

## What is technically interesting

- **An executable contract.** The API is written first as an OpenAPI 2.0 document (`FEFO.API.spec`); IRIS
  generates the dispatch class from it, and `info.x-ISC_DispatchParent` makes that generated class extend
  `FEFO.API.DispatchBase`, which checks every request against the same document before the implementation
  runs: unknown routes (404), methods (405 with `Allow`), `Accept` (406), every parameter's type, range,
  pattern, enum and date, unknown query parameters (so `minShelfLife=7` cannot silently fall back to 21), and
  the JSON body against its schema with a JSON pointer per problem. The API console page and the Python tests
  read the same document: the tests check 16 answers (13 of the 15 operations, a 404 and a 409 among them)
  and 8 error answers against the schemas it declares.
- **One error shape everywhere**: the contract checks answer before the generated class would, and the
  implementation overrides `%ReportRESTError` for what is left:
  `{"error":{"status":400,"code":"invalid_parameter","message":"...","details":[...]}}`.
- **FEFO allocation that holds up in a warehouse**: lines are allocated from one shared pool, so two lines
  never get the same units; kits are exploded through the BOM (effective dates and alternates respected) and
  report how many complete kits the picks make; `quantityReserved` is not available; shortages are reported
  per line and component, and `allowPartial: false` turns a short plan into `409 insufficient_stock` with the
  plan that would have been possible.
- **Demand-aware expiry risk in Embedded Python.** A day-by-day FEFO simulation of the basket demand plan,
  with the shipping rule applied on every day ("last pick day" = expiration date minus 22 days), what-if
  parameters for the rule and the demand, and a severity and suggested action for each lot.
- **SCO all the way.** Data from SC_Data only; one SCO issue per lot at risk through SCO's Issue API, kept
  in line by an idempotent sync (open, update, close, each close read back); Business KPIs on an IRIS BI
  cube that follows the as-of date (SCO's own inventory cube uses the wall clock), and the simulation itself
  as Business KPIs (`FEFOUnitsAtRisk`, `FEFOUnitsNotUsedInTime`, by product and reason) through a second
  cube refreshed with each sync; an IRIS BI dashboard shipped as DFI; CI runs SCO's per-minute task chain
  (`SC.Tasks.MasterTask`) with all of it installed and fails on any error.
- **Numbers that do not drift and are checked.** Everything uses one as-of date. An independent oracle
  (`tests/py/fefo_oracle.py`) recomputes next lots, pick plans and the whole simulation from the raw CSV files;
  CI compares the API with it (every part's next lot on 4 dates under 3 shelf-life rules, 28 pick plans, the
  simulation on 5 what-ifs, every lot) and the simulation model alone on 48 what-ifs.

## Bonus table

The technology bonuses this entry claims, with the names and points of the contest's
[technology bonus post](https://community.intersystems.com/post/technology-bonuses-intersystems-programming-contest-holiday-rush-supply-chain).

| Bonus | Points | Where to see it |
|---|---:|---|
| Docker Container Usage | 2 | `docker-compose.yml`, `Dockerfile`, `docker/`; the commands are in [Install](#install), and [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes) walks through a warehouse task |
| Embedded Python | 3 | `python/fefo_risk.py` run by `FEFO.Risk.Simulation` (the expiry risk simulation); also `python/fefo_dataset.py` run by `FEFO.Data.Loader` (the dataset mapping, adapted from sco-workbench, see [Data sources and licences](#data-sources-and-licences)) |

Total: 5 points.

## Architecture

```
 handheld / browser / WMS / curl                    GitHub Actions (tests)
              |                                              |
              v                                              v
 webgateway  (Apache + InterSystems Web Gateway, port 52773)
              |
              v
 sco  (SCO Community Edition 2026.1-1.7.3, namespace SC)
   /fefo/ui/ ............ pages (web/): home, picker, expiry at risk, API console
   /fefo/api/v1/ ........ FEFO.API.disp  <- generated from FEFO.API.spec (OpenAPI 2.0)
        |                   extends FEFO.API.DispatchBase: contract checks (FEFO.API.Contract)
        v
      FEFO.API.impl ...... one method per operationId
        |-- FEFO.Core.Inventory / Items / Allocator .... lots, FEFO order, pick plans (ObjectScript)
        |-- FEFO.Risk.Simulation ....................... demand simulation (Embedded Python, python/fefo_risk.py)
        '-- FEFO.Risk.Issues ........................... SCO issues through /api/SC/scdata/v1/issues
   SC_Data.ProductInventory, DemandPlan, BOM, InventoryThreshold, Product   (SCO data model)
   FEFOLotExpiry ........ IRIS BI cube, expiry status as of the as-of date
   FEFOLotRisk .......... IRIS BI cube on FEFO.Data.LotRisk, the simulation result per lot
   FEFOExpiringUnitsPct, FEFOExpiredUnits, FEFOLotsTooSoonToShip ... SCO Business KPIs on FEFOLotExpiry
   FEFOUnitsAtRisk, FEFOUnitsNotUsedInTime ......................... SCO Business KPIs on FEFOLotRisk
   FEFO/Expiry at risk .. IRIS BI dashboard (src/dfi/)
```

- `FEFO.Setup`: install step (called by IPM), container start hook, unit test runner, checks.
- `FEFO.AsOf`: the as-of date, day arithmetic, cube refresh. `FEFO.KPI.Deploy`: validates and deploys
  `kpi/*.json` through `/api/SC/scbi/v1/kpi/definitions`.
- `docker/Installer.cls`: the image build step; `docker/after-start.sh`: the start hook.

## The API

Base URL `http://localhost:52773/fefo/api/v1`, Basic authentication, JSON in and out. The contract is
`GET /openapi.json`; every endpoint accepts `asOf` (YYYY-MM-DD or `today`) for a one-off date.

| Method and path | Returns |
|---|---|
| `GET /items/{id}/next-lot` | the lot to pick next; 404 `item_not_found` or `no_eligible_lot` (with the reasons) |
| `POST /pick-plans` | a quantity per line split across lots in FEFO order; kits exploded; shortages; 409 with `allowPartial: false` |
| `GET /expiry-risk` | summary and the lots at risk, most urgent first, with severity, suggested action and SCO issue uid; filters `productId`, `reason`; what-ifs `minShelfLifeDays`, `demandFactor` |
| `GET /expiry-risk/products` | the simulation per part: demand, used, shortage and its first day, units at risk, reorder point |
| `POST /expiry-risk/issues` | brings the SCO issues in line now (`dryRun=true` only reports) |
| `GET /items`, `GET /items/{id}`, `GET /items/{id}/lots` | items with stock by status, next lot, kit components and buildable kits, thresholds; lots in FEFO order with why each cannot be picked |
| `GET /inventory/expiry` | lots and units by expiry status with exact percentages (the "% expiring inventory" tile) |
| `GET /health`, `GET`/`PUT /as-of`, `GET /dataset`, `GET /python`, `GET /openapi.json` | application state, the as-of date, row counts, Embedded Python, the contract |

Lists take `limit` (1 to 500, default 50) and `offset`, and answer with a `page` object
(`limit`, `offset`, `total`, `nextOffset`) and a `Link: <...>; rel="next"` header. Rules: days left are
calendar days from the as-of date to the date of the expiration timestamp; a lot can be picked with available
stock (quantity minus quantityReserved) and more days left than `minShelfLifeDays` (21 by default); FEFO order
is expiration timestamp, then lot id, lots without a date last. The contest data has no lot numbers, so the lot
is SCO's ProductInventory uid; pages and instructions show its first 8 characters.

<img src="docs/api-console.png" alt="API console page: GET /items/PART003/next-lot answered 200 with lot 111f92ef and the matching curl command" width="760">

## How the expiry risk is computed

1. The basket demand plan (`SC_Data.DemandPlan`, weekly, monthly and one 90-day row) is spread evenly over each
   period in whole baskets; days before the as-of date do not count.
2. Baskets are exploded into parts through the BOM.
3. For every site and part, each day's demand takes from the lots that can be picked that day, oldest expiry
   first. A lot can be picked while it has more than 21 days left, so its last pick day is its expiration date
   minus 22 days.
4. A lot is at risk if it is expired, already too close to expiry to ship, or still holds stock after its last
   pick day within the plan. Severity: 1 when it must be handled today (expired, 7 days or fewer left, or the
   last pick day within 2 days), 2 this week, 3 later. The action: write off, donate, markdown, or promote the
   baskets that use the part.

Incoming supply is not modelled, so the shortage figures are an upper bound; it does not change which existing
lots get used, because new lots expire later and FEFO takes the older ones first.

## The as-of date

The contest data is a snapshot taken on Friday, 2026-12-11, so every "today" uses one as-of date, 2026-12-11 by
default. Set `AS_OF_DATE=2026-12-18` (or `today`) in the environment or a `.env` file before starting, or
`PUT /fefo/api/v1/as-of` with `{"value":"2026-12-18"}` while it runs: the cube is rebuilt, the KPIs follow, and
the SCO issues are brought in line for the new date. With `today` the cube is refreshed every night at 00:05.
SCO's own built-in cubes, such as `ProductInventoryCube`, use the clock and are not affected.

## IPM

`module.xml` makes the application an IPM module: the classes in `src/`, the unit tests in `tests/`, and an
install step (`FEFO.Setup.Activate`) that copies `web/`, `python/`, `kpi/` and `data/contest/`, creates the web
application, loads the data and the dashboard. The Docker build installs it with `zpm "load"`. To install it
into another SCO instance, load the IPM installer in `%SYS`, then enable IPM and load the module in `SC`:

```
%SYS> do $system.OBJ.Load("/path/to/ipm-installer.xml", "c")
SC>   zpm "enable -community"
SC>   zpm "load /path/to/sco-fefo-picker"
```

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
  exits with status 1 if any test fails: the as-of rules, the dataset, the cube against SQL, the next lot and
  pick plans, the contract checks and the generated API, the simulation, the SCO issues, IPM, and one run of
  SCO's per-minute task chain (`SC.Tasks.MasterTask`) that must finish without an error.
- The second command runs the Python tests in `tests/py/`: they call the API, SCO's Data and Analytics APIs and
  the IRIS BI REST API through the Web Gateway and compare the answers with `tests/py/fefo_oracle.py`, which
  computes them from the CSV files directly; 16 answers and 8 error answers are also checked against the
  schemas of the contract. Some tests
  need no server: the oracle, the simulation model (against the oracle on 48 what-ifs) and the dataset
  mapping. Use `BASE_URL`, `IRIS_USER` and `IRIS_PASSWORD` to point them elsewhere.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Bind for 0.0.0.0:52773 failed: port is already allocated` | Another IRIS or SCO container uses the port. Stop it, or choose other ports: `WEB_PORT=52780 SUPERSERVER_PORT=1980 docker compose up -d --wait`, then use port 52780 in the URLs. |
| `unknown flag: --wait` | Docker Compose is older than v2.1.1. Update Docker, or run `docker compose up -d --build` and wait until `docker compose ps` shows `healthy`. |
| `--wait` ends with `container ... is unhealthy` | The start hook did not finish. Its log: `docker compose exec sco cat /tmp/fefo-after-start.log`. IRIS's log: `docker compose logs sco`. |
| The build stops with `Image build step failed` | The lines above it name the failing step. |
| The build log shows `WARNING: ... NOT registered with IPM` | IPM could not be downloaded or `zpm "load"` failed, so the sources were compiled directly: the application works, but `zpm "list"` does not show the module and `FEFO.Test.IPMTest` fails. Check access to pm.community.intersystems.com and rebuild. |
| 401 Unauthorized | Use `superuser` / `SYS`. If you changed the password in the portal, use the new one; the start hook reads `SCO_API_USER` and `SCO_API_PASSWORD`. |
| No SCO issues | `GET /fefo/api/v1/health` shows the last issue sync; `POST /fefo/api/v1/expiry-risk/issues` runs it again. |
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
src/FEFO/Risk/         expiry risk simulation (Embedded Python) and SCO issue sync
src/FEFO/              as-of date, setup, cube, KPI deployment, dataset loader
src/dfi/               IRIS BI pivots and dashboard (DFI)
python/                Python code run by IRIS: the risk model, the dataset mapping
kpi/                   SCO Business KPI definitions (JSON)
web/                   the pages
bruno/                 Bruno collection for the API
docs/                  screenshots taken by CI (.github/workflows/screenshots.yml)
data/contest/          the contest dataset (see its README)
tests/FEFO/Test/       ObjectScript unit tests
tests/py/              Python tests, the oracle, the HTTP and contract helpers
.github/               CI: follows this README on a clean runner
```

## Data sources and licences

- `data/contest/`: the contest dataset from
  [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup),
  commit `90f15b9`, unchanged, MIT licence (Copyright (c) 2026 InterSystems Corporation). The application
  reads only SCO's SC_Data tables loaded from it; it calls no outside service.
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
