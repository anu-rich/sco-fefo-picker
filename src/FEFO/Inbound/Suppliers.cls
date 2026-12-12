Include %occInclude

/// The suppliers as goods in sees them: who keeps the promised date, whose trucks are past it or past their ETA, and
/// whose lots arrive too old to ship.
/// <ul>
/// <li>Deliveries: the supply shipments SCO shows as arrived. Late means more than 8 hours after the time the
/// supplier promised (committedTimeOfArrival). That is the limit of SCO's own cube SupplyShipmentCube, so the
/// Business KPI FEFOSupplierLatePromisedPct, which reads that cube, counts the same late deliveries.</li>
/// <li>Shipments on the way, those past their estimated arrival (overdueShipments), those past the date the supplier
/// promised (pastPromisedShipments), and the lots to refuse with their value: the goods-in check of the despatch
/// advices (<class>FEFO.Inbound.GoodsIn</class>) for the as-of date and the shelf-life rule.</li>
/// </ul>
Class FEFO.Inbound.Suppliers
{

/// A delivery up to this many minutes after the promised time is on time.
Parameter TOLERANCEMINUTES = 480;

/// One entry per supplier with a delivery or a shipment on the way, the most value to refuse first.
/// <var>total</var> returns the same figures for all suppliers together.
ClassMethod List(asOf As %String = "", minDays As %String = "", Output total As %DynamicObject) As %DynamicArray
{
	set total = ..Entry()
	set rs = ..Query("SELECT uid, name FROM SC_Data.Supplier")
	while rs.%Next() { set entry(rs.%Get("uid")) = ..Entry(rs.%Get("uid"), rs.%Get("name")) }

	// deliveries against the promised time
	set rs = ..Query("SELECT supplierId, DATEDIFF('mi', committedTimeOfArrival, actualTimeOfArrival) AS minutesLate FROM SC_Data.SupplyShipment "_
		"WHERE supplierId IS NOT NULL AND actualTimeOfArrival IS NOT NULL AND committedTimeOfArrival IS NOT NULL")
	while rs.%Next() {
		set id = rs.%Get("supplierId"), late = (rs.%Get("minutesLate") > ..#TOLERANCEMINUTES)
		if '$data(entry(id)) set entry(id) = ..Entry(id)
		for row = entry(id), total {
			set row.deliveries = row.deliveries + 1
			if late {
				set row.late = row.late + 1
			} else {
				set row.onTime = row.onTime + 1
			}
		}
	}

	// shipments on the way and the lots to refuse
	set iter = ##class(FEFO.Inbound.GoodsIn).List(asOf, minDays).%GetIterator()
	while iter.%GetNext(.k, .check) {
		set id = check.supplier.id
		if 'check.incoming || (id = "") continue
		if '$data(entry(id)) set entry(id) = ..Entry(id, check.supplier.name)
		for row = entry(id), total {
			set row.shipmentsInTransit = row.shipmentsInTransit + 1
			if check.overdueDays set row.overdueShipments = row.overdueShipments + 1
			if check.daysPastPromised set row.pastPromisedShipments = row.pastPromisedShipments + 1
			set row.refusedLots = row.refusedLots + check.summary.refusedLots
			set row.refusedUnits = row.refusedUnits + check.summary.refusedUnits
			do ##class(FEFO.Inbound.GoodsIn).AddValue(row, check.summary.refusedValue, check.summary.currency)
		}
	}

	do ..Share(total)
	set id = ""
	for {
		set id = $order(entry(id), 1, row)
		quit:id=""
		if 'row.deliveries && 'row.shipmentsInTransit continue
		do ..Share(row)
		set sorted(-row.refusedValue, -row.refusedUnits, -row.pastPromisedShipments, id) = row
	}
	quit ##class(FEFO.Util.Sort).Values(.sorted)
}

/// An entry with nothing counted yet. Without an id it is the total.
ClassMethod Entry(id As %String = "", name As %String = "") As %DynamicObject [ Private ]
{
	set entry = {}
	if id '= "" set entry.supplierId = id, entry.name = $select(name '= "":name, 1:id)
	set entry.deliveries = 0, entry.onTime = 0, entry.late = 0
	do entry.%Set("onTimePercent", "", "null")
	set entry.shipmentsInTransit = 0, entry.overdueShipments = 0, entry.pastPromisedShipments = 0
	set entry.refusedLots = 0, entry.refusedUnits = 0, entry.refusedValue = 0
	do entry.%Set("currency", "", "null")
	quit entry
}

/// The share of the deliveries that came on time, with two decimals; it stays null without a delivery.
ClassMethod Share(entry As %DynamicObject) [ Private ]
{
	if entry.deliveries set entry.onTimePercent = +$fnumber(100 * entry.onTime / entry.deliveries, "", 2)
}

ClassMethod Query(sql As %String) As %SQL.StatementResult [ Private ]
{
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	quit rs
}

}
