Include %occInclude

/// The as-of cube agrees with SQL, a build is seen at once, and the as-of refresh task is scheduled.
Class FEFO.Test.CubeTest Extends %UnitTest.TestCase
{

Method TestCubeMatchesSql()
{
	set asOf = ##class(FEFO.AsOf).Date()
	for status = "Expired", "TooSoonToShip", "OkToShip" {
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.ProductInventory WHERE quantity > 0 AND FEFO.AsOfExpiryStatus(expirationDate) = ?", status)
		do rs.%Next()
		set sql = rs.%Get("n"), sc = $$$OK
		set mdx = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM [FEFOLotExpiry] WHERE [ExpiryStatus].[H1].[Status].&["_status_"]", , .sc)
		do $$$AssertStatusOK(sc, "MDX for "_status)
		set cube = $select($isobject(mdx):+mdx.%GetOrdinalValue(), 1:"")
		do $$$AssertEquals(cube, +sql, status_" lots as of "_asOf_": cube "_cube_", SQL "_sql)
	}
}

/// IRIS BI answers a query it has answered before from its result cache: after a build the answer must be a new one.
Method TestABuildIsSeenAtOnce()
{
	set before = ..UnitsAtRisk()
	set rs = ##class(%SQL.Statement).%ExecDirect(, "UPDATE FEFO_Data.LotRisk SET AtRisk = AtRisk + 1000 WHERE Lot = '364c0237'")
	do $$$AssertEquals(rs.%SQLCODE_"|"_rs.%ROWCOUNT, "0|1", "one row changed")
	do $$$AssertStatusOK(##class(FEFO.Setup).BuildCube("FEFOLotRisk"))
	do $$$AssertEquals(..UnitsAtRisk(), before + 1000, "right after the build")
	do $$$AssertStatusOK(##class(FEFO.Data.LotRisk).Refresh())
	do $$$AssertEquals(..UnitsAtRisk(), before, "right after the refresh")
}

ClassMethod UnitsAtRisk() As %Numeric
{
	set mdx = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT [Measures].[AtRisk] ON 0 FROM [FEFOLotRisk]", , .sc)
	$$$ThrowOnError(sc)
	quit +mdx.%GetOrdinalValue()
}

/// A lot leaves the stock: the next refresh sees it, and the one after that has nothing to do. In between, SCO's
/// per-minute task keeps the cube in step, as it does SCO's own cubes.
Method TestTheCubeFollowsTheStock()
{
	set lot = "364c0237-587f-47e1-821e-b92595de7cc7", change = "UPDATE SC_Data.ProductInventory SET quantity = ? WHERE uid = ?"
	do $$$AssertStatusOK(##class(FEFO.AsOf).Refresh(0))
	do $$$AssertEquals(..Expired(), 8, "expired lots in stock")
	do $$$AssertEquals(##class(%SQL.Statement).%ExecDirect(, change, 0, lot).%SQLCODE, 0)
	do $$$AssertStatusOK(##class(FEFO.AsOf).Refresh(0, .rebuilt))
	do $$$AssertEquals(rebuilt_"|"_..Expired(), "FEFOLotExpiry|7", "one lot fewer")
	do $$$AssertStatusOK(##class(FEFO.AsOf).Refresh(0, .rebuilt))
	do $$$AssertEquals(rebuilt, "", "nothing changed, nothing rebuilt")
	do $$$AssertEquals(##class(%SQL.Statement).%ExecDirect(, change, 230, lot).%SQLCODE, 0)
	for attempt = 1:1:12 {
		set sc = ##class(SC.Core.Tasks.SynchCube).%New().OnTask()
		if $$$ISOK(sc) || '($system.Status.GetErrorText(sc) [ "#20005") quit
		hang 5
	}
	do $$$AssertStatusOK(sc, "SCO's task")
	do $$$AssertEquals(..Expired(), 8, "SCO's per-minute task has picked the lot up")
	do $$$AssertStatusOK(##class(FEFO.AsOf).Refresh(0))
	do $$$AssertEquals(..Expired(), 8)
}

ClassMethod Expired() As %Integer
{
	set mdx = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM [FEFOLotExpiry] WHERE [ExpiryStatus].[H1].[Status].&[Expired]", , .sc)
	$$$ThrowOnError(sc)
	quit +mdx.%GetOrdinalValue()
}

Method TestRefreshTaskScheduled()
{
	do $$$AssertNotEquals(##class(FEFO.Setup).FindTask(), "", "the daily as-of refresh task exists")
}

}
