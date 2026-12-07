Include %occInclude

/// FEFO.API.DispatchBase on a second API, <class>FEFO.Test.DocsDemo.spec</class>: its document names the base in
/// info.x-ISC_DispatchParent and has no /openapi.json path. For these tests the API gets a web application of
/// its own, /fefo-docs-demo, which the tests reach through the Web Gateway (the way the install reaches SCO's
/// REST APIs) and remove afterwards.
Class FEFO.Test.DocsDemo.DocsTest Extends %UnitTest.TestCase
{

/// The web application of the second API, as the basePath of its document says.
Parameter APP = "/fefo-docs-demo";

/// Result of creating the web application in OnBeforeAllTests.
Property AppStatus As %Status;

Method OnBeforeAllTests() As %Status
{
	set ..AppStatus = ..WebApplication(1)
	quit $$$OK
}

Method OnAfterAllTests() As %Status
{
	quit ..WebApplication(0)
}

/// IRIS generated the dispatch class from the document with the base class as its parent; neither the generated
/// class nor the implementation has code for the documentation.
Method TestGeneratedOnTheBase()
{
	set disp = ##class(%Dictionary.CompiledClass).%OpenId("FEFO.Test.DocsDemo.disp", 0)
	do $$$AssertTrue($isobject(disp), "IRIS generated FEFO.Test.DocsDemo.disp from the document")
	do $$$AssertTrue($isobject(disp) && (disp.Super [ "FEFO.API.DispatchBase"), "it extends FEFO.API.DispatchBase (info.x-ISC_DispatchParent)")
	do $$$AssertNotTrue(##class(%Dictionary.MethodDefinition).%ExistsId("FEFO.Test.DocsDemo.disp||OnPreDispatch"), "the generated class has no OnPreDispatch of its own")
	set doc = ##class(FEFO.API.Contract).Document("FEFO.Test.DocsDemo.spec")
	do $$$AssertEquals(doc.info.title, "Greetings API (test)")
	do $$$AssertNotTrue(doc.paths.%IsDefined("/openapi.json"), "the document has no /openapi.json path")
}

/// The base reads the specification class from the generated class it runs in, with no default.
Method TestSpecificationClass()
{
	do $$$AssertEquals(##class(FEFO.Test.DocsDemo.disp).SpecificationClassName(), "FEFO.Test.DocsDemo.spec")
	do $$$AssertEquals(##class(FEFO.API.disp).SpecificationClassName(), "FEFO.API.spec")
	set thrown = 0
	try {
		do ##class(FEFO.API.DispatchBase).SpecificationClassName()
	} catch {
		set thrown = 1
	}
	do $$$AssertTrue(thrown, "a class that IRIS did not generate from a document has no specification class")
}

/// Over HTTP: /docs, /openapi.json and the contract checks come from the base class, and a valid request reaches
/// the implementation.
Method TestServedOverHTTP()
{
	do $$$AssertStatusOK(..AppStatus, "web application "_..#APP_" for the second API")
	quit:$$$ISERR(..AppStatus)
	set code = ..CallAPI("GET", "/docs", .body)
	do $$$AssertEquals(code, 200, "GET /docs")
	do $$$AssertTrue(body [ "<title>Greetings API (test): API documentation</title>", "the page is the second API's")
	do $$$AssertTrue(body [ "window.FEFO_SPEC_URL = ""/fefo-docs-demo/openapi.json""", "the console reads the second API's document")
	set code = ..CallAPI("GET", "/openapi.json", .body), doc = ..JSON(body)
	do $$$AssertEquals(code, 200, "GET /openapi.json, a path the document does not define")
	do $$$AssertEquals(doc.info.title, "Greetings API (test)")
	do $$$AssertTrue(doc.paths.%IsDefined("/greetings/{name}"), "the second API's operation")
	do $$$AssertNotTrue(doc.info.%IsDefined("x-ISC_DispatchParent"), "served without the IRIS extension")
	set code = ..CallAPI("GET", "/greetings/Sam", .body), doc = ..JSON(body)
	do $$$AssertEquals(code_" "_doc.greeting, "200 Hello, Sam", "a valid request reaches the implementation")
	set code = ..CallAPI("GET", "/greetings/Abcdefghijklmnopqrstu", .body)
	do $$$AssertEquals(code_" "_..ErrorCode(body), "400 invalid_parameter", "the path parameter's maxLength is checked")
	set code = ..CallAPI("GET", "/greetings/Sam?loud=true", .body)
	do $$$AssertEquals(code_" "_..ErrorCode(body), "400 invalid_parameter", "a query parameter the document does not declare is refused")
	set code = ..CallAPI("POST", "/greetings/Sam", .body)
	do $$$AssertEquals(code_" "_..ErrorCode(body), "405 method_not_allowed", "POST is not an operation of the path")
	set code = ..CallAPI("GET", "/farewells/Sam", .body)
	do $$$AssertEquals(code_" "_..ErrorCode(body), "404 not_found", "a path the document does not have")
}

/// One request to the second API through the Web Gateway; returns the HTTP status (0 when no answer arrived).
/// Each answer is logged with the test result.
Method CallAPI(method As %String, path As %String, Output body As %String) As %Integer
{
	set code = ##class(FEFO.Util.SCORest).Call(method, ..#APP_path, "", .body, .error)
	do ..LogMessage(method_" "_..#APP_path_": "_code_" "_$select(code = 0:error, 1:$extract($translate(body, $char(10, 13), "  "), 1, 200)))
	quit code
}

/// The JSON object in <var>text</var>, or an empty object when it holds none.
ClassMethod JSON(text As %String) As %DynamicObject
{
	set doc = ""
	try {
		set doc = {}.%FromJSON(text)
	} catch {
	}
	quit $select($isobject(doc) && ($classname(doc) = "%Library.DynamicObject"):doc, 1:{})
}

ClassMethod ErrorCode(text As %String) As %String
{
	set doc = ..JSON(text)
	quit $select($isobject(doc.error):doc.error.code, 1:"")
}

/// Create (<var>create</var> = 1) or remove the web application of the second API.
ClassMethod WebApplication(create As %Boolean) As %Status
{
	set ns = $namespace
	new $namespace
	set $namespace = "%SYS"
	set exists = ##class(Security.Applications).Exists(..#APP)
	if 'create quit $select(exists:##class(Security.Applications).Delete(..#APP), 1:$$$OK)
	set props("NameSpace") = ns
	set props("DispatchClass") = "FEFO.Test.DocsDemo.disp"
	set props("Enabled") = 1
	set props("AutheEnabled") = 32
	set props("Description") = "FEFO Picker unit tests: a second API built on FEFO.API.DispatchBase, removed after the tests"
	if exists quit ##class(Security.Applications).Modify(..#APP, .props)
	quit ##class(Security.Applications).Create(..#APP, .props)
}

}
