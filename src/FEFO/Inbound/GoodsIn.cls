Include %occInclude

/// Goods in: the suppliers' despatch advices (OASIS UBL 2.x DespatchAdvice, read by <class>FEFO.Inbound.UBL</class>)
/// checked lot by lot before the goods arrive.
/// <ul>
/// <li>Expected arrival: the estimated delivery date of the document (cac:EstimatedDeliveryPeriod; else SCO's
/// estimatedTimeOfArrival of the shipment), or the as-of date once that date has passed, because such a shipment
/// can arrive any time now.</li>
/// <li>Days left at arrival = expiry date minus expected arrival, in calendar days. A lot with the minimum
/// shelf life (21 days) or fewer left at arrival can never ship to a store: verdict refuse. Every other lot is
/// accepted; it can be picked from its arrival to its last pick day (expiry minus 22 days) and is incoming
/// supply of the expiry simulation (<class>FEFO.Risk.Simulation</class>).</li>
/// <li>Three dates, kept apart: overdueDays counts from the estimated arrival (ETA), daysPastPromised from the date
/// the supplier promised, and daysVersusRequested is the expected arrival minus the date the buyer asked for. Only
/// a promised date that has passed is held against the supplier.</li>
/// <li>Each document is matched with SCO's supply shipment and its lines (supplier, product, quantity). A
/// shipment that SCO shows as delivered, or does not know, does not count as incoming supply.</li>
/// <li>The value of a lot is its quantity at the purchase price: value / quantity of the purchase order line it
/// belongs to (SC_Data.PurchaseOrderLine). Without such a line it has no value.</li>
/// </ul>
/// <class>FEFO.Inbound.Issues</class> raises one SCO issue per refused lot; <class>FEFO.Inbound.Suppliers</class>
/// adds the lots up per supplier.
Class FEFO.Inbound.GoodsIn
{

/// Receive one document (a stream or a string). With <var>dryRun</var> it is only checked. Returns the HTTP
/// status for the API: 201 stored as new, 200 replaced, unchanged or only checked, 400 when the document
/// cannot be used (<var>reply</var> is then the error object, with one detail per problem).
ClassMethod Receive(document, dryRun As %Boolean = 0, source As %String = "api", Output reply As %DynamicObject) As %Integer
{
	set advice = ##class(FEFO.Inbound.UBL).Parse(document, .problems, .text)
	if '$isobject(advice) {
		set reply = ##class(FEFO.API.Errors).Object(400, "invalid_ubl", ##class(FEFO.API.Errors).Summary(problems, "The despatch advice cannot be used: "), problems)
		quit 400
	}
	set outcome = "checked"
	if 'dryRun set outcome = ..Store(advice, text, source)
	set reply = ..Check(advice)
	set reply.received = outcome
	if 'dryRun set reply.source = source
	quit $select(outcome = "created":201, 1:200)
}

