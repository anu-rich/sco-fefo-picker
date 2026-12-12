# -*- coding: utf-8 -*-
"""FEFO Picker's Power BI report: what it must show, computed here from the REST API without Power BI, and the clicks to test.

The same figures are asked from the model inside Power BI Desktop in DAX (QUERIES) and compared in run.py."""
from collections import defaultdict
from datetime import date

PROJECT = "FEFO Picker"
ADDRESS = "https://fefo-picker.developer.iris-cloud.app"

QUERIES = {
    "totals": """EVALUATE ROW ( "units in stock", [Units in stock], "units at risk", [Units at risk], "lots at risk", [Lots at risk],
        "units expired", [Units expired], "units too close", [Units too close], "units not used in time", [Units not used in time],
        "units used in time", [Units used in time], "share at risk", ROUND ( [Share at risk], 6 ),
        "trucks", [Trucks on the way], "past the promise", [Trucks past the promised date], "past the ETA", [Trucks past their ETA], "longest", [Longest past the promise],
        "lots arriving", [Lots arriving], "units arriving", [Units arriving], "lots to refuse", [Lots to refuse], "units to refuse", [Units to refuse], "value to refuse", ROUND ( [Value to refuse], 2 ),
        "lots to refuse today", [Lots to refuse now], "accepted units not used", [Accepted units not used],
        "units that can ship", [Units that can ship], "planned demand", [Planned demand], "demand covered", [Demand covered], "demand short", [Demand short],
        "open SCO issues", [Open SCO issues], "SCO KPI units at risk", [SCO KPI units at risk],
        "SCO KPI expiring share", ROUND ( [SCO KPI expiring share], 6 ) )""",
    "products": """EVALUATE SUMMARIZECOLUMNS ( Products[Product], "stock", [Units in stock], "risk", [Units at risk], "lots", [Lots at risk],
        "arriving", [Units arriving], "short", [Demand short], "kpi", [SCO KPI units at risk] )""",
    "next lots": "EVALUATE SELECTCOLUMNS ( Products, Products[Product ID], Products[Next lot], Products[Next lot expires], Products[Next lot days left] )",
    "suppliers": """EVALUATE SUMMARIZECOLUMNS ( Suppliers[Supplier], "trucks", [Trucks on the way], "past the promise", [Trucks past the promised date], "past the ETA", [Trucks past their ETA], "lots", [Lots arriving],
        "units", [Units arriving], "refuse lots", [Lots to refuse], "refuse units", [Units to refuse] )""",
    "refused lots": """EVALUATE SELECTCOLUMNS ( FILTER ( 'Lots on the way', 'Lots on the way'[Verdict] = "Refuse" ), 'Lots on the way'[Lot number],
        "units", 'Lots on the way'[Units], "left", 'Lots on the way'[Days left at arrival], "issue", RELATED ( 'SCO issues'[Status] ) )""",
    "lots at risk": """EVALUATE SELECTCOLUMNS ( FILTER ( Stock, Stock[Outcome] <> "Used in time" ), Stock[Lot], "units", Stock[Units], "what", Stock[What to do],
        "issue", RELATED ( 'SCO issues'[Status] ) )""",
    "headlines": """EVALUATE ROW ( "goods in", [Goods in headline], "stock", [Stock headline], "supplier", [Supplier headline], "product", [Product headline] )""",
}


def n(x):
    return f"{x:,}"


def requests(api):
    """what Power BI asks for (record.py saves the answers for a machine without Docker)"""
    page = "?limit=500&offset=0"
    parts = [i["productId"] for i in api("/fefo/api/v1/items" + page)["items"] if i["kind"] == "part"]
    return ["/fefo/api/v1/as-of", "/fefo/api/v1/expiry-risk" + page, "/fefo/api/v1/expiry-risk/products" + page, "/fefo/api/v1/despatch-advices" + page] \
        + [f"/fefo/api/v1/items/{p}/lots{page}" for p in parts] \
        + [f"/api/SC/scdata/v1/issues?pageSize=1000&pageIndex={i}" for i in (0, 1)] \
        + [f"/api/SC/scbi/v1/kpi/values/{k}?expandDimension=product" for k in ("FEFOUnitsAtRisk", "FEFOExpiringUnitsPct")]


