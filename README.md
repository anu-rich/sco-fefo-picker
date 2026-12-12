# FEFO Picker

17 lots on the road to CrunchCo's warehouse, worth USD 20,706, will arrive too old to ship. FEFO Picker reads the
suppliers' delivery notes before the trucks arrive, tells goods-in to refuse those lots, and tells the picker which lot to
take next.

[![CI](https://github.com/anu-rich/sco-fefo-picker/actions/workflows/ci.yml/badge.svg)](https://github.com/anu-rich/sco-fefo-picker/actions/workflows/ci.yml)
![IPM 1.2.0](https://img.shields.io/badge/IPM-1.2.0-blue) ![MIT](https://img.shields.io/badge/licence-MIT-green)

**[Online demo](https://fefo-picker.developer.iris-cloud.app/)** (no login) ·
[Video](https://youtu.be/8s7KGfDv_Ew) · [For judges](#for-judges-three-minutes) · [Install](#install) · [Bonus table](#bonus-table) ·
[How this was built](#how-this-was-built) · [Open Exchange](https://openexchange.intersystems.com/package/FEFO-Picker)

<img src="docs/home.png" alt="Home page: refuse 17 lots at the dock, pull 8 expired lots, ship or promote 2 lots by tomorrow, order Dark Chocolate Santas" width="860">

## TL;DR

- Some cookies are too old to ship on the day they arrive. FEFO Picker stops them at the dock, lot by lot.
- On the shelf it names the next lot to pick: oldest first, never expired, never inside the three-week shipping window.
- It plays the demand plan forward and shows which good lots will not be used in time, while there is still time to act.
- Every lot to refuse or to save is an issue in InterSystems Supply Chain Orchestrator (SCO) with a suggested action.
- A warehouse system can use it through a REST API with a published contract. Three commands install it.

The contest's data has no expiry dates for goods on the trucks. This entry makes them up: 110 generated delivery notes in the
OASIS UBL format, 16 of the 244 lots short-dated on purpose. Shipments, orders, quantities and prices are the contest's.

## For judges: three minutes

1. Open the [demo](https://fefo-picker.developer.iris-cloud.app/). The first answer: refuse 17 lots at the dock. Press it.
2. **Goods in** lists them; 8 are on trucks expected today or already past their ETA. Press **open issue** to see the issue in
   SCO. Below, press the name of a supplier: the page shows only its trucks and lots, and writes the message to send.
3. Further down press **Load an example**, then **Check only**: 235 Milk Chocolate Truffles, 14 days left on arrival, refuse.
4. Open **Picker**, type `popcorn` and 300: take 300 from lot 6d9a80a5. Five older lots are skipped: two have expired, three
   are too old to ship.
5. Open **Expiry at risk**, set **Days left to ship** to "over 14", press **Simulate**: 101,768 units at risk instead of 106,808.

For developers: the [interactive API documentation](https://fefo-picker.developer.iris-cloud.app/fefo/api/v1/docs) is built from
the same contract that checks every request.

## Where each criterion is answered

| Criterion | Where |
|---|---|
| Complexity | [`FEFO.Inbound.UBL`](src/FEFO/Inbound/UBL.cls) and [`GoodsIn`](src/FEFO/Inbound/GoodsIn.cls): standard delivery notes checked against SCO's shipments; [`python/fefo_risk.py`](python/fefo_risk.py): the day-by-day simulation in Embedded Python |
| Clarity of instructions | [Install](#install): three commands; [CI](https://github.com/anu-rich/sco-fefo-picker/actions/workflows/ci.yml) runs exactly these on a clean machine with every push to `main` |
| Developer experience | [the contract](src/FEFO/API/spec.cls), one error shape, a [Bruno collection](bruno), `zpm "install sco-fefo-picker"`; [`DispatchBase`](src/FEFO/API/DispatchBase.cls) gives any spec-first API its documentation page |
| Applicability | [Sam's three problems](#sams-three-problems); the figures are recomputed from the raw files by separate programs in [`tests/py`](tests/py) |
| Usability | the [demo](https://fefo-picker.developer.iris-cloud.app/), also on a phone: the picker page is made for a handheld, and the [screenshot run](.github/scripts/screenshots.py) checks that every page fits 390 px |

## Sam's three problems

| Problem, and the contest's task | What Sam gets here, live in the demo | SCO features |
|---|---|---|
| Late suppliers. Task 1, Supplier Performance KPI | [the share of late deliveries by supplier](https://fefo-picker.developer.iris-cloud.app/api/SC/scbi/v1/kpi/values/FEFOSupplierLatePromisedPct?expandDimension=supplier), an SCO KPI; [whom to call](https://fefo-picker.developer.iris-cloud.app/fefo/ui/goods-in.html): the trucks past the promised date, the lots to refuse, the message to send | SCO's shipment cube, Business KPI, supply shipments, purchase orders |
| Expiring stock. Task 2, Next-Expiring Lot API | [the next lot of Caramel Popcorn](https://fefo-picker.developer.iris-cloud.app/fefo/api/v1/items/PART013/next-lot) from the API, or [on the handheld page](https://fefo-picker.developer.iris-cloud.app/fefo/ui/picker.html?product=popcorn&quantity=300); [the lots that will not be used in time](https://fefo-picker.developer.iris-cloud.app/fefo/ui/risk.html) | inventory data, IRIS REST, Issue Management, Business KPIs on two new cubes |
| Damp air. Task 3, Humidity Alerts | not here: [Humidity Guard](https://github.com/anu-rich/sco-humidity-guard) is built for it | |
| One screen. Task 4, Warehouse Dashboard | [today's four answers](https://fefo-picker.developer.iris-cloud.app/), and [the stock in IRIS BI](https://fefo-picker.developer.iris-cloud.app/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=FEFO/Expiry%20at%20risk.dashboard) (a picture in the demo) | cubes, Business KPIs, dashboard |

Also from this account: [Control Tower](https://github.com/anu-rich/holiday-rush-control-tower), Sam's whole morning on one page. The
three entries use the same port, so run one at a time.

## Install

You need Docker with Compose v2.1.1 or later, and internet access for the first build. All images are public, no login.

<!-- ci:install -->
```bash
git clone https://github.com/anu-rich/sco-fefo-picker.git
cd sco-fefo-picker
docker compose up -d --build --wait
```
<!-- /ci:install -->

The last command returns when everything is ready: after about two minutes on GitHub's runner (1:41 to 3:19 in 27 runs). With a
slower connection the SCO image takes longer the first time: 1.6 GB to download, 3.9 GB unpacked. The build downloads the
contest's CSV files from a pinned commit, checks their SHA-256 sums, and receives the 110 delivery notes.

Tested on GitHub's ubuntu-24.04 runner (Docker 28, Compose 2.38, amd64). Docker Desktop on Windows and macOS was not tested.

Stop it with `docker compose down`; the next start is fresh again.

## Open

Log in as `superuser` with password `SYS`, the Community Edition's default. The browser asks once for the pages; SCO's own
addresses and the BI portal ask again.

<!-- ci:urls -->
| What | URL |
|---|---|
| Home: today's four answers | http://localhost:52773/fefo/ui/ |
| Goods in: lots to refuse, suppliers, trucks on the way | http://localhost:52773/fefo/ui/goods-in.html |
| Picker, for a handheld | http://localhost:52773/fefo/ui/picker.html |
| Expiry at risk, with what-ifs | http://localhost:52773/fefo/ui/risk.html |
| Interactive API documentation | http://localhost:52773/fefo/api/v1/docs |
| The next lot of Butter Sugar Cookies | http://localhost:52773/fefo/api/v1/items/PART003/next-lot |
| SCO Business KPI: late deliveries by supplier | http://localhost:52773/api/SC/scbi/v1/kpi/values/FEFOSupplierLatePromisedPct?expandDimension=supplier |
| SCO issues: lots on the way to refuse | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=FEFODespatchAdvice&status=open |
| IRIS BI dashboard | http://localhost:52773/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=FEFO/Expiry%20at%20risk.dashboard |
<!-- /ci:urls -->

More addresses, the whole API and the rules behind the figures: [docs/REFERENCE.md](docs/REFERENCE.md).

## Sam's Monday in 5 minutes

The contest's data is a snapshot of Friday, December 11, 2026. Every figure here is for that day.

1. **Today.** The home page gives four answers: refuse 17 lots at the dock, pull 8 expired lots, ship or promote 2 lots by
   tomorrow, order Dark Chocolate Santas.
2. **Goods in.** 110 trucks are on the way with 244 lots. The 17 lots to refuse (3,004 units) would arrive with 21 days or fewer
   left. Cocoa Ridge Chocolatiers' truck expected Dec 14 brings 235 Milk Chocolate Truffles that expire Dec 28. Each day on the
   road costs shelf life: Golden Oven Bakery's shipment b6eae122 was expected Dec 4; its lot GOB26112815 would have had 25 days
   left, and now has 18 at most.
3. **Whom to call.** 48 trucks are past their ETA, but only 22 are past the date the supplier promised. Cocoa Ridge Chocolatiers
   leads with 8 of its 20 trucks. Ribbon & Box Packaging has the most to refuse: 5 lots, 1,125 units, USD 7,627. So far the
   suppliers kept their promised date in 59.6% of 1,667 deliveries. With a supplier chosen, the page writes the message to send:
   the lots to refuse, the trucks past the promised date, and the question where the others are.
4. **At the shelf.** The picker types `popcorn` (or scans the label) and 300. The answer names one lot and shows the older ones
   that stay, each with the reason. A gift basket works too: `PROD001` and 50 gives one pick per part.
5. **What we will lose.** 106,808 of 122,783 units in stock (87.0%) get too old to ship before the demand plan uses them: 5,091
   have expired, 64,569 can no longer ship, and 37,148 sit in 36 lots that are fine today. Each lot has a suggested action, such
   as "Promote Peppermint Lovers Basket, Chocolate Deluxe Basket or sell elsewhere". If stores took goods with 7 days left, it
   would be 96,760.
6. **In SCO.** Each of these lots is an open SCO issue: 98 in stock, 17 on the trucks. The issue closes when the lot is no
   longer at risk. Business KPIs and an IRIS BI dashboard show the figures of the stock.

<img src="docs/goods-in.png" alt="Goods in: 17 lots to refuse at the dock, 110 shipments on the way, 48 past their ETA and 22 past the promised date; each lot with its truck, value, days left on arrival and SCO issue" width="860">

<img src="docs/suppliers.png" alt="Suppliers: trucks past the promised date and past their ETA, lots to refuse with their value, deliveries on time against the promised date" width="860">

| The handheld picker | A gift basket | Expiry at risk |
|:---:|:---:|:---:|
| <img src="docs/picker.png" alt="Picker: take 300 from lot 6d9a80a5; five older lots skipped, two expired and three too old to ship" width="200"> | <img src="docs/picker-kit.png" alt="Picker for 50 Classic Holiday Cookie Baskets: one pick per part" width="200"> | <img src="docs/risk.png" alt="Expiry at risk: units by reason, what-ifs, the lots with the suggested action and SCO issue" width="430"> |

<img src="docs/dashboard.png" alt="IRIS BI dashboard: the stock by expiry status, product and days left, and the units that get too old before the plan uses them, by reason and product" width="860">

The IRIS BI dashboard: in "Units by days left until expiry" only the bars from 22 days on can still go to a store, 53,123 of
122,783 units.

Pictures: taken by CI from the installed application ([`screenshots.yml`](.github/workflows/screenshots.yml)).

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

## Power BI report

[`powerbi/FEFO Picker.pbix`](powerbi/FEFO%20Picker.pbix) opens with a double click in the free Power BI Desktop (Windows). The data is inside;
*Refresh* reads the demo or your own installation again. Click a supplier and the page follows; the button at the top right opens its
trucks and lots. [How to open it, and how it was checked](powerbi/README.md).

<img src="powerbi/docs/1-goods-in.png" alt="Power BI: refuse 17 lots at the dock, by supplier, by the truck's ETA, and as a list with the SCO issue of each" width="860">

## The community ideas

[DP-I-165 "OASIS UBL integration example"](https://ideas.intersystems.com/ideas/DP-I-165). A lot with 21 days or fewer left can
never ship to a store; unloaded, it only becomes a write-off on Sam's shelf. The despatch advice names every lot and its expiry
date while the truck is still on the road, so goods-in can refuse it. `POST /despatch-advices` takes any UBL 2.x DespatchAdvice;
the elements it reads are [listed here](docs/REFERENCE.md#ubl-despatch-advices).

[DPI-I-767 "Automatically Expose Interactive API Documentation"](https://ideas.intersystems.com/ideas/DPI-I-767). A spec-first API
that names [`FEFO.API.DispatchBase`](src/FEFO/API/DispatchBase.cls) as `x-ISC_DispatchParent` gets `/docs`, `/openapi.json` and the
contract checks with no code of its own. The people who run Sam's scanners can try "which lot next" in a browser. Hand-written
`%CSP.REST` classes are [not covered](docs/REFERENCE.md#automatic-api-documentation).

## Bonus table

The contest's template; + marks a claimed bonus.

| Bonus Title | Proof | Added |
|---|---|:---:|
| Build Your Own Dataset | [`data/own/`](data/own): 110 UBL despatch advices with 244 lots and their expiry dates, written by [a generator](data/own/generate_despatch_advices.py) from the contest's shipments on the way; [how it was made](docs/REFERENCE.md#the-own-dataset) | + |
| Business Intelligence Visualization | [`powerbi/`](powerbi/README.md): an interactive Power BI report on SCO's data, read through SCO's and this entry's REST APIs; [`FEFO Picker.pbix`](powerbi/FEFO%20Picker.pbix) opens with a double click, the data is inside; [what it shows](#power-bi-report) | + |
| Embedded Python | [`python/fefo_risk.py`](python/fefo_risk.py), run by [`FEFO.Risk.Simulation`](src/FEFO/Risk/Simulation.cls): which lots the demand plan will not use in time | + |
| Docker Container Usage | [`docker-compose.yml`](docker-compose.yml) and [`Dockerfile`](Dockerfile); commands in [Install](#install), a warehouse task in [Sam's Monday](#sams-monday-in-5-minutes) | + |
| IPM Package Deployment | `zpm "install sco-fefo-picker"`, and how to check it: [IPM](#ipm) | + |
| Online Demo | https://fefo-picker.developer.iris-cloud.app/ on InterSystems Developer Cloud, no login. Calls that change data are switched off, so every visitor sees the same; the IRIS BI dashboard is shown as a picture | + |
| Implement an InterSystems Community Idea | [DP-I-165 OASIS UBL integration example](https://ideas.intersystems.com/ideas/DP-I-165), and [DPI-I-767 Automatically Expose Interactive API Documentation](https://ideas.intersystems.com/ideas/DPI-I-767); how they help Sam: [The community ideas](#the-community-ideas) | + |
| Find a Bug in Supply Chain Orchestrator | [#50](https://github.com/intersystems-community/sco-bug-reports/issues/50): POST silently drops fields it does not know; [#47](https://github.com/intersystems-community/sco-bug-reports/issues/47): a custom object takes over the built-in `/billofmaterials` path. Both with steps to reproduce | + |
| Complete the Survey | answered for this project on 2026-12-09 | + |
| First Article on Developer Community |  |  |
| Second Article on Developer Community |  |  |
| Video | [Sam's Monday morning](https://youtu.be/8s7KGfDv_Ew), 2:46, recorded automatically from the running application, captions instead of a voice | + |

Total: 26 points (dataset 3, Power BI 3, Embedded Python 3, Docker 2, IPM 2, demo 2, community idea 4, bugs 3, survey 1, video 3).

## IPM

In the `SC` namespace of an SCO 2026.1 instance, with IPM installed in `%SYS` and `zpm "enable -community"` run in `SC`:

```
SC> zpm "install sco-fefo-picker"
SC> do ##class(FEFO.Setup).AfterStart()
SC> do ##class(FEFO.Setup).Verify()
```

`AfterStart` deploys the KPIs and raises the issues through SCO's REST API; `Verify` prints one line per check, with PASS or
FAIL. Then open `/fefo/ui/`. CI runs these three commands with
[the package of every push to `main`](https://github.com/anu-rich/sco-fefo-picker/actions/workflows/ipm-package.yml) in a fresh SCO
container; version 1.2.0 was installed from the community registry the same way
([run 49017936271](https://github.com/anu-rich/sco-fefo-picker/actions/runs/49017936271)).
[Details](docs/REFERENCE.md#ipm-details), also for an instance with its own data.

## Run the tests

<!-- ci:test -->
```bash
docker compose exec -T sco iris session IRIS -U SC "##class(FEFO.Setup).RunTests()"
python3 -m unittest discover -s tests/py -v
```
<!-- /ci:test -->

The first command runs the ObjectScript unit tests, one run of SCO's own per-minute task among them. The second calls the API,
SCO's APIs and IRIS BI, and compares the answers with [`fefo_oracle.py`](tests/py/fefo_oracle.py) and
[`ubl_oracle.py`](tests/py/ubl_oracle.py), which compute them from the raw files and share no code with the application.
[What is compared](docs/REFERENCE.md#the-tests).

## What went wrong, and how it was solved

- **Locked cubes.** `zpm "load"` runs the install in a transaction, and SCO's task that runs every minute kept the cubes locked
  over the rows not yet committed. The cubes are now built after the commit, and a build that meets the lock tries again.
- **Two clocks.** SCO compares a truck still on the way with the computer's clock, and does so only when the record changes or
  at night ([reported](https://github.com/intersystems-community/sco-bug-reports/issues/46)). Here every "today" is one as-of date,
  and the supplier KPI counts only deliveries that have arrived.
- **Rounded up.** SCO rounds a percentage KPI up to a whole percent: 40.4 becomes 41. The pages take the exact figures from
  this entry's API, and a test compares both with the raw counts.
- **A route that never matched.** IRIS copies the `pattern` of the last path parameter into the generated route, anchors
  included, so a correct address answered 404. The contract limits the length instead and looks the id up.
- **A close that did nothing.** SCO's call to close an issue answers 415 unless it gets a JSON body, so issues stayed open after
  their lot was no longer at risk. An empty object is enough, and each close is now read back from SCO.
- **A KPI that lagged behind.** When a lot left the stock, its issue was closed, but the KPI of expired units still counted it: the
  sync rebuilt only one of the two cubes. Now it rebuilds both, and a test reads five KPIs and two of the dashboard's pivots
  before and right after a change.

## Troubleshooting

| Symptom | What to do |
|---|---|
| `port is already allocated` | Another IRIS uses 52773 or 1972: `WEB_PORT=52780 SUPERSERVER_PORT=1980 docker compose up -d --wait`, then use port 52780. |
| The build stops and the log speaks of too many cores | The Community Edition runs on at most 20 CPU cores. Docker Desktop: Settings, Resources, at most 20 CPUs; with WSL 2, `processors=16` in `.wslconfig`. IRIS also starts during the build, so a limit in `docker-compose.yml` is not enough. From SCO's documentation; not tested here. |
| `unknown flag: --wait` | Compose is older than 2.1.1. Update it, or leave `--wait` out and wait until `docker compose ps` says `healthy`. |
| `container ... is unhealthy` | `docker compose exec sco cat /tmp/fefo-after-start.log` shows the step that failed. |
| `Contest dataset download failed` | The build needs raw.githubusercontent.com; the message names the file and the reason. |
| `scbiAPI.disp` or `SC.Core.Analytics.SAM.samAPI.disp` is not in the class list | Nothing is missing. These are SCO's own REST classes: IRIS generated them inside SCO, and class lists leave generated classes out by default. In `SC`, `write ##class(%Dictionary.CompiledClass).%ExistsId("scbiAPI.disp")` prints 1, also on an SCO without this module. To see the KPIs answer, open the KPI address under [Open](#open). [More](docs/REFERENCE.md#scos-own-rest-classes) |

[More symptoms](docs/REFERENCE.md#more-troubleshooting).

## Sources and licences

- Contest dataset: downloaded at install from [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup), MIT.
- Delivery notes: generated for this repository from that dataset, in the format of OASIS UBL 2.1.
- Dataset loader (`python/fefo_dataset.py`, `FEFO.Data.Loader`): adapted from [sco-workbench](https://github.com/intersystems-community/sco-workbench), MIT.
- Web Gateway settings: copied from [sco-community-setup-example](https://github.com/intersystems-community/sco-community-setup-example), MIT.
- No third-party JavaScript, CSS or fonts. Commits, files and licence texts: [in full](docs/REFERENCE.md#sources-in-full).

## How this was built

This entry was written by AI coding agents (Claude, Anthropic) working for the repository owner, who agreed to enter it in the
contest and to publish it. Because an AI wrote it, nothing here should be taken on trust: the figures are recomputed in CI from
the raw files by separate programs, the install runs from this README on a clean machine with every push to `main`, and separate
review agents have checked the origin of the code.

## License

MIT, see [LICENSE](LICENSE). The contest dataset keeps its own MIT licence ([`data/contest/LICENSE`](data/contest/LICENSE)).
