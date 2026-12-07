/// Helpers shared by the REST handlers: JSON output and the common error shape
/// {"error":{"code":"...","message":"..."}} described in api/openapi.yaml.
Class AdventDesk.API.Base Extends %RegisteredObject [ Abstract ]
{

/// Writes a JSON body with the given HTTP status
ClassMethod Send(body As %DynamicAbstractObject, httpStatus As %String = "200 OK") As %Status
{
    set %response.Status = httpStatus
    set %response.ContentType = "application/json"
    set %response.CharSet = "utf-8"
    do body.%ToJSON()
    quit $$$OK
}

/// Writes an error body. code is one of the values of Error.error.code in the contract.
ClassMethod SendError(httpStatus As %String, code As %String, message As %String) As %Status
{
    quit ..Send({"error": {"code": (code), "message": (message)}}, httpStatus)
}

ClassMethod BadRequest(message As %String) As %Status
{
    quit ..SendError("400 Bad Request", "bad_request", message)
}

ClassMethod NotFound(message As %String) As %Status
{
    quit ..SendError("404 Not Found", "not_found", message)
}

/// Answer of an endpoint that is in the contract but not built yet
ClassMethod NotImplemented(id As %String = "") As %Status
{
    quit ..SendError("501 Not Implemented", "not_implemented", "This endpoint is in the API contract but is not implemented yet.")
}

}