/// Store a parsed advice and its lots; the same id replaces the stored one. Returns created, replaced or
/// unchanged (the same document again).
ClassMethod Store(advice As %DynamicObject, text As %String, source As %String) As %String
{
	set hash = ##class(FEFO.Util.Http).SHA256($zconvert(text, "O", "UTF8"))
	set row = ##class(FEFO.Data.DespatchAdvice).AdviceIdIndexOpen(advice.id)
	if $isobject(row) && (row.DocumentSHA256 = hash) quit "unchanged"
	set outcome = $select($isobject(row):"replaced", 1:"created")
	tstart
	try {
		if '$isobject(row) {
			set row = ##class(FEFO.Data.DespatchAdvice).%New()
			set row.AdviceId = advice.id
		}
		set row.UUID = advice.uuid, row.UBLVersion = $extract(advice.ublVersion, 1, 10), row.IssueDate = ..H(advice.issueDate)
		set row.IssueTime = $extract(advice.issueTime, 1, 30)
		set row.SupplierId = advice.supplierId, row.SupplierName = $extract(advice.supplierName, 1, 200)
		set row.SiteId = advice.siteId, row.SiteName = $extract(advice.siteName, 1, 200)
		set row.ShipmentId = advice.shipmentId
		set row.CarrierId = advice.carrierId, row.CarrierName = $extract(advice.carrierName, 1, 200)
		set row.DespatchDate = ..H(advice.despatchDate), row.EstimatedArrival = ..H(advice.estimatedArrival)
		set row.RequestedDelivery = ..H(advice.requestedDelivery), row.PromisedDelivery = ..H(advice.promisedDelivery)
		set orders = "", iter = advice.orderReferences.%GetIterator()
		while iter.%GetNext(.k, .order) { set orders = orders_$select(orders = "":"", 1:",")_order }
		set row.OrderReferences = $extract(orders, 1, 4000)
		set units = 0, iter = advice.lines.%GetIterator()
		while iter.%GetNext(.k, .line) { set units = units + line.quantity }
		set row.Lines = advice.lines.%Size(), row.Units = units
		set row.ReceivedAt = $zdatetime($horolog, 3), row.Source = $extract(source, 1, 200), row.DocumentSHA256 = hash
		do row.Document.Clear()
		$$$ThrowOnError(row.Document.Write(text))
		$$$ThrowOnError(row.%Save())
		set rs = ##class(%SQL.Statement).%ExecDirect(, "DELETE FROM FEFO_Data.DespatchLot WHERE AdviceId = ?", advice.id)
		if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
		set iter = advice.lines.%GetIterator()
		while iter.%GetNext(.k, .line) {
			set lot = ##class(FEFO.Data.DespatchLot).%New()
			set lot.AdviceId = advice.id, lot.LineId = line.lineId, lot.ShipmentId = advice.shipmentId, lot.SiteId = advice.siteId
			set lot.OrderId = line.orderId, lot.OrderLineId = line.orderLineId, lot.ProductId = line.productId
			set lot.ProductName = $extract(line.name, 1, 200), lot.Quantity = line.quantity, lot.UnitCode = $extract(line.unitCode, 1, 10)
			set lot.LotNumber = line.lotNumber, lot.ManufactureDate = ..H(line.manufactureDate), lot.ExpiryDate = ..H(line.expiryDate)
			$$$ThrowOnError(lot.%Save())
		}
		tcommit
	} catch ex {
		trollback 1
		throw ex
	}
	quit outcome
}

