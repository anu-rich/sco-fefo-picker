Include %occInclude

/// The one shape of every error the application answers with:
/// <pre>{"error":{"status":404,"code":"item_not_found","message":"...","details":[...]}}</pre>
/// <var>code</var> is stable and listed in the OpenAPI document; <var>message</var> is for people;
/// <var>details</var> lists each problem, with the parameter name or a JSON pointer into the body.
Class FEFO.API.Errors
{

/// HTTP status line for a status code, e.g. 404 Not Found.
ClassMethod StatusLine(status As %Integer) As %String
{
	set status = +status
	quit status_" "_$case(status, 200:"OK", 201:"Created", 204:"No Content", 400:"Bad Request", 401:"Unauthorized", 403:"Forbidden", 404:"Not Found",
		405:"Method Not Allowed", 406:"Not Acceptable", 409:"Conflict", 415:"Unsupported Media Type",
		422:"Unprocessable Entity", 500:"Internal Server Error", 502:"Bad Gateway", 503:"Service Unavailable",
		:"Error")
}

/// The error body as a dynamic object.
ClassMethod Object(status As %Integer, code As %String, message As %String, details As %DynamicArray = "") As %DynamicObject
{
	set error = {"status":(+status), "code":(code), "message":(message)}
	if $isobject(details) && details.%Size() set error.details = details
	quit {"error":(error)}
}

/// Write an error reply now. Used where no implementation method runs: the login check, routing and the
/// contract checks before dispatch.
ClassMethod Write(status As %Integer, code As %String, message As %String, details As %DynamicArray = "") As %Status
{
	set %response.Status = ..StatusLine(status)
	set %response.ContentType = "application/json"
	set %response.CharSet = "utf-8"
	do %response.SetHeader("Cache-Control", "no-store")
	// %WriteResponse, not WRITE: the dispatch class generated from the contract ignores direct writes
	do ##class(%REST.Impl).%WriteResponse(..Object(status, code, message, details))
	quit $$$OK
}

/// "first problem (and N more)" for the message of an error with several details.
ClassMethod Summary(details As %DynamicArray, prefix As %String = "") As %String
{
	if '$isobject(details) || 'details.%Size() quit prefix
	set first = details.%Get(0), text = ""
	if first.name '= "" {
		set text = $case(first.in, "query":"Query parameter ", "path":"Path parameter ", "header":"Header ", :"")_first.name_" "_first.message
	} elseif first.pointer '= "" {
		set text = "Body "_first.pointer_" "_first.message
	} else {
		set text = first.message
	}
	if details.%Size() > 1 set text = text_" (and "_(details.%Size() - 1)_" more)"
	quit prefix_text
}

}
