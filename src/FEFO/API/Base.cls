Include %occInclude

/// Login check of the web application /fefo. The web application admits requests without valid
/// credentials as UnknownUser, and <method>OnPreDispatch</method> answers them 401 with a Basic challenge,
/// so that a browser shows its login dialog and then sends the user name and password with every request.
/// (With password-only authentication IRIS would answer such requests 404, and a browser would never ask.)
Class FEFO.API.Base Extends %CSP.REST [ Abstract ]
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

/// Runs before every request of the web application: only authenticated users get further.
ClassMethod OnPreDispatch(pUrl As %String, pMethod As %String, ByRef pContinue As %Boolean) As %Status
{
	if $username = "UnknownUser" {
		set pContinue = 0
		do %response.SetHeader("WWW-Authenticate", "Basic realm=""FEFO Picker""")
		quit ##class(FEFO.API.Errors).Write(401, "unauthorized", "Log in with an IRIS user name and password.")
	}
	quit $$$OK
}

}