/// Remove a stored advice and its lots. Returns 1 when there was one.
ClassMethod Delete(adviceId As %String) As %Boolean
{
	set row = ##class(FEFO.Data.DespatchAdvice).AdviceIdIndexOpen(adviceId)
	if '$isobject(row) quit 0
	set id = row.%Id()
	kill row
	set rs = ##class(%SQL.Statement).%ExecDirect(, "DELETE FROM FEFO_Data.DespatchLot WHERE AdviceId = ?", adviceId)
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	$$$ThrowOnError(##class(FEFO.Data.DespatchAdvice).%DeleteId(id))
	quit 1
}

/// Receive every *.xml file of a folder (the install loads data/own/despatch-advices/ this way).
ClassMethod ReceiveFolder(dir As %String, verbose As %Boolean = 1) As %Status
{
	set sc = $$$OK
	try {
		set dir = ##class(%File).NormalizeDirectory(dir)
		if '##class(%File).DirectoryExists(dir) $$$ThrowStatus($$$ERROR($$$GeneralError, "No folder "_dir))
		set files = ##class(%ResultSet).%New("%File:FileSet")
		$$$ThrowOnError(files.Execute(dir, "*.xml", "Name", 0))
		set count = 0, created = 0, replaced = 0, unchanged = 0, problems = ""
		while files.Next() {
			set path = files.Get("Name"), name = ##class(%File).GetFilename(path)
			set stream = ##class(%Stream.FileBinary).%New()
			$$$ThrowOnError(stream.LinkToFile(path))
			set advice = ##class(FEFO.Inbound.UBL).Parse(stream, .found, .text)
			if '$isobject(advice) {
				set problems = problems_$select(problems = "":"", 1:"; ")_name_": "_##class(FEFO.API.Errors).Summary(found)
				continue
			}
			set outcome = ..Store(advice, text, "file:"_name), count = count + 1
			if outcome = "created" set created = created + 1
			if outcome = "replaced" set replaced = replaced + 1
			if outcome = "unchanged" set unchanged = unchanged + 1
		}
		if verbose write "  ", count, " documents from ", dir, ": ", created, " new, ", replaced, " replaced, ", unchanged, " unchanged", !
		if problems '= "" $$$ThrowStatus($$$ERROR($$$GeneralError, "Despatch advices that cannot be used: "_problems))
		if 'count $$$ThrowStatus($$$ERROR($$$GeneralError, "No despatch advices in "_dir))
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// The goods-in check of one advice (as <class>FEFO.Inbound.UBL</class> reads it, or as stored).
ClassMethod Check(advice As %DynamicObject, asOf As %String = "", minDays As %String = "") As %DynamicObject
{
	set asOf = ##class(FEFO.AsOf).Date(asOf), day = $zdateh(asOf, 3)
	set minDays = $select(minDays = "":##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS, 1:+minDays)
	set sco = ..Shipment(advice.shipmentId), warnings = []
	set eta = $select(advice.estimatedArrival '= "":advice.estimatedArrival, 1:sco.estimatedArrival)
	set requested = $select(advice.requestedDelivery '= "":advice.requestedDelivery, 1:sco.requestedDelivery)
	set promised = $select(advice.promisedDelivery '= "":advice.promisedDelivery, 1:sco.promisedDelivery)
	if eta = "" do warnings.%Push("No estimated delivery date in the document or in SCO: the as-of date is used as the arrival")
	set expected = $select(eta = "":asOf, $zdateh(eta, 3) < day:asOf, 1:eta), arrival = $zdateh(expected, 3)

	set check = {"asOf":(asOf), "minShelfLifeDays":(minDays), "id":(advice.id), "uuid":(advice.uuid), "ublVersion":(advice.ublVersion), "issueDate":(advice.issueDate)}
	set check.supplier = {"id":(advice.supplierId), "name":(advice.supplierName)}
	set check.site = {"id":(advice.siteId), "name":(advice.siteName)}
	set check.shipmentId = advice.shipmentId
	if advice.carrierId '= "" {
		set check.carrier = {"id":(advice.carrierId), "name":(advice.carrierName)}
	} else {
		do check.%Set("carrier", "", "null")
	}
	do ..SetDate(check, "despatchDate", advice.despatchDate), ..SetDate(check, "estimatedArrival", eta)
	do ..SetDate(check, "requestedDelivery", requested), ..SetDate(check, "promisedDelivery", promised)
	set check.expectedArrival = expected
	set check.overdueDays = ..DaysPast(eta, day), check.daysPastPromised = ..DaysPast(promised, day)
	if requested '= "" {
		set check.daysVersusRequested = arrival - $zdateh(requested, 3)
		set check.timing = $select(check.daysVersusRequested > 0:"late", check.daysVersusRequested < 0:"early", 1:"onTime")
	} else {
		do check.%Set("daysVersusRequested", "", "null")
		set check.timing = "unknown"
	}
	set check.sco = {"status":(sco.status)}
	do check.sco.%Set("shipmentFound", sco.found, "boolean")
	do check.sco.%Set("delivered", sco.delivered, "boolean")
	do check.sco.%Set("supplierMatches", sco.found && (sco.supplierId = advice.supplierId), "boolean")
	if 'sco.found do warnings.%Push("SCO has no supply shipment "_advice.shipmentId_"; its lots are not counted as incoming supply")
	if sco.found && sco.delivered do warnings.%Push("SCO shows shipment "_advice.shipmentId_" as delivered; its lots are not counted as incoming supply")
	if sco.found && (sco.supplierId '= advice.supplierId) do warnings.%Push("The document names supplier "_advice.supplierId_", SCO's shipment "_sco.supplierId)
	do check.%Set("incoming", sco.found && 'sco.delivered, "boolean")

	do ..ShipmentLines(advice.shipmentId, .shipped)
	set lots = [], summary = {"lots":0, "units":0, "acceptedLots":0, "acceptedUnits":0, "refusedLots":0, "refusedUnits":0, "refusedValue":0}
	do summary.%Set("currency", "", "null")
	set standard = (asOf = ##class(FEFO.AsOf).Date()) && (minDays = ##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS)
	set iter = advice.lines.%GetIterator()
	while iter.%GetNext(.k, .line) {
		set info = "", product = ##class(FEFO.Core.Inventory).FindProduct(line.productId, .info)
		if product = "" do warnings.%Push("Line "_line.lineId_": SCO has no product "_line.productId)
		set expiry = $zdateh(line.expiryDate, 3), left = expiry - arrival
		set name = $select(line.name '= "":line.name, $isobject(info):info.name, 1:line.productId)
		set lot = {"lineId":(line.lineId), "lotNumber":(line.lotNumber), "productId":($select(product '= "":product, 1:line.productId)), "name":(name)}
		set lot.quantity = +line.quantity, lot.unitCode = line.unitCode, lot.orderId = line.orderId, lot.orderLineId = line.orderLineId
		do ..SetDate(lot, "manufactureDate", line.manufactureDate)
		set lot.expiryDate = line.expiryDate, lot.daysLeftAtArrival = left
		set lot.lastPickDate = $zdate(expiry - minDays - 1, 3), lot.pickableDays = $select(left > minDays:left - minDays, 1:0)
		set lot.verdict = $select(left <= minDays:"refuse", 1:"accept")
		if left <= 0 {
			set lot.reason = "expiredOnArrival"
		} elseif left <= minDays {
			set lot.reason = "tooShortToShip"
		} else {
			do lot.%Set("reason", "", "null")
		}
		set uid = ""
		if standard && (lot.verdict = "refuse") set uid = $get(^FEFO.Issues("in", ##class(FEFO.Inbound.Issues).Stem(advice.id, line.lineId)))
		if uid '= "" {
			set lot.issueUid = uid
		} else {
			do lot.%Set("issueUid", "", "null")
		}
		// SCO's shipment line for the same purchase order line, with the purchase price of that order line
		set key = line.orderId_"|"_(+line.orderLineId), value = "", currency = ""
		if '$data(shipped(key), scoLine) {
			do warnings.%Push("Line "_line.lineId_": SCO's shipment has no line for order "_line.orderId_" line "_line.orderLineId)
		} else {
			if (product '= "") && ($zconvert($list(scoLine, 1), "U") '= $zconvert(product, "U")) do warnings.%Push("Line "_line.lineId_": SCO's order line is for "_$list(scoLine, 1)_", the document says "_product)
			set sent(key) = $get(sent(key)) + line.quantity
			if $list(scoLine, 3) '= "" set value = +$fnumber($list(scoLine, 3) * line.quantity, "", 2), currency = $list(scoLine, 4)
		}
		if value '= "" {
			set lot.value = value
		} else {
			do lot.%Set("value", "", "null")
		}
		if currency '= "" {
			set lot.currency = currency
		} else {
			do lot.%Set("currency", "", "null")
		}
		do lots.%Push(lot)
		set summary.lots = summary.lots + 1, summary.units = summary.units + lot.quantity
		if lot.verdict = "accept" {
			set summary.acceptedLots = summary.acceptedLots + 1, summary.acceptedUnits = summary.acceptedUnits + lot.quantity
		} else {
			set summary.refusedLots = summary.refusedLots + 1, summary.refusedUnits = summary.refusedUnits + lot.quantity
			do ..AddValue(summary, value, currency)
		}
	}
	set key = ""
	for {
		set key = $order(sent(key), 1, quantity)
		quit:key=""
		if quantity '= $list(shipped(key), 2) do warnings.%Push("Order "_$piece(key, "|", 1)_" line "_$piece(key, "|", 2)_": "_quantity_" units in the document, SCO's shipment line says "_$list(shipped(key), 2))
	}
	set check.summary = summary, check.lots = lots, check.warnings = warnings
	quit check
}

/// Add the value of refused lots to the refusedValue of <var>totals</var>. totals.currency is the currency of that
/// sum: null while nothing with a price has been added, "mixed" when the prices are in several currencies.
ClassMethod AddValue(totals As %DynamicObject, value As %String, currency As %String)
{
	if (value = "") || (currency = "") quit
	set totals.refusedValue = totals.refusedValue + value
	set totals.currency = $select((totals.currency = "") || (totals.currency = currency):currency, 1:"mixed")
}

/// Every stored advice checked, in order of estimated arrival.
ClassMethod List(asOf As %String = "", minDays As %String = "") As %DynamicArray
{
	set checks = []
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM FEFO_Data.DespatchAdvice ORDER BY EstimatedArrival, AdviceId")
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	while rs.%Next() {
		set row = ##class(FEFO.Data.DespatchAdvice).%OpenId(rs.%Get("ID"), 0)
		if '$isobject(row) continue
		do checks.%Push(..Stored(row, asOf, minDays))
	}
	quit checks
}

/// The check of one stored advice, or "" when there is none with this id.
ClassMethod Get(adviceId As %String, asOf As %String = "", minDays As %String = "") As %DynamicObject
{
	set row = ##class(FEFO.Data.DespatchAdvice).AdviceIdIndexOpen(adviceId, 0)
	if '$isobject(row) quit ""
	quit ..Stored(row, asOf, minDays)
}

/// The stored document as received (a stream), or "".
ClassMethod Document(adviceId As %String) As %Stream.Object
{
	set row = ##class(FEFO.Data.DespatchAdvice).AdviceIdIndexOpen(adviceId, 0)
	if '$isobject(row) quit ""
	quit row.Document
}

/// The check of a stored advice, with when and from where it was received.
ClassMethod Stored(row As FEFO.Data.DespatchAdvice, asOf As %String, minDays As %String) As %DynamicObject [ Private ]
{
	set advice = {"id":(row.AdviceId), "uuid":(row.UUID), "ublVersion":(row.UBLVersion), "issueDate":(..D(row.IssueDate)), "issueTime":(row.IssueTime),
		"supplierId":(row.SupplierId), "supplierName":(row.SupplierName), "siteId":(row.SiteId), "siteName":(row.SiteName),
		"shipmentId":(row.ShipmentId), "carrierId":(row.CarrierId), "carrierName":(row.CarrierName),
		"despatchDate":(..D(row.DespatchDate)), "estimatedArrival":(..D(row.EstimatedArrival)),
		"requestedDelivery":(..D(row.RequestedDelivery)), "promisedDelivery":(..D(row.PromisedDelivery)), "lines":[]}
	set sql = "SELECT LineId, OrderId, OrderLineId, ProductId, ProductName, Quantity, UnitCode, LotNumber, ManufactureDate, ExpiryDate FROM FEFO_Data.DespatchLot WHERE AdviceId = ? ORDER BY ID"
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql, row.AdviceId)
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	while rs.%Next() {
		do advice.lines.%Push({"lineId":(rs.%Get("LineId")), "orderId":(rs.%Get("OrderId")), "orderLineId":(rs.%Get("OrderLineId")),
			"productId":(rs.%Get("ProductId")), "name":(rs.%Get("ProductName")), "quantity":(+rs.%Get("Quantity")), "unitCode":(rs.%Get("UnitCode")),
			"lotNumber":(rs.%Get("LotNumber")), "manufactureDate":(..D(rs.%Get("ManufactureDate"))), "expiryDate":(..D(rs.%Get("ExpiryDate")))})
	}
	set check = ..Check(advice, asOf, minDays)
	set check.receivedAt = row.ReceivedAt, check.source = row.Source
	quit check
}

/// The accepted lots of every shipment in transit, as rows for the expiry simulation (JSON):
/// [key, site, product, quantity, expiry date, arrival date, lot number, despatch advice id].
ClassMethod IncomingRows(asOf As %String = "", minDays As %String = "") As %String
{
	set rows = [], checks = ..List(asOf, minDays), iter = checks.%GetIterator()
	while iter.%GetNext(.k, .check) {
		if 'check.incoming continue
		set lots = check.lots.%GetIterator()
		while lots.%GetNext(.j, .lot) {
			if lot.verdict '= "accept" continue
			do rows.%Push([(check.id_"/"_lot.lineId), (check.site.id), (lot.productId), (lot.quantity), (lot.expiryDate), (check.expectedArrival), (lot.lotNumber), (check.id)])
		}
	}
	quit rows.%ToJSON()
}

/// Add to every accepted lot of <var>checks</var> what the expiry simulation (incoming supply included)
/// does with it: plan = {usedByPlan, atRisk, lastPickDate}, null for lots that are not incoming supply.
ClassMethod AddPlan(checks As %DynamicArray, asOf As %String = "", minDays As %String = "")
{
	set minDays = $select(minDays = "":##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS, 1:+minDays)
	set risk = ##class(FEFO.Risk.Simulation).Run(asOf, minDays, "", 1, 1)
	set iter = risk.incoming.%GetIterator()
	while iter.%GetNext(.k, .lot) { set plan(lot.key) = lot }
	set iter = checks.%GetIterator()
	while iter.%GetNext(.k, .check) {
		set lots = check.lots.%GetIterator()
		while lots.%GetNext(.j, .lot) {
			if $data(plan(check.id_"/"_lot.lineId), used) {
				set lot.plan = {"usedByPlan":(used.usedByPlan), "atRisk":(used.atRisk), "lastPickDate":(used.lastPickDate)}
			} else {
				do lot.%Set("plan", "", "null")
			}
		}
	}
}

/// SCO's supply shipment: found, delivered, status, supplierId and its dates (YYYY-MM-DD).
ClassMethod Shipment(uid As %String) As %DynamicObject
{
	set out = {"status":"", "supplierId":"", "estimatedArrival":"", "requestedDelivery":"", "promisedDelivery":""}
	do out.%Set("found", 0, "boolean"), out.%Set("delivered", 0, "boolean")
	if uid = "" quit out
	set sql = "SELECT supplierId, ""status"" AS shipmentStatus, %ODBCOUT(estimatedTimeOfArrival) AS eta, %ODBCOUT(requestedTimeOfArrival) AS requested, "_
		"%ODBCOUT(committedTimeOfArrival) AS committed, %ODBCOUT(actualTimeOfArrival) AS arrived FROM SC_Data.SupplyShipment WHERE uid = ?"
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql, uid)
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	if 'rs.%Next() quit out
	set out.status = rs.%Get("shipmentStatus"), out.supplierId = rs.%Get("supplierId")
	set out.estimatedArrival = $extract(rs.%Get("eta"), 1, 10), out.requestedDelivery = $extract(rs.%Get("requested"), 1, 10)
	set out.promisedDelivery = $extract(rs.%Get("committed"), 1, 10)
	do out.%Set("found", 1, "boolean")
	do out.%Set("delivered", (rs.%Get("arrived") '= "") || ($zconvert(out.status, "U") = "DELIVERED"), "boolean")
	quit out
}

/// SCO's lines of a supply shipment: <var>lines</var>(purchase order id|line number) = $lb(product, quantity
/// shipped, purchase price per unit, currency). The price is value / quantity of the purchase order line, or ""
/// when SCO has no such line or no value for it.
ClassMethod ShipmentLines(uid As %String, Output lines) [ Private ]
{
	kill lines
	if uid = "" quit
	set sql = "SELECT l.purchaseOrderId, l.purchaseOrderLineNumber, l.productId, l.quantityShipped, p.""value"" AS lineValue, p.quantity AS lineQuantity, p.valueCurrency "_
		"FROM SC_Data.SupplyShipmentLine l LEFT JOIN SC_Data.PurchaseOrderLine p ON p.uid = l.purchaseOrderLineId WHERE l.supplyShipmentId = ?"
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql, uid)
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	while rs.%Next() {
		set price = $select((rs.%Get("lineValue") = "") || (rs.%Get("lineQuantity") <= 0):"", 1:rs.%Get("lineValue") / rs.%Get("lineQuantity"))
		set lines(rs.%Get("purchaseOrderId")_"|"_(+rs.%Get("purchaseOrderLineNumber"))) = $listbuild(rs.%Get("productId"), +rs.%Get("quantityShipped"), price, rs.%Get("valueCurrency"))
	}
}

/// Days since a YYYY-MM-DD date passed, on the $HOROLOG day <var>day</var>; 0 when it has not passed or is not known.
ClassMethod DaysPast(date As %String, day As %Integer) As %Integer [ Private ]
{
	quit $select(date = "":0, $zdateh(date, 3) < day:day - $zdateh(date, 3), 1:0)
}

/// Set a YYYY-MM-DD field, or null when there is no date.
ClassMethod SetDate(object As %DynamicObject, field As %String, value As %String) [ Private ]
{
	if value = "" {
		do object.%Set(field, "", "null")
	} else {
		do object.%Set(field, value)
	}
}

/// $HOROLOG day of a YYYY-MM-DD date, or "".
ClassMethod H(date As %String) As %String [ Private ]
{
	quit $select(date = "":"", 1:$zdateh(date, 3))
}

/// YYYY-MM-DD of a $HOROLOG day, or "".
ClassMethod D(day As %String) As %String [ Private ]
{
	quit $select(day = "":"", 1:$zdate(day, 3))
}

}
