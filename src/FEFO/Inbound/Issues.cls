Include %occInclude

/// Keeps one SCO issue open for every lot that a supplier's despatch advice announces with too little shelf
/// life left at arrival to ever ship to a store (verdict refuse in <class>FEFO.Inbound.GoodsIn</class>), on a
/// shipment still in transit, so that goods in can refuse it before the truck is unloaded.
/// <p>Same route as <class>FEFO.Risk.Issues</class>, SCO's Data API with triggerType API; here
/// triggerObjectId FEFODespatchAdvice, impactedObjectType SupplyShipment and impactedObjectId the shipment
/// uid, and the description names the lot and the reason. Severity: 1 when the shipment arrives within two
/// days (or is past its ETA), 2 within a week, 3 later. A lot that is no longer refused, for example after a
/// change of the as-of date or a corrected despatch advice, gets its issue closed. Issue uids are
/// FEFO-IN-&lt;despatch advice id&gt;-L&lt;line&gt;-&lt;n&gt;. Runs with the other issue sync: at every start,
/// after every change of the as-of date, every night and after a despatch advice is received or removed.</p>
Class FEFO.Inbound.Issues
{

Parameter TRIGGER = "FEFODespatchAdvice";

Parameter PREFIX = "FEFO-IN-";

/// The uid of the issue for one despatch line, without its counter.
ClassMethod Stem(adviceId As %String, lineId As %String) As %String
{
	quit ..#PREFIX_$translate(adviceId, " /?#&%", "______")_"-L"_$translate(lineId, " /?#&%", "______")
}

/// Bring SCO's issues in line with the refused lots. <var>result</var> reports what changed.
ClassMethod Sync(dryRun As %Boolean = 0, Output result As %DynamicObject) As %Status
{
	set sc = $$$OK, result = ""
	lock +^FEFO.Issues("inboundSync"):60
	if '$test quit $$$ERROR($$$GeneralError, "Another sync of the goods-in issues is still running")
	try {
		set asOf = ##class(FEFO.AsOf).Date(), minDays = ##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS
		set checks = ##class(FEFO.Inbound.GoodsIn).List(asOf, minDays), iter = checks.%GetIterator()
		while iter.%GetNext(.k, .check) {
			if 'check.incoming continue
			set severity = ..Severity($zdateh(check.expectedArrival, 3) - $zdateh(asOf, 3))
			set lots = check.lots.%GetIterator()
			while lots.%GetNext(.j, .lot) {
				if lot.verdict '= "refuse" continue
				set wanted(..Stem(check.id, lot.lineId)) = {"shipmentId":(check.shipmentId), "severity":(severity), "description":(..Description(check, lot, minDays))}
			}
		}
		$$$ThrowOnError(..Existing(.open, .lastNumber))

		set changes = [], failures = [], opened = 0, updated = 0, unchanged = 0, closed = 0, refused = 0
		set stem = ""
		for {
			set stem = $order(wanted(stem), 1, want)
			quit:stem=""
			set refused = refused + 1
			if $data(open(stem), issue) {
				set uid = issue.uid
				if (issue.description = want.description) && (+issue.severity = want.severity) {
					set unchanged = unchanged + 1
					if 'dryRun set ^FEFO.Issues("in", stem) = uid
					continue
				}
				set done = $select(dryRun:$$$OK, 1:##class(FEFO.Risk.Issues).Update(uid, want.description, want.severity, want.shipmentId, ..#TRIGGER, "SupplyShipment"))
				if $$$ISERR(done) {
					do failures.%Push({"change":"updated", "uid":(uid), "error":($system.Status.GetErrorText(done))})
					continue
				}
				set updated = updated + 1
				do changes.%Push({"change":"updated", "uid":(uid), "shipmentId":(want.shipmentId), "severity":(want.severity), "description":(want.description)})
			} else {
				set uid = stem_"-"_($get(lastNumber(stem)) + 1)
				set done = $select(dryRun:$$$OK, 1:##class(FEFO.Risk.Issues).Create(.uid, want.shipmentId, want.description, want.severity, ..#TRIGGER, "SupplyShipment"))
				if $$$ISERR(done) {
					do failures.%Push({"change":"opened", "uid":(uid), "error":($system.Status.GetErrorText(done))})
					continue
				}
				set opened = opened + 1
				do changes.%Push({"change":"opened", "uid":(uid), "shipmentId":(want.shipmentId), "severity":(want.severity), "description":(want.description)})
			}
			if 'dryRun set ^FEFO.Issues("in", stem) = uid
		}
		set stem = ""
		for {
			set stem = $order(open(stem), 1, issue)
			quit:stem=""
			if $data(wanted(stem)) continue
			set done = $select(dryRun:$$$OK, 1:##class(FEFO.Risk.Issues).Close(issue.uid))
			if $$$ISERR(done) {
				do failures.%Push({"change":"closed", "uid":(issue.uid), "error":($system.Status.GetErrorText(done))})
				continue
			}
			if 'dryRun kill ^FEFO.Issues("in", stem)
			set closed = closed + 1
			do changes.%Push({"change":"closed", "uid":(issue.uid), "shipmentId":(issue.impactedObjectId)})
		}
		set result = {"asOf":(asOf), "minShelfLifeDays":(minDays), "triggerObjectId":(..#TRIGGER), "refusedLots":(refused)}
		do result.%Set("dryRun", ''dryRun, "boolean")
		set result.opened = opened, result.updated = updated, result.unchanged = unchanged, result.closed = closed
		set result.failed = failures.%Size(), result.changes = changes, result.failures = failures
		if 'dryRun {
			set ^FEFO.State("inboundIssues") = {"syncedAt":($zdatetime($horolog, 3)), "asOf":(asOf), "refusedLots":(refused), "opened":(opened), "updated":(updated), "unchanged":(unchanged), "closed":(closed), "failed":(failures.%Size()), "failures":(failures)}.%ToJSON()
		}
	} catch ex {
		set sc = ex.AsStatus()
		if 'dryRun set ^FEFO.State("inboundIssues") = {"failedAt":($zdatetime($horolog, 3)), "error":($system.Status.GetErrorText(sc))}.%ToJSON()
	}
	lock -^FEFO.Issues("inboundSync")
	quit sc
}

/// 1 when the shipment arrives within two days (or is past its ETA), 2 within a week, 3 later.
ClassMethod Severity(daysToArrival As %Integer) As %Integer
{
	quit $select(daysToArrival <= 2:1, daysToArrival <= 7:2, 1:3)
}

/// One line for goods in, also the SCO issue description (SCO keeps 128 characters), e.g.
/// Refuse lot GOB26112815 Honey Roasted Cashews (8 oz), shipment b6eae122: 18 days left at arrival Dec 11; 22 needed to ship.
ClassMethod Description(check As %DynamicObject, lot As %DynamicObject, minDays As %Integer) As %String
{
	set arrival = ##class(FEFO.Core.Text).ShortDate(check.expectedArrival)
	if lot.daysLeftAtArrival <= 0 {
		set tail = "expires "_##class(FEFO.Core.Text).ShortDate(lot.expiryDate, lot.daysLeftAtArrival)_", by its arrival "_arrival_"."
	} else {
		set tail = lot.daysLeftAtArrival_" day"_$select(lot.daysLeftAtArrival = 1:"", 1:"s")_" left at arrival "_arrival_"; "_(minDays + 1)_" needed to ship."
	}
	set name = lot.name, short = $piece(name, " (", 1), text = ""
	for label = name, short, $extract(short, 1, 24) {
		set text = "Refuse lot "_lot.lotNumber_" "_label_", shipment "_$extract(check.shipmentId, 1, 8)_": "_tail
		if $length(text) <= 128 return text
	}
	quit $extract(text, 1, 128)
}

/// This application's goods-in issues in SCO, read through the Data API: <var>open</var>(stem) = the issue
/// that is not closed, <var>lastNumber</var>(stem) = the highest counter used. Duplicates are closed.
ClassMethod Existing(Output open, Output lastNumber) As %Status
{
	kill open, lastNumber
	set sc = $$$OK
	try {
		set path = ##class(FEFO.Util.SCORest).Prefix()_"/scdata/v1/issues?triggerObjectId="_..#TRIGGER_"&pageSize=1000"
		set code = ##class(FEFO.Util.SCORest).Call("GET", path, , .body, .error)
		if (code '= 200) && (code '= 404) $$$ThrowStatus($$$ERROR($$$GeneralError, "GET issues: HTTP "_code_" "_error_" "_$extract(body, 1, 300)))
		set list = ""
		try { set list = {}.%FromJSON(body) } catch {}
		if $isobject(list) && list.%IsA("%Library.DynamicArray") {
			set iter = list.%GetIterator()
			while iter.%GetNext(.k, .issue) {
				set uid = issue.uid
				if $extract(uid, 1, $length(..#PREFIX)) '= ..#PREFIX continue
				set stem = $piece(uid, "-", 1, *-1), number = +$piece(uid, "-", *)
				if number > $get(lastNumber(stem)) set lastNumber(stem) = number
				if issue.status = "closed" continue
				if $data(open(stem), other) {
					set keep = $select(+$piece(other.uid, "-", *) > number:other, 1:issue)
					set drop = $select(keep = issue:other, 1:issue)
					$$$ThrowOnError(##class(FEFO.Risk.Issues).Close(drop.uid))
					set open(stem) = keep
				} else {
					set open(stem) = issue
				}
			}
		}
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Open goods-in issues in SCO: a list of {uid, shipmentId, severity, description}.
ClassMethod OpenIssues(Output issues As %DynamicArray) As %Status
{
	set issues = []
	set sc = ..Existing(.open)
	if $$$ISERR(sc) quit sc
	set stem = ""
	for {
		set stem = $order(open(stem), 1, issue)
		quit:stem=""
		do issues.%Push({"uid":(issue.uid), "shipmentId":(issue.impactedObjectId), "severity":(issue.severity), "description":(issue.description)})
	}
	quit $$$OK
}

}
