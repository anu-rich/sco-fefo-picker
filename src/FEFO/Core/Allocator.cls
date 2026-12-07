Include %occInclude

/// FEFO allocation for pick plans (POST /pick-plans).
/// <ul>
/// <li>Lines are allocated in request order from one shared pool, so two lines never get the same units.</li>
/// <li>A kit (a product with BOM lines, such as a gift basket) is exploded into its parts; a part line
/// is its own single component.</li>
/// <li>Each component takes from its pickable lots in FEFO order (see <class>FEFO.Core.Inventory</class>);
/// what the lots cannot cover is a shortage. A line is complete, partial or unfilled; so is the plan.</li>
/// <li>Nothing is stored or reserved: the plan is a calculation over SCO's current data.</li>
/// </ul>
Class FEFO.Core.Allocator
{

/// Build a plan from a request body that has passed the contract check. Returns the plan, or "" with
/// <var>error</var> set (an error object for the API) when a line names a product that does not exist.
ClassMethod Plan(request As %DynamicObject, Output error As %DynamicObject) As %DynamicObject
{
	set error = ""
	set asOf = ##class(FEFO.AsOf).Date(request.asOf)
	set minDays = $select(request.%IsDefined("minShelfLifeDays"):+request.minShelfLifeDays, 1:##class(FEFO.Core.Inventory).#MINSHELFLIFEDAYS)
	set site = request.site, count = request.lines.%Size()

	// every product must exist before anything is allocated
	set details = []
	for i = 0:1:count - 1 {
		set wanted = request.lines.%Get(i).productId
		set id = ##class(FEFO.Core.Inventory).FindProduct(wanted, .info)
		if id = "" {
			do details.%Push({"in":"body", "pointer":("/lines/"_i_"/productId"), "message":("there is no product "_wanted)})
			continue
		}
		set product(i) = id, productName(i) = info.name
	}
	if details.%Size() {
		set error = ##class(FEFO.API.Errors).Object(422, "unknown_product", ##class(FEFO.API.Errors).Summary(details), details)
		quit ""
	}

	set picks = [], lines = [], shortages = [], seq = 0, requested = 0, allocated = 0, lotsUsed = 0
	set complete = 0, unfilled = 0
	for i = 0:1:count - 1 {
		set quantity = +request.lines.%Get(i).quantity
		kill parts
		set partCount = ##class(FEFO.Core.Inventory).Components(product(i), asOf, .parts)
		set kind = $select(partCount:"kit", 1:"part")
		if 'partCount set partCount = 1, parts(1) = $listbuild(product(i), 1)
		set components = [], lineAllocated = 0, lineShort = 0, buildable = ""
		for c = 1:1:partCount {
			set part = $list(parts(c), 1), per = $list(parts(c), 2), need = quantity * per, got = 0
			if '$data(lotCount(part)) {
				kill found
				set lotCount(part) = ##class(FEFO.Core.Inventory).Lots(part, asOf, minDays, site, .found)
				merge lotsOf(part) = found
				set partName(part) = ##class(FEFO.Core.Inventory).ProductName(part)
			}
			for k = 1:1:lotCount(part) {
				quit:got=need
				set lot = lotsOf(part, k)
				if 'lot.pickable continue
				set lotId = lot.lotId
				set free = $select($data(pool(lotId)):pool(lotId), 1:lot.available)
				if free <= 0 continue
				set take = $select(free < (need - got):free, 1:need - got)
				set pool(lotId) = free - take, got = got + take
				if '$data(touched(lotId)) set touched(lotId) = 1, lotsUsed = lotsUsed + 1
				set seq = seq + 1
				set pick = {"seq":(seq), "line":(i + 1), "productId":(part), "name":(partName(part)),
					"lotId":(lotId), "lot":(lot.lot), "site":(lot.site), "quantity":(take),
					"expirationDate":(lot.expirationDate), "daysLeft":(lot.daysLeft), "lotRemaining":(pool(lotId)),
					"instruction":(##class(FEFO.Core.Text).Instruction(take, lot.lot, lot.expirationDate, lot.daysLeft))}
				if lot.%GetTypeOf("expirationDate") = "null" {
					do pick.%Set("expirationDate", "", "null")
					do pick.%Set("daysLeft", "", "null")
				}
				do picks.%Push(pick)
			}
			set short = need - got
			do components.%Push({"productId":(part), "name":(partName(part)), "perUnit":(per), "required":(need), "allocated":(got), "short":(short)})
			if short > 0 do shortages.%Push({"line":(i + 1), "productId":(part), "name":(partName(part)), "required":(need), "allocated":(got), "short":(short)})
			set requested = requested + need, allocated = allocated + got
			set lineAllocated = lineAllocated + got, lineShort = lineShort + short
			if kind = "kit" {
				set can = got \ per
				set buildable = $select(buildable = "":can, can < buildable:can, 1:buildable)
			}
		}
		set status = $select(lineShort = 0:"complete", lineAllocated = 0:"unfilled", 1:"partial")
		if status = "complete" set complete = complete + 1
		if status = "unfilled" set unfilled = unfilled + 1
		set line = {"line":(i + 1), "productId":(product(i)), "name":(productName(i)), "quantity":(quantity), "kind":(kind), "status":(status)}
		if kind = "kit" set line.buildable = +buildable
		set line.components = components
		do lines.%Push(line)
	}

	set plan = {}
	if request.reference '= "" {
		set plan.reference = request.reference
	} else {
		do plan.%Set("reference", "", "null")
	}
	set plan.asOf = asOf, plan.minShelfLifeDays = minDays
	if site '= "" {
		set plan.site = site
	} else {
		do plan.%Set("site", "", "null")
	}
	set plan.status = $select(complete = count:"complete", unfilled = count:"unfilled", 1:"partial")
	set plan.totals = {"lines":(count), "requestedUnits":(requested), "allocatedUnits":(allocated), "shortUnits":(requested - allocated), "picks":(seq), "lots":(lotsUsed)}
	set plan.lines = lines, plan.picks = picks, plan.shortages = shortages
	quit plan
}

}
