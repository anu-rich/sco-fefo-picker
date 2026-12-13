Include %occInclude

/// Next lot, pick plans and purchase prices on the contest data (as of 2026-12-11 unless a test says otherwise).
/// Expected values were computed from the contest CSV files by tests/py/fefo_oracle.py.
Class FEFO.Test.PickingTest Extends %UnitTest.TestCase
{

Parameter ASOF = "2026-12-11";

/// Butter Sugar Cookies: the next lot is 111f92ef (expires Jan 11, 31 days left); the five older lots are
/// inside the 21-day window.
Method TestButterSugarCookiesNextLot()
{
	set n = ##class(FEFO.Core.Inventory).Lots("PART003", ..#ASOF, 21, "", .lots)
	do $$$AssertEquals(n, 8, "PART003 has 8 lots")
	set first = ""
	for i = 1:1:n { if lots(i).pickable { set first = lots(i) quit } }
	do $$$AssertTrue($isobject(first), "a lot can be picked")
	do $$$AssertEquals(first.lot, "111f92ef")
	do $$$AssertEquals(first.daysLeft, 31)
	do $$$AssertEquals(first.available, 2960)
	do $$$AssertEquals(first.expirationDate, "2027-01-11")
	do $$$AssertEquals(##class(FEFO.Core.Text).Instruction(300, first.lot, first.expirationDate, first.daysLeft), "Take 300 from lot 111f92ef (expires Jan 11, 31 days left)")
	// the five older lots are all inside the 21-day window
	for i = 1:1:5 {
		do $$$AssertEquals(lots(i).skipReason, "tooSoonToShip", "older lot "_lots(i).lot_" is too soon to ship")
	}
}

/// Candy Canes: the next lot expires in January 2028, so the instruction names the year.
Method TestFarDatesHaveTheirYear()
{
	set n = ##class(FEFO.Core.Inventory).Lots("PART001", ..#ASOF, 21, "", .lots), first = ""
	for i = 1:1:n { if lots(i).pickable { set first = lots(i) quit } }
	do $$$AssertEquals(first.expirationDate_"|"_first.daysLeft, "2028-01-14|399")
	do $$$AssertEquals(##class(FEFO.Core.Text).Instruction("", first.lot, first.expirationDate, first.daysLeft), "Take from lot "_first.lot_" (expires Jan 14, 2028, 399 days left)")
	do $$$AssertEquals(##class(FEFO.Core.Text).ShortDate("2027-10-07", 300), "Oct 7", "300 days away: no year")
	do $$$AssertEquals(##class(FEFO.Core.Text).ShortDate("2027-10-08", 301), "Oct 8, 2027", "301 days away: with the year")
	do $$$AssertEquals(##class(FEFO.Core.Text).ShortDate("2025-12-11", -365), "Dec 11, 2025", "long past: with the year")
}

/// FEFO order: expiration ascending across all lots of every part.
Method TestFefoOrder()
{
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT productId FROM SC_Data.ProductInventory")
	while rs.%Next() {
		set n = ##class(FEFO.Core.Inventory).Lots(rs.%Get("productId"), ..#ASOF, 21, "", .lots)
		for i = 2:1:n {
			do $$$AssertTrue(lots(i - 1).expiresAt ']] lots(i).expiresAt, rs.%Get("productId")_": lot "_(i - 1)_" expires no later than lot "_i)
		}
	}
}

/// 8 expired, 54 too soon to ship and 57 pickable lots among the lots in stock.
Method TestLotStatesAddUp()
{
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT productId FROM SC_Data.ProductInventory")
	set expired = 0, soon = 0, ok = 0, empty = 0
	while rs.%Next() {
		set n = ##class(FEFO.Core.Inventory).Lots(rs.%Get("productId"), ..#ASOF, 21, "", .lots)
		for i = 1:1:n {
			set reason = lots(i).skipReason
			if reason = "noStock" { set empty = empty + 1 }
			elseif reason = "expired" { set expired = expired + 1 }
			elseif reason = "tooSoonToShip" { set soon = soon + 1 }
			elseif lots(i).pickable { set ok = ok + 1 }
		}
	}
	do $$$AssertEquals(expired, 8, "expired lots")
	do $$$AssertEquals(soon, 54, "lots too soon to ship")
	do $$$AssertEquals(ok, 57, "pickable lots")
	do $$$AssertEquals(empty, 1, "one lot has no stock")
}

/// What a unit of each part costs, for the value of the stock: in the contest's data one price for every part. One order
/// line in another currency, and the part has no price any more; the others keep theirs.
Method TestPurchasePrices()
{
	do ##class(FEFO.Core.Inventory).PurchasePrices(.prices)
	set product = "", count = 0
	for {
		set product = $order(prices(product))
		quit:product=""
		set count = count + 1
	}
	do $$$AssertEquals(count_"|"_$listtostring(prices("PART003"), " ")_"|"_$listtostring(prices("PART007"), " "), "16|4.25 USD|8.5 USD")
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 uid FROM SC_Data.PurchaseOrderLine WHERE productId = 'PART003'")
	do rs.%Next()
	set line = rs.%Get("uid")
	tstart
	set rs = ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.PurchaseOrderLine SET valueCurrency = 'EUR' WHERE uid = ?", line)
	set changed = rs.%SQLCODE_"|"_rs.%ROWCOUNT
	do ##class(FEFO.Core.Inventory).PurchasePrices(.mixed)
	trollback 1
	do $$$AssertEquals(changed_"|"_$get(mixed("PART003"), "?")_"|"_$listtostring(mixed("PART007"), " "), "0|1||8.5 USD")
}

Method TestPlanOneLot()
{
	set plan = ##class(FEFO.Core.Allocator).Plan({"lines":[{"productId":"part003", "quantity":300}]}, .error)
	do $$$AssertNotTrue($isobject(error), "no error")
	do $$$AssertEquals(plan.status, "complete")
	do $$$AssertEquals(plan.picks.%Size(), 1)
	set pick = plan.picks.%Get(0)
	do $$$AssertEquals(pick.lot, "111f92ef")
	do $$$AssertEquals(pick.quantity, 300)
	do $$$AssertEquals(pick.lotRemaining, 2660)
	do $$$AssertEquals(plan.lines.%Get(0).productId, "PART003", "the product id is matched case-insensitively")
}

/// Two lines draw from one pool: the second line continues where the first stopped.
Method TestPlanSharedPool()
{
	set plan = ##class(FEFO.Core.Allocator).Plan({"lines":[{"productId":"PART003", "quantity":2900}, {"productId":"PART003", "quantity":100}]}, .error)
	do $$$AssertEquals(plan.status, "complete")
	do $$$AssertEquals(plan.picks.%Size(), 3)
	do $$$AssertEquals(plan.picks.%Get(0).lot_"/"_plan.picks.%Get(0).quantity, "111f92ef/2900")
	do $$$AssertEquals(plan.picks.%Get(1).lot_"/"_plan.picks.%Get(1).quantity, "111f92ef/60")
	do $$$AssertEquals(plan.picks.%Get(2).lot_"/"_plan.picks.%Get(2).quantity, "600db225/40")
	do $$$AssertEquals(plan.totals.lots, 2)
}

/// A kit is exploded through the BOM: 50 Classic Holiday Cookie Baskets need 5 parts.
Method TestPlanKit()
{
	set plan = ##class(FEFO.Core.Allocator).Plan({"lines":[{"productId":"PROD001", "quantity":50}]}, .error)
	set line = plan.lines.%Get(0)
	do $$$AssertEquals(line.kind, "kit")
	do $$$AssertEquals(line.components.%Size(), 5)
	do $$$AssertEquals(line.components.%Get(0).productId_"/"_line.components.%Get(0).required, "PART003/100", "2 Butter Sugar Cookies per basket")
	do $$$AssertEquals(line.status, "complete")
	do $$$AssertEquals(line.buildable, 50)
}

/// Short stock: Gingerbread Cookies has 233 pickable units.
Method TestPlanShortage()
{
	set plan = ##class(FEFO.Core.Allocator).Plan({"lines":[{"productId":"PART004", "quantity":1000}]}, .error)
	do $$$AssertEquals(plan.status, "partial")
	do $$$AssertEquals(plan.totals.allocatedUnits, 233)
	do $$$AssertEquals(plan.totals.shortUnits, 767)
	do $$$AssertEquals(plan.shortages.%Size(), 1)
	set none = ##class(FEFO.Core.Allocator).Plan({"lines":[{"productId":"PART004", "quantity":10}], "asOf":"2027-02-28"}, .error)
	do $$$AssertEquals(none.status, "unfilled", "nothing can be picked on 2027-02-28")
}

Method TestPlanUnknownProduct()
{
	set plan = ##class(FEFO.Core.Allocator).Plan({"lines":[{"productId":"PART003", "quantity":1}, {"productId":"NOPE", "quantity":1}]}, .error)
	do $$$AssertEquals(plan, "")
	do $$$AssertEquals(error.error.status, 422)
	do $$$AssertEquals(error.error.code, "unknown_product")
	do $$$AssertEquals(error.error.details.%Get(0).pointer, "/lines/1/productId")
}

/// A shorter minimum shelf life makes older lots pickable.
Method TestMinShelfLife()
{
	set plan = ##class(FEFO.Core.Allocator).Plan({"lines":[{"productId":"PART003", "quantity":10}], "minShelfLifeDays":7}, .error)
	do $$$AssertEquals(plan.picks.%Get(0).lot, "6e74476b", "with 7 days, the lot expiring Dec 19 (8 days left) comes first")
}

}
