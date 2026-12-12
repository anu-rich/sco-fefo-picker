# Power BI report

An interactive Power BI report on the data of InterSystems Supply Chain Orchestrator (SCO). It answers the questions of FEFO Picker
for the whole warehouse: which lots to refuse at the dock, which stock gets too old to ship, which supplier to call, and which lot
goes out next.

![Goods in: 17 lots to refuse, by supplier, by the ETA of their truck, and as a list with the SCO issue of each](docs/1-goods-in.png)

## Open it

1. Install [Power BI Desktop](https://www.microsoft.com/en-us/download/details.aspx?id=58494): free, Windows, November 2026 or later.
2. Open [`FEFO Picker.pbix`](FEFO%20Picker.pbix) with a double click. The data is in the file: no login, no SCO needed.
3. *Home > Refresh > Data* reads the [online demo](https://fefo-picker.developer.iris-cloud.app/) again. The first time, Power BI asks
   how to connect: choose *Anonymous*, then *Connect*. If that first refresh ends with an error, refresh once more.

**Your own installation** (the three commands of the main README): press the arrow under *Home > Transform data*, choose *Edit
parameters*, set `SCO address` to `http://localhost:52773`, `SCO user` to `superuser` and `SCO password` to `SYS`, press *OK*, then
*Apply changes*. The parameters are plain text in the file, so do not save it with a password that matters.

`FEFO Picker.pbip` is the same report as text, without data: the model in `FEFO Picker.SemanticModel` (TMDL), the pages in
`FEFO Picker.Report` (PBIR). Open it and press *Refresh now*.

## What it shows

| Page | Sam's question | What to click |
|---|---|---|
| **Goods in** | Which lots must not come in? | a supplier: the page follows, and the button at the top right opens its trucks |
| **Expiring stock** | What gets too old to ship, and what do we do with it today? | a product, then the button; or the filters *When to act* and *What to do* |
| **Supplier** | Whom do I call, and about which trucks? | a truck: its lots appear below |
| **Product** | Which lot goes out next, what is on the way, when does the plan run short? | choose a product at the top right |

While editing, Power BI follows a button with Ctrl + click. *Supplier* and *Product* are drill-through pages: a right click on a
supplier or a product in any chart or table, then *Drill through*, opens them too. There, *Show all suppliers* or *Show all products*
gives you the whole list back, to choose another one.

| One supplier chosen | Its trucks and lots |
|:---:|:---:|
| ![Goods in after a click on Ribbon & Box Packaging: 5 lots to refuse](docs/1-goods-in-one-supplier.png) | ![Supplier page: trucks past the promised date, lots to refuse](docs/3-supplier.png) |
| **What gets too old to ship** | **Which lot goes out next** |
| ![Expiring stock: 106,808 of 122,783 units get too old to ship, by product and by days left](docs/2-expiring-stock.png) | ![Product page for Butter Sugar Cookies: take lot 111f92ef next](docs/4-product.png) |

## Where the data comes from

| Tables in Power BI | Read from |
|---|---|
| SCO issues | SCO's Data API, `/api/SC/scdata/v1/issues` |
| SCO KPI at risk, SCO KPI expiring | SCO's Analytics API, `/api/SC/scbi/v1/kpi/values/FEFOUnitsAtRisk` and `FEFOExpiringUnitsPct`, by product |
| Products, Lots | SCO's products and inventory lots, `/fefo/api/v1/items` and `/items/{id}/lots` |
| Lots at risk, Demand plan | the simulation over SCO's demand plan, `/fefo/api/v1/expiry-risk` and `/expiry-risk/products` |
| Suppliers, Trucks, Lots on the way | SCO's supply shipments with the suppliers' despatch advices, `/fefo/api/v1/despatch-advices` |

The line at the bottom of every page compares the units at risk in the report with SCO's own Business KPI. The lots on the trucks,
with their numbers and expiry dates, come from this entry's own dataset of 110 generated delivery notes, because the contest's data has
no expiry dates for goods on the way; the shipments, quantities, prices and delivery dates are the contest's.

## How it was checked

The workflow [`powerbi`](../.github/workflows/powerbi.yml) installs the application as the README says, installs Power BI Desktop from
Microsoft on a Windows machine, opens the project, refreshes it and saves the `.pbix`. It opens that file again and then

- asks the model in DAX for 714 figures and compares them with figures computed from the REST API without Power BI
  ([`report.py`](../.github/powerbi/report.py)): totals, every product, every supplier, every refused lot, every lot at risk;
- clicks like Sam: one supplier, the button to its trucks, the drill-through to a product, and reads what the pages then say;
- takes the pictures above.

The Windows machine cannot run the Linux containers, so it gets the recorded answers of the installation at `http://localhost:52773`,
behind the same login; when the online demo runs the same version, the report is refreshed from the demo too. The line at the bottom
of each page says where the data in the file came from.

The report was written as text by an AI coding agent (Claude, Anthropic), like the rest of this repository.