def expected(api):
    """api(path) -> decoded JSON of one GET request; returns {query: rows as Power BI must answer them} and the facts for the story"""

    def every(path):
        out, offset = [], 0
        while offset is not None:
            a = api(f"{path}?limit=500&offset={offset}")
            out += a["items"]
            offset = a["page"]["nextOffset"]
        return out

    items = [i for i in every("/fefo/api/v1/items") if i["kind"] == "part"]
    risk = every("/fefo/api/v1/expiry-risk")
    summary = api("/fefo/api/v1/expiry-risk?limit=1")["summary"]
    plan = every("/fefo/api/v1/expiry-risk/products")
    advices = every("/fefo/api/v1/despatch-advices")
    lots = [(a, l) for a in advices for l in a["lots"]]
    refused = [(a, l) for a, l in lots if l["verdict"] == "refuse"]
    issues = {i["uid"]: i for i in api("/api/SC/scdata/v1/issues?pageSize=1000")}
    kpi = lambda k: api(f"/api/SC/scbi/v1/kpi/values/{k}")["values"][0]
    part = api("/api/SC/scbi/v1/kpi/values/FEFOExpiringUnitsPct")["values"][0]["details"]
    by_product = {v["label"]: v["value"] for v in api("/api/SC/scbi/v1/kpi/values/FEFOUnitsAtRisk?expandDimension=product")["values"]}
    stock = sum(i["stock"]["units"] for i in items)
    at_risk = sum(r["atRisk"] for r in risk)
    reason = lambda k: sum(r["atRisk"] for r in risk if r["reason"] == k)
    # three figures SCO computes itself must agree with the application's
    assert kpi("FEFOUnitsAtRisk")["value"] == at_risk == summary["unitsAtRisk"], "SCO's KPI FEFOUnitsAtRisk and the API differ"
    assert kpi("FEFOExpiredUnits")["value"] == reason("expired"), "SCO's KPI FEFOExpiredUnits and the API differ"
    assert kpi("FEFOUnitsNotUsedInTime")["value"] == reason("notUsedInTime"), "SCO's KPI FEFOUnitsNotUsedInTime and the API differ"

    past_eta = [a for a in advices if a["overdueDays"] > 0]
    past_promise = {a["id"]: max(0, (date.fromisoformat(a["asOf"]) - date.fromisoformat(a["promisedDelivery"])).days) for a in advices}
    late = sum(n > 0 for n in past_promise.values())
    # the application counts the trucks past the promised date, the trucks past their ETA and the lots to refuse itself (since 1.2.0)
    said = api("/fefo/api/v1/despatch-advices?limit=500&offset=0")["summary"]
    for name, mine in (("pastPromisedShipments", late), ("overdueShipments", len(past_eta)), ("refusedLots", len(refused))):
        assert said.get(name, mine) == mine, f"{name}: the application says {said[name]}, its documents {mine}"
    value = sum(l.get("value") or 0 for _, l in refused)
    short = sum(p["shortage"] for p in plan)
    by_supplier = defaultdict(lambda: [0] * 7)
    for a in advices:
        s = by_supplier[a["supplier"]["name"]]
        s[0] += 1
        s[1] += past_promise[a["id"]] > 0
        s[2] += a["overdueDays"] > 0
        for l in a["lots"]:
            s[3] += 1
            s[4] += l["quantity"]
            if l["verdict"] == "refuse":
                s[5] += 1
                s[6] += l["quantity"]
    do = {"writeOff": "Write off", "donate": "Donate", "markdown": "Mark down", "pullForward": "Promote"}
    want = {
        "totals": [[stock, at_risk, len(risk), reason("expired"), reason("tooSoonToShip"), reason("notUsedInTime"), stock - at_risk, round(at_risk / stock, 6),
                    len(advices), late, len(past_eta), max(past_promise.values()),
                    len(lots), sum(l["quantity"] for _, l in lots), len(refused), sum(l["quantity"] for _, l in refused), round(value, 2) or None,
                    sum(a["expectedArrival"] == a["asOf"] for a, _ in refused),
                    sum(l["plan"]["atRisk"] for _, l in lots if l["verdict"] == "accept" and l["plan"]),
                    sum(i["stock"]["pickableUnits"] for i in items), sum(p["demand"] for p in plan), sum(p["used"] for p in plan), short,
                    sum(i["status"] == "open" for i in issues.values()), at_risk, round(part["rawValue"] / part["baseValue"], 6)]],
        "products": [[i["name"], i["stock"]["units"], sum(r["atRisk"] for r in risk if r["productId"] == i["productId"]) or None,
                      sum(r["productId"] == i["productId"] for r in risk) or None,
                      sum(l["quantity"] for _, l in lots if l["productId"] == i["productId"]) or None,
                      next(p["shortage"] for p in plan if p["productId"] == i["productId"]), by_product[i["name"]]] for i in items],
        "next lots": [[i["productId"]] + next_lot(api, i["productId"]) for i in items],
        "suppliers": [[k, v[0], v[1] or None, v[2] or None, v[3], v[4], v[5] or None, v[6] or None] for k, v in by_supplier.items()],
        "refused lots": [[l["lotNumber"], l["quantity"], l["daysLeftAtArrival"], issues[l["issueUid"]]["status"]] for _, l in refused],
        "lots at risk": [[r["lot"], r["atRisk"], do[r["action"]], issues[r["issueUid"]]["status"]] for r in risk],
        "headlines": [[f"Refuse {len(refused)} lots at the dock: they arrive too old to ship",
                       f"{n(at_risk)} of {n(stock)} units get too old to ship",
                       f"All suppliers: {late} trucks past the promised date, {len(refused)} lots to refuse",
                       "Choose a product to see which lot goes out next"]],
    }
    supplier = max(by_supplier, key=lambda k: by_supplier[k][6])
    product = max(items, key=lambda i: i["stock"]["units"])
    facts = {"headlines": want["headlines"][0], "supplier": [supplier] + by_supplier[supplier],
             "product": [product["name"], product["stock"]["units"], next_lot(api, product["productId"])[0]]}
    facts["trucks of"] = {k: f"with {v[3]} lots, {n(v[4])} units" for k, v in by_supplier.items()}
    return want, facts


