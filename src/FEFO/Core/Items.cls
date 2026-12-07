Include %occInclude

/// Items as the API shows them: product fields, part or kit, stock by expiry status, the next lot to pick,
/// kit components with how many kits the pickable stock allows, and the inventory thresholds.
Class FEFO.Core.Items
{

/// One item, or "" when the product does not exist.
ClassMethod Item(id As %String, asOf As %String, minDays As %Integer, site As %String = "") As %DynamicObject
{
	set id = ##class(FEFO.Core.Inventory).FindProduct(id, .info)
	if id = "" quit ""
	set parts = ##class(FEFO.Core.Inventory).Components(id, asOf, .components)
	set item = {"productId":(id), "name":(info.name), "type":(info.type), "category":(info.category), "family":(info.family), "kind":($select(parts:"kit", 1:"part"))}
	set count = ##class(FEFO.Core.Inventory).Lots(id, asOf, minDays, site, .lots)
	set item.stock = ##class(FEFO.Core.Inventory).Summary(count, .lots)
	for i = 1:1:count {
		if lots(i).pickable {
			set item.nextLot = lots(i)
			quit
		}
	}
	if parts {
		set list = [], buildable = ""
		for c = 1:1:parts {
			set part = $list(components(c), 1), per = $list(components(c), 2)
			kill partLots
			set partCount = ##class(FEFO.Core.Inventory).Lots(part, asOf, minDays, site, .partLots)
			set pickable = ##class(FEFO.Core.Inventory).Summary(partCount, .partLots).pickableUnits
			do list.%Push({"productId":(part), "name":(##class(FEFO.Core.Inventory).ProductName(part)), "perKit":(per), "pickableUnits":(pickable)})
			set can = pickable \ per
			set buildable = $select(buildable = "":can, can < buildable:can, 1:buildable)
		}
		set item.components = list, item.buildable = +buildable
	}
	set threshold = ##class(FEFO.Core.Inventory).Threshold(id, site)
	if $isobject(threshold) {
		do threshold.%Set("pickableBelowLower", item.stock.pickableUnits < threshold.lower, "boolean")
		set item.threshold = threshold
	} else {
		do item.%Set("threshold", "", "null")
	}
	quit item
}

/// Product ids in id order, optionally filtered by a search text (id or name, case-insensitive).
ClassMethod Ids(search As %String = "", Output ids) As %Integer
{
	kill ids
	set count = 0, search = $zconvert(search, "U")
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product ORDER BY uid")
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
	while rs.%Next() {
		if (search '= "") && '($zconvert(rs.%Get("uid"), "U") [ search) && '($zconvert(rs.%Get("name"), "U") [ search) continue
		set count = count + 1, ids(count) = rs.%Get("uid")
	}
	quit count
}

}
