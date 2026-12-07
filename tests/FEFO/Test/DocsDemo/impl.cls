/// Implementation of the test API <class>FEFO.Test.DocsDemo.spec</class>: its one operation. There is no code here
/// for /docs, /openapi.json or the contract checks; they come from <class>FEFO.API.DispatchBase</class>.
Class FEFO.Test.DocsDemo.impl Extends %REST.Impl [ ProcedureBlock ]
{

/// Internal errors are reported without their detail.
Parameter ExposeServerExceptions = 0;

/// GET /greetings/{name}
ClassMethod getGreeting(name As %String) As %DynamicObject
{
	quit {"greeting":("Hello, "_name)}
}

}
