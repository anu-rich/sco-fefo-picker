Include %occInclude

/// One row per lot in stock with the result of the expiry risk simulation (<class>FEFO.Risk.Simulation</class>)
/// for the as-of setting and the standard 21-day rule. It is the source of the IRIS BI cube FEFOLotRisk and
/// so of the SCO Business KPIs on the simulation. <class>FEFO.Risk.Issues</class> refreshes it each time it
/// syncs the SCO issues (at start, after a change of the as-of date and every night).
Class FEFO.Data.LotRisk Extends %Persistent [ Final ]
{

/// Changes are recorded for cube synchronization.
Parameter DSTIME = "AUTO";

Property AsOf As %Date;

Property LotId As %String(MAXLEN = 64) [ Required ];

Property Lot As %String(MAXLEN = 8);

Property ProductId As %String(MAXLEN = 64);

Property ProductName As %String(MAXLEN = 200);

Property Site As %String(MAXLEN = 64);

/// Available units on the as-of date.
Property Quantity As %Numeric(SCALE = 3);

/// Expired, TooSoonToShip, OkToShip or NoExpiryDate.
Property Status As %String(MAXLEN = 20);

/// expired, tooSoonToShip, notUsedInTime, or notAtRisk.
Property Reason As %String(MAXLEN = 20);

/// 1 act today, 2 this week, 3 plan ahead; 0 when not at risk.
Property Severity As %Integer;

/// writeOff, donate, markdown, pullForward, or none.
Property Action As %String(MAXLEN = 20);

/// Units that will not be used before the lot expires.
Property AtRisk As %Numeric(SCALE = 3);

/// Units the demand plan uses before the lot's last pick day.
Property UsedByPlan As %Numeric(SCALE = 3);

Property ExpirationDate As %Date;

Property LastPickDate As %Date;

Index LotIdIndex On LotId [ Unique ];

/// Bring the rows in line with a simulation result (the as-of setting, 21 days, when none is given) and
/// rebuild the cube FEFOLotRisk.
ClassMethod Refresh(risk As %DynamicObject = "") As %Status
{
	set sc = $$$OK
	try {
		if '$isobject(risk) set risk = ##class(FEFO.Risk.Simulation).Run()
		set asOf = $zdateh(risk.asOf, 3)
		set iter = risk.lots.%GetIterator()
		while iter.%GetNext(.k, .lot) {
			set row = ..LotIdIndexOpen(lot.lotId, , .openStatus)
			if '$isobject(row) {
				set row = ..%New()
				set row.LotId = lot.lotId
			}
			set row.AsOf = asOf, row.Lot = lot.lot, row.ProductId = lot.productId, row.ProductName = lot.name
			set row.Site = lot.site, row.Quantity = lot.quantity, row.Status = lot.status
			set row.Reason = $select(lot.reason '= "":lot.reason, 1:"notAtRisk")
			set row.Severity = +lot.severity, row.Action = $select(lot.action '= "":lot.action, 1:"none")
			set row.AtRisk = lot.atRisk, row.UsedByPlan = lot.usedByPlan
			set row.ExpirationDate = $select(lot.expirationDate '= "":$zdateh(lot.expirationDate, 3), 1:"")
			set row.LastPickDate = $select(lot.lastPickDate '= "":$zdateh(lot.lastPickDate, 3), 1:"")
			$$$ThrowOnError(row.%Save())
			set seen(lot.lotId) = 1
		}
		// lots that are no longer in stock leave the table
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, LotId FROM FEFO_Data.LotRisk")
		while rs.%Next() {
			if '$data(seen(rs.%Get("LotId"))) $$$ThrowOnError(..%DeleteId(rs.%Get("ID")))
		}
		$$$ThrowOnError(##class(FEFO.Setup).BuildCube("FEFOLotRisk"))
		try { do ##class(%DeepSee.Utils).%KillCache("FEFOLotRisk") } catch {}
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

Storage Default
{
<Data name="LotRiskDefaultData">
<Value name="1">
<Value>%%CLASSNAME</Value>
</Value>
<Value name="2">
<Value>AsOf</Value>
</Value>
<Value name="3">
<Value>LotId</Value>
</Value>
<Value name="4">
<Value>Lot</Value>
</Value>
<Value name="5">
<Value>ProductId</Value>
</Value>
<Value name="6">
<Value>ProductName</Value>
</Value>
<Value name="7">
<Value>Site</Value>
</Value>
<Value name="8">
<Value>Quantity</Value>
</Value>
<Value name="9">
<Value>Status</Value>
</Value>
<Value name="10">
<Value>Reason</Value>
</Value>
<Value name="11">
<Value>Severity</Value>
</Value>
<Value name="12">
<Value>Action</Value>
</Value>
<Value name="13">
<Value>AtRisk</Value>
</Value>
<Value name="14">
<Value>UsedByPlan</Value>
</Value>
<Value name="15">
<Value>ExpirationDate</Value>
</Value>
<Value name="16">
<Value>LastPickDate</Value>
</Value>
</Data>
<DataLocation>^FEFO.Data.LotRiskD</DataLocation>
<DefaultData>LotRiskDefaultData</DefaultData>
<IdLocation>^FEFO.Data.LotRiskD</IdLocation>
<IndexLocation>^FEFO.Data.LotRiskI</IndexLocation>
<StreamLocation>^FEFO.Data.LotRiskS</StreamLocation>
<Type>%Storage.Persistent</Type>
}

}
