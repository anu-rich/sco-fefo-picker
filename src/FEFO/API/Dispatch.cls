Include %occInclude

/// Web application /fefo: the pages under /ui/ (with short links /pick, /risk, /goods-in and /api) and the REST API
/// under /api/v1/, which is forwarded to the dispatch class IRIS generates from the OpenAPI document
/// (<class>FEFO.API.spec</class>). Pages and API sit in one web application so that one browser login
/// covers the pages and the API calls they make.
Class FEFO.API.Dispatch Extends FEFO.API.Base
{

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
<Route Url="/" Method="GET" Call="Home"/>
<Route Url="/ui" Method="GET" Call="Home"/>
<Route Url="/ui/" Method="GET" Call="UIIndex"/>
<Route Url="/ui/:file" Method="GET" Call="UIFile"/>
<Route Url="/pick" Method="GET" Call="Picker"/>
<Route Url="/risk" Method="GET" Call="Risk"/>
<Route Url="/goods-in" Method="GET" Call="GoodsIn"/>
<Route Url="/api" Method="GET" Call="Console"/>
<Map Prefix="/api/v1" Forward="FEFO.API.disp"/>
</Routes>
}

/// Redirect to the home page.
ClassMethod Home() As %Status
{
	quit ..SendTo("ui/")
}

/// Short link for handhelds: the picker page.
ClassMethod Picker() As %Status
{
	quit ..SendTo("ui/picker.html")
}

/// Short link: the expiry risk page.
ClassMethod Risk() As %Status
{
	quit ..SendTo("ui/risk.html")
}

/// Short link: the goods-in page.
ClassMethod GoodsIn() As %Status
{
	quit ..SendTo("ui/goods-in.html")
}

/// Short link: the API console.
ClassMethod Console() As %Status
{
	quit ..SendTo("ui/api.html")
}

ClassMethod SendTo(target As %String) As %Status [ Private ]
{
	set %response.Status = "302 Found"
	do %response.SetHeader("Location", %request.Application_target)
	quit $$$OK
}

/// The home page.
ClassMethod UIIndex() As %Status
{
	quit ..UIFile("index.html")
}

/// One file of the installed web/ folder. Only plain file names are served (no paths).
ClassMethod UIFile(file As %String) As %Status
{
	if '$match(file, "[A-Za-z0-9_-][A-Za-z0-9_.-]{0,99}") || (file [ "..") {
		quit ##class(FEFO.API.Errors).Write(404, "not_found", "Not found")
	}
	set path = ##class(FEFO.Setup).Home()_"web/"_file
	if '##class(%File).Exists(path) quit ##class(FEFO.API.Errors).Write(404, "not_found", "Not found: "_file)
	set ext = $zconvert($piece(file, ".", *), "L")
	set %response.ContentType = $case(ext, "html":"text/html", "js":"text/javascript", "css":"text/css",
		"svg":"image/svg+xml", "png":"image/png", "ico":"image/x-icon", "json":"application/json",
		"txt":"text/plain", "xml":"application/xml", "webmanifest":"application/manifest+json", :"application/octet-stream")
	set %response.CharSet = $select($listfind($listbuild("html", "js", "css", "svg", "json", "txt", "xml", "webmanifest"), ext):"utf-8", 1:"")
	set %response.NoCharSetConvert = 1
	do %response.SetHeader("Cache-Control", "no-cache")
	set stream = ##class(%Stream.FileBinary).%New()
	set sc = stream.LinkToFile(path)
	if $$$ISERR(sc) quit ##class(FEFO.API.Errors).Write(500, "internal_error", "Cannot read "_file)
	quit stream.OutputToDevice()
}

}
