Include %occInclude

/// Implementation of the FEFO Picker API: one class method per operationId of <class>FEFO.API.spec</class>.
/// The generated dispatch class FEFO.API.disp calls these methods after <class>FEFO.API.DispatchBase</class>
/// has checked the request against the contract, so the values read here are already valid. Each method
/// returns a dynamic object, written as JSON; errors use the one shape of <class>FEFO.API.Errors</class>.
Class FEFO.API.impl Extends %REST.Impl [ ProcedureBlock ]
{

/// Internal errors are reported without their detail.
Parameter ExposeServerExceptions = 0;

/// Errors raised by the generated dispatch class get the same shape as every other error.
ClassMethod %ReportRESTError(statusCode As %String, sc As %Status, exposeServerExceptions As %Boolean = 0)
{
	set status = +statusCode
	if status < 400 set status = 500
	set code = $case(status, 400:"invalid_parameter", 401:"unauthorized", 404:"not_found", 405:"method_not_allowed", 406:"not_acceptable", 415:"unsupported_media_type", :"internal_error")
	if status >= 500 {
		set message = "Unexpected error"_$select(exposeServerExceptions:": "_$system.Status.GetErrorText(sc), 1:"")
	} else {
		set message = $system.Status.GetErrorText(sc)
	}
	do ..%SetStatusCode(##class(FEFO.API.Errors).StatusLine(status))
	do ..%SetContentType("application/json")
	do ..%WriteResponse(##class(FEFO.API.Errors).Object(status, code, message))
}

// ---- Today ----

/// GET /today: what to do today, the answers of the home page.
ClassMethod getToday(asOf As %String) As %DynamicObject
{
	try {
		return ##class(FEFO.Core.Today).Answers(..AsOf())
	} catch ex {
		return ..Unexpected(ex)
	}
}

// ---- Inventory ----

/// GET /items
ClassMethod listItems(asOf As %String, minShelfLifeDays As %Integer, site As %String, q As %String, kind As %String, limit As %Integer, offset As %Integer) As %DynamicObject
{
	try {
		set asOf = ..AsOf(), minDays = ..MinDays(), site = ..Query("site"), kind = ..Query("kind", "all")
		set count = ##class(FEFO.Core.Items).Ids(..Query("q"), .ids)
		set all = []
		for i = 1:1:count {
			set item = ##class(FEFO.Core.Items).Item(ids(i), asOf, minDays, site)
			if '$isobject(item) || ((kind '= "all") && (item.kind '= kind)) continue
			do all.%Push(item)
		}
		set reply = {"asOf":(asOf), "minShelfLifeDays":(minDays)}
		do ..PageOf(all, reply)
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// GET /items/{id}
ClassMethod getItem(id As %String, asOf As %String, minShelfLifeDays As %Integer, site As %String) As %DynamicObject
{
	try {
		set item = ##class(FEFO.Core.Items).Item($get(id), ..AsOf(), ..MinDays(), ..Query("site"))
		if '$isobject(item) return ..ItemNotFound($get(id))
		return item
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// GET /items/{id}/lots
ClassMethod listItemLots(id As %String, asOf As %String, minShelfLifeDays As %Integer, site As %String, pickable As %String, limit As %Integer, offset As %Integer) As %DynamicObject
{
	try {
		set product = ##class(FEFO.Core.Inventory).FindProduct($get(id), .info)
		if product = "" return ..ItemNotFound($get(id))
		set asOf = ..AsOf(), minDays = ..MinDays(), which = ..Query("pickable", "all")
		set count = ##class(FEFO.Core.Inventory).Lots(product, asOf, minDays, ..Query("site"), .lots)
		set all = []
		for i = 1:1:count {
			if (which = "yes") && 'lots(i).pickable continue
			if (which = "no") && lots(i).pickable continue
			do all.%Push(lots(i))
		}
		set reply = {"asOf":(asOf), "minShelfLifeDays":(minDays), "item":{"productId":(product), "name":(info.name)}}
		do ..PageOf(all, reply)
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

// ---- Picking ----

/// GET /items/{id}/next-lot
ClassMethod getNextLot(id As %String, asOf As %String, minShelfLifeDays As %Integer, site As %String) As %DynamicObject
{
	try {
		set product = ##class(FEFO.Core.Inventory).FindProduct($get(id), .info)
		if product = "" return ..ItemNotFound($get(id))
		set asOf = ..AsOf(), minDays = ..MinDays(), site = ..Query("site")
		set count = ##class(FEFO.Core.Inventory).Lots(product, asOf, minDays, site, .lots)
		set chosen = 0, skippedLots = 0, skippedUnits = 0, expired = 0, tooSoon = 0, laterLots = 0, laterUnits = 0
		for i = 1:1:count {
			set lot = lots(i)
			if lot.pickable {
				if 'chosen {
					set chosen = i
				} else {
					set laterLots = laterLots + 1, laterUnits = laterUnits + lot.available
				}
				continue
			}
			if lot.skipReason = "noStock" continue
			set skippedLots = skippedLots + 1, skippedUnits = skippedUnits + lot.available
			if lot.skipReason = "expired" set expired = expired + 1
			if lot.skipReason = "tooSoonToShip" set tooSoon = tooSoon + 1
		}
		if 'chosen {
			set details = []
			if ##class(FEFO.Core.Inventory).Components(product, asOf, .parts) {
				set message = product_" is a kit built from parts and has no lots of its own; POST /pick-plans with it to get the lots of its parts"
				for c = 1:1:$order(parts(""), -1) {
					do details.%Push({"in":"data", "name":($list(parts(c), 1)), "message":("component, "_$list(parts(c), 2)_" per kit")})
				}
			} else {
				set message = "No lot of "_product_" can be picked on "_asOf_" with more than "_minDays_" days of shelf life left"
				if expired do details.%Push({"in":"data", "message":(expired_" lot(s) with stock are expired")})
				if tooSoon do details.%Push({"in":"data", "message":(tooSoon_" lot(s) with stock expire within "_minDays_" days")})
				if 'skippedLots do details.%Push({"in":"data", "message":"no lot has stock"})
			}
			return ..Fail(##class(FEFO.API.Errors).Object(404, "no_eligible_lot", message, details))
		}
		set lot = lots(chosen)
		set reply = {"asOf":(asOf), "minShelfLifeDays":(minDays)}
		if site '= "" {
			set reply.site = site
		} else {
			do reply.%Set("site", "", "null")
		}
		set reply.item = {"productId":(product), "name":(info.name)}
		set reply.lot = lot
		set reply.instruction = ##class(FEFO.Core.Text).Instruction("", lot.lot, lot.expirationDate, lot.daysLeft)
		set reply.alsoPickable = {"lots":(laterLots), "units":(laterUnits)}
		set reply.skipped = {"lots":(skippedLots), "units":(skippedUnits), "expired":(expired), "tooSoonToShip":(tooSoon)}
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// POST /pick-plans
ClassMethod createPickPlan(body As %DynamicObject) As %DynamicObject
{
	try {
		set body = ..Body($get(body))
		set plan = ##class(FEFO.Core.Allocator).Plan(body, .error)
		if $isobject(error) return ..Fail(error)
		set allowPartial = $select(body.%IsDefined("allowPartial"):''body.allowPartial, 1:1)
		if 'allowPartial && (plan.status '= "complete") {
			set details = [], iter = plan.shortages.%GetIterator()
			while iter.%GetNext(.k, .short) {
				do details.%Push({"in":"data", "name":(short.productId), "message":("line "_short.line_": "_short.allocated_" of "_short.required_" can be picked, "_short.short_" short")})
			}
			set error = ##class(FEFO.API.Errors).Object(409, "insufficient_stock", "The stock cannot cover every line ("_plan.totals.shortUnits_" units short); nothing was planned because allowPartial is false. error.plan shows what is possible.", details)
			set inner = error.error
			set inner.plan = plan
			return ..Fail(error)
		}
		return plan
	} catch ex {
		return ..Unexpected(ex)
	}
}

// ---- Expiry risk ----

/// GET /expiry-risk
ClassMethod getExpiryRisk(asOf As %String, minShelfLifeDays As %Integer, site As %String, demandFactor As %Numeric, incoming As %Boolean, productId As %String, reason As %String, limit As %Integer, offset As %Integer) As %DynamicObject
{
	try {
		set risk = ..Risk(.standard)
		set product = $zconvert(..Query("productId"), "U"), reasonWanted = ..Query("reason")
		set all = [], iter = risk.lots.%GetIterator()
		while iter.%GetNext(.k, .lot) {
			if lot.reason = "" continue
			if (product '= "") && ($zconvert(lot.productId, "U") '= product) continue
			if (reasonWanted '= "") && (lot.reason '= reasonWanted) continue
			do lot.%Remove("leftAtHorizon")
			set uid = $select(standard:$get(^FEFO.Issues("lot", lot.lotId)), 1:"")
			if uid '= "" {
				set lot.issueUid = uid
			} else {
				do lot.%Set("issueUid", "", "null")
			}
			do all.%Push(lot)
		}
		set reply = ..RiskHead(risk)
		do ..PageOf(all, reply)
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// GET /expiry-risk/products
ClassMethod getExpiryRiskByProduct(asOf As %String, minShelfLifeDays As %Integer, site As %String, demandFactor As %Numeric, incoming As %Boolean, limit As %Integer, offset As %Integer) As %DynamicObject
{
	try {
		set risk = ..Risk()
		set reply = ..RiskHead(risk)
		do ..PageOf(risk.products, reply)
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// POST /expiry-risk/issues: the issues for lots in stock at risk, and under incoming those for the lots on
/// the way to refuse.
ClassMethod syncExpiryRiskIssues(dryRun As %Boolean) As %DynamicObject
{
	try {
		set dry = (..Query("dryRun") = "true")
		set sc = ##class(FEFO.Risk.Issues).Sync(dry, .result)
		if $$$ISOK(sc) set sc = ##class(FEFO.Inbound.Issues).Sync(dry, .inbound)
		if $$$ISERR(sc) {
			return ..Fail(##class(FEFO.API.Errors).Object(502, "sco_api_error", "SCO's issue API did not answer as expected: "_$system.Status.GetErrorText(sc)))
		}
		set result.incoming = inbound
		return result
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// GET /issues/{uid}: the issue as SCO has it now. Only issues that this application raised, so the API shows
/// nothing else of SCO.
ClassMethod getIssue(uid As %String) As %DynamicObject
{
	try {
		set uid = $get(uid), prefix = ##class(FEFO.Risk.Issues).#PREFIX, code = 404
		set issue = $select($extract(uid, 1, $length(prefix)) = prefix:##class(FEFO.Risk.Issues).Issue(uid, .code), 1:"")
		if $isobject(issue) return issue
		if code = 404 return ..Fail(##class(FEFO.API.Errors).Object(404, "issue_not_found", "This application has raised no SCO issue "_uid, [{"in":"path", "name":"uid", "message":("unknown issue "_uid)}]))
		return ..Fail(##class(FEFO.API.Errors).Object(502, "sco_api_error", "SCO's issue API did not answer as expected: HTTP "_code))
	} catch ex {
		return ..Unexpected(ex)
	}
}

// ---- Goods in ----

/// GET /despatch-advices
ClassMethod listDespatchAdvices(asOf As %String, minShelfLifeDays As %Integer, verdict As %String, supplierId As %String, limit As %Integer, offset As %Integer) As %DynamicObject
{
	try {
		set asOf = ..AsOf(), minDays = ..MinDays(), which = ..Query("verdict", "any"), supplier = $zconvert(..Query("supplierId"), "U")
		set checks = ##class(FEFO.Inbound.GoodsIn).List(asOf, minDays)
		do ##class(FEFO.Inbound.GoodsIn).AddPlan(checks, asOf, minDays)
		set summary = {"advices":0, "shipmentsInTransit":0, "overdueShipments":0, "pastPromisedShipments":0, "lots":0, "units":0, "acceptedLots":0, "acceptedUnits":0, "refusedLots":0, "refusedUnits":0, "refusedValue":0}
		do summary.%Set("currency", "", "null")
		set all = [], iter = checks.%GetIterator()
		while iter.%GetNext(.k, .check) {
			set summary.advices = summary.advices + 1
			if check.incoming {
				set summary.shipmentsInTransit = summary.shipmentsInTransit + 1
				if check.overdueDays set summary.overdueShipments = summary.overdueShipments + 1
				if check.daysPastPromised set summary.pastPromisedShipments = summary.pastPromisedShipments + 1
			}
			set totals = check.summary
			set summary.lots = summary.lots + totals.lots, summary.units = summary.units + totals.units
			set summary.acceptedLots = summary.acceptedLots + totals.acceptedLots, summary.acceptedUnits = summary.acceptedUnits + totals.acceptedUnits
			set summary.refusedLots = summary.refusedLots + totals.refusedLots, summary.refusedUnits = summary.refusedUnits + totals.refusedUnits
			do ##class(FEFO.Inbound.GoodsIn).AddValue(summary, totals.refusedValue, totals.currency)
			if (which = "refuse") && 'totals.refusedLots continue
			if (supplier '= "") && ($zconvert(check.supplier.id, "U") '= supplier) continue
			do all.%Push(check)
		}
		set reply = {"asOf":(asOf), "minShelfLifeDays":(minDays), "summary":(summary)}
		do ..PageOf(all, reply)
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// POST /despatch-advices: the body is the UBL document, read from the request content as sent.
ClassMethod receiveDespatchAdvice(body As %Stream.Object, dryRun As %Boolean) As %DynamicObject
{
	try {
		set dry = (..Query("dryRun") = "true")
		set code = ##class(FEFO.Inbound.GoodsIn).Receive(%request.Content, dry, "api", .reply)
		if code >= 400 return ..Fail(reply)
		if 'dry && (reply.received '= "unchanged") set reply.issues = ..SyncIssues()
		do ..%SetStatusCode(##class(FEFO.API.Errors).StatusLine(code))
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// GET /despatch-advices/{id}
ClassMethod getDespatchAdvice(id As %String, asOf As %String, minShelfLifeDays As %Integer) As %DynamicObject
{
	try {
		set check = ##class(FEFO.Inbound.GoodsIn).Get($get(id), ..AsOf(), ..MinDays())
		if '$isobject(check) return ..AdviceNotFound($get(id))
		set checks = []
		do checks.%Push(check)
		do ##class(FEFO.Inbound.GoodsIn).AddPlan(checks, ..AsOf(), ..MinDays())
		return check
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// DELETE /despatch-advices/{id}
ClassMethod deleteDespatchAdvice(id As %String) As %DynamicObject
{
	try {
		if '##class(FEFO.Inbound.GoodsIn).Delete($get(id)) return ..AdviceNotFound($get(id))
		set reply = {"id":($get(id))}
		do reply.%Set("deleted", 1, "boolean")
		set reply.issues = ..SyncIssues()
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// GET /despatch-advices/{id}/document: the stored document (application/xml).
ClassMethod getDespatchAdviceDocument(id As %String) As %Stream.Object
{
	try {
		set document = ##class(FEFO.Inbound.GoodsIn).Document($get(id))
		if '$isobject(document) {
			do ..%SetContentType("application/json")
			return ..AdviceNotFound($get(id))
		}
		do ..%SetContentType("application/xml")
		do document.Rewind()
		return document
	} catch ex {
		do ..%SetContentType("application/json")
		return ..Unexpected(ex)
	}
}

/// GET /suppliers
ClassMethod listSuppliers(asOf As %String, minShelfLifeDays As %Integer, limit As %Integer, offset As %Integer) As %DynamicObject
{
	try {
		set asOf = ..AsOf(), minDays = ..MinDays()
		set suppliers = ##class(FEFO.Inbound.Suppliers).List(asOf, minDays, .total)
		set reply = {"asOf":(asOf), "minShelfLifeDays":(minDays), "summary":(total)}
		do ..PageOf(suppliers, reply)
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

// ---- Inventory summary ----

/// GET /inventory/expiry: lots and units by status, computed in SQL with FEFO.AsOfExpiryStatus (the
/// function the IRIS BI cube uses), with exact percentages of the units in stock, and their value at the purchase price.
ClassMethod getInventoryExpiry(asOf As %String) As %DynamicObject
{
	try {
		set asOf = ..AsOf()
		set statuses = $listbuild("Expired", "TooSoonToShip", "OkToShip", "NoExpiryDate")
		set lots = {}, units = {}, percent = {}, value = {}, currency = "", ptr = 0
		while $listnext(statuses, ptr, status) {
			do lots.%Set(status, 0, "number")
			do units.%Set(status, 0, "number")
			do value.%Set(status, 0, "number")
		}
		do ##class(FEFO.Core.Inventory).PurchasePrices(.prices)
		set sql = "SELECT FEFO.AsOfExpiryStatus(expirationDate, ?) AS expiryStatus, productId, quantity FROM SC_Data.ProductInventory WHERE quantity > 0"
		set rs = ##class(%SQL.Statement).%ExecDirect(, sql, asOf)
		if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
		set total = 0
		while rs.%Next() {
			set status = rs.%Get("expiryStatus")
			do lots.%Set(status, lots.%Get(status) + 1, "number")
			do units.%Set(status, units.%Get(status) + rs.%Get("quantity"), "number")
			set total = total + rs.%Get("quantity")
			set product = $zconvert(rs.%Get("productId"), "U"), price = $select(product = "":"", 1:$get(prices(product)))
			if price = "" continue
			do value.%Set(status, value.%Get(status) + ($list(price, 1) * rs.%Get("quantity")), "number")
			set currency = $select((currency = "") || (currency = $list(price, 2)):$list(price, 2), 1:"mixed")
		}
		set ptr = 0
		while $listnext(statuses, ptr, status) {
			do percent.%Set(status, $select(total:$fnumber(100 * units.%Get(status) / total, "", 2), 1:0), "number")
			do value.%Set(status, +$fnumber(value.%Get(status), "", 2), "number")
		}
		set reply = {"asOf":(asOf), "shipWindowDays":(##class(FEFO.AsOf).ShipWindowDays()), "lots":(lots), "units":(units), "unitsInStock":(total), "percent":(percent), "value":(value)}
		if currency = "" {
			do reply.%Set("currency", "", "null")
		} else {
			set reply.currency = currency
		}
		return reply
	} catch ex {
		return ..Unexpected(ex)
	}
}

// ---- Application ----

/// GET /health
ClassMethod getHealth() As %DynamicObject
{
	set ready = $get(^FEFO.State("ready"))
	set startup = {"finishedAt":(ready)}
	do startup.%Set("ready", ready '= "", "boolean")
	set issues = {}, inbound = {}, advices = 0
	try { set issues = {}.%FromJSON($get(^FEFO.State("issues"), "{}")) } catch {}
	try { set inbound = {}.%FromJSON($get(^FEFO.State("inboundIssues"), "{}")) } catch {}
	try {
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM FEFO_Data.DespatchAdvice")
		if rs.%Next() set advices = +rs.%Get("n")
	} catch {}
	set ipm = {"module":(##class(FEFO.Setup).#APPNAME)}
	do ipm.%Set("registered", ##class(FEFO.Setup).IPMRegistered(), "boolean")
	return {
		"status":"ok",
		"application":(##class(FEFO.Setup).#APPNAME),
		"version":(##class(FEFO.Setup).#VERSION),
		"namespace":($namespace),
		"asOf":(##class(FEFO.AsOf).Date()),
		"dataset":(..DatasetState()),
		"startup":(startup),
		"issues":(issues),
		"inboundIssues":(inbound),
		"despatchAdvices":(advices),
		"ipm":(ipm)
	}
}

/// GET /as-of
ClassMethod getAsOf() As %DynamicObject
{
	return ..AsOfInfo()
}

/// PUT /as-of: change the setting; the as-of cubes are rebuilt and the SCO issues follow.
ClassMethod putAsOf(body As %DynamicObject) As %DynamicObject
{
	try {
		set body = ..Body($get(body))
		set sc = ##class(FEFO.AsOf).Set(body.value, .rebuilt)
		if $$$ISERR(sc) $$$ThrowStatus(sc)
		set info = ..AsOfInfo(), cubes = []
		for i = 1:1:$length(rebuilt, ",") {
			if $piece(rebuilt, ",", i) '= "" do cubes.%Push($piece(rebuilt, ",", i))
		}
		set info.rebuiltCubes = cubes
		set sc = ##class(FEFO.Risk.Issues).Sync(0, .result)
		if $$$ISERR(sc) {
			set info.issues = {"error":($system.Status.GetErrorText(sc))}
		} else {
			set info.issues = {"lotsAtRisk":(result.lotsAtRisk), "opened":(result.opened), "updated":(result.updated), "unchanged":(result.unchanged), "closed":(result.closed), "failed":(result.failed), "failures":(result.failures)}
		}
		set sc = ##class(FEFO.Inbound.Issues).Sync(0, .inbound)
		if $$$ISERR(sc) {
			set info.incomingIssues = {"error":($system.Status.GetErrorText(sc))}
		} else {
			set info.incomingIssues = {"refusedLots":(inbound.refusedLots), "opened":(inbound.opened), "updated":(inbound.updated), "unchanged":(inbound.unchanged), "closed":(inbound.closed), "failed":(inbound.failed), "failures":(inbound.failures)}
		}
		return info
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// GET /dataset
ClassMethod getDataset() As %DynamicObject
{
	set state = ..DatasetState(.tables)
	set source = ##class(FEFO.Data.Contest).Source()
	if $isobject(source) {
		set state.source = source
	} else {
		do state.%Set("source", "", "null")
	}
	set state.tables = tables
	return state
}

/// GET /python
ClassMethod getPython(asOf As %String) As %DynamicObject
{
	try {
		return {}.%FromJSON(##class(FEFO.Py).Info(..AsOf()))
	} catch ex {
		return ..Unexpected(ex)
	}
}

/// GET /openapi.json: the contract this API is generated from and checked against.
ClassMethod getOpenAPI() As %DynamicObject
{
	set doc = ##class(FEFO.API.Contract).Document()
	do doc.info.%Remove("x-ISC_DispatchParent")
	return doc
}

// ---- helpers ----

/// A query parameter as sent (already checked against the contract), or <var>default</var>.
ClassMethod Query(name As %String, default As %String = "") As %String [ Private ]
{
	set value = $get(%request.Data(name, 1))
	return $select(value '= "":value, 1:default)
}

/// The as-of date for this request: ?asOf= or the setting.
ClassMethod AsOf() As %String [ Private ]
{
	return ##class(FEFO.AsOf).Date(..Query("asOf"))
}

/// The minimum shelf life for this request: ?minShelfLifeDays= or 21.
ClassMethod MinDays() As %Integer [ Private ]
{
	return +..Query("minShelfLifeDays", ##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS)
}

/// The request body (the dispatch class passes it; parsed here when it does not).
ClassMethod Body(body) As %DynamicObject [ Private ]
{
	if $isobject(body) return body
	do %request.Content.Rewind()
	return {}.%FromJSON(%request.Content)
}

/// Run the simulation for this request's parameters. <var>standard</var> is 1 when they are the ones the
/// issue sync uses (as-of setting, 21 days, every site, factor 1, lots on the way counted), so the issue uids apply.
ClassMethod Risk(Output standard As %Boolean) As %DynamicObject [ Private ]
{
	set asOf = ..AsOf(), minDays = ..MinDays(), site = ..Query("site"), factor = +..Query("demandFactor", 1)
	set incoming = (..Query("incoming", "true") '= "false")
	set standard = (asOf = ##class(FEFO.AsOf).Date()) && (minDays = ##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS) && (site = "") && (factor = 1) && incoming
	set risk = ##class(FEFO.Risk.Simulation).Run(asOf, minDays, site, factor, incoming)
	do risk.%Set("incomingCounted", incoming, "boolean")
	return risk
}

/// The common head of the risk replies.
ClassMethod RiskHead(risk As %DynamicObject) As %DynamicObject [ Private ]
{
	set reply = {"asOf":(risk.asOf), "minShelfLifeDays":(risk.minShelfLifeDays), "demandFactor":(risk.demandFactor)}
	do reply.%Set("incoming", risk.incomingCounted, "boolean")
	if risk.site '= "" {
		set reply.site = risk.site
	} else {
		do reply.%Set("site", "", "null")
	}
	set reply.horizon = risk.horizon, reply.summary = risk.summary
	return reply
}

/// Put one page of <var>all</var> into <var>reply</var> as items and page, from ?limit= and ?offset=, and
/// set a Link header with rel="next" when there is a next page.
ClassMethod PageOf(all As %DynamicArray, reply As %DynamicObject) [ Private ]
{
	set limit = +..Query("limit", 50), offset = +..Query("offset", 0), total = all.%Size()
	set items = []
	for i = offset:1:offset + limit - 1 {
		quit:i>=total
		do items.%Push(all.%Get(i))
	}
	set reply.items = items
	set page = {"limit":(limit), "offset":(offset), "total":(total)}
	set next = offset + limit
	if next < total {
		set page.nextOffset = next
		set query = "", name = ""
		for {
			set name = $order(%request.Data(name))
			quit:name=""
			if (name = "limit") || (name = "offset") continue
			set query = query_$zconvert(name, "O", "URL")_"="_$zconvert($get(%request.Data(name, 1)), "O", "URL")_"&"
		}
		do ..%SetHeader("Link", "<"_%request.URL_"?"_query_"limit="_limit_"&offset="_next_">; rel=""next""")
	} else {
		do page.%Set("nextOffset", "", "null")
	}
	set reply.page = page
}

/// Set the status of an error object and return it.
ClassMethod Fail(error As %DynamicObject) As %DynamicObject [ Private ]
{
	do ..%SetStatusCode(##class(FEFO.API.Errors).StatusLine(error.error.status))
	do ..%SetContentType("application/json")
	return error
}

ClassMethod AdviceNotFound(id As %String) As %DynamicObject [ Private ]
{
	return ..Fail(##class(FEFO.API.Errors).Object(404, "despatch_advice_not_found", "No despatch advice "_id_" has been received", [{"in":"path", "name":"id", "message":("unknown despatch advice "_id)}]))
}

/// Bring both kinds of SCO issues in line after the lots on the way changed; reports what changed.
ClassMethod SyncIssues() As %DynamicObject [ Private ]
{
	set out = {}
	set sc = ##class(FEFO.Risk.Issues).Sync(0, .stock)
	if $$$ISOK(sc) {
		set out.expiryRisk = {"lotsAtRisk":(stock.lotsAtRisk), "opened":(stock.opened), "updated":(stock.updated), "unchanged":(stock.unchanged), "closed":(stock.closed), "failed":(stock.failed)}
	} else {
		set out.expiryRisk = {"error":($system.Status.GetErrorText(sc))}
	}
	set sc = ##class(FEFO.Inbound.Issues).Sync(0, .inbound)
	if $$$ISOK(sc) {
		set out.incoming = {"refusedLots":(inbound.refusedLots), "opened":(inbound.opened), "updated":(inbound.updated), "unchanged":(inbound.unchanged), "closed":(inbound.closed), "failed":(inbound.failed)}
	} else {
		set out.incoming = {"error":($system.Status.GetErrorText(sc))}
	}
	return out
}

ClassMethod ItemNotFound(id As %String) As %DynamicObject [ Private ]
{
	return ..Fail(##class(FEFO.API.Errors).Object(404, "item_not_found", "There is no product "_id_" in SC_Data.Product", [{"in":"path", "name":"id", "message":("unknown product "_id)}]))
}

/// An unexpected failure: logged, answered 500 without internals.
ClassMethod Unexpected(ex As %Exception.AbstractException) As %DynamicObject [ Private ]
{
	try { do ex.Log() } catch {}
	set message = "Unexpected error"_$select(..#ExposeServerExceptions:": "_ex.DisplayString(), 1:"")
	return ..Fail(##class(FEFO.API.Errors).Object(500, "internal_error", message))
}

/// The as-of setting, the date in effect and the rules derived from it.
ClassMethod AsOfInfo() As %DynamicObject [ Private ]
{
	set window = ##class(FEFO.AsOf).ShipWindowDays()
	return {
		"setting":(##class(FEFO.AsOf).Setting()),
		"date":(##class(FEFO.AsOf).Date()),
		"default":(##class(FEFO.AsOf).#DEFAULT),
		"shipWindowDays":(window),
		"rules":{
			"Expired":"0 days left or fewer",
			"TooSoonToShip":("1 to "_window_" days left"),
			"OkToShip":("more than "_window_" days left")
		}
	}
}

/// Expected rows (from the load report) and rows present, in total and per table.
ClassMethod DatasetState(Output tables As %DynamicArray) As %DynamicObject
{
	set tables = [], rows = 0, expected = 0, complete = 1, report = ""
	try { set report = {}.%FromJSON($get(^FEFO.Config("dataset"), "{}")) } catch {}
	if $isobject(report) && $isobject(report.tables) {
		set iter = report.tables.%GetIterator()
		while iter.%GetNext(.k, .t) {
			set n = ##class(FEFO.Data.Loader).Count(t.table)
			set rows = rows + n, expected = expected + t.expected
			if n < t.expected set complete = 0
			do tables.%Push({"table":(t.table), "file":(t.file), "rows":(n), "expected":(t.expected)})
		}
	}
	set state = {"rows":(rows), "expected":(expected)}
	do state.%Set("loaded", complete && (expected > 0), "boolean")
	return state
}

}
