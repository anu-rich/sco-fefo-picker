Include %occInclude

/// Reads an OASIS UBL 2.x DespatchAdvice, the advance ship notice a supplier sends when goods leave
/// ("A document used to describe the despatch or delivery of goods and services", UBL 2.1 section 3.1.16;
/// Universal Business Language Version 2.1, OASIS Standard, 04 November 2013,
/// https://docs.oasis-open.org/ubl/os-UBL-2.1/UBL-2.1.html).
/// <p>The document is read with %XML.TextReader. Element names are matched by namespace URI and local name,
/// so any prefixes work. What is read, as element paths of the UBL 2.1 schemas (cac = CommonAggregateComponents-2,
/// cbc = CommonBasicComponents-2):</p>
/// <ul>
/// <li>header: cbc:UBLVersionID, cbc:ID, cbc:UUID, cbc:IssueDate, cbc:IssueTime, cac:OrderReference/cbc:ID;</li>
/// <li>parties: cac:DespatchSupplierParty/cac:Party and cac:DeliveryCustomerParty/cac:Party, each with
/// cac:PartyIdentification/cbc:ID and cac:PartyName/cbc:Name;</li>
/// <li>shipment: cac:Shipment/cbc:ID (the SCO supply shipment uid) and, under cac:Shipment/cac:Delivery,
/// cac:EstimatedDeliveryPeriod, cac:RequestedDeliveryPeriod and cac:PromisedDeliveryPeriod (cbc:EndDate),
/// cac:CarrierParty and cac:Despatch/cbc:ActualDespatchDate;</li>
/// <li>lines: cac:DespatchLine with cbc:ID, cbc:DeliveredQuantity (and its unitCode),
/// cac:OrderLineReference (cbc:LineID, cac:OrderReference/cbc:ID) and cac:Item with cbc:Name,
/// cac:BuyersItemIdentification/cbc:ID (the SCO product id) and cac:ItemInstance with cbc:ManufactureDate
/// and cac:LotIdentification (cbc:LotNumberID, cbc:ExpiryDate).</li>
/// </ul>
/// <p>One lot per despatch line: a lot's quantity is the line's DeliveredQuantity, so an order line delivered
/// in two lots comes as two despatch lines that reference the same order line, which UBL allows (UBL 2.1,
/// section 2.7.1). Documents with a DOCTYPE are refused, so no external entity is ever resolved.</p>
Class FEFO.Inbound.UBL
{

Parameter NSDOCUMENT = "urn:oasis:names:specification:ubl:schema:xsd:DespatchAdvice-2";

Parameter NSCAC = "urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2";

Parameter NSCBC = "urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2";

/// Largest document accepted, in characters.
Parameter MAXLENGTH = 2000000;

/// Read a document given as a stream or a string. Returns the advice as a dynamic object, or "" when it
/// cannot be used; <var>problems</var> then lists every problem as {in:"body", pointer, message}, the pointer
/// being the element path, e.g. /DespatchAdvice/cac:DespatchLine[2]/cac:Item/cac:BuyersItemIdentification/cbc:ID.
/// <var>text</var> returns the document as read.
ClassMethod Parse(document, Output problems As %DynamicArray, Output text As %String) As %DynamicObject
{
	set problems = [], text = ""
	if $isobject(document) {
		do document.Rewind()
		while 'document.AtEnd && ($length(text) <= ..#MAXLENGTH) { set text = text_document.Read(32000) }
	} else {
		set text = document
	}
	if $zstrip(text, "<>W") = "" {
		do ..Problem(problems, "/", "The document is empty")
		quit ""
	}
	if $length(text) > ..#MAXLENGTH {
		do ..Problem(problems, "/", "The document is larger than "_$fnumber(..#MAXLENGTH, ",")_" characters")
		quit ""
	}
	if $zconvert(text, "U") [ "<!DOCTYPE" {
		do ..Problem(problems, "/", "Documents with a DOCTYPE declaration are not accepted")
		quit ""
	}
	set sc = ##class(%XML.TextReader).ParseString(text, .reader)
	if $$$ISERR(sc) {
		do ..Problem(problems, "/", "Not well-formed XML: "_$system.Status.GetErrorText(sc))
		quit ""
	}
	set advice = {"orderReferences":[], "lines":[]}
	set path = "", buffer = "", line = "", count = 0, root = 0
	while reader.Read() {
		set type = reader.NodeType
		if type = "element" {
			if 'root {
				set root = 1
				if (reader.LocalName '= "DespatchAdvice") || (reader.NamespaceUri '= ..#NSDOCUMENT) {
					do ..Problem(problems, "/", "The root element must be DespatchAdvice in the namespace "_..#NSDOCUMENT_" (found "_reader.LocalName_" in "_$select(reader.NamespaceUri = "":"no namespace", 1:reader.NamespaceUri)_")")
					quit
				}
			}
			set path = path_"/"_..Name(reader.NamespaceUri, reader.LocalName), buffer = ""
			if path = "/DespatchAdvice/cac:DespatchLine" {
				set count = count + 1, line = {"index":(count), "lots":0, "instances":0}
			} elseif path = "/DespatchAdvice/cac:DespatchLine/cbc:DeliveredQuantity" {
				if reader.MoveToAttributeName("unitCode") set line.unitCode = reader.Value
				do reader.MoveToElement()
			} elseif path = "/DespatchAdvice/cac:DespatchLine/cac:Item/cac:ItemInstance" {
				set line.instances = line.instances + 1
			} elseif path = "/DespatchAdvice/cac:DespatchLine/cac:Item/cac:ItemInstance/cac:LotIdentification" {
				set line.lots = line.lots + 1
			}
		} elseif (type = "chars") || (type = "cdata") {
			set buffer = buffer_reader.Value
		} elseif type = "endelement" {
			do ..Take(advice, line, path, $zstrip(buffer, "<>W"))
			if path = "/DespatchAdvice/cac:DespatchLine" {
				do advice.lines.%Push(line)
				set line = ""
			}
			set path = $piece(path, "/", 1, *-1), buffer = ""
		}
	}
	if problems.%Size() quit ""
	do ..Validate(advice, problems)
	if problems.%Size() quit ""
	quit advice
}

/// cac:Name, cbc:Name, the document element's own name, or {namespace}Name for any other namespace.
ClassMethod Name(uri As %String, local As %String) As %String [ Private ]
{
	quit $case(uri, ..#NSCAC:"cac:"_local, ..#NSCBC:"cbc:"_local, ..#NSDOCUMENT:local, :"{"_uri_"}"_local)
}

/// Keep the text of one element when its path is one the goods-in check uses.
ClassMethod Take(advice As %DynamicObject, line, path As %String, value As %String) [ Private ]
{
	set head = "/DespatchAdvice/", party = "/cac:Party/cac:PartyIdentification/cbc:ID", name = "/cac:Party/cac:PartyName/cbc:Name"
	set delivery = head_"cac:Shipment/cac:Delivery/", prefix = head_"cac:DespatchLine/"
	if $isobject(line) && ($extract(path, 1, $length(prefix)) = prefix) {
		set sub = $extract(path, $length(prefix) + 1, *), item = "cac:Item/cac:ItemInstance/"
		if sub = "cbc:ID" {
			set line.lineId = value
		} elseif sub = "cbc:DeliveredQuantity" {
			set line.quantityText = value
		} elseif (sub = "cac:OrderLineReference/cbc:LineID") && (line.orderLineId = "") {
			set line.orderLineId = value
		} elseif (sub = "cac:OrderLineReference/cac:OrderReference/cbc:ID") && (line.orderId = "") {
			set line.orderId = value
		} elseif sub = "cac:Item/cbc:Name" {
			set line.name = value
		} elseif sub = "cac:Item/cac:BuyersItemIdentification/cbc:ID" {
			set line.productId = value
		} elseif sub = "cac:Item/cac:SellersItemIdentification/cbc:ID" {
			set line.sellersItemId = value
		} elseif sub = (item_"cbc:ManufactureDate") {
			set line.manufactureDate = value
		} elseif sub = (item_"cbc:BestBeforeDate") {
			set line.bestBeforeDate = value
		} elseif sub = (item_"cac:LotIdentification/cbc:LotNumberID") {
			set line.lotNumber = value
		} elseif sub = (item_"cac:LotIdentification/cbc:ExpiryDate") {
			set line.expiryDate = value
		}
		quit
	}
	if path = (head_"cbc:UBLVersionID") {
		set advice.ublVersion = value
	} elseif path = (head_"cbc:ID") {
		set advice.id = value
	} elseif path = (head_"cbc:UUID") {
		set advice.uuid = value
	} elseif path = (head_"cbc:IssueDate") {
		set advice.issueDate = value
	} elseif path = (head_"cbc:IssueTime") {
		set advice.issueTime = value
	} elseif path = (head_"cac:OrderReference/cbc:ID") {
		do advice.orderReferences.%Push(value)
	} elseif path = (head_"cac:DespatchSupplierParty"_party) {
		set advice.supplierId = value
	} elseif path = (head_"cac:DespatchSupplierParty"_name) {
		set advice.supplierName = value
	} elseif path = (head_"cac:DeliveryCustomerParty"_party) {
		set advice.siteId = value
	} elseif path = (head_"cac:DeliveryCustomerParty"_name) {
		set advice.siteName = value
	} elseif path = (head_"cac:Shipment/cbc:ID") {
		set advice.shipmentId = value
	} elseif path = (delivery_"cac:EstimatedDeliveryPeriod/cbc:EndDate") {
		set advice.estimatedArrival = value
	} elseif (path = (delivery_"cac:EstimatedDeliveryPeriod/cbc:StartDate")) && (advice.estimatedArrival = "") {
		set advice.estimatedArrival = value
	} elseif path = (delivery_"cac:RequestedDeliveryPeriod/cbc:EndDate") {
		set advice.requestedDelivery = value
	} elseif path = (delivery_"cac:PromisedDeliveryPeriod/cbc:EndDate") {
		set advice.promisedDelivery = value
	} elseif path = (delivery_"cac:CarrierParty/cac:PartyIdentification/cbc:ID") {
		set advice.carrierId = value
	} elseif path = (delivery_"cac:CarrierParty/cac:PartyName/cbc:Name") {
		set advice.carrierName = value
	} elseif path = (delivery_"cac:Despatch/cbc:ActualDespatchDate") {
		set advice.despatchDate = value
	}
}

/// What the goods-in check needs; each problem names the element path.
ClassMethod Validate(advice As %DynamicObject, problems As %DynamicArray) [ Private ]
{
	set head = "/DespatchAdvice/"
	if (advice.ublVersion '= "") && ($extract(advice.ublVersion, 1, 2) '= "2.") {
		do ..Problem(problems, head_"cbc:UBLVersionID", "UBL 2.x is expected; this document says "_advice.ublVersion)
	}
	if advice.id = "" do ..Problem(problems, head_"cbc:ID", "is required: the despatch advice number")
	for field = "id", "uuid", "supplierId", "siteId", "shipmentId", "carrierId" {
		if $length(advice.%Get(field)) > 64 do ..Problem(problems, ..FieldPath(field), "has more than 64 characters")
	}
	for field = "issueDate", "estimatedArrival", "requestedDelivery", "promisedDelivery", "despatchDate" {
		set value = advice.%Get(field)
		if value = "" continue
		set date = ..Date(value)
		if date = "" {
			do ..Problem(problems, ..FieldPath(field), "must be a date (YYYY-MM-DD); found "_value)
		} else {
			do advice.%Set(field, date)
		}
	}
	if advice.issueDate = "" do ..Problem(problems, head_"cbc:IssueDate", "is required")
	if advice.supplierId = "" do ..Problem(problems, head_"cac:DespatchSupplierParty/cac:Party/cac:PartyIdentification/cbc:ID", "is required: the supplier (an SCO supplier id)")
	if advice.siteId = "" do ..Problem(problems, head_"cac:DeliveryCustomerParty/cac:Party/cac:PartyIdentification/cbc:ID", "is required: the receiving site (an SCO location id)")
	if advice.shipmentId = "" do ..Problem(problems, head_"cac:Shipment/cbc:ID", "is required: the supply shipment (an SCO supply shipment uid)")
	if advice.lines.%Size() = 0 do ..Problem(problems, head_"cac:DespatchLine", "at least one despatch line is required")
	set iter = advice.lines.%GetIterator()
	while iter.%GetNext(.k, .line) {
		set at = head_"cac:DespatchLine["_line.index_"]/", lot = at_"cac:Item/cac:ItemInstance/cac:LotIdentification/"
		if line.lineId = "" {
			do ..Problem(problems, at_"cbc:ID", "is required")
		} elseif $data(seen(line.lineId)) {
			do ..Problem(problems, at_"cbc:ID", "line "_line.lineId_" appears twice")
		}
		if line.lineId '= "" set seen(line.lineId) = 1
		set quantity = line.quantityText
		if '$isvalidnum(quantity) || (+quantity <= 0) {
			do ..Problem(problems, at_"cbc:DeliveredQuantity", "must be a positive number"_$select(quantity = "":"", 1:"; found "_quantity))
		} else {
			set line.quantity = +quantity
		}
		do line.%Remove("quantityText")
		if line.productId = "" do ..Problem(problems, at_"cac:Item/cac:BuyersItemIdentification/cbc:ID", "is required: the buyer's item id (the SCO product id)")
		if (line.instances > 1) || (line.lots > 1) {
			do ..Problem(problems, at_"cac:Item/cac:ItemInstance", "one lot per despatch line: send each lot on its own despatch line")
		}
		if line.lotNumber = "" do ..Problem(problems, lot_"cbc:LotNumberID", "is required: the lot number")
		set fields = $listbuild("lineId:cbc:ID", "orderId:cac:OrderLineReference/cac:OrderReference/cbc:ID",
			"orderLineId:cac:OrderLineReference/cbc:LineID", "productId:cac:Item/cac:BuyersItemIdentification/cbc:ID",
			"lotNumber:cac:Item/cac:ItemInstance/cac:LotIdentification/cbc:LotNumberID"), ptr = 0
		while $listnext(fields, ptr, field) {
			if $length(line.%Get($piece(field, ":", 1))) > 64 do ..Problem(problems, at_$piece(field, ":", 2, *), "has more than 64 characters")
		}
		if $length(line.unitCode) > 10 do ..Problem(problems, at_"cbc:DeliveredQuantity/@unitCode", "has more than 10 characters")
		set expiry = ..Date(line.expiryDate)
		if expiry = "" {
			do ..Problem(problems, lot_"cbc:ExpiryDate", "is required and must be a date (YYYY-MM-DD)"_$select(line.expiryDate = "":"", 1:"; found "_line.expiryDate))
		} else {
			set line.expiryDate = expiry
		}
		if line.manufactureDate '= "" set line.manufactureDate = ..Date(line.manufactureDate)
		do line.%Remove("lots"), line.%Remove("instances")
	}
}

/// YYYY-MM-DD for an xsd:date (with or without a time zone such as Z or +01:00), or "".
ClassMethod Date(value As %String) As %String
{
	set value = $zstrip(value, "<>W")
	if $extract(value, 1, 10) '? 4N1"-"2N1"-"2N quit ""
	set rest = $extract(value, 11, *)
	if (rest '= "") && (rest '= "Z") && (rest '? 1(1"+",1"-")2N1":"2N) quit ""
	quit ##class(FEFO.AsOf).Resolve($extract(value, 1, 10))
}

ClassMethod FieldPath(field As %String) As %String [ Private ]
{
	set delivery = "/DespatchAdvice/cac:Shipment/cac:Delivery/"
	set party = "/cac:Party/cac:PartyIdentification/cbc:ID"
	quit $case(field, "id":"/DespatchAdvice/cbc:ID", "uuid":"/DespatchAdvice/cbc:UUID",
		"supplierId":"/DespatchAdvice/cac:DespatchSupplierParty"_party, "siteId":"/DespatchAdvice/cac:DeliveryCustomerParty"_party,
		"shipmentId":"/DespatchAdvice/cac:Shipment/cbc:ID", "carrierId":delivery_"cac:CarrierParty/cac:PartyIdentification/cbc:ID",
		"issueDate":"/DespatchAdvice/cbc:IssueDate",
		"estimatedArrival":delivery_"cac:EstimatedDeliveryPeriod/cbc:EndDate",
		"requestedDelivery":delivery_"cac:RequestedDeliveryPeriod/cbc:EndDate",
		"promisedDelivery":delivery_"cac:PromisedDeliveryPeriod/cbc:EndDate",
		"despatchDate":delivery_"cac:Despatch/cbc:ActualDespatchDate", :"/DespatchAdvice")
}

ClassMethod Problem(problems As %DynamicArray, pointer As %String, message As %String) [ Private ]
{
	if problems.%Size() < 50 do problems.%Push({"in":"body", "pointer":(pointer), "message":(message)})
}

}
