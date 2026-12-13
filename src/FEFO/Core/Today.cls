Include %occInclude

/// What to do today: the four answers of the home page, in its order.
/// <ol>
/// <li>refuse: the lots on the way that would arrive too old to ship (<class>FEFO.Inbound.GoodsIn</class>);</li>
/// <li>pull: the expired lots still in stock;</li>
/// <li>lastDays: the lots that can be picked until today or tomorrow and that the demand plan will not use up;</li>
/// <li>order: the part the demand plan runs short of first, the trucks on the way counted.</li>
/// </ol>
/// The last three come from the expiry simulation (<class>FEFO.Risk.Simulation</class>). Each answer is one
/// instruction, one line of figures and the page that shows the lots, for one as-of date and the 21-day rule.
Class FEFO.Core.Today
{

/// {asOf, minShelfLifeDays, answers: [{id, title, detail, page, and the figures behind the text}]}
ClassMethod Answers(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(FEFO.AsOf).Date(asOf), minDays = ##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS
	set risk = ##class(FEFO.Risk.Simulation).Run(asOf, minDays)
	set answers = []
	do answers.%Push(..Refuse(asOf, minDays))
	do answers.%Push(..Pull(risk))
	do answers.%Push(..LastDays(risk))
	do answers.%Push(..Order(risk))
	quit {"asOf":(asOf), "minShelfLifeDays":(minDays), "answers":(answers)}
}

/// The lots to refuse at the dock, their value at the purchase price, and how many of them can arrive today
/// because the estimated arrival (ETA) of their truck is the as-of date or earlier. The delivery notes that the install
/// loads are generated for this entry: while any of them is for a shipment on the way, the answer says so (the goods-in
/// page goes by the same mark, their source).
ClassMethod Refuse(asOf As %String, minDays As %Integer) As %DynamicObject
{
	set answer = {"id":"refuse", "title":"", "detail":"", "page":"goods-in.html", "lots":0, "units":0, "refusedValue":0}
	do answer.%Set("currency", "", "null")
	set answer.arrivingToday = 0, shipments = 0, whose = ""
	set iter = ##class(FEFO.Inbound.GoodsIn).List(asOf, minDays).%GetIterator()
	while iter.%GetNext(.k, .check) {
		if 'check.incoming continue
		set shipments = shipments + 1, totals = check.summary
		if $extract(check.source, 1, 5) = "file:" set whose = " The delivery notes are this entry's own examples."
		set answer.lots = answer.lots + totals.refusedLots, answer.units = answer.units + totals.refusedUnits
		do ##class(FEFO.Inbound.GoodsIn).AddValue(answer, totals.refusedValue, totals.currency)
		if check.expectedArrival = asOf set answer.arrivingToday = answer.arrivingToday + totals.refusedLots
	}
	if 'answer.lots {
		set answer.title = "No lot to refuse at the dock"
		set answer.detail = $select(shipments:"Every lot on the "_..Count(shipments, "shipment")_" on the way arrives with more than "_minDays_" days left."_whose, 1:"No delivery note of a shipment on the way has been received.")
		quit answer
	}
	set answer.title = "Refuse "_..Count(answer.lots, "lot")_" at the dock"
	set money = $select((answer.currency = "") || (answer.currency = "mixed"):"", 1:", "_##class(FEFO.Core.Text).Money(answer.refusedValue, answer.currency)_" at purchase price,")
	set answer.detail = ..Count(answer.units, "unit")_money_" would arrive too old to ship."
	if answer.arrivingToday set answer.detail = answer.detail_" "_answer.arrivingToday_" of the lots "_$select(answer.arrivingToday = 1:"is on a truck", 1:"are on trucks")_" expected today or already past their ETA."
	set answer.detail = answer.detail_whose
	quit answer
}

/// The expired lots still in stock.
ClassMethod Pull(risk As %DynamicObject) As %DynamicObject
{
	set expired = risk.summary.byReason.expired
	set answer = {"id":"pull", "title":"", "detail":"", "page":"risk.html?reason=expired", "lots":(expired.lots), "units":(expired.units)}
	if expired.lots {
		set answer.title = "Pull "_..Count(expired.lots, "expired lot"), answer.detail = ..Count(expired.units, "unit")_" past their date, still in stock."
	} else {
		set answer.title = "No expired lot to pull", answer.detail = "Every lot in stock is within its date."
	}
	quit answer
}

/// The lots that can still ship, must be picked by tomorrow at the latest, and that the demand plan will not use
/// up: the last day first, then the most units; the first three are named.
ClassMethod LastDays(risk As %DynamicObject) As %DynamicObject
{
	set answer = {"id":"lastDays", "title":"", "detail":"", "page":"risk.html?reason=notUsedInTime", "lots":0, "units":0}
	set iter = risk.lots.%GetIterator()
	while iter.%GetNext(.k, .lot) {
		if lot.reason '= "notUsedInTime" continue
		set days = ..Days(risk, lot.lastPickDate)
		if days > 1 continue
		set answer.lots = answer.lots + 1, answer.units = answer.units + lot.atRisk
		set sorted(days, -lot.atRisk, lot.lotId) = lot
	}
	if 'answer.lots {
		set answer.title = "No lot on its last day", answer.detail = "No lot that the demand plan leaves over has to be picked by tomorrow."
		quit answer
	}
	set answer.title = "Ship or promote "_..Count(answer.lots, "lot")_" by tomorrow", text = ""
	set lots = ##class(FEFO.Util.Sort).Values(.sorted)
	for i = 0:1:$select(answer.lots > 3:2, 1:answer.lots - 1) {
		set lot = lots.%Get(i)
		set text = text_..ShortName(lot.name)_": "_..Count(lot.atRisk, "unit")_", last day "_$select(..Days(risk, lot.lastPickDate) < 1:"today", 1:"tomorrow")_". "
	}
	if answer.lots > 3 set text = text_(answer.lots - 3)_" more. "
	set answer.detail = text_"After that no store takes them."
	quit answer
}

