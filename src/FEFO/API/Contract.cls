Include %occInclude

/// Checks each request against the OpenAPI document of <class>FEFO.API.spec</class> before the
/// implementation runs, so the document is not only documentation but the rule book:
/// <ul>
/// <li>route and method: 404 not_found, 405 method_not_allowed (with an Allow header);</li>
/// <li>Accept header against the media types the operation produces: 406 not_acceptable;</li>
/// <li>every declared path and query parameter: type, minimum, maximum, minLength, maxLength, pattern,
/// enum and the date format; a query parameter that the operation does not declare is refused, so a typo
/// cannot silently fall back to a default: 400 invalid_parameter;</li>
/// <li>the body: Content-Type against the media types the operation consumes (415 unsupported_media_type);
/// for JSON also its syntax (400 invalid_json) and the body schema, a JSON Schema subset with type, required,
/// properties, additionalProperties, items, minItems, maxItems, minimum, maximum, minLength, maxLength,
/// pattern, enum, x-nullable and $ref (400 invalid_body). Other bodies, such as the UBL documents of
/// POST /despatch-advices, are read and checked by the implementation.</li>
/// </ul>
/// Each problem becomes one entry of error.details, with the parameter name or a JSON pointer into the body.
Class FEFO.API.Contract
{

Parameter SPECCLASS = "FEFO.API.spec";

/// Vendor extension used on date parameters: YYYY-MM-DD (a real calendar date) or the word today.
Parameter DATEFORMAT = "date-or-today";

/// The OpenAPI document of a specification class (by default FEFO Picker's) as a dynamic object.
ClassMethod Document(spec As %String = "") As %DynamicObject
{
	if spec = "" set spec = ..#SPECCLASS
	set xdata = ##class(%Dictionary.CompiledXData).%OpenId(spec_"||OpenAPI", 0)
	if '$isobject(xdata) $$$ThrowStatus($$$ERROR($$$GeneralError, "The OpenAPI document of "_spec_" is not compiled"))
	do xdata.Data.Rewind()
	quit {}.%FromJSON(xdata.Data)
}

/// Check the current request (%request). Returns 1 when it breaks the contract, with the HTTP status, the
/// error code, a message, the details and, for 405, the allowed methods. <var>path</var> is relative to the
/// API base path, e.g. /items/PART003/next-lot. <var>spec</var> is the specification class (default FEFO Picker's).
ClassMethod Check(method As %String, path As %String, Output status As %Integer, Output code As %String, Output message As %String, Output details As %DynamicArray, Output allow As %String, spec As %String = "") As %Boolean
{
	set status = 0, code = "", message = "", details = [], allow = ""
	set doc = ..Document(spec)
	set op = ..Match(doc, method, path, .pathValues, .allow)
	if '$isobject(op) {
		if allow = "" {
			set status = 404, code = "not_found"
			set message = "There is no endpoint "_$zconvert(method, "U")_" "_path_"; the API is described at "_doc.basePath_"/openapi.json"
		} else {
			set status = 405, code = "method_not_allowed"
			set message = $zconvert(method, "U")_" is not allowed on "_path_"; allowed: "_allow
		}
		quit 1
	}
	set produces = ..MediaTypes(doc, op, "produces")
	if '..Acceptable(produces) {
		set status = 406, code = "not_acceptable"
		set message = "This endpoint answers "_$listtostring(produces, " or ")_", which the Accept header does not allow"
		quit 1
	}
	set bodyParameter = ""
	if $isobject(op.parameters) {
		set iter = op.parameters.%GetIterator()
		while iter.%GetNext(.k, .parameter) {
			if parameter.in = "body" {
				set bodyParameter = parameter
				continue
			}
			do ..CheckParameter(doc, parameter, pathValues, details)
		}
	}
	do ..CheckUnknownQuery(op, details)
	if details.%Size() {
		set status = 400, code = "invalid_parameter", message = ##class(FEFO.API.Errors).Summary(details)
		quit 1
	}
	if $isobject(bodyParameter) {
		quit ..CheckBody(doc, bodyParameter, .status, .code, .message, details, ..MediaTypes(doc, op, "consumes"))
	}
	quit 0
}

