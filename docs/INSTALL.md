# Install, addresses, tests, troubleshooting

The three commands are in the [README](../README.md#install).

- [What the install needs and does](#what-the-install-needs-and-does)
- [All addresses](#all-addresses)
- [IPM](#ipm)
- [Run the tests](#run-the-tests)
- [Troubleshooting](#troubleshooting)

## What the install needs and does

You need Docker with Compose v2.1.1 or later, and internet access for the first build. All images are public, no login.

The last of the three commands returns when everything is ready: after about two minutes on GitHub's runner (in 60 runs 1:41
to 4:23, median 2:10). With a slower connection the SCO image takes longer the first time: 1.6 GB to download, 3.9 GB
unpacked. The build downloads the contest's CSV files from a pinned commit, checks their SHA-256 sums, and receives the 110
delivery notes.

Tested on GitHub's ubuntu-24.04 runner (Docker 28, Compose 2.38, amd64). Docker Desktop on Windows and macOS was not tested.

Stop it with `docker compose down`; the next start is fresh again.

Step by step: `docker compose up -d --build --wait` un-expires the Community Edition's default passwords, installs IPM, and
loads this module with `zpm "load"`. That compiles the code, generates the REST API from its OpenAPI document, downloads the
contest dataset from the pinned commit and checks each file's SHA-256, loads it, receives the despatch advices of `data/own/`
and loads the IRIS BI dashboard. The cubes are built once that install is committed. If the dataset cannot be downloaded, the
build stops and says which file, from where and why. Each container start applies the as-of date, deploys the Business KPIs
through SCO's Analytics API and brings the SCO issues in line.

Python 3 is needed only to run the API tests. The SCO image is published for linux/amd64 and linux/arm64; CI tests amd64. To keep
changes between runs, use `docker compose stop` and `docker compose start`.

## All addresses

Log in as `superuser` with password `SYS`, the Community Edition's default. The browser asks once for the pages; SCO's own
addresses and the BI portal ask again. CI checks that every one of these addresses answers.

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
[Details](#ipm-details), also for an instance with its own data.

### IPM details

`module.xml` makes the application an IPM module: the classes in `src/`, the unit tests in `tests/`, and an install step
(`FEFO.Setup.Activate`) that copies `web/`, `python/`, `kpi/`, `data/own/` and the dataset manifest, creates the web application,
downloads and loads the contest dataset, receives the despatch advices and loads the dashboard. The module holds no copy of the
contest dataset.

`FEFO.Setup.AfterStart` does the work of the container start hook. It calls SCO's REST API, at `http://webgateway` as
`superuser`/`SYS` unless `SCO_REST_BASE`, `SCO_API_USER` and `SCO_API_PASSWORD` say otherwise, so the predefined passwords must
not be expired. The install step downloads the contest dataset from GitHub.

The `ipm-registry` workflow installs the published package from the community registry into a fresh SCO container and then runs the
README's checks; it is started on demand after a release. `ipm-package` does the same with the package built from the commit, on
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

## Run the tests

The two commands are in the [README](../README.md#install).

The first command runs the ObjectScript unit tests, one run of SCO's own per-minute task among them. The second calls the API,
SCO's APIs and IRIS BI, and compares the answers with [`fefo_oracle.py`](../tests/py/fefo_oracle.py) and
[`ubl_oracle.py`](../tests/py/ubl_oracle.py), which compute them from the raw files and share no code with the application.

- The ObjectScript `%UnitTest` classes in `tests/FEFO/Test/` run inside the container: the as-of rules, the dataset and its
  checksums, the cube against SQL and after a change of the stock, the next lot and pick plans, the contract checks and the
  generated API, the documentation and checks of a second API built on the same base class, the UBL reader, the goods-in
  check and the suppliers, today's answers, the simulation, the SCO issues, IPM, and one run of SCO's per-minute task chain
  (`SC.Tasks.MasterTask`) that must finish without an error.
- The Python tests in `tests/py/` call the API, SCO's Data and Analytics APIs and the IRIS BI REST API through the Web
  Gateway and compare the answers with two oracles, which compute them from the contest CSV files and the despatch advices:
  every part's next lot on 4 dates under 3 shelf-life rules, 28 pick plans, the simulation on 5 what-ifs, every lot and
  despatch advice, every supplier for 3 combinations of date and rule, and today's answers and the value of the stock on 4
  dates. 25 answers (19 of the 23 operations) and 8 error answers are also checked against the schemas of the contract.
- `test_z_at_once.py` changes things and puts them back: a new as-of date, a despatch advice removed and received again, a
  lot that leaves the stock and whose issue is closed. It reads five KPIs and two pivots of the dashboard before each change
  and right after it, because IRIS BI answers a question it has answered before from its result cache.
- Some need no server: the oracles, the simulation model (against the oracle on 66 what-ifs), the dataset mapping, the
  despatch advice generator (the documents are exactly what it writes, and every unit of every shipment line in transit is in
  one), and the figures, links and addresses of the README and of these documents.
- The UBL schema test validates every document against the OASIS UBL 2.1 schemas. It needs lxml (`python3 -m pip install
  lxml`) and downloads the schemas; without them it is skipped. CI installs lxml and does not allow the skip.

The tests download the contest dataset into `data/contest/` the first time (same pinned commit and checksums). `BASE_URL`,
`IRIS_USER` and `IRIS_PASSWORD` point them elsewhere.

## Troubleshooting

| Symptom | What to do |
|---|---|
| `port is already allocated` | Another IRIS uses 52773 or 1972: `WEB_PORT=52780 SUPERSERVER_PORT=1980 docker compose up -d --wait`, then use port 52780. |
| The build stops and the log speaks of too many cores | The Community Edition runs on at most 20 CPU cores. Docker Desktop: Settings, Resources, at most 20 CPUs; with WSL 2, `processors=16` in `.wslconfig`. IRIS also starts during the build, so a limit in `docker-compose.yml` is not enough. From SCO's documentation; not tested here. |
| `unknown flag: --wait` | Compose is older than 2.1.1. Update it, or leave `--wait` out and wait until `docker compose ps` says `healthy`. |
| `container ... is unhealthy` | `docker compose exec sco cat /tmp/fefo-after-start.log` shows the step that failed. |
| `Contest dataset download failed` | The build needs raw.githubusercontent.com; the message names the file and the reason. |
| `scbiAPI.disp` or `SC.Core.Analytics.SAM.samAPI.disp` is not in the class list | Nothing is missing. These are SCO's own REST classes: IRIS generated them inside SCO, and class lists leave generated classes out by default. In `SC`, `write ##class(%Dictionary.CompiledClass).%ExistsId("scbiAPI.disp")` prints 1, also on an SCO without this module. To see the KPIs answer, open the KPI address under [All addresses](#all-addresses). [More](REFERENCE.md#scos-own-rest-classes) |
| The build stops with `Image build step failed` | The lines above it name the failing step. |
| The build log shows `WARNING: ... NOT registered with IPM` | IPM could not be downloaded or `zpm "load"` failed, so the sources were compiled directly: the application works, but `zpm "list"` does not show the module. Check access to pm.community.intersystems.com and rebuild. |
| 401 Unauthorized | Use `superuser` / `SYS`. If you changed the password in the portal, use the new one; the start hook reads `SCO_API_USER` and `SCO_API_PASSWORD`. |
| No SCO issues | `GET /fefo/api/v1/health` shows the last issue syncs; `POST /fefo/api/v1/expiry-risk/issues` runs them again. |
| `POST /despatch-advices` answers 415 | Send the document with `Content-Type: application/xml` (or `text/xml`). |
| The BI portal answers 403 | Analytics is off on `/csp/sc`; the install step turns it on. Rebuild: `docker compose up -d --build --wait`. |
| Windows: `/bin/sh^M` or similar errors | The files were checked out with CRLF line endings. `.gitattributes` prevents this for new clones; otherwise run `git config --global core.autocrlf false` and clone again. |
| Start from scratch | `docker compose down`, then `docker compose up -d --build --wait`. |
