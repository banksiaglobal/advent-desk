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

/// Answers with a refusal: $listbuild(code, message) of a method that does the
/// work of an operation for whoever asks, over HTTP or not (see
/// AdventDesk.API.Issues:Log). The code is bad_request, not_found or internal.
ClassMethod Refused(refusal As %List) As %Status
{
    set code = $listget(refusal, 1), message = $listget(refusal, 2)
    if code = "bad_request" quit ..BadRequest(message)
    if code = "not_found" quit ..NotFound(message)
    quit ..SendError("500 Internal Server Error", "internal", message)
}

/// The JSON object of the request body, "" when the body is not one.
/// given is 1 when there is a body at all.
ClassMethod JsonBody(Output given As %Boolean) As %DynamicObject
{
    set given = 0, request = ""
    set content = %request.Content
    if $isobject(content) set content = content.Read(1000000)
    if $zstrip(content, "<>W") = "" quit ""
    set given = 1
    try {
        // The body arrives as the bytes of UTF-8
        if '$locate(content, "[^\x00-\xFF]") set content = $zconvert(content, "I", "UTF8")
        set request = {}.%FromJSON(content)
    } catch ex {
        set request = ""
    }
    quit $select($isobject(request) && request.%IsA("%DynamicObject"): request, 1: "")
}

/// Answer of an endpoint that is in the contract but not built yet
ClassMethod NotImplemented(id As %String = "") As %Status
{
    quit ..SendError("501 Not Implemented", "not_implemented", "This endpoint is in the API contract but is not implemented yet.")
}

}
