/// The questions the desk sends suppliers about their trucks, for the desk itself
/// (AdventDesk.Supplier.Desk): GET /supplier-requests, POST
/// /shipments/{id}/request, POST /supplier-requests/demo, and GET /suppliers/word.
/// The supplier answers elsewhere, without an account: AdventDesk.Supplier.PublicApi.
Class AdventDesk.API.Requests Extends AdventDesk.API.Base
{

Parameter STATUSES = "waiting,answered,escalated,closed,failed";

/// Demonstration links one account can get in a day (UTC)
Parameter DEMOLIMIT = 30;

/// GET /supplier-requests?status=&supplier=
ClassMethod List() As %Status
{
    set status = $zconvert($get(%request.Data("status", 1), "all"), "L")
    if (status '= "all") && '$listfind($listfromstring(..#STATUSES), status) quit ..BadRequest("status is one of: all, "_$replace(..#STATUSES, ",", ", ")_".")
    quit ..Send(..ListBody(status, $get(%request.Data("supplier", 1))))
}

ClassMethod ListBody(status As %String = "all", supplier As %String = "") As %DynamicObject
{
    set body = {"today": (##class(AdventDesk.Config).Today()), "settings": (..Settings()), "counts": {}, "requests": []}
    for i = 1:1:$length(..#STATUSES, ",") {
        do body.counts.%Set($piece(..#STATUSES, ",", i), 0, "number")
    }
    do body.counts.%Set("needCall", 0, "number")
    do body.counts.%Set("noCall", 0, "number")
    do ##class(AdventDesk.Data.Request).Rows(supplier, 500, .ids)
    for n = 1:1:+$get(ids) {
        set request = ##class(AdventDesk.Data.Request).%OpenId(ids(n))
        continue:'$isobject(request)
        do body.counts.%Set(request.status, body.counts.%Get(request.status) + 1, "number")
        if request.status = "escalated" do body.counts.%Set("needCall", body.counts.needCall + 1, "number")
        if request.noCall do body.counts.%Set("noCall", body.counts.noCall + 1, "number")
        if (status = "all") || (status = request.status) do body.requests.%Push(..RequestObject(request))
    }
    quit body
}

/// How the desk asks: by itself or when told, over which ways, and how long it waits
ClassMethod Settings() As %DynamicObject
{
    set settings = {}
    do settings.%Set("autoAsk", ##class(AdventDesk.Supplier.Desk).AutoAsk(), "boolean")
    do settings.%Set("simulator", ##class(AdventDesk.Supplier.Desk).Simulated(), "boolean")
    set settings.ways = [], ways = ##class(AdventDesk.Supplier.Desk).Ways()
    for i = 1:1:$select(ways = "": 0, 1: $length(ways, ",")) {
        do settings.ways.%Push($piece(ways, ",", i))
    }
    do settings.%Set("waitMinutes", +$fnumber(##class(AdventDesk.Supplier.Desk).WaitSeconds() / 60, "", 1), "number")
    do settings.%Set("linkHours", ##class(AdventDesk.Supplier.Desk).#TOKENHOURS, "number")
    do settings.%Set("remainingToday", ##class(AdventDesk.Supplier.Desk).Remaining(), "number")
    set settings.note = $select(##class(AdventDesk.Supplier.Desk).Simulated(): "The answers come from a simulator, not from suppliers: the operator of this server switched it on.", ways = "": "No way to reach a supplier is configured: a question can only be answered by whoever holds its link (POST /supplier-requests/demo).", 1: "Questions leave over the channels of the alerts.")
    // A server that keeps its channels for the alerts says so: no question goes there
    do settings.%Set("alertsOnly", ##class(AdventDesk.Supplier.Desk).AlertsOnly(), "boolean")
    if settings.alertsOnly set settings.note = settings.note_" A channel of the alerts is kept for the alerts here (the operator of the server keeps its channels, or the Telegram channel is public): no question, and no link to answer one, goes there."
    quit settings
}

/// POST /shipments/{id}/request with nothing, or {"waitSeconds": 120, "hold": true}
ClassMethod Ask(id As %String) As %Status
{
    set request = ..JsonBody(.given)
    if given && '$isobject(request) quit ..BadRequest("The body is empty or a JSON object with waitSeconds and hold.")
    set wait = "", hold = 0
    if $isobject(request) {
        set type = request.%GetTypeOf("waitSeconds")
        if (type '= "unassigned") && (type '= "null") {
            set wait = request.waitSeconds, least = ##class(AdventDesk.Supplier.Desk).#MINWAIT, most = ##class(AdventDesk.Supplier.Desk).#MAXWAIT
            if (type '= "number") || (wait '? 1.6N) || (wait < least) || (wait > most) quit ..BadRequest("'waitSeconds' is how long the desk waits for the answer, in whole seconds from "_least_" to "_most_".")
        }
        set type = request.%GetTypeOf("hold")
        if (type '= "unassigned") && (type '= "null") && (type '= "boolean") quit ..BadRequest("'hold' is true or false.")
        set hold = (type = "boolean") && request.hold
    }
    if '##class(AdventDesk.Core.Promises).Shipment(id, .info) || 'info("onTheRoad") quit ..NotFound("Shipment '"_id_"' is not on the road.")
    quit ..Start(info("id"), wait, hold)
}

/// POST /supplier-requests/demo: a fresh question whose link the caller holds,
/// to answer as the supplier himself
ClassMethod Demo() As %Status
{
    if ##class(AdventDesk.Data.Request).AskedSince($zdate(+$ztimestamp, 3)_" 00:00:00", $username_" (demo)") >= ..#DEMOLIMIT quit ..SendError("429 Too Many Requests", "rate_limited", "The desk hands out "_..#DEMOLIMIT_" demonstration links a day, and today has had them.")
    set shipment = ..DemoTruck()
    if shipment = "" quit ..SendError("409 Conflict", "conflict", "Every truck on the road has an open question, an open promise or an open task to call already.")
    quit ..Start(shipment, "", 1, " (demo)")
}

/// The truck a demonstration asks about: one nothing is open about. The truck
/// that costs the most when it is not here comes first, then a truck at risk,
/// then the one due first. "" when none.
ClassMethod DemoTruck() As %String
{
    set todayH = ##class(AdventDesk.Config).TodayH(), best = "", bestKey = ""
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.API.Impact).Context(.board, .context)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY committedTimeOfArrival, uid")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = rs.%Get("uid")
        continue:##class(AdventDesk.Data.Promise).OpenFor(id)
        continue:##class(AdventDesk.Data.Request).ActiveFor(id)
        continue:##class(AdventDesk.Data.Scenario).OpenTaskFor(id)
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .context, id, "")
        set key = $listbuild($select($isobject(option): +option.impact.revenue, 1: 0), ##class(AdventDesk.Supplier.Desk).AtRisk(id, ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival")), todayH))
        // The rows come the one due first on top: only a better truck replaces it
        if (best = "") || ($list(key, 1) > $list(bestKey, 1)) || (($list(key, 1) = $list(bestKey, 1)) && ($list(key, 2) > $list(bestKey, 2))) set best = id, bestKey = key
    }
    quit best
}

ClassMethod Start(shipmentId As %String, wait As %String, hold As %Boolean, mark As %String = "") As %Status
{
    set desk = "AdventDesk.Supplier.Desk"
    set active = ##class(AdventDesk.Data.Request).ActiveFor(shipmentId)
    if 'active {
        if 'hold && ($classmethod(desk, "Ways") = "") quit ..SendError("409 Conflict", "conflict", "No way to reach a supplier is configured: no e-mail, no Telegram, no simulator."_$select($classmethod(desk, "AlertsOnly"): " The channels of the alerts are kept for the alerts here (the operator of the server keeps them, or the Telegram channel is public).", 1: "")_" With ""hold"": true the question is made and its link is yours to answer.")
        if $classmethod(desk, "Remaining") = 0 quit ..SendError("429 Too Many Requests", "rate_limited", "The desk has asked its suppliers as often as it does in a day.")
    }
    set sc = $classmethod(desk, "Start", shipmentId, $username_mark, wait, hold, .request, .started)
    if $$$ISERR(sc) || '$isobject(request) quit ..SendError("503 Service Unavailable", "sco_unavailable", "The production did not take the question: "_$system.Status.GetOneErrorText(sc))
    set body = ..RequestObject(request)
    do body.%Set("started", started, "boolean")
    quit ..Send(body, $select(started: "201 Created", 1: "200 OK"))
}

/// GET /suppliers/word
ClassMethod Word() As %Status
{
    quit ..Send(##class(AdventDesk.Supplier.Word).ListBody())
}

/// The SupplierRequest of the contract
ClassMethod RequestObject(request As AdventDesk.Data.Request) As %DynamicObject
{
    set card = $select(request.card = "": {}, 1: {}.%FromJSON(request.card))
    set body = {}
    do body.%Set("id", +request.%Id(), "number")
    set body.shipmentId = request.shipmentId, body.supplierId = request.supplierId, body.supplierName = card.supplierName
    set body.status = request.status
    do body.%Set("needsCall", request.status = "escalated", "boolean")
    // Nothing settled and still no call: no basket waits for the truck
    do body.%Set("noCall", ''request.noCall, "boolean")
    set body.summary = ..Summary(request, card)
    set body.askedOn = request.askedOn, body.askedAt = ..Stamp(request.askedAt)
    do ..SetOrNull(body, "askedBy", request.askedBy)
    do ..SetOrNull(body, "waitUntil", ..Stamp($select(request.askedAt = "": "", 1: $system.SQL.DATEADD("s", +request.waitSeconds, request.askedAt))))
    do ..SetOrNull(body, "linkExpiresAt", ..Stamp(request.expiresAt))
    set body.channels = $select(request.channels = "": {}, 1: {}.%FromJSON(request.channels))
    do body.%Set("held", request.held, "boolean")
    // Whoever holds the link of a question answers as the supplier: he is shown where
    if request.held && (request.status = "waiting") {
        set body.replyUrl = ##class(AdventDesk.Supplier.Desk).ReplyUrl(request.token), body.replyCode = request.code
    } else {
        do body.%Set("replyUrl", "", "null")
        do body.%Set("replyCode", "", "null")
    }
    do ..SetOrNull(body, "answer", request.answer)
    do ..SetOrNull(body, "promisedDate", request.promisedDate)
    do ..SetOrNull(body, "note", request.note)
    do ..SetOrNull(body, "via", request.via)
    do ..SetOrNull(body, "answeredAt", ..Stamp(request.answeredAt))
    do body.%Set("answeredLate", request.late, "boolean")
    do ..SetOrNull(body, "reason", request.reason)
    if (request.status = "waiting") || (request.price = "") {
        do body.%Set("price", "", "null")
    } else {
        set body.price = {"currency": "USD", "source": (##class(AdventDesk.API.Scenario).#DESK)}
        do body.price.%Set("baskets", +request.baskets, "number")
        do body.price.%Set("revenue", +request.revenue, "number")
        set body.price.display = ##class(AdventDesk.API.Scenario).Display(request.baskets, request.revenue), body.price.summary = request.price
    }
    do body.%Set("promiseId", $select(request.promiseId: +request.promiseId, 1: ""), $select(request.promiseId: "number", 1: "null"))
    // The task to call, and the analysis SCO was asked for with the new day
    set run = $select(request.taskRunId: ##class(AdventDesk.Data.Scenario).%OpenId(request.taskRunId), 1: "")
    do body.%Set("taskId", $select($isobject(run) && (run.taskId '= ""): +run.taskId, 1: ""), $select($isobject(run) && (run.taskId '= ""): "number", 1: "null"))
    set run = $select(request.scenarioId: ##class(AdventDesk.Data.Scenario).%OpenId(request.scenarioId), 1: "")
    if $isobject(run) {
        set body.scenario = {"status": (run.status), "issueId": (run.issueId), "scenarioAnalysisId": (run.analysisId), "source": (##class(AdventDesk.API.Scenario).#SCO)}
        do body.scenario.%Set("days", request.delayDays, $select(request.delayDays = "": "null", 1: "number"))
        // What SCO counted for the delay of the answer: the possibility of the run with those days
        set match = ""
        if (run.status = "complete") && (run.options '= "") {
            set iterator = [].%FromJSON(run.options).%GetIterator()
            while iterator.%GetNext(.index, .option) {
                if (option.days '= "") && (option.days = request.delayDays) set match = option
            }
        }
        if $isobject(match) {
            do body.scenario.%Set("baskets", +match.baskets, "number")
            do body.scenario.%Set("revenue", +match.revenue, "number")
            set body.scenario.display = ##class(AdventDesk.API.Scenario).Display(match.baskets, match.revenue)
        } else {
            do body.scenario.%Set("baskets", "", "null")
            do body.scenario.%Set("revenue", "", "null")
            do body.scenario.%Set("display", "", "null")
        }
    } else {
        do body.%Set("scenario", "", "null")
    }
    // The whole way of the question is one session of the production (Visual Trace)
    do ..SetOrNull(body, "productionSessionId", request.sessionId)
    set body.target = "suppliers", body.params = {"supplier": (request.supplierId), "shipment": (request.shipmentId)}
    quit body
}

/// Where a question stands, in a sentence
ClassMethod Summary(request As AdventDesk.Data.Request, card As %DynamicObject) As %String
{
    // The truck by its committed day and what it carries; a moment is a field of the answer (waitUntil), not words
    set name = card.supplierName, truck = ##class(AdventDesk.Scenario.Desk).TruckWords(request.shipmentId, ##class(AdventDesk.Core.Dates).ToH(card.committedDeliveryDate))
    set said = $case(request.answer, "on-time": "on time", "new-date": "it arrives on "_##class(AdventDesk.Supplier.Desk).Day(request.promisedDate), "not-coming": "it is not coming", "dont-know": "don't know", : "")
    if request.status = "waiting" quit "Asked "_name_" about "_truck_"; waiting for the answer."
    if request.status = "failed" quit "The question to "_name_" about "_truck_" could not be started."
    if request.status = "answered" quit name_" answered about "_truck_": "_said_". No call needed."
    set why = $case(request.reason, "silent": "did not answer about "_truck, "not-sent": "could not be asked about "_truck_", the question left by no channel", "dont-know": "does not know when "_truck_" arrives", "not-coming": "says "_truck_" is not coming", "past-horizon": "named "_$select(request.promisedDate = "": "a day", 1: ##class(AdventDesk.Supplier.Desk).Day(request.promisedDate))_" for "_truck_", past the horizon", : "")
    if request.status = "escalated" quit name_" "_why_": the warehouse manager has to call."_$select(request.late && (said '= ""): " Later the supplier answered: "_said_".", 1: "")
    if why = "" quit "The question to "_name_" about "_truck_" is closed."_$select(request.price = "": "", 1: " "_request.price)
    if request.noCall quit name_" "_why_". No call needed: no basket waits for the truck."
    quit name_" "_why_"; the call is made."_$select(request.late && (said '= ""): " The supplier answered after all: "_said_".", 1: "")
}

ClassMethod Stamp(value As %String) As %String [ CodeMode = expression ]
{
##class(AdventDesk.API.Scenario).Stamp(value)
}

ClassMethod SetOrNull(object As %DynamicObject, key As %String, value As %String)
{
    do ##class(AdventDesk.API.Shipments).SetOrNull(object, key, value)
}

}
