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
	for name = "%DeepSee.Utils||%KillCache", "%DeepSee.Query.Engine||%ClearCache" {
		set method = ##class(%Dictionary.CompiledMethod).%OpenId(name)
		do $$$LogMessage(name_": "_$select($isobject(method):"("_method.FormalSpec_") returns "_method.ReturnType, 1:"not in this IRIS"))
	}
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

Method TestRefreshTaskScheduled()
{
	do $$$AssertNotEquals(##class(FEFO.Setup).FindTask(), "", "the daily as-of refresh task exists")
}

}