/// The media types an operation produces or consumes (<var>which</var>), from the operation or the document,
/// as a $LIST; application/json when neither says.
ClassMethod MediaTypes(doc As %DynamicObject, op As %DynamicObject, which As %String) As %List
{
	set list = $select($isobject(op.%Get(which)):op.%Get(which), $isobject(doc.%Get(which)):doc.%Get(which), 1:"")
	if '$isobject(list) quit $listbuild("application/json")
	set types = "", iter = list.%GetIterator()
	while iter.%GetNext(.k, .type) { set types = types_$listbuild($zconvert(type, "L")) }
	quit $select(types = "":$listbuild("application/json"), 1:types)
}

/// Find the operation for a method and path. Returns the operation object, or "" when there is none;
/// <var>allow</var> then lists the methods the path supports ("" when the path itself is unknown).
ClassMethod Match(doc As %DynamicObject, method As %String, path As %String, Output pathValues As %DynamicObject, Output allow As %String) As %DynamicObject
{
	set method = $zconvert(method, "L"), allow = "", pathValues = {}
	set verbs = $listbuild("get", "put", "post", "delete", "patch", "head", "options")
	set iter = doc.paths.%GetIterator()
	while iter.%GetNext(.template, .item) {
		set matcher = ##class(%Regex.Matcher).%New(..TemplateRegex(template, .names))
		if 'matcher.Match(path) continue
		set methods = "", verbIter = item.%GetIterator()
		while verbIter.%GetNext(.verb, .x) {
			if $listfind(verbs, verb) set methods = methods_$listbuild($zconvert(verb, "U"))
		}
		set allow = $listtostring(methods, ", ")
		set op = item.%Get(method)
		if '$isobject(op) return ""
		for i = 1:1:$listlength(names) {
			set value = matcher.Group(i)
			if value [ "%" set value = $zconvert(value, "I", "URL")
			do pathValues.%Set($list(names, i), value)
		}
		return op
	}
	quit ""
}

/// Anchored regular expression for a path template such as /items/{id}/next-lot;
/// <var>names</var> returns the parameter names in order.
ClassMethod TemplateRegex(template As %String, Output names As %List) As %String
{
	set names = "", regex = "^"
	for i = 2:1:$length(template, "/") {
		set segment = $piece(template, "/", i)
		if (segment ? 1"{"1.E1"}") {
			set names = names_$listbuild($extract(segment, 2, *-1))
			set regex = regex_"/([^/]+)"
		} elseif segment '= "" {
			set regex = regex_"/\Q"_segment_"\E"
		} else {
			set regex = regex_"/"
		}
	}
	quit regex_"$"
}

/// True when the Accept header allows one of the media types in <var>types</var> (or there is none).
ClassMethod Acceptable(types As %List = {$listbuild("application/json")}) As %Boolean
{
	set accept = $zconvert(%request.GetCgiEnv("HTTP_ACCEPT"), "L")
	if $zstrip(accept, "<>W") = "" quit 1
	for i = 1:1:$length(accept, ",") {
		set range = $zstrip($piece($piece(accept, ",", i), ";", 1), "<>W")
		if range = "*/*" return 1
		set ptr = 0
		while $listnext(types, ptr, type) {
			if (range = type) || (range = ($piece(type, "/", 1)_"/*")) return 1
		}
	}
	quit 0
}

