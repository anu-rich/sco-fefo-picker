Include %occInclude

/// The OpenAPI contract: the generated API matches it, and the checks that run before every request behave.
Class FEFO.Test.ContractTest Extends %UnitTest.TestCase
{

Method TestDocumentAndImplementationMatch()
{
	set doc = ##class(FEFO.API.Contract).Document()
	do $$$AssertEquals(doc.swagger, "2.0")
	do $$$AssertEquals(doc.basePath, "/fefo/api/v1")
	set operations = 0, paths = doc.paths.%GetIterator()
	while paths.%GetNext(.path, .item) {
		set verbs = item.%GetIterator()
		while verbs.%GetNext(.verb, .op) {
			set operations = operations + 1
			do $$$AssertTrue(##class(%Dictionary.CompiledMethod).%ExistsId("FEFO.API.impl||"_op.operationId), $zconvert(verb, "U")_" "_path_": FEFO.API.impl has "_op.operationId)
			do $$$AssertTrue(##class(%Dictionary.CompiledMethod).%ExistsId("FEFO.API.disp||"_op.operationId), $zconvert(verb, "U")_" "_path_": the generated FEFO.API.disp routes "_op.operationId)
		}
	}
	do $$$AssertEquals(operations, 22, "22 operations")
	do $$$AssertEquals(doc.info.version, ##class(FEFO.Setup).#VERSION, "the contract and the module carry one version")
}

Method TestDispatchClassIsGeneratedWithTheContractChecks()
{
	set disp = ##class(%Dictionary.CompiledClass).%OpenId("FEFO.API.disp", 0)
	do $$$AssertTrue($isobject(disp), "FEFO.API.disp exists")
	do $$$AssertTrue($isobject(disp) && (disp.Super [ "FEFO.API.DispatchBase"), "it extends FEFO.API.DispatchBase (info.x-ISC_DispatchParent)")
	// the base finds the specification of whichever generated class it runs in, for /docs, /openapi.json and the checks
	do $$$AssertEquals(##class(FEFO.API.disp).SpecificationClassName(), "FEFO.API.spec")
	do $$$AssertEquals(##class(FEFO.API.Contract).Document("FEFO.API.spec").info.title, "FEFO Picker API")
}

Method TestRouting()
{
	set doc = ##class(FEFO.API.Contract).Document()
	set op = ##class(FEFO.API.Contract).Match(doc, "GET", "/items/PART003/next-lot", .values, .allow)
	do $$$AssertEquals(op.operationId, "getNextLot")
	do $$$AssertEquals(values.id, "PART003")
	set op = ##class(FEFO.API.Contract).Match(doc, "DELETE", "/items/PART003/next-lot", .values, .allow)
	do $$$AssertEquals(op, "", "DELETE is not an operation")
	do $$$AssertEquals(allow, "GET", "but the path exists, so 405 with Allow: GET")
	set op = ##class(FEFO.API.Contract).Match(doc, "GET", "/items/PART003/next", .values, .allow)
	do $$$AssertEquals(op_"|"_allow, "|", "unknown path")
	set op = ##class(FEFO.API.Contract).Match(doc, "GET", "/openapi.json", .values, .allow)
	do $$$AssertEquals(op.operationId, "getOpenAPI")
	set op = ##class(FEFO.API.Contract).Match(doc, "GET", "/openapiXjson", .values, .allow)
	do $$$AssertEquals(op, "", "the dot is literal")
	set op = ##class(FEFO.API.Contract).Match(doc, "GET", "/despatch-advices/DA-20261210-f4d42743/document", .values, .allow)
	do $$$AssertEquals(op.operationId_" "_values.id, "getDespatchAdviceDocument DA-20261210-f4d42743")
	set op = ##class(FEFO.API.Contract).Match(doc, "DELETE", "/despatch-advices/DA-1", .values, .allow)
	do $$$AssertEquals(op.operationId, "deleteDespatchAdvice")
	set op = ##class(FEFO.API.Contract).Match(doc, "PUT", "/despatch-advices/DA-1", .values, .allow)
	do $$$AssertEquals(allow, "GET, DELETE", "405 with Allow: GET, DELETE")
}

/// Each operation's media types: XML in for POST /despatch-advices, XML out for the stored document, JSON elsewhere.
Method TestMediaTypes()
{
	set doc = ##class(FEFO.API.Contract).Document()
	set receive = doc.paths.%Get("/despatch-advices").post
	do $$$AssertEquals($listtostring(##class(FEFO.API.Contract).MediaTypes(doc, receive, "consumes")), "application/xml,text/xml")
	do $$$AssertEquals($listtostring(##class(FEFO.API.Contract).MediaTypes(doc, receive, "produces")), "application/json")
	set document = doc.paths.%Get("/despatch-advices/{id}/document").get
	do $$$AssertEquals($listtostring(##class(FEFO.API.Contract).MediaTypes(doc, document, "produces")), "application/xml")
	set plan = doc.paths.%Get("/pick-plans").post
	do $$$AssertEquals($listtostring(##class(FEFO.API.Contract).MediaTypes(doc, plan, "consumes")), "application/json")
}

Method TestParameterChecks()
{
	set integer = {"type":"integer", "minimum":1, "maximum":500}
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(integer, "50"), "")
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(integer, "0"), "must be at least 1")
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(integer, "501"), "must be at most 500")
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(integer, "5.5"), "must be a whole number")
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(integer, "ten"), "must be a whole number")
	set date = {"type":"string", "pattern":"^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format":"date-or-today"}
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(date, "2026-12-11"), "")
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(date, "today"), "")
	do $$$AssertTrue(##class(FEFO.API.Contract).CheckText(date, "2026-02-30") [ "not a calendar date")
	do $$$AssertTrue(##class(FEFO.API.Contract).CheckText(date, "11.12.2026") '= "")
	set enum = {"type":"string", "enum":["all", "yes", "no"]}
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(enum, "maybe"), "must be one of all, yes, no")
	set flag = {"type":"boolean"}
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(flag, "true"), "")
	do $$$AssertEquals(##class(FEFO.API.Contract).CheckText(flag, "1"), "must be true or false")
}

Method TestBodyChecks()
{
	set doc = ##class(FEFO.API.Contract).Document()
	set schema = {"$ref":"#/definitions/PickPlanRequest"}
	set details = []
	do ##class(FEFO.API.Contract).CheckValue(doc, schema, {"lines":[{"productId":"PART003", "quantity":300}]}, "object", "", details)
	do $$$AssertEquals(details.%Size(), 0, "a valid body")
	set details = []
	do ##class(FEFO.API.Contract).CheckValue(doc, schema, {"lines":[{"productId":"PART003", "quantity":0}, {"quantity":2.5}], "colour":"red"}, "object", "", details)
	set found = ""
	for i = 0:1:details.%Size() - 1 { set found = found_details.%Get(i).pointer_" "_details.%Get(i).message_"; " }
	do $$$AssertTrue(found [ "/lines/0/quantity must be at least 1", found)
	do $$$AssertTrue(found [ "/lines/1/productId is required", found)
	do $$$AssertTrue(found [ "/lines/1/quantity must be a whole number", found)
	do $$$AssertTrue(found [ "/colour is not a known property", found)
	set details = []
	do ##class(FEFO.API.Contract).CheckValue(doc, schema, {"lines":[]}, "object", "", details)
	do $$$AssertEquals(details.%Get(0).message, "must have at least 1 item(s)")
}

Method TestErrorShape()
{
	set error = ##class(FEFO.API.Errors).Object(404, "item_not_found", "There is no product X", [{"in":"path", "name":"id", "message":"unknown product X"}])
	do $$$AssertEquals(error.error.status, 404)
	do $$$AssertEquals(error.error.code, "item_not_found")
	do $$$AssertEquals(##class(FEFO.API.Errors).Summary(error.error.details), "Path parameter id unknown product X")
	do $$$AssertEquals(##class(FEFO.API.Errors).StatusLine(422), "422 Unprocessable Entity")
}

}
