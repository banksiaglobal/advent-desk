/// Where a supplier answers a question of the desk: the web application
/// /api/advent-desk/supplier/v1. It is the one door of Advent Desk that asks for
/// no account: the supplier has none. What opens it is the token of the question,
/// 40 random hex digits that arrive with the question and work for two days.
///
///   GET  /reply/{token}   what the page of the answer shows: who is asked about
///                         which truck, and what can be answered
///   POST /reply/{token}   the answer: {"answer": "new-date", "date": "2026-12-17", "note": "..."}
///
/// Nothing else is served here, and nothing of the plan of the warehouse is in
/// an answer. Requests are counted by the minute: so many in all, so many for
/// one token, so many with a token that does not exist; past that the answer is
/// 429. A question takes one answer; a body over 8 KB is not read. The answer
/// itself goes into the production (AdventDesk.Supplier.DeskService).
Class AdventDesk.Supplier.PublicApi Extends %CSP.REST
{

/// Where the application is
Parameter URL = "/api/advent-desk/supplier/v1";

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter UseSession = 0;

/// Requests a minute: in all, for one token, and with tokens that do not exist
Parameter PERMINUTE = 120;

Parameter PERTOKEN = 12;

Parameter UNKNOWN = 20;

/// The most an answer weighs, in bytes: three short fields, a note of 500 characters
Parameter MAXBODY = 8192;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/reply/:token" Method="GET" Call="Get"/>
  <Route Url="/reply/:token" Method="POST" Call="Post"/>
</Routes>
}

ClassMethod Get(token As %String) As %Status
{
    set request = ..Open(token, .refused)
    if '$isobject(request) quit refused
    quit ..Send(..Card(request))
}

