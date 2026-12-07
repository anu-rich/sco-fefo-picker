/// Expiry risk: a FEFO simulation of SCO's demand plan, exploded through the BOM, in Embedded Python.
/// The rows come from SC_Data (ProductInventory, DemandPlan, BOM, Product, InventoryThreshold) and, as incoming
/// supply, from the lots that goods in accepts on the suppliers' despatch advices
/// (<class>FEFO.Inbound.GoodsIn</class>); the model is in python/fefo_risk.py, which explains it step by step.
Class FEFO.Risk.Simulation
{

/// Run the simulation and return the result as a dynamic object: asOf, minShelfLifeDays, demandFactor, site,
/// horizon, summary, lots (every lot in stock, the lots at risk first, most urgent first), incoming (the lots on
/// the way, in arrival order) and products. <var>incoming</var> 0 leaves the lots on the way out (what if
/// nothing arrives).
ClassMethod Run(asOf As %String = "", minDays As %Integer = 21, site As %String = "", factor As %Numeric = 1, incoming As %Boolean = 1) As %DynamicObject
{
	set asOf = ##class(FEFO.AsOf).Date(asOf)
	set rows = $select(incoming:##class(FEFO.Inbound.GoodsIn).IncomingRows(asOf, +minDays), 1:"[]")
	quit {}.%FromJSON(..RunJSON(asOf, +minDays, site, +factor, ##class(FEFO.Setup).Home()_"python/", rows))
}

/// The simulation itself, as JSON text. <var>incoming</var> is a JSON array of incoming lots:
/// [key, site, product, quantity, expiry date, arrival date, lot number, despatch advice id].
ClassMethod RunJSON(asOf As %String, minDays As %Integer, site As %String, factor As %Numeric, folder As %String, incoming As %String) As %String [ Language = python ]
{
    import json
    import sys
    import iris
    if folder not in sys.path:
        sys.path.insert(0, folder)
    import fefo_risk

    def rows(sql):
        return [list(row) for row in iris.sql.exec(sql)]

    lots = rows("SELECT uid, siteLocationId, productId, quantity, quantityReserved, %ODBCOUT(expirationDate) "
                "FROM SC_Data.ProductInventory")
    plan = rows("SELECT locationId, productId, %ODBCOUT(startDate), timeFrameDays, quantity FROM SC_Data.DemandPlan")
    bom = rows("SELECT productId, itemId, quantity, isAlternate, %ODBCOUT(effectiveStartDate), "
               "%ODBCOUT(effectiveEndDate), uid FROM SC_Data.BOM")
    products = rows("SELECT uid, name FROM SC_Data.Product")
    thresholds = rows("SELECT siteLocationId, productId, quantityLowerThreshold, quantityUpperThreshold "
                      "FROM SC_Data.InventoryThreshold")
    arriving = json.loads(incoming) if incoming else []
    result = fefo_risk.run(lots, plan, bom, products, thresholds, asOf, int(minDays), site or None, float(factor),
                           arriving)
    return json.dumps(result)
}

}
