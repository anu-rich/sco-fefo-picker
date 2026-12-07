Include %occInclude

/// Outgoing HTTPS for the install step: downloading the pinned contest dataset
/// (<class>FEFO.Data.Contest</class>). The application makes no other outgoing calls.
Class FEFO.Util.Http
{

/// Name of a client TLS configuration in %SYS for outgoing HTTPS requests; FEFOClient is created once
/// when the instance has none this code can use.
ClassMethod SSLConfiguration() As %String
{
	new $namespace
	set $namespace = "%SYS"
	if ##class(Security.SSLConfigs).Exists("FEFOClient") quit "FEFOClient"
	if ##class(Security.SSLConfigs).Exists("ISC.FeatureTracker.SSL.Config") quit "ISC.FeatureTracker.SSL.Config"
	do ##class(Security.SSLConfigs).Create("FEFOClient")
	quit "FEFOClient"
}

/// GET a URL. Returns the HTTP status, or 0 when no answer arrived (<var>error</var> says why).
/// <var>body</var> is the answer as it came, without character set conversion (a stream).
ClassMethod Get(url As %String, Output body, Output error As %String, timeout As %Integer = 60) As %Integer
{
	set body = "", error = ""
	try {
		set scheme = $zconvert($piece(url, "://", 1), "L"), rest = $piece(url, "://", 2), host = $piece(rest, "/", 1)
		set request = ##class(%Net.HttpRequest).%New()
		set request.Https = (scheme = "https")
		set request.Server = $piece(host, ":", 1)
		if $piece(host, ":", 2) '= "" set request.Port = $piece(host, ":", 2)
		if request.Https set request.SSLConfiguration = ..SSLConfiguration()
		set request.Timeout = timeout
		set request.ReadRawMode = 1
		set request.UserAgent = "sco-fefo-picker"
		set sc = request.Get("/"_$piece(rest, "/", 2, *))
		if $$$ISERR(sc) {
			set error = $system.Status.GetErrorText(sc)
			return 0
		}
		set body = request.HttpResponse.Data
		return request.HttpResponse.StatusCode
	} catch ex {
		set error = ex.DisplayString()
	}
	quit 0
}

/// Lower-case hexadecimal text of a binary string, e.g. a SHA-256 hash.
ClassMethod Hex(bytes As %String) As %String
{
	set hex = ""
	for i = 1:1:$length(bytes) {
		set hex = hex_$extract("0123456789abcdef", $ascii(bytes, i) \ 16 + 1)_$extract("0123456789abcdef", $ascii(bytes, i) # 16 + 1)
	}
	quit hex
}

/// SHA-256 of a stream or a string, as lower-case hexadecimal text.
ClassMethod SHA256(data) As %String
{
	if $isobject(data) {
		do data.Rewind()
		set hash = $system.Encryption.SHAHashStream(256, data, .sc)
		do data.Rewind()
		if $$$ISERR(sc) $$$ThrowStatus(sc)
		quit ..Hex(hash)
	}
	quit ..Hex($system.Encryption.SHAHash(256, data))
}

/// SHA-256 of a file, or "" when the file does not exist.
ClassMethod FileSHA256(path As %String) As %String
{
	if '##class(%File).Exists(path) quit ""
	set stream = ##class(%Stream.FileBinary).%New()
	$$$ThrowOnError(stream.LinkToFile(path))
	quit ..SHA256(stream)
}

}
