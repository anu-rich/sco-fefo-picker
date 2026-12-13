Include %occInclude

/// Reads SCO's inventory and catalog tables (SC_Data.ProductInventory, Product, BOM, InventoryThreshold) and
/// works out each lot's state on an as-of date.
/// <ul>
/// <li>Days left = calendar days from the as-of date to the date of the expiration timestamp.</li>
/// <li>Available = quantity minus quantityReserved.</li>
/// <li>A lot can be picked when it has available stock and more days left than the minimum shelf life
/// (21 by default: the contest's "too soon to ship within the next 3 weeks"); expired lots never.
/// Lots without an expiration date can always be picked.</li>
/// <li>FEFO order: earliest expiration timestamp first, lots without an expiration date last, then lot id.</li>
/// <li>The value of a lot in stock is its quantity at the purchase price of its product (<method>PurchasePrices</method>).</li>
/// </ul>
Class FEFO.Core.Inventory
{

/// Default minimum shelf life in days.
Parameter MINSHELFLIFEDAYS = 21;

/// Canonical product id for <var>id</var> (case-insensitive), or "" when there is no such product.
/// <var>info</var> gets productId, name, type, category and family.
ClassMethod FindProduct(id As %String, Output info As %DynamicObject) As %String
{
	set info = ""
	if id = "" quit ""
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 uid, name, ""type"" AS ptype, productCategory, productFamily FROM SC_Data.Product WHERE UPPER(uid) = UPPER(?)", id)
	do ..Check(rs)
	if 'rs.%Next() quit ""
	set info = {"productId":(rs.%Get("uid")), "name":(rs.%Get("name")), "type":(rs.%Get("ptype")), "category":(rs.%Get("productCategory")), "family":(rs.%Get("productFamily"))}
	quit rs.%Get("uid")
}

/// Product name, or the id itself when the product is unknown.
ClassMethod ProductName(id As %String) As %String
{
	if id = "" quit ""
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name FROM SC_Data.Product WHERE uid = ?", id)
	if (rs.%SQLCODE = 0) && rs.%Next() && (rs.%Get("name") '= "") quit rs.%Get("name")
	quit id
}

/// BOM components of a kit, for kits built from parts (the gift baskets). Returns the number of components;
/// <var>parts</var>(i) = $lb(part id, quantity per kit). Alternate lines and lines outside their effective
/// dates on <var>asOf</var> are left out. A product without BOM lines returns 0.
ClassMethod Components(productId As %String, asOf As %String, Output parts) As %Integer
{
	kill parts
	set count = 0
	set sql = "SELECT uid, itemId, quantity, isAlternate, %ODBCOUT(effectiveStartDate) AS fromDate, %ODBCOUT(effectiveEndDate) AS toDate FROM SC_Data.BOM WHERE productId = ? ORDER BY uid"
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql, productId)
	do ..Check(rs)
	while rs.%Next() {
		if +rs.%Get("isAlternate") continue
		set from = $extract(rs.%Get("fromDate"), 1, 10), to = $extract(rs.%Get("toDate"), 1, 10)
		if (from '= "") && (from ] asOf) continue
		if (to '= "") && (asOf ] to) continue
		if (rs.%Get("itemId") = "") || (+rs.%Get("quantity") <= 0) continue
		set count = count + 1, parts(count) = $listbuild(rs.%Get("itemId"), +rs.%Get("quantity"))
	}
	quit count
}

/// Kits (products with BOM lines) that use a part.
ClassMethod KitsUsing(partId As %String) As %List
{
	set list = ""
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT productId FROM SC_Data.BOM WHERE itemId = ? ORDER BY productId", partId)
	do ..Check(rs)
	while rs.%Next() { set list = list_$listbuild(rs.%Get("productId")) }
	quit list
}

/// The lots of a product in FEFO order with their state on <var>asOf</var>. Returns the number of lots;
/// <var>lots</var>(i) is a dynamic object: lotId, lot, productId, site, quantity, reserved, available,
/// expiresAt, expirationDate, daysLeft, status, pickable, skipReason.
ClassMethod Lots(productId As %String, asOf As %String, minDays As %Integer, site As %String = "", Output lots) As %Integer
{
	kill lots
	set sql = "SELECT uid, siteLocationId, quantity, quantityReserved, %ODBCOUT(expirationDate) AS expiresAt FROM SC_Data.ProductInventory WHERE productId = ?"
	if site '= "" {
		set rs = ##class(%SQL.Statement).%ExecDirect(, sql_" AND UPPER(siteLocationId) = UPPER(?)", productId, site)
	} else {
		set rs = ##class(%SQL.Statement).%ExecDirect(, sql, productId)
	}
	do ..Check(rs)
	while rs.%Next() {
		set expiresAt = $piece(rs.%Get("expiresAt"), ".", 1), uid = rs.%Get("uid")
		// sort key: dated lots first, then the expiration timestamp, then the lot id
		set sorted(expiresAt = "", $select(expiresAt = "":" ", 1:expiresAt), uid) = $listbuild(rs.%Get("siteLocationId"), +rs.%Get("quantity"), +rs.%Get("quantityReserved"), expiresAt)
	}
	set count = 0, k1 = ""
	for {
		set k1 = $order(sorted(k1))
		quit:k1=""
		set k2 = ""
		for {
			set k2 = $order(sorted(k1, k2))
			quit:k2=""
			set uid = ""
			for {
				set uid = $order(sorted(k1, k2, uid), 1, data)
				quit:uid=""
				set count = count + 1, lots(count) = ..LotObject(productId, uid, data, asOf, minDays)
			}
		}
	}
	quit count
}

/// One lot as a dynamic object.
ClassMethod LotObject(productId As %String, uid As %String, data As %List, asOf As %String, minDays As %Integer) As %DynamicObject
{
	set site = $list(data, 1), quantity = $list(data, 2), reserved = $list(data, 3), expiresAt = $list(data, 4)
	set available = quantity - reserved
	set date = $extract(expiresAt, 1, 10)
	set left = $select(date = "":"", 1:$zdateh(date, 3) - $zdateh(asOf, 3))
	set reason = $select(available <= 0:"noStock", left = "":"", left <= 0:"expired", left <= minDays:"tooSoonToShip", 1:"")
	set lot = {
		"lotId":(uid), "lot":($extract(uid, 1, 8)), "productId":(productId), "site":(site),
		"quantity":(quantity), "reserved":(reserved), "available":(available),
		"expiresAt":(expiresAt), "expirationDate":(date), "daysLeft":(left),
		"status":(..Status(left, minDays))
	}
	if date = "" {
		do lot.%Set("expiresAt", "", "null")
		do lot.%Set("expirationDate", "", "null")
		do lot.%Set("daysLeft", "", "null")
	}
	do lot.%Set("pickable", reason = "", "boolean")
	if reason = "" {
		do lot.%Set("skipReason", "", "null")
	} else {
		set lot.skipReason = reason
	}
	quit lot
}

/// Expired (0 days left or fewer), TooSoonToShip (1 to minDays), OkToShip, or NoExpiryDate.
ClassMethod Status(daysLeft As %String, minDays As %Integer) As %String
{
	if daysLeft = "" quit "NoExpiryDate"
	quit $select(daysLeft <= 0:"Expired", daysLeft <= minDays:"TooSoonToShip", 1:"OkToShip")
}

/// Stock of a product from its lots: lots and units in stock, pickable lots and units, and per status.
ClassMethod Summary(count As %Integer, ByRef lots) As %DynamicObject
{
	set stock = {"lots":0, "units":0, "pickableLots":0, "pickableUnits":0,
		"Expired":{"lots":0, "units":0}, "TooSoonToShip":{"lots":0, "units":0}, "OkToShip":{"lots":0, "units":0}}
	for i = 1:1:count {
		set lot = lots(i)
		if lot.available <= 0 continue
		set stock.lots = stock.lots + 1, stock.units = stock.units + lot.available
		if lot.pickable set stock.pickableLots = stock.pickableLots + 1, stock.pickableUnits = stock.pickableUnits + lot.available
		set bucket = stock.%Get(lot.status)
		if $isobject(bucket) set bucket.lots = bucket.lots + 1, bucket.units = bucket.units + lot.available
	}
	quit stock
}

/// Lower and upper inventory thresholds of a product (summed over sites when <var>site</var> is ""),
/// or "" when there are none.
ClassMethod Threshold(productId As %String, site As %String = "") As %DynamicObject
{
	set sql = "SELECT COUNT(*) AS n, SUM(quantityLowerThreshold) AS lowq, SUM(quantityUpperThreshold) AS highq FROM SC_Data.InventoryThreshold WHERE productId = ?"
	if site '= "" {
		set rs = ##class(%SQL.Statement).%ExecDirect(, sql_" AND UPPER(siteLocationId) = UPPER(?)", productId, site)
	} else {
		set rs = ##class(%SQL.Statement).%ExecDirect(, sql, productId)
	}
	do ..Check(rs)
	if 'rs.%Next() || 'rs.%Get("n") quit ""
	quit {"lower":(+rs.%Get("lowq")), "upper":(+rs.%Get("highq"))}
}

/// What a unit of each product costs: <var>prices</var>(product id in upper case) = $lb(price, currency). The same rule as
/// for a lot on a truck (<class>FEFO.Inbound.GoodsIn</class>), value / quantity of the purchase order line; SCO's stock does
/// not say which order line a lot came with, so here it is all order lines of the product together. In the contest's data
/// every product has one price in all its lines. A product without an order line, or bought in several currencies, has none.
ClassMethod PurchasePrices(Output prices)
{
	kill prices
	set sql = "SELECT productId, valueCurrency, SUM(""value"") AS amount, SUM(quantity) AS units FROM SC_Data.PurchaseOrderLine WHERE ""value"" IS NOT NULL AND quantity > 0 GROUP BY productId, valueCurrency"
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
	do ..Check(rs)
	while rs.%Next() {
		set product = $zconvert(rs.%Get("productId"), "U")
		if (product = "") || (rs.%Get("valueCurrency") = "") continue
		set prices(product) = $select($data(prices(product)):"", 1:$listbuild(rs.%Get("amount") / rs.%Get("units"), rs.%Get("valueCurrency")))
	}
}

/// Throw when an SQL statement failed.
ClassMethod Check(rs) [ Private ]
{
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
}

}
