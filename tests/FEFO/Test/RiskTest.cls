Include %occInclude

/// The expiry risk simulation (Embedded Python) and the SCO issues raised from it.
/// Expected values were computed from the contest CSV files by tests/py/fefo_oracle.py.
Class FEFO.Test.RiskTest Extends %UnitTest.TestCase
{

Method TestSimulationOnTheContestData()
{
	set risk = ##class(FEFO.Risk.Simulation).Run("2026-12-11", 21, "", 1)
	set summary = risk.summary
	do $$$AssertEquals(summary.lotsInStock, 119)
	do $$$AssertEquals(summary.unitsInStock, 122783)
	do $$$AssertEquals(summary.byReason.expired.lots_"/"_summary.byReason.expired.units, "8/5091")
	do $$$AssertEquals(summary.byReason.tooSoonToShip.lots_"/"_summary.byReason.tooSoonToShip.units, "54/64569")
	do $$$AssertEquals(summary.byReason.notUsedInTime.lots_"/"_summary.byReason.notUsedInTime.units, "35/36061")
	do $$$AssertEquals(risk.horizon.to, "2027-03-12", "the 90-day plan of PROD006 ends on 2027-03-12")
}

/// For every lot: used + at risk + left after the horizon = available; suggestions fit SCO's 128 characters.
Method TestEveryUnitIsAccountedFor()
{
	set risk = ##class(FEFO.Risk.Simulation).Run("2026-12-11", 21, "", 1)
	set iter = risk.lots.%GetIterator(), used = 0
	while iter.%GetNext(.k, .lot) {
		do $$$AssertEquals(lot.usedByPlan + lot.atRisk + lot.leftAtHorizon, lot.quantity, "lot "_lot.lot)
		set used = used + lot.usedByPlan
		if lot.reason '= "" {
			do $$$AssertTrue($length(lot.suggestedAction) <= 128, "lot "_lot.lot_" suggestion fits an SCO issue description")
			do $$$AssertTrue((lot.severity >= 1) && (lot.severity <= 3), "lot "_lot.lot_" severity 1 to 3")
		}
	}
	do $$$AssertEquals(used, risk.summary.usedUnits, "units used = demand - shortage")
}

/// Butter Sugar Cookies lot 111f92ef: fine today (31 days) but 1,240 units are not used by Dec 20.
Method TestLotFineTodayButNotUsedInTime()
{
	set risk = ##class(FEFO.Risk.Simulation).Run("2026-12-11", 21, "", 1)
	set iter = risk.lots.%GetIterator(), found = ""
	while iter.%GetNext(.k, .lot) {
		if lot.lot = "111f92ef" set found = lot
	}
	do $$$AssertTrue($isobject(found))
	do $$$AssertEquals(found.reason, "notUsedInTime")
	do $$$AssertEquals(found.lastPickDate, "2026-12-20")
	do $$$AssertEquals(found.usedByPlan, 1720)
	do $$$AssertEquals(found.atRisk, 1240)
	do $$$AssertEquals(found.action, "pullForward")
}

/// What-if: a 7-day rule leaves fewer units at risk than the 21-day rule.
Method TestShorterShelfLifeRule()
{
	set strict = ##class(FEFO.Risk.Simulation).Run("2026-12-11", 21, "", 1).summary.unitsAtRisk
	set loose = ##class(FEFO.Risk.Simulation).Run("2026-12-11", 7, "", 1).summary.unitsAtRisk
	do $$$AssertEquals(strict, 105721)
	do $$$AssertEquals(loose, 94020)
}

/// The risk table and its cube (behind the SCO KPIs on the simulation) hold the same numbers as the simulation.
Method TestRiskTableAndCube()
{
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n, SUM(AtRisk) AS units FROM FEFO_Data.LotRisk")
	do rs.%Next()
	do $$$AssertEquals(rs.%Get("n"), 119, "one row per lot in stock")
	do $$$AssertEquals(+rs.%Get("units"), 105721, "units at risk")
	set sc = $$$OK
	set mdx = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT [Measures].[AtRisk] ON 0 FROM [FEFOLotRisk] WHERE [Reason].[H1].[Reason].&[notUsedInTime]", , .sc)
	do $$$AssertStatusOK(sc, "MDX on FEFOLotRisk")
	do $$$AssertEquals($select($isobject(mdx):+mdx.%GetOrdinalValue(), 1:""), 36061, "units in lots fine today but unused in time")
}

/// The start hook raised one open SCO issue per lot at risk; a second sync changes nothing.
Method TestIssuesAreInLineWithTheRisk()
{
	set sc = ##class(FEFO.Risk.Issues).Sync(1, .result)
	do $$$AssertStatusOK(sc, "dry-run sync")
	quit:$$$ISERR(sc)
	do $$$AssertEquals(result.opened + result.updated + result.closed, 0, "nothing to change: "_result.changes.%ToJSON())
	do $$$AssertEquals(result.unchanged, result.lotsAtRisk)
	do $$$AssertEquals(result.failed, 0, "no call refused: "_result.failures.%ToJSON())
	set sc = ##class(FEFO.Risk.Issues).OpenIssues(.issues)
	do $$$AssertStatusOK(sc, "read the open issues through SCO's Data API")
	do $$$AssertEquals(issues.%Size(), result.lotsAtRisk, "one open issue per lot at risk")
}

}
