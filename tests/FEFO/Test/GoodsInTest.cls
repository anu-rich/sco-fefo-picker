Include %occInclude

/// Goods in: reading UBL 2.x despatch advices, the 21-day check at arrival, the documents of data/own/ as
/// received at install, and the SCO issues for the lots to refuse. Expected values were computed from the
/// documents and the contest CSV files by tests/py/ubl_oracle.py.
Class FEFO.Test.GoodsInTest Extends %UnitTest.TestCase
{

/// A small despatch advice written for this test: two lots of one order line, one of them short-dated.
XData Sample [ MimeType = application/xml ]
{
<DespatchAdvice xmlns="urn:oasis:names:specification:ubl:schema:xsd:DespatchAdvice-2" xmlns:a="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2" xmlns:b="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2">
  <b:UBLVersionID>2.1</b:UBLVersionID>
  <b:ID>DA-UNIT-TEST-1</b:ID>
  <b:IssueDate>2026-12-10</b:IssueDate>
  <a:DespatchSupplierParty><a:Party><a:PartyIdentification><b:ID>SUP-0002</b:ID></a:PartyIdentification><a:PartyName><b:Name>Golden Oven Bakery</b:Name></a:PartyName></a:Party></a:DespatchSupplierParty>
  <a:DeliveryCustomerParty><a:Party><a:PartyIdentification><b:ID>LOC-WARE-001</b:ID></a:PartyIdentification></a:Party></a:DeliveryCustomerParty>
  <a:Shipment>
    <b:ID>unit-test-shipment</b:ID>
    <a:Delivery>
      <a:RequestedDeliveryPeriod><b:EndDate>2026-12-18</b:EndDate></a:RequestedDeliveryPeriod>
      <a:EstimatedDeliveryPeriod><b:EndDate>2026-12-20Z</b:EndDate></a:EstimatedDeliveryPeriod>
    </a:Delivery>
  </a:Shipment>
  <a:DespatchLine>
    <b:ID>1</b:ID>
    <b:DeliveredQuantity unitCode="EA">100</b:DeliveredQuantity>
    <a:OrderLineReference><b:LineID>10</b:LineID><a:OrderReference><b:ID>PO-1</b:ID></a:OrderReference></a:OrderLineReference>
    <a:Item><b:Name>Butter Sugar Cookies (12 ct)</b:Name><a:BuyersItemIdentification><b:ID>part003</b:ID></a:BuyersItemIdentification>
      <a:ItemInstance><a:LotIdentification><b:LotNumberID>L-OK</b:LotNumberID><b:ExpiryDate>2027-01-11</b:ExpiryDate></a:LotIdentification></a:ItemInstance></a:Item>
  </a:DespatchLine>
  <a:DespatchLine>
    <b:ID>2</b:ID>
    <b:DeliveredQuantity unitCode="EA">40</b:DeliveredQuantity>
    <a:OrderLineReference><b:LineID>10</b:LineID><a:OrderReference><b:ID>PO-1</b:ID></a:OrderReference></a:OrderLineReference>
    <a:Item><a:BuyersItemIdentification><b:ID>PART003</b:ID></a:BuyersItemIdentification>
      <a:ItemInstance><a:LotIdentification><b:LotNumberID>L-SHORT</b:LotNumberID><b:ExpiryDate>2027-01-10</b:ExpiryDate></a:LotIdentification></a:ItemInstance></a:Item>
  </a:DespatchLine>
</DespatchAdvice>
}

ClassMethod SampleText() As %String
{
	set xdata = ##class(%Dictionary.CompiledXData).%OpenId($classname()_"||Sample", 0)
	do xdata.Data.Rewind()
	quit xdata.Data.Read(100000)
}

/// Any prefixes work: the reader matches namespaces, not prefixes.
Method TestParse()
{
	set advice = ##class(FEFO.Inbound.UBL).Parse(..SampleText(), .problems)
	do $$$AssertTrue($isobject(advice), "parsed: "_problems.%ToJSON())
	quit:'$isobject(advice)
	do $$$AssertEquals(advice.id_"|"_advice.supplierId_"|"_advice.siteId_"|"_advice.shipmentId, "DA-UNIT-TEST-1|SUP-0002|LOC-WARE-001|unit-test-shipment")
	do $$$AssertEquals(advice.estimatedArrival_"|"_advice.requestedDelivery, "2026-12-20|2026-12-18", "a time zone after the date is allowed")
	do $$$AssertEquals(advice.lines.%Size(), 2)
	set line = advice.lines.%Get(0)
	do $$$AssertEquals(line.lineId_"|"_line.quantity_"|"_line.unitCode_"|"_line.orderId_"|"_line.orderLineId, "1|100|EA|PO-1|10")
	do $$$AssertEquals(line.productId_"|"_line.lotNumber_"|"_line.expiryDate, "part003|L-OK|2027-01-11")
}

/// On Dec 11 the shipment is expected Dec 20: lot L-OK has 22 days left at arrival (accept), L-SHORT 21 (refuse).
Method TestTheTwentyOneDayRuleAtArrival()
{
	set advice = ##class(FEFO.Inbound.UBL).Parse(..SampleText(), .problems)
	set check = ##class(FEFO.Inbound.GoodsIn).Check(advice, "2026-12-11", 21)
	do $$$AssertEquals(check.expectedArrival_"|"_check.overdueDays_"|"_check.daysVersusRequested_"|"_check.timing, "2026-12-20|0|2|late")
	set ok = check.lots.%Get(0), short = check.lots.%Get(1)
	do $$$AssertEquals(ok.productId, "PART003", "the product id as SCO spells it")
	do $$$AssertEquals(ok.daysLeftAtArrival_"|"_ok.verdict_"|"_ok.lastPickDate_"|"_ok.pickableDays, "22|accept|2026-12-20|1")
	do $$$AssertEquals(short.daysLeftAtArrival_"|"_short.verdict_"|"_short.reason_"|"_short.pickableDays, "21|refuse|tooShortToShip|0")
	do $$$AssertEquals(check.summary.acceptedUnits_"|"_check.summary.refusedUnits, "100|40")
	do $$$AssertTrue('check.incoming, "SCO does not know this shipment, so it is not incoming supply")
	do $$$AssertEquals(short.%GetTypeOf("value")_"|"_check.summary.refusedValue_"|"_check.summary.%GetTypeOf("currency"), "null|0|null", "no purchase order line, no price")
	do $$$AssertTrue(check.warnings.%ToJSON() [ "SCO has no supply shipment", check.warnings.%ToJSON())
	do $$$AssertEquals(check.%GetTypeOf("promisedDelivery")_"|"_check.daysPastPromised, "null|0", "no promised date in the document, and SCO does not know the shipment")
	// a week after its ETA the shipment is expected on the as-of date; the promised date is another matter
	set check = ##class(FEFO.Inbound.GoodsIn).Check(advice, "2026-12-27", 21)
	do $$$AssertEquals(check.expectedArrival_"|"_check.overdueDays_"|"_check.daysPastPromised, "2026-12-27|7|0")
	do $$$AssertEquals(check.lots.%Get(0).daysLeftAtArrival_"|"_check.lots.%Get(0).verdict, "15|refuse", "late arrival, less shelf life")
}

Method TestProblemsNameTheElement()
{
	set text = $replace(..SampleText(), "<b:LotNumberID>L-OK</b:LotNumberID>", "")
	set text = $replace(text, "<b:ExpiryDate>2027-01-10</b:ExpiryDate>", "<b:ExpiryDate>10.01.2027</b:ExpiryDate>")
	set advice = ##class(FEFO.Inbound.UBL).Parse(text, .problems)
	do $$$AssertEquals(advice, "", "refused")
	set found = problems.%ToJSON()
	do $$$AssertTrue(found [ "/DespatchAdvice/cac:DespatchLine[1]/cac:Item/cac:ItemInstance/cac:LotIdentification/cbc:LotNumberID", found)
	do $$$AssertTrue(found [ "/DespatchAdvice/cac:DespatchLine[2]/cac:Item/cac:ItemInstance/cac:LotIdentification/cbc:ExpiryDate", found)
	set advice = ##class(FEFO.Inbound.UBL).Parse("<!DOCTYPE x [<!ENTITY e SYSTEM ""file:///etc/passwd"">]><DespatchAdvice/>", .problems)
	do $$$AssertTrue((advice = "") && (problems.%ToJSON() [ "DOCTYPE"), "no DOCTYPE, so no external entity")
	set advice = ##class(FEFO.Inbound.UBL).Parse("<Invoice xmlns=""urn:oasis:names:specification:ubl:schema:xsd:Invoice-2""/>", .problems)
	do $$$AssertTrue((advice = "") && (problems.%ToJSON() [ "root element must be DespatchAdvice"), problems.%ToJSON())
	set advice = ##class(FEFO.Inbound.UBL).Parse("<DespatchAdvice", .problems)
	do $$$AssertTrue((advice = "") && (problems.%ToJSON() [ "Not well-formed"), problems.%ToJSON())
}

/// Past the ETA and past the promised date are two things: shipment 8a70ac11 was expected on Dec 6 and promised for
/// Dec 12, so on Dec 11 it is 5 days past its ETA and still within the promise.
Method TestTheEtaIsNotThePromise()
{
	set check = ##class(FEFO.Inbound.GoodsIn).Get("DA-20261203-8a70ac11", "2026-12-11", 21)
	do $$$AssertEquals(check.estimatedArrival_"|"_check.promisedDelivery_"|"_check.overdueDays_"|"_check.daysPastPromised, "2026-12-06|2026-12-12|5|0")
	set check = ##class(FEFO.Inbound.GoodsIn).Get("DA-20261203-8a70ac11", "2026-12-14", 21)
	do $$$AssertEquals(check.overdueDays_"|"_check.daysPastPromised, "8|2")
	// a document without the promised date: SCO's committed arrival counts
	set text = ##class(FEFO.Inbound.GoodsIn).Document("DA-20261203-8a70ac11").Read(100000), tag = "cac:PromisedDeliveryPeriod>"
	set advice = ##class(FEFO.Inbound.UBL).Parse($piece(text, "<"_tag, 1)_$piece(text, "</"_tag, 2), .problems)
	do $$$AssertTrue($isobject(advice), problems.%ToJSON())
	quit:'$isobject(advice)
	set check = ##class(FEFO.Inbound.GoodsIn).Check(advice, "2026-12-14", 21)
	do $$$AssertEquals(advice.promisedDelivery_"|"_check.promisedDelivery_"|"_check.daysPastPromised, "|2026-12-12|2")
}

/// Store, store again, replace and remove, without touching the documents of the dataset.
Method TestStoreReplaceDelete()
{
	set text = ..SampleText()
	do $$$AssertEquals(##class(FEFO.Inbound.GoodsIn).Receive(text, 0, "test", .reply), 201, "stored")
	do $$$AssertEquals(##class(FEFO.Inbound.GoodsIn).Receive(text, 0, "test", .reply), 200)
	do $$$AssertEquals(reply.received, "unchanged")
	do $$$AssertEquals(##class(FEFO.Inbound.GoodsIn).Receive($replace(text, ">40<", ">45<"), 0, "test", .reply), 200)
	do $$$AssertEquals(reply.received_"|"_reply.summary.units, "replaced|145")
	set check = ##class(FEFO.Inbound.GoodsIn).Get("DA-UNIT-TEST-1", "2026-12-11", 21)
	do $$$AssertEquals(check.source_"|"_check.lots.%Size(), "test|2")
	do $$$AssertTrue(##class(FEFO.Inbound.GoodsIn).Document("DA-UNIT-TEST-1").Read(100000) [ ">45<", "the document as received")
	do $$$AssertTrue(##class(FEFO.Inbound.GoodsIn).Delete("DA-UNIT-TEST-1"), "removed")
	do $$$AssertEquals(##class(FEFO.Inbound.GoodsIn).Get("DA-UNIT-TEST-1"), "")
	do $$$AssertEquals(##class(FEFO.Inbound.GoodsIn).Receive($replace(text, "<b:ID>1</b:ID>", ""), 1, "test", .reply), 400)
	do $$$AssertEquals(reply.error.code, "invalid_ubl")
}

/// The install received the 110 documents of data/own/despatch-advices: 244 lots; on Dec 11, 17 to refuse.
Method TestTheDatasetWasReceived()
{
	set dir = ##class(FEFO.Setup).Home()_"data/own/despatch-advices/", files = 0
	set rs = ##class(%ResultSet).%New("%File:FileSet")
	do rs.Execute(dir, "*.xml")
	while rs.Next() { set files = files + 1 }
	do $$$AssertEquals(files, 110, "110 documents in the dataset")
	set checks = ##class(FEFO.Inbound.GoodsIn).List("2026-12-11", 21)
	do $$$AssertEquals(checks.%Size(), files, "every document received")
	set lots = 0, refused = 0, value = 0, incoming = 0, iter = checks.%GetIterator()
	while iter.%GetNext(.k, .check) {
		set lots = lots + check.summary.lots, refused = refused + check.summary.refusedLots, value = value + check.summary.refusedValue
		if check.incoming set incoming = incoming + 1
		do $$$AssertEquals(check.warnings.%Size(), 0, check.id_": "_check.warnings.%ToJSON())
	}
	do $$$AssertEquals(lots_"|"_refused_"|"_incoming, "244|17|110")
	do $$$AssertEquals(value, 20706.25, "value of the lots to refuse at the purchase price, in USD")
	do $$$AssertEquals({}.%FromJSON(##class(FEFO.Inbound.GoodsIn).IncomingRows("2026-12-11", 21)).%Size(), 227, "227 accepted lots are incoming supply")
}

/// The suppliers: 994 of 1,667 deliveries came on time for the promised date; Ribbon & Box Packaging has the most
/// value to refuse.
Method TestSuppliers()
{
	set suppliers = ##class(FEFO.Inbound.Suppliers).List("2026-12-11", 21, .total)
	do $$$AssertEquals(suppliers.%Size(), 6)
	do $$$AssertEquals(total.onTime_"|"_total.deliveries_"|"_total.onTimePercent, "994|1667|59.63")
	do $$$AssertEquals(total.shipmentsInTransit_"|"_total.overdueShipments_"|"_total.pastPromisedShipments_"|"_total.refusedLots_"|"_total.refusedUnits_"|"_total.refusedValue_"|"_total.currency, "110|48|22|17|3004|20706.25|USD")
	set first = suppliers.%Get(0), last = suppliers.%Get(5)
	do $$$AssertEquals(first.name_"|"_first.refusedLots_"|"_first.refusedUnits_"|"_first.refusedValue, "Ribbon & Box Packaging|5|1125|7626.5")
	do $$$AssertEquals(last.name_"|"_last.refusedValue, "North Pole Confections|665")
	// a sum over several currencies is marked, not hidden
	set totals = {"refusedValue":0}
	do totals.%Set("currency", "", "null")
	do ##class(FEFO.Inbound.GoodsIn).AddValue(totals, 10, "USD"), ##class(FEFO.Inbound.GoodsIn).AddValue(totals, "", "")
	do $$$AssertEquals(totals.refusedValue_" "_totals.currency, "10 USD", "a lot without a price changes nothing")
	do ##class(FEFO.Inbound.GoodsIn).AddValue(totals, 5, "EUR")
	do $$$AssertEquals(totals.currency, "mixed")
}

/// The start hook raised one open SCO issue per lot to refuse; a second sync changes nothing.
Method TestIssuesForTheLotsToRefuse()
{
	set sc = ##class(FEFO.Inbound.Issues).Sync(1, .result)
	do $$$AssertStatusOK(sc, "dry-run sync")
	quit:$$$ISERR(sc)
	do $$$AssertEquals(result.opened + result.updated + result.closed, 0, "nothing to change: "_result.changes.%ToJSON())
	do $$$AssertEquals(result.refusedLots_"|"_result.unchanged, "17|17")
	set sc = ##class(FEFO.Inbound.Issues).OpenIssues(.issues)
	do $$$AssertStatusOK(sc, "read the open issues through SCO's Data API")
	do $$$AssertEquals(issues.%Size(), 17, "one open issue per lot to refuse")
	set iter = issues.%GetIterator()
	while iter.%GetNext(.k, .issue) {
		do $$$AssertTrue(($length(issue.description) <= 128) && ($extract(issue.description, 1, 11) = "Refuse lot "), issue.description)
	}
}

}
