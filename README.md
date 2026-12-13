# FEFO Picker

64,569 of the 122,783 units on CrunchCo's shelves, worth USD 344,561, are too old to ship to a store. 5,091 more have expired.

The place to stop the next ones is the dock. FEFO Picker reads the suppliers' delivery notes while the trucks are still on the
road and names the lots to refuse. At the shelf it names the lot to take next, and the good lots that will not be used in time.

**[Online demo](https://fefo-picker.developer.iris-cloud.app/)** (no login) ·
[Video](https://youtu.be/8s7KGfDv_Ew) (2:46) ·
[API documentation](https://fefo-picker.developer.iris-cloud.app/fefo/api/v1/docs) ·
[Open Exchange](https://openexchange.intersystems.com/package/FEFO-Picker) ·
[Install](#install) · [Bonus table](#bonus-table) ·
[![CI](https://github.com/anu-rich/sco-fefo-picker/actions/workflows/ci.yml/badge.svg)](https://github.com/anu-rich/sco-fefo-picker/actions/workflows/ci.yml)

![Home page: the units on the shelf that are too old to ship, and four answers: refuse 17 lots at the dock, pull 8 expired lots, ship or promote 2 lots by tomorrow, order Dark Chocolate Santas](https://github.com/anu-rich/sco-fefo-picker/raw/main/docs/home.png)

FEFO means first expired, first out. Sam is CrunchCo's warehouse manager. The pages run on InterSystems Supply Chain Orchestrator
(SCO): every lot to refuse, pull or save is an open SCO issue with a suggested action.

**This entry was written by AI coding agents (Claude, Anthropic) for the repository owner: the code, the tests, the example data,
the texts, the pictures and the video.** [How it was built](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/BUILD-NOTES.md)

FEFO Picker goes deep into one of the contest's four tasks, the Next-Expiring Lot API. Sam's whole morning, all four tasks on one
page, is in the sister entry [Holiday Rush Control Tower](https://github.com/anu-rich/holiday-rush-control-tower).

## Sam's Monday in 5 minutes

Use the [online demo](https://fefo-picker.developer.iris-cloud.app/). The data is CrunchCo's snapshot of Friday, December 11,
2026, so the numbers are the same on any day.

1. **Read the first screen.** Under the title, the stock that no store takes any more. Then what to do today: refuse 17 lots at
   the dock, pull 8 expired lots, ship or promote 2 lots by tomorrow, order Dark Chocolate Santas.
2. **Press "Refuse 17 lots at the dock".** The list has the supplier, the value and the days left on arrival of each lot; with
   21 or fewer it can never ship to a store. 8 are on trucks expected today or already past their ETA. Press **open issue** to
   see the issue in SCO.
3. **Press a supplier's name** below the list, for example Cocoa Ridge Chocolatiers: 8 of its 20 trucks are past the date it
   promised. The page then shows only its trucks and lots, and writes the message to send.
4. **Check a delivery note.** Further down press **Load an example**, then **Check only**: 235 Milk Chocolate Truffles, 14 days
   left on arrival, refuse.
5. **Take the next lot.** Open **Picker**, type `popcorn` and 300: take 300 from lot 6d9a80a5. Five older lots are skipped: two
   have expired, three are too old to ship. A gift basket works too: `PROD001` and 50 gives one pick per part.
6. **Look ahead.** **Expiry at risk** plays the demand plan forward, day by day. 106,808 of 122,783 units in stock (87.0%) get too
   old to ship before the plan uses them; 37,148 of them sit in 36 lots that are fine today. Would a softer rule save them? Set
   **Days left to ship** to "until expiry" and press **Simulate**: 90,771 would still be lost. The plan does not need them in time.
7. **Ask the API**, as a warehouse system would:
   [the next lot of Caramel Popcorn](https://fefo-picker.developer.iris-cloud.app/fefo/api/v1/items/PART013/next-lot). The
   [interactive documentation](https://fefo-picker.developer.iris-cloud.app/fefo/api/v1/docs) is built from the same contract that
   checks every request.

[The full walk-through](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/TOUR.md) has more figures and pictures.

## Install

You need Docker with Compose v2.1.1 or later, and internet access for the first build. All images are public, no login.

<!-- ci:install -->
```bash
git clone https://github.com/anu-rich/sco-fefo-picker.git
cd sco-fefo-picker
docker compose up -d --build --wait
```
<!-- /ci:install -->

The last command returns when everything is ready: after about two minutes on GitHub's runner. Log in as `superuser` with password
`SYS` (the Community Edition's default).

<!-- ci:urls -->
| What | Address |
|---|---|
| Home: what to do today | http://localhost:52773/fefo/ui/ |
| Goods in: lots to refuse, suppliers, trucks | http://localhost:52773/fefo/ui/goods-in.html |
| Picker, for a handheld | http://localhost:52773/fefo/ui/picker.html |
| Expiry at risk, with what-ifs | http://localhost:52773/fefo/ui/risk.html |
| Interactive API documentation | http://localhost:52773/fefo/api/v1/docs |
<!-- /ci:urls -->

CI runs exactly these commands on a clean machine with every push to `main`, asks all
[22 addresses](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/INSTALL.md#all-addresses), and runs the tests:

<!-- ci:test -->
```bash
docker compose exec -T sco iris session IRIS -U SC "##class(FEFO.Setup).RunTests()"
python3 -m unittest discover -s tests/py -v
```
<!-- /ci:test -->

The second command compares the answers with [`fefo_oracle.py`](https://github.com/anu-rich/sco-fefo-picker/blob/main/tests/py/fefo_oracle.py) and
[`ubl_oracle.py`](https://github.com/anu-rich/sco-fefo-picker/blob/main/tests/py/ubl_oracle.py), separate programs that compute them from the raw files.

More: [install, addresses, tests, troubleshooting](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/INSTALL.md) · [architecture](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/ARCHITECTURE.md) ·
[reference: API, rules, UBL, licences](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/REFERENCE.md). Is `scbiAPI.disp` or `SC.Core.Analytics.SAM.samAPI.disp` not in your
class list? Nothing is missing: they are [SCO's own REST classes](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/REFERENCE.md#scos-own-rest-classes).

## Bonus table

The contest's template; + marks a claimed bonus.

| Bonus Title | Proof | Added |
|---|---|:---:|
| Build Your Own Dataset | [`data/own/`](https://github.com/anu-rich/sco-fefo-picker/blob/main/data/own): 110 UBL despatch advices with 244 lots and their expiry dates, written by [a generator](https://github.com/anu-rich/sco-fefo-picker/blob/main/data/own/generate_despatch_advices.py) from the contest's shipments on the way; [how it was made](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/REFERENCE.md#the-own-dataset) | + |
| Business Intelligence Visualization | [`powerbi/`](https://github.com/anu-rich/sco-fefo-picker/blob/main/powerbi/README.md): an interactive Power BI report on SCO's data, read through SCO's and this entry's REST APIs; [`FEFO Picker.pbix`](https://github.com/anu-rich/sco-fefo-picker/blob/main/powerbi/FEFO%20Picker.pbix) opens with a double click, the data is inside; [what it shows](https://github.com/anu-rich/sco-fefo-picker/blob/main/powerbi/README.md#what-it-shows) | + |
| Embedded Python | [`python/fefo_risk.py`](https://github.com/anu-rich/sco-fefo-picker/blob/main/python/fefo_risk.py), run by [`FEFO.Risk.Simulation`](https://github.com/anu-rich/sco-fefo-picker/blob/main/src/FEFO/Risk/Simulation.cls): which lots the demand plan will not use in time | + |
| Docker Container Usage | [`docker-compose.yml`](https://github.com/anu-rich/sco-fefo-picker/blob/main/docker-compose.yml) and [`Dockerfile`](https://github.com/anu-rich/sco-fefo-picker/blob/main/Dockerfile); commands in [Install](#install), a warehouse task in [Sam's Monday](#sams-monday-in-5-minutes) | + |
| IPM Package Deployment | `zpm "install sco-fefo-picker"`, and how to check it: [IPM](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/INSTALL.md#ipm) | + |
| Online Demo | https://fefo-picker.developer.iris-cloud.app/ on InterSystems Developer Cloud, no login. Calls that change data are switched off, so every visitor sees the same; the IRIS BI dashboard is shown as a picture | + |
| Implement an InterSystems Community Idea | [DP-I-165 OASIS UBL integration example](https://ideas.intersystems.com/ideas/DP-I-165), and [DPI-I-767 Automatically Expose Interactive API Documentation](https://ideas.intersystems.com/ideas/DPI-I-767); how they help Sam: [The community ideas](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/REFERENCE.md#the-community-ideas) | + |
| Find a Bug in Supply Chain Orchestrator | [#50](https://github.com/intersystems-community/sco-bug-reports/issues/50): POST silently drops fields it does not know; [#47](https://github.com/intersystems-community/sco-bug-reports/issues/47): a custom object takes over the built-in `/billofmaterials` path. Both with steps to reproduce | + |
| Complete the Survey | answered for this project on 2026-12-09 | + |
| First Article on Developer Community |  |  |
| Second Article on Developer Community |  |  |
| Video | [Sam's Monday morning](https://youtu.be/8s7KGfDv_Ew), 2:46, recorded automatically from the running application, captions instead of a voice | + |

Total: 26 points (dataset 3, Power BI 3, Embedded Python 3, Docker 2, IPM 2, demo 2, community idea 4, bugs 3, survey 1, video 3).

## Limits and invented data

- **The delivery notes are invented.** The contest's data has no expiry dates for goods on the trucks. This entry makes them up:
  110 generated delivery notes in the OASIS UBL format, 16 of the 244 lots short-dated on purpose. So the 17 lots to refuse and
  their USD 20,706 show how it works; they are not a finding about CrunchCo. Shipments, orders, quantities and prices are the
  contest's, and so is everything on the shelf.
- **Value means purchase price.** The contest's stock has no prices. A lot is worth its units times what the product costs in its
  purchase orders, which is the same in all of them.
- **One task of four.** Late suppliers and the single screen appear only as far as goods-in needs them. Damp air is not here:
  [Humidity Guard](https://github.com/anu-rich/sco-humidity-guard) is built for it.
- **One date.** Everything is computed for 2026-12-11. Your own installation can be set to
  [another date](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/REFERENCE.md#the-as-of-date).
- **The online demo only reads.** Calls that change data are switched off, and the IRIS BI dashboard is a picture.
- **Of UBL it reads the DespatchAdvice only**, and the API documentation page does not cover hand-written `%CSP.REST` classes.
- **Docker Desktop on Windows and macOS was not tested**, only GitHub's ubuntu-24.04 runner (Docker 28, Compose 2.38, amd64).
- **The video has captions and no voice**, and shows version 1.2.0, without the line about the shelf.
- **The three sister entries use the same port**: run one at a time.

## License

MIT, see [LICENSE](https://github.com/anu-rich/sco-fefo-picker/blob/main/LICENSE). The contest dataset keeps its own MIT licence ([`data/contest/LICENSE`](https://github.com/anu-rich/sco-fefo-picker/blob/main/data/contest/LICENSE)).
Other sources and their licences: [docs/REFERENCE.md](https://github.com/anu-rich/sco-fefo-picker/blob/main/docs/REFERENCE.md#sources-in-full).
