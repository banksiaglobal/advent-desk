/// A small dispatch class for the tests of AdventDesk.API.Docs: it gets its
/// documentation by extending that class and naming a contract, here its own XData
/// block. The contract describes two of its routes (one with another name for the
/// parameter), leaves one out and has one operation the class does not answer.
Class AdventDesk.Test.DocsSample Extends AdventDesk.API.Docs
{

Parameter DOCSCONTRACT = "AdventDesk.Test.DocsSample";

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/things" Method="GET" Call="List"/>
  <Route Url="/things/:id" Method="GET" Call="Get"/>
  <Route Url="/things/:id/notes" Method="POST" Call="AddNote"/>
  <Map Prefix="/sub" Forward="AdventDesk.Test.DocsSampleSub"/>
</Routes>
}

XData OpenAPI [ MimeType = application/json ]
{
{
  "openapi": "3.0.3",
  "info": {"title": "Things", "version": "2.1.0"},
  "tags": [{"name": "Things"}],
  "paths": {
    "/things": {
      "get": {
        "tags": ["Things"],
        "summary": "Every thing",
        "operationId": "listThings",
        "responses": {"200": {"description": "The things", "content": {"application/json": {"example": [{"id": 7, "name": "sleigh"}]}}}}
      }
    },
    "/things/{thingId}": {
      "parameters": [{"name": "thingId", "in": "path", "required": true, "schema": {"type": "integer"}}],
      "get": {
        "tags": ["Things"],
        "summary": "One thing",
        "operationId": "getThing",
        "responses": {"200": {"description": "The thing"}}
      },
      "delete": {
        "tags": ["Things"],
        "summary": "Throw a thing away",
        "operationId": "deleteThing",
        "responses": {"204": {"description": "Gone"}}
      }
    }
  }
}
}

ClassMethod List() As %Status
{
    quit $$$OK
}

ClassMethod Get(id As %Integer) As %Status
{
    quit $$$OK
}

/// Adds a note to a thing. The body is the note.
ClassMethod AddNote(id As %Integer) As %Status
{
    quit $$$OK
}

}
