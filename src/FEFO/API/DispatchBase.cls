Include %occInclude

/// Superclass of the dispatch class that IRIS generates from an OpenAPI document: an API whose document names
/// this class in info.x-ISC_DispatchParent (FEFO Picker's does, so FEFO.API.disp extends it) gets, with no code
/// of its own:
/// <ul>
/// <li><b>GET &lt;base&gt;/docs</b>: interactive documentation, a console built in the browser from the API's own
/// OpenAPI document, so it is always in step with the API that IRIS generates from the same document;</li>
/// <li><b>GET &lt;base&gt;/openapi.json</b>: that document, unless the API defines the path itself;</li>
/// <li>the contract checks of <class>FEFO.API.Contract</class>: before a request reaches the implementation,
/// <method>OnPreDispatch</method> checks it against the same document, and unknown routes, wrong methods,
/// unacceptable Accept headers, bad parameters and bodies are answered here, in the one error shape of
/// <class>FEFO.API.Errors</class>.</li>
/// </ul>
/// The specification class is read from the generated class's SpecificationClass parameter, with no default:
/// the unit tests show the same on a second API (FEFO.Test.DocsDemo.spec, which has no /openapi.json path).
Class FEFO.API.DispatchBase Extends %CSP.REST [ Abstract ]
{

Parameter CHARSET = "utf-8";

Parameter CONTENTTYPE = "application/json";

/// <var>pUrl</var> is relative to the API base, e.g. /items/PART003/next-lot.
ClassMethod OnPreDispatch(pUrl As %String, pMethod As %String, ByRef pContinue As %Boolean) As %Status
{
	set pContinue = 0
	try {
		do %response.SetHeader("Cache-Control", "no-store")
		set spec = ..SpecificationClassName()
		if $zconvert(pMethod, "U") = "GET" {
			if (pUrl = "/docs") || (pUrl = "/docs/") {
				do ..WriteDocs(spec)
				quit
			}
			if (pUrl = "/openapi.json") && '##class(FEFO.API.Contract).Document(spec).paths.%IsDefined("/openapi.json") {
				set doc = ##class(FEFO.API.Contract).Document(spec)
				do doc.info.%Remove("x-ISC_DispatchParent")
				set %response.ContentType = "application/json"
				do ##class(%REST.Impl).%WriteResponse(doc)
				quit
			}
		}
		if ##class(FEFO.API.Contract).Check(pMethod, pUrl, .status, .code, .message, .details, .allow, spec) {
			if allow '= "" do %response.SetHeader("Allow", allow)
			do ##class(FEFO.API.Errors).Write(status, code, message, details)
		} else {
			set pContinue = 1
		}
	} catch ex {
		do ##class(FEFO.API.Errors).Write(500, "internal_error", "The request could not be checked against the API contract")
	}
	quit $$$OK
}

/// The specification class of the generated dispatch class this runs in, from the SpecificationClass parameter
/// that IRIS gives every class it generates from an OpenAPI document (FEFO.API.spec for FEFO.API.disp). A class
/// that was not generated from a document has none, and its requests are answered 500.
ClassMethod SpecificationClassName() As %String
{
	set spec = $parameter($classname(), "SpecificationClass")
	if spec = "" $$$ThrowStatus($$$ERROR($$$GeneralError, $classname()_" was not generated from an OpenAPI document (no SpecificationClass parameter)"))
	quit spec
}

/// The interactive documentation page: the console of web/api.js pointed at this API's OpenAPI document.
ClassMethod WriteDocs(spec As %String)
{
	set doc = ##class(FEFO.API.Contract).Document(spec)
	set base = doc.basePath, ui = ##class(FEFO.Setup).#WEBAPP_"/ui/"
	set title = $zconvert(doc.info.title, "O", "HTML")
	set html = "<!doctype html>"_$char(10)_"<html lang=""en""><head><meta charset=""utf-8""><meta name=""viewport"" content=""width=device-width, initial-scale=1"">"_
		"<title>"_title_": API documentation</title><link rel=""icon"" href="""_ui_"favicon.svg"" type=""image/svg+xml""><link rel=""stylesheet"" href="""_ui_"style.css""></head><body>"_$char(10)_
		"<header class=""top""><div class=""row""><span class=""brand""><img src="""_ui_"favicon.svg"" alt="""" width=""28"" height=""28"">"_title_"</span>"_
		"<span class=""chip"">version "_$zconvert(doc.info.version, "O", "HTML")_"</span></div></header>"_$char(10)_
		"<main><h1>API documentation</h1><p class=""lead"">Every operation of <code id=""base"">"_$zconvert(base, "O", "HTML")_"</code>, read from <a href="""_base_"/openapi.json"">its OpenAPI document</a>, "_
		"the one IRIS generates the API from. Open one, fill in the parameters and send it; the answer and the matching curl command appear below it.</p>"_
		"<p id=""error"" class=""error"" role=""alert"" hidden></p><div id=""ops"">Loading the contract...</div></main>"_$char(10)_
		"<script>window.FEFO_SPEC_URL = """_base_"/openapi.json"";</script>"_
		"<script src="""_ui_"app.js""></script><script src="""_ui_"api.js""></script></body></html>"_$char(10)
	set %response.ContentType = "text/html"
	set %response.CharSet = "utf-8"
	do ##class(%REST.Impl).%WriteResponse(html)
}

}
