/// A second spec-first REST API, used only by the unit tests (<class>FEFO.Test.DocsDemo.DocsTest</class>), to show
/// that <class>FEFO.API.DispatchBase</class> works for an API other than FEFO Picker's: the document names the
/// base class in info.x-ISC_DispatchParent, it has no /openapi.json path, and the API has no code for its
/// documentation. Compiling this class makes IRIS generate FEFO.Test.DocsDemo.disp, which extends the base.
Class FEFO.Test.DocsDemo.spec Extends %REST.Spec [ DependsOn = FEFO.API.DispatchBase, ProcedureBlock ]
{

XData OpenAPI [ MimeType = application/json ]
{
{
  "swagger": "2.0",
  "info": {
    "title": "Greetings API (test)",
    "version": "1.0.0",
    "description": "A one-operation API that exists only while the unit tests run.",
    "x-ISC_DispatchParent": "FEFO.API.DispatchBase"
  },
  "basePath": "/fefo-docs-demo",
  "produces": ["application/json"],
  "paths": {
    "/greetings/{name}": {
      "get": {
        "operationId": "getGreeting",
        "summary": "A greeting for a name",
        "parameters": [
          {"name": "name", "in": "path", "required": true, "type": "string", "minLength": 1, "maxLength": 20, "description": "At most 20 characters"}
        ],
        "responses": {
          "200": {"description": "The greeting", "schema": {"type": "object", "properties": {"greeting": {"type": "string"}}}}
        }
      }
    }
  }
}
}

}