/// The part the plan runs short of first: the units missing within 14 days, then those missing by the end of the plan,
/// each with the units that open purchase orders should bring by then. When the open orders cover the whole gap, they
/// are what to chase.
ClassMethod Order(risk As %DynamicObject) As %DynamicObject
{
	set answer = {"id":"order", "title":"No part to order", "detail":"The stock and the trucks on the way cover the demand plan.", "page":"risk.html#parts", "units":0}
	set iter = risk.products.%GetIterator()
	while iter.%GetNext(.k, .part) {
		if part.firstShortageDate '= "" set sorted(part.firstShortageDate, -part.shortage, part.productId) = part
	}
	if '$data(sorted) quit answer
	set part = ##class(FEFO.Util.Sort).Values(.sorted).%Get(0), soon = risk.horizon.next14DaysTo
	set onOrder = ..OnOrder(part.productId, soon, .onOrderSoon)
	set answer.units = part.shortage, answer.productId = part.productId
	set answer.firstShortageDate = part.firstShortageDate, answer.onOrderUnits = onOrder
	set answer.next14Days = {"to":(soon), "units":(part.shortageNext14Days), "onOrderUnits":(onOrderSoon)}
	set answer.title = $select(onOrder < part.shortage:"Order ", 1:"Chase the open orders for ")_..ShortName(part.name)
	set text = "The demand plan runs short on "_..Date(risk, part.firstShortageDate)_", even with the trucks on the way"
	if part.shortageNext14Days {
		set text = text_": "_..Count(part.shortageNext14Days, "unit")_" missing by "_..Date(risk, soon)_". Open orders should bring "_..Some(onOrderSoon)_" by then"
	}
	set answer.detail = text_". By "_..Date(risk, risk.horizon.to)_": "_##class(FEFO.Core.Text).Units(part.shortage)_" missing, "_..Some(onOrder)_" on order."
	quit answer
}

/// Units of a product on purchase orders that are neither closed nor cancelled, less what shipments already carry.
/// <var>soon</var> returns those of them that were asked for by the date <var>by</var>.
ClassMethod OnOrder(productId As %String, by As %String, Output soon As %Numeric) As %Numeric
{
	set sql = "SELECT l.uid, l.quantity, o.orderStatus, %ODBCOUT(l.requestedDeliveryDate) AS lineDate, %ODBCOUT(o.requestedDeliveryDate) AS orderDate "_
		"FROM SC_Data.PurchaseOrderLine l JOIN SC_Data.PurchaseOrder o ON o.uid = l.purchaseOrderId WHERE l.productId = ?"
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql, productId)
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	while rs.%Next() {
		if $listfind($listbuild("CLOSED", "CANCELLED", "CANCELED"), $zconvert(rs.%Get("orderStatus"), "U")) continue
		set line = rs.%Get("uid"), left(line) = rs.%Get("quantity")
		set requested = $extract($select(rs.%Get("lineDate") '= "":rs.%Get("lineDate"), 1:rs.%Get("orderDate")), 1, 10)
		if (requested '= "") && ($zdateh(requested, 3) <= $zdateh(by, 3)) set early(line) = ""
	}
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT purchaseOrderLineId, quantityShipped FROM SC_Data.SupplyShipmentLine WHERE productId = ? AND purchaseOrderLineId IS NOT NULL", productId)
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	while rs.%Next() {
		set line = rs.%Get("purchaseOrderLineId")
		if $data(left(line)) set left(line) = left(line) - rs.%Get("quantityShipped")
	}
	set units = 0, soon = 0, line = ""
	for {
		set line = $order(left(line), 1, open)
		quit:line=""
		if open <= 0 continue
		set units = units + open
		if $data(early(line)) set soon = soon + open
	}
	quit units
}

/// Days from the as-of date of a simulation to a date.
ClassMethod Days(risk As %DynamicObject, date As %String) As %Integer [ Private ]
{
	quit $zdateh(date, 3) - $zdateh(risk.asOf, 3)
}

ClassMethod Date(risk As %DynamicObject, date As %String) As %String [ Private ]
{
	quit ##class(FEFO.Core.Text).ShortDate(date, ..Days(risk, date))
}

/// A product name without its pack size: "Peppermint Bark (8 oz)" -> "Peppermint Bark".
ClassMethod ShortName(name As %String) As %String [ Private ]
{
	quit $piece(name, " (", 1)
}

/// "1,632", or "none" for 0.
ClassMethod Some(number As %Numeric) As %String [ Private ]
{
	quit $select(number:##class(FEFO.Core.Text).Units(number), 1:"none")
}

ClassMethod Count(number As %Numeric, word As %String) As %String [ Private ]
{
	quit ##class(FEFO.Core.Text).Count(number, word)
}

}