def next_lot(api, product):
    """the picker's own endpoint, which the report does not use"""
    l = api(f"/fefo/api/v1/items/{product}/next-lot")["lot"]
    return [l["lot"], l["expirationDate"], l["daysLeft"]]


def story(d, facts):
    """clicks through the report like Sam, takes the pictures, and checks that the pages follow the clicks; returns what did not"""
    problems = []

    def see(where, *texts):
        missing = d.shows(*texts)
        print(("ok    " if not missing else "FAIL  ") + where + ": " + (" | ".join(texts) if not missing else f"missing {missing}"))
        problems.extend(missing)

    d.page("Goods in")
    see("Goods in", facts["headlines"][0])
    d.canvas_picture("1-goods-in")
    d.window_picture("window")
    name, trucks, late, _, lots, units, refuse, refuse_units = facts["supplier"]
    d.bar("Units to refuse, by supplier").click()
    d.settle()
    see("click on " + name, f"{name}: refuse {refuse} lots at the dock", f"of {lots} on the way; {n(refuse_units)} units")
    d.canvas_picture("1-goods-in-one-supplier")
    d.press_button("See the trucks of this supplier")
    see("button to the supplier page", f"{name}: {late} truck{'' if late == 1 else 's'} past the promised date, {refuse} lots to refuse", f"with {lots} lots, {n(units)} units")
    d.canvas_picture("3-supplier")
    d.press_button("Show all suppliers")             # after a drill-through the selector offers only the one item until this button is pressed
    other = d.choose(name)
    see("the selector after 'Show all suppliers'", f"{other}:", f"{facts['trucks of'].get(other)}")
    d.page("Expiring stock")
    see("Expiring stock", facts["headlines"][1])
    d.canvas_picture("2-expiring-stock")
    product, in_stock, lot = facts["product"]
    d.drill(d.bar("What becomes of the units in stock"), "Product")
    see("drill through to " + product, f"{product}: take lot {lot} next", n(in_stock))
    d.canvas_picture("4-product")
    d.press_button("Show all products")             # after a drill-through the selector offers only the one item until this button is pressed
    other = d.choose(product)
    see("the selector after 'Show all products'", f"{other}:")
    d.page("Goods in")
    return problems
