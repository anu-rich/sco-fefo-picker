Include %occInclude

/// Superclass of the dispatch class that IRIS generates from the OpenAPI document (FEFO.API.disp; the
/// document names this class in info.x-ISC_DispatchParent). Before a request reaches the implementation,
/// <method>OnPreDispatch</method> checks it against the same document (<class>FEFO.API.Contract</class>):
/// unknown routes, wrong methods, unacceptable Accept headers, bad parameters and bodies are answered here,
/// in the one error shape of <class>FEFO.API.Errors</class>, and never reach the implementation.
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
		if ##class(FEFO.API.Contract).Check(pMethod, pUrl, .status, .code, .message, .details, .allow) {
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

}