ClassMethod Post(token As %String) As %Status
{
    set request = ..Open(token, .refused)
    if '$isobject(request) quit refused
    // Nobody has an account here: what is far too large for an answer is not read
    if ..Weight() > ..#MAXBODY quit ..Refuse("413 Payload Too Large", "bad_request", "An answer is "_..#MAXBODY_" bytes at most.")
    set body = ##class(AdventDesk.API.Base).JsonBody(.given)
    if '$isobject(body) quit ..Refuse("400 Bad Request", "bad_request", "The body must be a JSON object with answer.")
    for key = "answer", "date", "note" {
        set type = body.%GetTypeOf(key)
        if (type '= "string") && (type '= "null") && (type '= "unassigned") return ..Refuse("400 Bad Request", "bad_request", "'"_key_"' is a string.")
    }
    set sc = ##class(AdventDesk.Supplier.DeskService).Reply(token, "", body.answer, body.date, body.note, "link", .result)
    if $$$ISERR(sc) || '$isobject(result) quit ..Refuse("503 Service Unavailable", "sco_unavailable", "The answer could not be taken in just now. Try again in a moment.")
    if result.Code = "ok" {
        do request.%Reload()
        set card = ..Card(request)
        set card.message = result.Message
        quit ..Send(card)
    }
    if result.Code = "invalid" quit ..Refuse("400 Bad Request", "bad_request", result.Message)
    if result.Code = "conflict" quit ..Refuse("409 Conflict", "conflict", result.Message)
    if result.Code = "unknown" quit ..Refuse("404 Not Found", "not_found", result.Message)
    quit ..Refuse("503 Service Unavailable", "sco_unavailable", result.Message)
}

/// The bytes of the body of the request
ClassMethod Weight() As %Integer
{
    set content = %request.Content
    quit $select($isobject(content): +content.Size, 1: $length(content))
}

/// The question of a token, when the request may be answered; refused is the
/// answer already sent otherwise
ClassMethod Open(token As %String, Output refused As %Status) As AdventDesk.Data.Request
{
    set refused = $$$OK
    if '..Allow("all", ..#PERMINUTE) {
        set refused = ..TooMany()
        quit ""
    }
    set id = $select(token ? 40(1N,1"a",1"b",1"c",1"d",1"e",1"f"): ##class(AdventDesk.Data.Request).ByToken(token), 1: 0)
    set request = $select(id: ##class(AdventDesk.Data.Request).%OpenId(id), 1: "")
    if $isobject(request) && (request.expiresAt '= "") && (##class(AdventDesk.Supplier.Desk).Now() ] request.expiresAt) set request = ""
    if '$isobject(request) {
        set refused = $select(..Allow("unknown", ..#UNKNOWN): ..Refuse("404 Not Found", "not_found", "This link is not valid, or it has expired."), 1: ..TooMany())
        quit ""
    }
    if '..Allow("token|"_id, ..#PERTOKEN) {
        set refused = ..TooMany()
        quit ""
    }
    quit request
}

/// Counts a request of this minute under a key: 1 while the key is within its limit
ClassMethod Allow(key As %String, limit As %Integer) As %Boolean
{
    set minute = (+$ztimestamp * 1440) + ($piece($ztimestamp, ",", 2) \ 60)
    set count = $increment(^AdventDesk.Supplier("rate", minute, key))
    // The minutes before the last one are of no use any more
    set old = ""
    for {
        set old = $order(^AdventDesk.Supplier("rate", old))
        quit:(old="")||(old>=(minute-1))
        kill ^AdventDesk.Supplier("rate", old)
    }
    quit count <= limit
}

ClassMethod TooMany() As %Status
{
    do %response.SetHeader("Retry-After", 60)
    quit ..Refuse("429 Too Many Requests", "rate_limited", "Too many requests. Try again in a minute.")
}

/// The SupplierReplyCard of the contract: what the page of the answer shows
ClassMethod Card(request As AdventDesk.Data.Request) As %DynamicObject
{
    set card = {}.%FromJSON(request.card)
    // Open while the desk waits, and afterwards while the manager has not made the call
    set open = (request.answer = "") && ((request.status = "waiting") || (request.status = "escalated"))
    set card.status = $select(request.answer '= "": "answered", open: "open", 1: "closed")
    do card.%Set("canAnswer", open, "boolean")
    set card.askedAt = ##class(AdventDesk.API.Scenario).Stamp(request.askedAt)
    set card.waitUntil = ##class(AdventDesk.API.Scenario).Stamp($system.SQL.DATEADD("s", +request.waitSeconds, request.askedAt))
    set card.linkExpiresAt = ##class(AdventDesk.API.Scenario).Stamp(request.expiresAt)
    if request.answer = "" {
        do card.%Set("answered", "", "null")
    } else {
        set card.answered = {"answer": (request.answer)}
        do ##class(AdventDesk.API.Shipments).SetOrNull(card.answered, "date", request.promisedDate)
        do ##class(AdventDesk.API.Shipments).SetOrNull(card.answered, "note", request.note)
        set card.answered.at = ##class(AdventDesk.API.Scenario).Stamp(request.answeredAt), card.answered.via = request.via
    }
    set card.message = $select(request.answer '= "": ##class(AdventDesk.Supplier.Desk).Thanks(request.answer, request.promisedDate), open: card.question, 1: "This question is closed.")
    do card.%Remove("supplierId")
    quit card
}

ClassMethod Send(body As %DynamicObject, status As %String = "200 OK") As %Status
{
    set %response.Status = status, %response.ContentType = "application/json", %response.CharSet = "utf-8"
    // An answer is for the one who asked, now: no proxy keeps it
    do %response.SetHeader("Cache-Control", "no-store")
    do body.%ToJSON()
    quit $$$OK
}

ClassMethod Refuse(status As %String, code As %String, message As %String) As %Status
{
    quit ..Send({"error": {"code": (code), "message": (message)}}, status)
}

/// Unhandled errors answer in the same JSON shape, and say nothing of the inside
ClassMethod Http500(ex As %Exception.AbstractException) As %Status
{
    do ##class(AdventDesk.Alerts.Channels).Log("[supplier] "_$system.Status.GetOneErrorText(ex.AsStatus()))
    quit ..Refuse("500 Internal Server Error", "internal", "The request could not be answered.")
}

}
