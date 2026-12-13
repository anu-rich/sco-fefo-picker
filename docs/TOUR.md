# Sam's Monday, in full

The long version of [Sam's Monday in 5 minutes](../README.md#sams-monday-in-5-minutes), in the
[online demo](https://fefo-picker.developer.iris-cloud.app/) (no login) or in your own installation
(http://localhost:52773/fefo/ui/).

What FEFO Picker does:

- Some cookies are too old to ship on the day they arrive. FEFO Picker stops them at the dock, lot by lot.
- On the shelf it names the next lot to pick: oldest first, never expired, never inside the three-week shipping window.
- It plays the demand plan forward and shows which good lots will not be used in time, while there is still time to act.
- Every lot to refuse or to save is an issue in InterSystems Supply Chain Orchestrator (SCO) with a suggested action.
- A warehouse system can use it through a REST API with a published contract. Three commands install it.

The contest's data is a snapshot of Friday, December 11, 2026. Every figure here is for that day.

1. **On the shelf.** The line under the title of the home page: "64,569 of the 122,783 units on the shelf, worth USD 344,561,
   are too old to ship to a store. 5,091 more have expired." These are 54 lots with 1 to 21 days left and 8 expired lots. It
   is the contest's own data, at [purchase price](REFERENCE.md#the-rules).
2. **Today.** The home page gives four answers: refuse 17 lots at the dock, pull 8 expired lots, ship or promote 2 lots by
   tomorrow, order Dark Chocolate Santas.
3. **Goods in.** 110 trucks are on the way with 244 lots. The lots and their dates come from this entry's own [example
   delivery notes](REFERENCE.md#the-own-dataset); 16 of the lots are short-dated on purpose. The 17 lots to refuse (3,004
   units, USD 20,706) would arrive with 21 days or fewer left. Cocoa Ridge Chocolatiers' truck expected Dec 14 brings 235
   Milk Chocolate Truffles that expire Dec 28. Each day on the road costs shelf life: Golden Oven Bakery's shipment b6eae122
   was expected Dec 4; its lot GOB26112815 would have had 25 days left, and now has 18 at most.
4. **Whom to call.** 48 trucks are past their ETA, but only 22 are past the date the supplier promised. Cocoa Ridge
   Chocolatiers leads with 8 of its 20 trucks. Ribbon & Box Packaging has the most to refuse: 5 lots, 1,125 units, USD 7,627.
   So far the suppliers kept their promised date in 59.6% of 1,667 deliveries. With a supplier chosen, the page writes the
   message to send: the lots to refuse, the trucks past the promised date, and the question where the others are.
5. **A new delivery note.** On the same page, **Load an example**, then **Check only**: 235 Milk Chocolate Truffles, 14 days
   left on arrival, refuse. A warehouse system sends the document to [the API](REFERENCE.md#ubl-despatch-advices) instead.
6. **At the shelf.** The picker types `popcorn` (or scans the label) and 300. The answer names one lot, 300 from 6d9a80a5,
   and shows the five older ones that stay, each with the reason: two have expired, three are too old to ship. A gift basket
   works too: `PROD001` and 50 gives one pick per part.
7. **What we will lose.** 106,808 of 122,783 units in stock (87.0%) get too old to ship before the demand plan uses them:
   5,091 have expired, 64,569 can no longer ship, and 37,148 sit in 36 lots that are fine today. Each lot has a suggested
   action, such as "Promote Peppermint Lovers Basket, Chocolate Deluxe Basket or sell elsewhere". Would a softer rule save
   them? With 14 days left instead of 21 it would be 101,768. If stores took goods with 7 days left, it would be 96,760; if
   they took everything until its last day, still 90,771. The demand plan does not need these units in time.
8. **In SCO.** Each of these lots is an open SCO issue: 98 in stock, 17 on the trucks. The issue closes when the lot is no
   longer at risk. Business KPIs and an IRIS BI dashboard show the figures of the stock.

<img src="goods-in.png" alt="Goods in: 17 lots to refuse at the dock, 110 shipments on the way, 48 past their ETA and 22 past the promised date; each lot with its truck, value, days left on arrival and SCO issue" width="860">

<img src="suppliers.png" alt="Suppliers: trucks past the promised date and past their ETA, lots to refuse with their value, deliveries on time against the promised date" width="860">

| The handheld picker | A gift basket | Expiry at risk |
|:---:|:---:|:---:|
| <img src="picker.png" alt="Picker: take 300 from lot 6d9a80a5; five older lots skipped, two expired and three too old to ship" width="200"> | <img src="picker-kit.png" alt="Picker for 50 Classic Holiday Cookie Baskets: one pick per part" width="200"> | <img src="risk.png" alt="Expiry at risk: units by reason, what-ifs, the lots with the suggested action and SCO issue" width="430"> |

<img src="dashboard.png" alt="IRIS BI dashboard: the stock by expiry status, product and days left, and the units that get too old before the plan uses them, by reason and product" width="860">

The IRIS BI dashboard: in "Units by days left until expiry" only the bars from 22 days on can still go to a store, 53,123 of
122,783 units.

Pictures: taken by CI from the installed application ([`screenshots.yml`](../.github/workflows/screenshots.yml)).

## Two sister entries

[Holiday Rush Control Tower](https://github.com/anu-rich/holiday-rush-control-tower) shows Sam's whole morning on one page;
[Humidity Guard](https://github.com/anu-rich/sco-humidity-guard) is built for damp air. The three entries use the same port, so
run one at a time.
