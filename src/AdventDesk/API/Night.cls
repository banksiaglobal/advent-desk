/// The night shift of the desk over HTTP: the journal of what the desk did and
/// prepared while nobody was there, the signatures, and the policy that says what
/// it may do by itself. See AdventDesk.Night.Shift and AdventDesk.Night.Policy.
Class AdventDesk.API.Night Extends AdventDesk.API.Base
{

/// GET /night: the report of the night of the application date, or of ?night=YYYY-MM-DD
ClassMethod Get() As %Status
{
    set date = $get(%request.Data("night", 1))
    if (date '= "") && (##class(AdventDesk.Core.Dates).ToH(date) = "") quit ..BadRequest("'night' is a date, YYYY-MM-DD.")
    quit ..Send(##class(AdventDesk.Night.Shift).Body(date))
}

/// POST /night/run: the night shift now. What it has done or proposed once it
/// does not do again, so a second run of the same day adds nothing new.
ClassMethod Run() As %Status
{
    if ##class(AdventDesk.Weather.Forecast).Playing() quit ..BadRequest("A played scenario has no night shift: it changes nothing.")
    if '##class(AdventDesk.Night.Shift).MayRun() {
        do %response.SetHeader("Retry-After", 3600)
        quit ..SendError("429 Too Many Requests", "rate_limited", "The night shift runs "_##class(AdventDesk.Night.Shift).#DAILYRUNS_" times a day by hand at most, and today has had them. It runs by itself every night.")
    }
    set sc = ##class(AdventDesk.Night.Shift).Run($username, .report)
    if $$$ISERR(sc) quit ..SendError("409 Conflict", "conflict", $system.Status.GetOneErrorText(sc))
    do ##class(AdventDesk.Events.Watch).Collect(1)
    set body = ##class(AdventDesk.Night.Shift).Body()
    set body.run = report
    quit ..Send(body)
}

ClassMethod Approve(id As %String) As %Status
{
    quit ..Decide(id, "approve")
}

ClassMethod Reject(id As %String) As %Status
{
    quit ..Decide(id, "reject")
}

ClassMethod Cancel(id As %String) As %Status
{
    quit ..Decide(id, "cancel")
}

/// POST /night/actions/{id}/approve, /reject and /cancel
ClassMethod Decide(id As %String, verb As %String) As %Status
{
    if (id '? 1.9N) quit ..NotFound("The journal of the night shift has no action "_id_".")
    if verb = "cancel" {
        set why = ##class(AdventDesk.Night.Shift).Cancel(+id, $username, .action, .code)
    } else {
        set why = ##class(AdventDesk.Night.Shift).Sign(+id, verb = "approve", $username, .action, .code)
    }
    if why '= "" quit $case(code, "not_found": ..NotFound(why), "sco_unavailable": ..SendError("502 Bad Gateway", "sco_unavailable", why), "internal": ..SendError("500 Internal Server Error", "internal", why), : ..SendError("409 Conflict", "conflict", why))
    do ##class(AdventDesk.Events.Watch).Collect(1)
    quit ..Send(##class(AdventDesk.Night.Shift).ActionObject(action))
}

/// GET /night/policy
ClassMethod Policy() As %Status
{
    quit ..Send(##class(AdventDesk.Night.Policy).Body())
}

/// PUT /night/policy with {"levels": {"truck.ask": "sign", ...}}: the kinds that
/// are named change, null puts a kind back to its default. Nothing changes when
/// anything in the body is wrong.
ClassMethod SetPolicy() As %Status
{
    set request = ..JsonBody()
    if '$isobject(request) || (request.%GetTypeOf("levels") '= "object") quit ..BadRequest("The body is a JSON object with 'levels': an object of kind and level.")
    set iterator = request.levels.%GetIterator(), wrong = ""
    while iterator.%GetNext(.kind, .level, .type) {
        if ##class(AdventDesk.Night.Policy).Allowed(kind) = "" set wrong = "'"_kind_"' is no kind of action. The kinds: "_$replace(##class(AdventDesk.Night.Policy).#KINDS, ",", ", ")_"." quit
        if (type '= "string") && (type '= "null") set wrong = "The level of "_kind_" is a string, or null for its default." quit
        if type = "null" set level = ""
        if (level '= "") && '$listfind($listfromstring(##class(AdventDesk.Night.Policy).Allowed(kind)), level) {
            set wrong = $select((level = "auto") && (##class(AdventDesk.Night.Policy).Never(kind) '= ""): ##class(AdventDesk.Night.Policy).Never(kind), 1: "The level of "_kind_" is one of: "_$replace(##class(AdventDesk.Night.Policy).Allowed(kind), ",", ", ")_".")
            quit
        }
        set change(kind) = level
    }
    if wrong '= "" quit ..BadRequest(wrong)
    set kind = ""
    for {
        set kind = $order(change(kind), 1, level)
        quit:kind=""
        set wrong = ##class(AdventDesk.Night.Policy).Set(kind, level)
        quit:wrong'=""
    }
    if wrong '= "" quit ..SendError("500 Internal Server Error", "internal", wrong)
    quit ..Send(##class(AdventDesk.Night.Policy).Body())
}

}