/// Check one path or query parameter of the current request.
ClassMethod CheckParameter(doc As %DynamicObject, parameter As %DynamicObject, pathValues As %DynamicObject, details As %DynamicArray)
{
	set name = parameter.name, where = parameter.in, value = "", present = 0
	if where = "path" {
		set present = pathValues.%IsDefined(name), value = pathValues.%Get(name)
	} elseif where = "query" {
		if $data(%request.Data(name, 2)) {
			do details.%Push({"in":"query", "name":(name), "message":"is given more than once"})
			quit
		}
		set value = $get(%request.Data(name, 1)), present = (value '= "")
	} elseif where = "header" {
		set value = %request.GetCgiEnv("HTTP_"_$translate($zconvert(name, "U"), "-", "_")), present = (value '= "")
	} else {
		quit
	}
	if 'present {
		if parameter.required do details.%Push({"in":(where), "name":(name), "message":"is required"})
		quit
	}
	set problem = ..CheckText(parameter, value)
	if problem '= "" do details.%Push({"in":(where), "name":(name), "message":(problem)})
}

/// Refuse query parameters the operation does not declare.
ClassMethod CheckUnknownQuery(op As %DynamicObject, details As %DynamicArray)
{
	if $isobject(op.parameters) {
		set iter = op.parameters.%GetIterator()
		while iter.%GetNext(.k, .parameter) {
			if parameter.in = "query" set declared(parameter.name) = 1
		}
	}
	set name = ""
	for {
		set name = $order(%request.Data(name))
		quit:name=""
		if $data(declared(name)) || ($extract(name) = "_") || ($extract(name, 1, 3) = "CSP") continue
		do details.%Push({"in":"query", "name":(name), "message":"is not a parameter of this endpoint"})
	}
}

/// Check a value given as text in the URL against its declared type and constraints; returns the problem or "".
ClassMethod CheckText(schema As %DynamicObject, text As %String) As %String
{
	set type = schema.type
	if type = "integer" {
		if (text '? .1"-"1.N) || ($length(text) > 15) quit "must be a whole number"
		quit ..CheckNumber(schema, +text)
	}
	if type = "number" {
		if '$isvalidnum(text) || ($length(text) > 30) quit "must be a number"
		quit ..CheckNumber(schema, +text)
	}
	if type = "boolean" {
		if '$listfind($listbuild("true", "false"), text) quit "must be true or false"
		quit ""
	}
	quit ..CheckString(schema, text)
}

/// minimum, maximum and enum of a number; returns the problem or "".
ClassMethod CheckNumber(schema As %DynamicObject, number As %Numeric) As %String
{
	if schema.%IsDefined("minimum") && (number < schema.minimum) quit "must be at least "_schema.minimum
	if schema.%IsDefined("maximum") && (number > schema.maximum) quit "must be at most "_schema.maximum
	if $isobject(schema.enum) && '..InEnum(schema.enum, number) quit "must be one of "_..EnumText(schema.enum)
	quit ""
}

/// minLength, maxLength, enum, pattern and the date format of a string; returns the problem or "".
ClassMethod CheckString(schema As %DynamicObject, text As %String) As %String
{
	if schema.%IsDefined("minLength") && ($length(text) < schema.minLength) quit "must have at least "_schema.minLength_" character(s)"
	if schema.%IsDefined("maxLength") && ($length(text) > schema.maxLength) quit "must have at most "_schema.maxLength_" characters"
	if $isobject(schema.enum) && '..InEnum(schema.enum, text) quit "must be one of "_..EnumText(schema.enum)
	set isDate = (schema.%Get("x-fefo-format") = ..#DATEFORMAT)
	if schema.pattern '= "" {
		set matcher = ##class(%Regex.Matcher).%New(schema.pattern, text)
		if 'matcher.Locate() quit $select(isDate:"must be a date (YYYY-MM-DD) or today", 1:"does not have the expected form "_schema.pattern)
	}
	if isDate && (##class(FEFO.AsOf).Resolve(text) = "") quit "must be a date (YYYY-MM-DD) or today; "_text_" is not a calendar date"
	quit ""
}

ClassMethod InEnum(enum As %DynamicArray, value) As %Boolean
{
	set iter = enum.%GetIterator()
	while iter.%GetNext(.k, .item) {
		if item = value return 1
	}
	quit 0
}

ClassMethod EnumText(enum As %DynamicArray) As %String
{
	set text = "", iter = enum.%GetIterator()
	while iter.%GetNext(.k, .item) {
		set text = text_$select(text = "":"", 1:", ")_item
	}
	quit text
}

/// Content type, and for JSON the syntax and schema of the body. Returns 1 when it breaks the contract.
/// <var>consumes</var> lists the media types the operation accepts.
ClassMethod CheckBody(doc As %DynamicObject, parameter As %DynamicObject, Output status As %Integer, Output code As %String, Output message As %String, details As %DynamicArray, consumes As %List = {$listbuild("application/json")}) As %Boolean
{
	set content = %request.Content
	if '$isobject(content) || (content.Size = 0) {
		if 'parameter.required quit 0
		set status = 400, code = "invalid_body", message = "This endpoint needs a body ("_$listtostring(consumes, " or ")_")"
		do details.%Push({"in":"body", "pointer":"", "message":"the request body is empty"})
		quit 1
	}
	set type = $zconvert($zstrip($piece(%request.ContentType, ";", 1), "<>W"), "L")
	if '$listfind(consumes, type) {
		set status = 415, code = "unsupported_media_type"
		set message = "Send the body as "_$listtostring(consumes, " or ")_$select(type = "":"", 1:" (it was "_type_")")
		quit 1
	}
	// bodies that are not JSON (the UBL documents) are read and checked by the implementation
	if type '= "application/json" quit 0
	set body = "", problem = ""
	try {
		do content.Rewind()
		set body = {}.%FromJSON(content)
	} catch ex {
		set problem = ex.DisplayString()
	}
	do content.Rewind()
	if (problem '= "") || '$isobject(body) {
		set status = 400, code = "invalid_json", message = "The body is not valid JSON"
		quit 1
	}
	set type = $select(body.%IsA("%Library.DynamicArray"):"array", 1:"object")
	do ..CheckValue(doc, parameter.schema, body, type, "", details, 0)
	if details.%Size() {
		set status = 400, code = "invalid_body", message = ##class(FEFO.API.Errors).Summary(details)
		quit 1
	}
	quit 0
}

/// Check a JSON value of the given type (as %GetTypeOf names it) against a schema; problems are added to
/// <var>details</var> with a JSON pointer.
ClassMethod CheckValue(doc As %DynamicObject, schema As %DynamicObject, value, type As %String, pointer As %String, details As %DynamicArray, depth As %Integer = 0)
{
	if (depth > 20) || (details.%Size() >= 50) quit
	set schema = ..Resolve(doc, schema)
	if '$isobject(schema) quit
	set where = $select(pointer = "":"/", 1:pointer)
	set expected = schema.type
	if type = "null" {
		if (expected '= "") && 'schema.%Get("x-nullable") do ..Problem(details, where, "must not be null")
		quit
	}
	if expected '= "" {
		set ok = 1
		if expected = "integer" {
			set ok = (type = "number") && (value = (value \ 1))
		} elseif $listfind($listbuild("object", "array", "string", "boolean", "number"), expected) {
			set ok = (type = expected)
		}
		if 'ok {
			do ..Problem(details, where, "must be "_$case(expected, "integer":"a whole number", "object":"an object", "array":"an array", :"a "_expected))
			quit
		}
	}
	if type = "object" {
		if $isobject(schema.required) {
			set iter = schema.required.%GetIterator()
			while iter.%GetNext(.k, .name) {
				if 'value.%IsDefined(name) do ..Problem(details, pointer_"/"_name, "is required")
			}
		}
		set properties = schema.properties
		set extraType = schema.%GetTypeOf("additionalProperties"), extra = schema.%Get("additionalProperties")
		set iter = value.%GetIterator()
		while iter.%GetNext(.name, .child) {
			set childType = value.%GetTypeOf(name)
			if $isobject(properties) && properties.%IsDefined(name) {
				do ..CheckValue(doc, properties.%Get(name), child, childType, pointer_"/"_name, details, depth + 1)
			} elseif (extraType = "boolean") && 'extra {
				do ..Problem(details, pointer_"/"_name, "is not a known property")
			} elseif extraType = "object" {
				do ..CheckValue(doc, extra, child, childType, pointer_"/"_name, details, depth + 1)
			}
		}
		quit
	}
	if type = "array" {
		set size = value.%Size()
		if schema.%IsDefined("minItems") && (size < schema.minItems) do ..Problem(details, where, "must have at least "_schema.minItems_" item(s)")
		if schema.%IsDefined("maxItems") && (size > schema.maxItems) do ..Problem(details, where, "must have at most "_schema.maxItems_" items")
		if $isobject(schema.items) {
			for i = 0:1:size - 1 {
				do ..CheckValue(doc, schema.items, value.%Get(i), value.%GetTypeOf(i), pointer_"/"_i, details, depth + 1)
			}
		}
		quit
	}
	set problem = ""
	if type = "string" {
		set problem = ..CheckString(schema, value)
	} elseif type = "number" {
		set problem = ..CheckNumber(schema, value)
	}
	if problem '= "" do ..Problem(details, where, problem)
}

/// Follow $ref links (#/definitions/..., #/responses/...) to the schema they point at.
ClassMethod Resolve(doc As %DynamicObject, schema As %DynamicObject) As %DynamicObject
{
	set hops = 0
	while $isobject(schema) && (schema.%Get("$ref") '= "") && (hops < 10) {
		set ref = schema.%Get("$ref"), hops = hops + 1
		if $extract(ref, 1, 2) '= "#/" quit
		set node = doc
		for i = 2:1:$length(ref, "/") {
			set node = $select($isobject(node):node.%Get($piece(ref, "/", i)), 1:"")
		}
		set schema = node
	}
	quit schema
}

ClassMethod Problem(details As %DynamicArray, pointer As %String, message As %String) [ Private ]
{
	if details.%Size() < 50 do details.%Push({"in":"body", "pointer":(pointer), "message":(message)})
}

}
