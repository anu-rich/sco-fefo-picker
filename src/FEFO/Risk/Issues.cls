Include %occInclude

/// Keeps one SCO issue open for every lot at risk, through SCO's documented issue APIs (the "custom logic
/// that scans tables and creates issues with the data API" route of SCO's Issue Management):
/// <ul>
/// <li>a new lot at risk: <code>POST /api/SC/scdata/v1/issues</code> with triggerType API, triggerObjectId
/// FEFOExpiryRisk, impactedObjectType ProductInventory, impactedObjectId = the lot id, severity, and the
/// suggested action as the description (SCO keeps 128 characters);</li>
/// <li>a lot whose suggestion or severity changed: <code>PATCH /api/SC/scdata/v1/issues/{uid}</code>;</li>
/// <li>a lot no longer at risk: <code>POST /api/SC/scbi/v1/closeissue/{uid}</code>.</li>
/// </ul>
/// The risk is the simulation for the as-of setting with the standard 21-day rule, incoming supply included
/// (the accepted lots of the suppliers' despatch advices); the same result refreshes
/// <class>FEFO.Data.LotRisk</class> and the cube FEFOLotRisk, and the cube FEFOLotExpiry follows the stock, so
/// that the SCO KPIs and the dashboard agree with the issues at once. Running the sync again changes nothing; it
/// runs at every container start, after every change of the as-of date and on
/// <code>POST /api/v1/expiry-risk/issues</code>. Issue uids are FEFO-&lt;first 8 characters of the lot id&gt;-&lt;n&gt;.
Class FEFO.Risk.Issues
{

Parameter TRIGGER = "FEFOExpiryRisk";

Parameter PREFIX = "FEFO-";

/// Bring SCO's issues in line with the lots at risk. <var>result</var> reports what changed.
ClassMethod Sync(dryRun As %Boolean = 0, Output result As %DynamicObject) As %Status
{
	set sc = $$$OK, result = ""
	lock +^FEFO.Issues("sync"):60
	if '$test quit $$$ERROR($$$GeneralError, "Another issue sync is still running")
	try {
		set asOf = ##class(FEFO.AsOf).Date(), minDays = ##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS
		set risk = ##class(FEFO.Risk.Simulation).Run(asOf, minDays, "", 1, 1)
		// the cubes behind the SCO KPIs and the dashboard follow: the lots in stock, and the risk table with this result
		set stockStatus = $select(dryRun:$$$OK, 1:##class(FEFO.AsOf).Refresh(0))
		set tableStatus = $select(dryRun:$$$OK, 1:##class(FEFO.Data.LotRisk).Refresh(risk))
		set iter = risk.lots.%GetIterator()
		while iter.%GetNext(.k, .lot) {
			if lot.reason '= "" set wanted(lot.lotId) = lot
		}
		$$$ThrowOnError(..Existing(.open, .lastNumber))

		set changes = [], failures = [], opened = 0, updated = 0, unchanged = 0, closed = 0, atRisk = 0
		// one refused call is reported and does not stop the others
		set lotId = ""
		for {
			set lotId = $order(wanted(lotId), 1, lot)
			quit:lotId=""
			set atRisk = atRisk + 1, description = lot.suggestedAction, severity = +lot.severity
			if $data(open(lotId), issue) {
				set uid = issue.uid
				if (issue.description = description) && (+issue.severity = severity) {
					set unchanged = unchanged + 1
					if 'dryRun set ^FEFO.Issues("lot", lotId) = uid
					continue
				}
				set done = $select(dryRun:$$$OK, 1:..Update(uid, description, severity, lotId))
				if $$$ISERR(done) {
					do failures.%Push({"change":"updated", "uid":(uid), "lotId":(lotId), "error":($system.Status.GetErrorText(done))})
					continue
				}
				set updated = updated + 1
				do changes.%Push({"change":"updated", "uid":(uid), "lotId":(lotId), "severity":(severity), "description":(description)})
			} else {
				set uid = ..#PREFIX_$extract(lotId, 1, 8)_"-"_($get(lastNumber(lotId)) + 1)
				set done = $select(dryRun:$$$OK, 1:..Create(.uid, lotId, description, severity))
				if $$$ISERR(done) {
					do failures.%Push({"change":"opened", "uid":(uid), "lotId":(lotId), "error":($system.Status.GetErrorText(done))})
					continue
				}
				set opened = opened + 1
				do changes.%Push({"change":"opened", "uid":(uid), "lotId":(lotId), "severity":(severity), "description":(description)})
			}
			if 'dryRun set ^FEFO.Issues("lot", lotId) = uid
		}
		set lotId = ""
		for {
			set lotId = $order(open(lotId), 1, issue)
			quit:lotId=""
			if $data(wanted(lotId)) continue
			set done = $select(dryRun:$$$OK, 1:..Close(issue.uid))
			if $$$ISERR(done) {
				do failures.%Push({"change":"closed", "uid":(issue.uid), "lotId":(lotId), "error":($system.Status.GetErrorText(done))})
				continue
			}
			if 'dryRun kill ^FEFO.Issues("lot", lotId)
			set closed = closed + 1
			do changes.%Push({"change":"closed", "uid":(issue.uid), "lotId":(lotId)})
		}
		set result = {"asOf":(asOf), "minShelfLifeDays":(minDays)}
		do result.%Set("dryRun", ''dryRun, "boolean")
		set result.triggerObjectId = ..#TRIGGER, result.lotsAtRisk = atRisk
		set result.opened = opened, result.updated = updated, result.unchanged = unchanged, result.closed = closed
		if $$$ISERR(stockStatus) do failures.%Push({"change":"stockCube", "error":($system.Status.GetErrorText(stockStatus))})
		if $$$ISERR(tableStatus) do failures.%Push({"change":"riskTable", "error":($system.Status.GetErrorText(tableStatus))})
		set result.failed = failures.%Size(), result.changes = changes, result.failures = failures
		if 'dryRun {
			set ^FEFO.State("issues") = {"syncedAt":($zdatetime($horolog, 3)), "asOf":(asOf), "lotsAtRisk":(atRisk), "opened":(opened), "updated":(updated), "unchanged":(unchanged), "closed":(closed), "failed":(failures.%Size()), "failures":(failures)}.%ToJSON()
		}
	} catch ex {
		set sc = ex.AsStatus()
		if 'dryRun set ^FEFO.State("issues") = {"failedAt":($zdatetime($horolog, 3)), "error":($system.Status.GetErrorText(sc))}.%ToJSON()
	}
	lock -^FEFO.Issues("sync")
	quit sc
}

/// The issues this application raised before, from SCO's Data API. <var>open</var>(lot id) = the issue that
/// is not closed; <var>lastNumber</var>(lot id) = the highest n used in its uids. Duplicates are closed.
/// One request with the largest page SCO allows (1,000) and no page index, so nothing depends on how SCO
/// numbers its pages; there are at most a few hundred such issues.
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
				set lotId = issue.impactedObjectId, uid = issue.uid
				if (lotId = "") || (uid = "") continue
				set number = +$piece(uid, "-", *)
				if number > $get(lastNumber(lotId)) set lastNumber(lotId) = number
				if issue.status = "closed" continue
				if $data(open(lotId), other) {
					// two open issues for one lot: keep the newer, close the other
					set keep = $select(+$piece(other.uid, "-", *) > number:other, 1:issue)
					set drop = $select(keep = issue:other, 1:issue)
					$$$ThrowOnError(..Close(drop.uid))
					set open(lotId) = keep
				} else {
					set open(lotId) = issue
				}
			}
		}
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Raise the issue for a lot (or, with <var>trigger</var> and <var>impactedType</var>, any other SCO object). If
/// SCO refuses the uid (for example because an older issue already has it), the next number is tried;
/// <var>uid</var> returns the one used.
ClassMethod Create(ByRef uid As %String, lotId As %String, description As %String, severity As %Integer, trigger As %String = "FEFOExpiryRisk", impactedType As %String = "ProductInventory") As %Status
{
	set sc = $$$OK
	for attempt = 1:1:3 {
		set issue = {"uid":(uid), "description":(description), "triggerType":"API", "triggerObjectId":(trigger),
			"impactedObjectType":(impactedType), "impactedObjectId":(lotId), "severity":(severity), "status":"open"}
		set sc = ..Expect("POST", ##class(FEFO.Util.SCORest).Prefix()_"/scdata/v1/issues", issue.%ToJSON(), "200,201")
		quit:$$$ISOK(sc)
		set uid = $piece(uid, "-", 1, *-1)_"-"_($piece(uid, "-", *) + 1)
	}
	quit sc
}

/// Change the description and severity of an open issue (PATCH; PUT with the whole issue if PATCH is refused).
ClassMethod Update(uid As %String, description As %String, severity As %Integer, lotId As %String = "", trigger As %String = "FEFOExpiryRisk", impactedType As %String = "ProductInventory") As %Status
{
	set path = ##class(FEFO.Util.SCORest).Prefix()_"/scdata/v1/issues/"_$zconvert(uid, "O", "URL")
	set sc = ..Expect("PATCH", path, {"description":(description), "severity":(severity)}.%ToJSON(), "200,204")
	if $$$ISOK(sc) || (lotId = "") quit sc
	set issue = {"uid":(uid), "description":(description), "triggerType":"API", "triggerObjectId":(trigger),
		"impactedObjectType":(impactedType), "impactedObjectId":(lotId), "severity":(severity), "status":"open"}
	quit ..Expect("PUT", path, issue.%ToJSON(), "200,201,204")
}

/// Close an issue (POST /scbi/v1/closeissue/{uid}) and read it back: SCO can set an issue back to open
/// when its own processing of a new issue finishes after the close, so a close is repeated until SCO
/// reports the issue closed.
ClassMethod Close(uid As %String) As %Status
{
	set path = ##class(FEFO.Util.SCORest).Prefix()_"/scbi/v1/closeissue/"_$zconvert(uid, "O", "URL")
	for attempt = 1:1:3 {
		// SCO answers 415 to a POST without a JSON body
		set sc = ..Expect("POST", path, "{}", "200,201,204")
		if $$$ISERR(sc) return sc
		set status = ..IssueStatus(uid)
		if status = "closed" return $$$OK
		hang attempt
	}
	quit $$$ERROR($$$GeneralError, "SCO answered the close of "_uid_" with success, but the issue is still "_status)
}

/// One issue as SCO's Data API reports it, or "" when it answers something else; <var>code</var> is the HTTP status.
ClassMethod Issue(uid As %String, Output code As %Integer) As %DynamicObject
{
	set code = ##class(FEFO.Util.SCORest).Call("GET", ##class(FEFO.Util.SCORest).Prefix()_"/scdata/v1/issues/"_$zconvert(uid, "O", "URL"), , .body, .error)
	set issue = ""
	if code = 200 try { set issue = {}.%FromJSON(body) } catch {}
	quit issue
}

/// The status of one issue as SCO's Data API reports it.
ClassMethod IssueStatus(uid As %String) As %String
{
	set issue = ..Issue(uid, .code)
	quit $select($isobject(issue):issue.status, 1:"unknown (HTTP "_code_")")
}

ClassMethod Expect(method As %String, path As %String, body As %String, codes As %String) As %Status [ Private ]
{
	set code = ##class(FEFO.Util.SCORest).Call(method, path, body, .response, .error)
	if $listfind($listfromstring(codes), code) quit $$$OK
	quit $$$ERROR($$$GeneralError, method_" "_path_": HTTP "_code_" "_error_" "_$extract(response, 1, 300))
}

/// Open issues of this application in SCO, read through the Data API: a list of {uid, lotId, severity,
/// description, status}.
ClassMethod OpenIssues(Output issues As %DynamicArray) As %Status
{
	set issues = []
	set sc = ..Existing(.open)
	if $$$ISERR(sc) quit sc
	set lotId = ""
	for {
		set lotId = $order(open(lotId), 1, issue)
		quit:lotId=""
		do issues.%Push({"uid":(issue.uid), "lotId":(lotId), "severity":(issue.severity), "description":(issue.description), "status":(issue.status)})
	}
	quit $$$OK
}

}
