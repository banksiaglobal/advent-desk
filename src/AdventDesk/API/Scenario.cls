/// POST /shipments/{id}/scenario, GET /tasks and POST /tasks/{id}/complete: "what
/// if it is late?" asked of the scenario analysis module of SCO, and the Workflow
/// task that comes of it (AdventDesk.Scenario.Desk). GET /shipments/{id}/delay
/// says with every figure where it is from: Mark().
Class AdventDesk.API.Scenario Extends AdventDesk.API.Base
{

/// Where a figure is from: counted by SCO on a snapshot of its scenario analysis
Parameter SCO = "sco-scenario-analysis";

/// Where a figure is from: counted by the desk itself
Parameter DESK = "desk";

/// The longest note POST /tasks/{id}/complete takes
Parameter NOTELENGTH = 500;

/// Seconds POST /tasks/{id}/complete waits for the process to write the answer down
Parameter WAIT = 8;

/// POST /shipments/{id}/scenario with nothing, or {"days": 5} for one more delay
ClassMethod Ask(id As %String) As %Status
{
    set request = ..JsonBody(.given)
    if given && '$isobject(request) quit ..BadRequest("The body is empty or a JSON object with days.")
    set days = ""
    if $isobject(request) && (request.%GetTypeOf("days") '= "unassigned") && (request.%GetTypeOf("days") '= "null") {
        set days = request.days
        if (request.%GetTypeOf("days") '= "number") || (days '? 1.3N) || (days < 1) || (days > ##class(AdventDesk.Scenario.Desk).#MAXDAYS) quit ..BadRequest("'days' is a delay in whole days, from 1 to "_##class(AdventDesk.Scenario.Desk).#MAXDAYS_".")
    }
    if '##class(AdventDesk.Core.Promises).Shipment(id, .info) || 'info("onTheRoad") quit ..NotFound("Shipment '"_id_"' is not on the road.")
    if '##class(AdventDesk.Scenario.Template).Installed() quit ..SendError("503 Service Unavailable", "sco_unavailable", "SCO does not have the scenario analysis template "_##class(AdventDesk.Scenario.Template).#NAME_". GET /shipments/{id}/delay answers from the count of the desk.")

    if '##class(AdventDesk.Data.Scenario).ActiveFor(info("id")) && (##class(AdventDesk.Scenario.Desk).Remaining() = 0) quit ..SendError("429 Too Many Requests", "rate_limited", "The desk asks SCO for "_##class(AdventDesk.Scenario.Desk).DailyLimit()_" scenario analyses a day at most, and today has had them. GET /shipments/{id}/delay answers from the count of the desk.")
    set sc = ##class(AdventDesk.Scenario.Desk).Ask(info("id"), days, $username, .run, .started)
    if $$$ISERR(sc) || '$isobject(run) quit ..SendError("503 Service Unavailable", "sco_unavailable", $system.Status.GetOneErrorText(sc))
    // The other screens hear of the new issue now (GET /events)
    if started do ##class(AdventDesk.Events.Watch).Collect(1)
    set body = ..RunObject(run)
    do body.%Set("started", started, "boolean")
    quit ..Send(body, $select(started: "202 Accepted", 1: "200 OK"))
}

/// GET /tasks?status=open|done|all
ClassMethod Tasks() As %Status
{
    set status = $zconvert($get(%request.Data("status", 1), "open"), "L")
    if '$listfind($listbuild("open", "done", "all"), status) quit ..BadRequest("status is open, done or all.")
    quit ..Send(..TasksBody(status))
}

ClassMethod TasksBody(status As %String = "open") As %DynamicObject
{
    set body = {"today": (##class(AdventDesk.Config).Today()), "role": (##class(AdventDesk.Scenario.Desk).#ROLE), "counts": {"open": 0, "done": 0}, "tasks": []}
    do ##class(AdventDesk.Data.Scenario).WithTask(.ids)
    for n = 1:1:+$get(ids) {
        set run = ##class(AdventDesk.Data.Scenario).%OpenId(ids(n))
        continue:'$isobject(run)||(run.taskId="")
        set state = $select(run.taskStatus = "open": "open", 1: "done")
        do body.counts.%Set(state, body.counts.%Get(state) + 1, "number")
        if (status = "all") || (status = state) do body.tasks.%Push(..TaskObject(run))
    }
    quit body
}

/// POST /tasks/{id}/complete with {"outcome", "date", "note"}
ClassMethod Complete(id As %String) As %Status
{
    set run = $select(id ? 1.18N: ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).ByTask(id)), 1: "")
    if '$isobject(run) quit ..NotFound("Task '"_id_"' does not exist.")
    set request = ..JsonBody(.given)
    if '$isobject(request) quit ..BadRequest("The body must be a JSON object with outcome.")
    set outcomes = ##class(AdventDesk.Scenario.Desk).#OUTCOMES
    set outcome = $select(request.%GetTypeOf("outcome") = "string": request.outcome, 1: "")
    if '$listfind($listfromstring(outcomes), outcome) quit ..BadRequest("'outcome' is what the supplier said: "_$replace(outcomes, ",", ", ")_".")

    set type = request.%GetTypeOf("date"), date = $select(type = "string": request.date, 1: "")
    if (type '= "string") && (type '= "null") && (type '= "unassigned") quit ..BadRequest("'date' is a day as YYYY-MM-DD, or null.")
    if (outcome '= "new-date") && (date '= "") quit ..BadRequest("'date' goes with the outcome new-date only.")
    if outcome = "new-date" {
        set promisedH = $select(date ? 4N1"-"2N1"-"2N: ##class(AdventDesk.Core.Dates).ToH(date), 1: "")
        if promisedH = "" quit ..BadRequest("With new-date, 'date' is the day the supplier named, as YYYY-MM-DD.")
        set todayH = ##class(AdventDesk.Config).TodayH()
        if promisedH < todayH quit ..BadRequest("'date' is "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH)_", before today ("_##class(AdventDesk.Core.Dates).ShortLabel(todayH)_").")
        set ahead = ##class(AdventDesk.Core.Promises).#MAXDAYSAHEAD
        if promisedH > (todayH + ahead) quit ..BadRequest("'date' is more than "_ahead_" days ahead.")
    }
    set type = request.%GetTypeOf("note")
    if (type '= "string") && (type '= "null") && (type '= "unassigned") quit ..BadRequest("'note' is a string or null.")
    set note = $select(type = "string": $zstrip(request.note, "<>W"), 1: "")
    if $length(note) > ..#NOTELENGTH quit ..BadRequest("'note' is longer than "_..#NOTELENGTH_" characters.")
    if run.taskStatus '= "open" quit ..SendError("409 Conflict", "conflict", "Task "_id_" is answered already: "_##class(AdventDesk.Scenario.Desk).Said(run))

    set sc = ##class(AdventDesk.Scenario.Desk).Complete(id, outcome, date, note, $username)
    if $$$ISERR(sc) quit ..SendError("503 Service Unavailable", "sco_unavailable", "The production did not take the answer: "_$system.Status.GetOneErrorText(sc))
    // The process that waited for the task writes the answer down and has SCO close the issue
    set until = $zhorolog + ..#WAIT
    for {
        do run.%Reload()
        quit:('run.active)||($zhorolog>until)
        hang 0.2
    }
    do ##class(AdventDesk.Events.Watch).Collect(1)
    quit ..Send(..TaskObject(run))
}

/// The ShipmentScenario of the contract: a run as SCO answered it, or as it waits
ClassMethod RunObject(run As AdventDesk.Data.Scenario) As %DynamicObject
{
    set body = {"shipmentId": (run.shipmentId), "supplierId": (run.supplierId), "supplierName": (##class(AdventDesk.Core.Promises).SupplierName(run.supplierId))}
    set body.status = run.status
    do ..SetOrNull(body, "message", run.message)
    set body.source = ..#SCO, body.template = ##class(AdventDesk.Scenario.Template).#NAME
    set body.issueId = run.issueId, body.scenarioAnalysisId = run.analysisId
    set body.askedOn = run.askedOn, body.horizon = run.horizon, body.askedAt = ..Stamp(run.askedAt)
    do ..SetOrNull(body, "completedAt", ..Stamp(run.completedAt))
    // Counted on the data of the application date: on a later day it is history
    do body.%Set("fresh", (run.status = "complete") && (run.askedOn = ##class(AdventDesk.Config).Today()), "boolean")
    set body.options = []
    if run.options '= "" {
        set iterator = [].%FromJSON(run.options).%GetIterator()
        while iterator.%GetNext(.index, .option) {
            set item = {}
            do item.%Set("option", +option.option, "number")
            do item.%Set("days", option.days, $select(option.days = "": "null", 1: "number"))
            set item.rule = option.rule, item.snapshotId = option.snapshotId
            do item.%Set("baskets", +option.baskets, "number")
            do item.%Set("revenue", +option.revenue, "number")
            set item.display = ..Display(option.baskets, option.revenue)
            do item.%Set("recommended", option.option = run.recommended, "boolean")
            do body.options.%Push(item)
        }
    }
    do body.%Set("recommendedOption", run.recommended, $select(run.recommended = "": "null", 1: "number"))
    if run.status = "complete" {
        set body.atStake = {"currency": "USD"}
        do body.atStake.%Set("baskets", +run.baskets, "number")
        do body.atStake.%Set("revenue", +run.revenue, "number")
        set body.atStake.display = ..Display(run.baskets, run.revenue)
    } else {
        do body.%Set("atStake", "", "null")
    }
    do ..SetOrNull(body, "followUp", run.followUp)
    if run.taskId = "" {
        do body.%Set("task", "", "null")
    } else {
        set body.task = ..TaskObject(run)
    }
    quit body
}

/// The Task of the contract
ClassMethod TaskObject(run As AdventDesk.Data.Scenario) As %DynamicObject
{
    set task = {}
    do task.%Set("id", +run.taskId, "number")
    set task.status = $select(run.taskStatus = "open": "open", 1: "done"), task.role = ##class(AdventDesk.Scenario.Desk).#ROLE
    set task.subject = run.taskSubject, task.message = run.taskMessage
    set task.shipmentId = run.shipmentId, task.supplierId = run.supplierId, task.supplierName = ##class(AdventDesk.Core.Promises).SupplierName(run.supplierId)
    // A task that came of a question to the supplier has no analysis of SCO behind it
    set own = (run.kind = "supplier-request")
    set task.kind = $select(own: "supplier-request", 1: "scenario")
    do ..SetOrNull(task, "issueId", run.issueId)
    do ..SetOrNull(task, "scenarioAnalysisId", $select(own: "", 1: run.analysisId))
    set task.source = $select(own: ..#DESK, 1: ..#SCO)
    if own {
        do task.%Set("requestId", +$piece(run.analysisId, ":", 2), "number")
    } else {
        do task.%Set("requestId", "", "null")
    }
    do task.%Set("baskets", +run.baskets, "number")
    do task.%Set("revenue", +run.revenue, "number")
    set task.currency = "USD", task.display = ..Display(run.baskets, run.revenue)
    set task.createdAt = ..Stamp(run.taskCreatedAt)
    // When the desk asked the supplier, for a task that came of its question: the
    // message says what was asked, the moment is this field
    set request = $select(own: ##class(AdventDesk.Data.Request).%OpenId(+$piece(run.analysisId, ":", 2)), 1: "")
    do ..SetOrNull(task, "askedAt", $select($isobject(request): ..Stamp(request.askedAt), 1: ""))
    set task.outcomes = []
    for i = 1:1:$length(##class(AdventDesk.Scenario.Desk).#OUTCOMES, ",") {
        do task.outcomes.%Push($piece(##class(AdventDesk.Scenario.Desk).#OUTCOMES, ",", i))
    }
    do ..SetOrNull(task, "outcome", run.outcome)
    do ..SetOrNull(task, "promisedDate", run.promisedDate)
    do ..SetOrNull(task, "note", run.note)
    do ..SetOrNull(task, "answer", $select(run.outcome = "": "", 1: ##class(AdventDesk.Scenario.Desk).Said(run)))
    do ..SetOrNull(task, "answeredBy", $select(run.outcome = "": "", 1: run.answeredBy))
    do ..SetOrNull(task, "answeredAt", ..Stamp(run.answeredAt))
    if +run.promiseId = 0 {
        do task.%Set("promiseId", "", "null")
    } else {
        do task.%Set("promiseId", +run.promiseId, "number")
    }
    set task.target = "suppliers", task.params = {"supplier": (run.supplierId), "shipment": (run.shipmentId)}
    quit task
}

/// Says with the answer of GET /shipments/{id}/delay where its figures are from.
/// The options are always counted by the desk, at once. When SCO has analysed the
/// same truck on the same application date, an option SCO counted too and that
/// came out the same there carries the source SCO and its snapshot; the answer
/// as a whole is from SCO when every option is. Anything else is from the desk:
/// no run, a run that waits or failed, a look ahead, a delay SCO was not asked
/// about, or data that has moved since.
ClassMethod Mark(body As %DynamicObject)
{
    set run = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).LatestFor(body.shipment.id))
    set usable = $isobject(run) && (run.status = "complete") && (run.askedOn = body.today) && (run.options '= "")
    set known = $select(usable: [].%FromJSON(run.options), 1: [])
    set all = usable
    set iterator = body.options.%GetIterator()
    while iterator.%GetNext(.index, .option) {
        set match = ""
        if $isobject(option.impact) {
            set others = known.%GetIterator()
            while others.%GetNext(.at, .other) {
                continue:(other.days'=option.days)
                if (+other.baskets = +option.impact.baskets) && ($zabs(other.revenue - option.impact.revenue) < 0.005) set match = other
                quit
            }
        }
        if $isobject(match) {
            set option.source = ..#SCO, option.scenario = {"snapshotId": (match.snapshotId)}
            do option.scenario.%Set("option", +match.option, "number")
        } else {
            set option.source = ..#DESK, all = 0
            do option.%Set("scenario", "", "null")
        }
    }
    set body.source = $select(all: ..#SCO, 1: ..#DESK)
    if $isobject(run) {
        set body.scenario = ..RunObject(run)
    } else {
        do body.%Set("scenario", "", "null")
    }
}

/// "80 baskets, $4,554", or "No baskets lost"
ClassMethod Display(baskets As %Numeric, revenue As %Numeric) As %String
{
    quit $select(baskets > 0: ##class(AdventDesk.Scenario.Desk).Stake(baskets, revenue), 1: "No baskets lost")
}

/// "2026-12-14 12:20:01" as "2026-12-14T12:20:01Z"
ClassMethod Stamp(value As %String) As %String
{
    quit $select(value = "": "", 1: $translate($piece(value, ".", 1), " ", "T")_"Z")
}

ClassMethod SetOrNull(object As %DynamicObject, key As %String, value As %String)
{
    do ##class(AdventDesk.API.Shipments).SetOrNull(object, key, value)
}

}
