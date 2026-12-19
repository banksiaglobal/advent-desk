/// "The supplier answers himself." For a truck at risk the desk asks its supplier
/// when it arrives, waits for the answer, and bothers the warehouse manager only
/// when the answer does not settle it:
///
///   1. Start()    a question (AdventDesk.Data.Request) with a token, and a process
///                 of the production for it (AdventDesk.Supplier.Process). The
///                 process has the question sent over the channels of the alerts
///                 (AdventDesk.Supplier.AskOperation) and waits, by a timer.
///   2. Take()     the answer: by the link with the token (no account of the desk),
///                 by a message with the code, or from the simulator. It goes into
///                 the production (AdventDesk.Supplier.DeskService), which hands it
///                 to the waiting process.
///   3. Decide()   the process weighs it. A day the supplier named is a promise
///                 with the source "supplier", priced by the count of the desk and
///                 handed to the scenario analysis of SCO. No answer in time,
///                 "don't know", "not coming" or a day past the horizon: when
///                 baskets wait for the truck by the count of the desk, the
///                 warehouse manager gets a Workflow task to call, and an alert.
///                 When none waits, nobody has to call: the question is closed
///                 and says so (noCall).
///   4. TaskDone() the call is made: what the supplier said on the phone is
///                 written down as with any task of the desk (GET /tasks).
///
/// A truck has one open question at a time. Nothing here runs in a look ahead.
Class AdventDesk.Supplier.Desk
{

/// The process that waits for an answer
Parameter PROCESS = "Advent Desk supplier answers";

/// What a supplier can say
Parameter ANSWERS = "on-time,new-date,not-coming,dont-know";

/// Minutes the desk waits for an answer unless ADVENT_DESK_SUPPLIER_WAIT_MINUTES says otherwise
Parameter WAITMINUTES = 120;

/// The shortest and the longest wait a question can be given, seconds
Parameter MINWAIT = 5;

Parameter MAXWAIT = 172800;

/// Hours the link of a question works
Parameter TOKENHOURS = 48;

/// Questions the desk asks in a day (UTC) at most
Parameter DAILYLIMIT = 200;

/// Questions one round of the production starts at most
Parameter PERROUND = 5;

/// SCO is asked to count the new day of an answer only while more than this many
/// of its analyses of the day are left: the rest are for the desk itself
Parameter SCORESERVE = 20;

/// The command of the Workflow task of a question starts with this
Parameter COMMAND = "supplier-request:";

/// A setting: from the environment, else from the settings of the desk; a test
/// puts its own into %AdventDeskAlertSetting(name)
ClassMethod Setting(variable As %String, name As %String, default As %String = "") As %String [ CodeMode = expression ]
{
##class(AdventDesk.Alerts.Channels).Setting(variable, name, default)
}

ClassMethod On(value As %String) As %Boolean [ CodeMode = expression ]
{
$listfind($listbuild("1", "true", "yes", "on"), $zconvert($zstrip(value, "<>W"), "L")) > 0
}

/// Do simulated suppliers answer (AdventDesk.Supplier.Simulator)?
ClassMethod Simulated() As %Boolean [ CodeMode = expression ]
{
..On(..Setting("ADVENT_DESK_SUPPLIER_SIMULATOR", "supplierSimulator"))
}

/// Does the desk ask by itself about every truck at risk? That is the policy of
/// the night shift (AdventDesk.Night.Policy): by default it does when the server
/// is told to (ADVENT_DESK_SUPPLIER_REQUESTS) and when the simulator answers.
ClassMethod AutoAsk() As %Boolean [ CodeMode = expression ]
{
##class(AdventDesk.Night.Policy).Level("truck.ask") = "auto"
}

/// Seconds the desk waits for an answer
ClassMethod WaitSeconds() As %Integer
{
    set minutes = ..Setting("ADVENT_DESK_SUPPLIER_WAIT_MINUTES", "supplierWaitMinutes", ..#WAITMINUTES)
    if '$isvalidnum(minutes) || (minutes <= 0) set minutes = ..#WAITMINUTES
    set seconds = (minutes * 60) \ 1
    quit $select(seconds < ..#MINWAIT: ..#MINWAIT, seconds > ..#MAXWAIT: ..#MAXWAIT, 1: seconds)
}

/// What a channel of the alerts that keeps to the alerts says of a question
Parameter ALERTSONLY = "alerts-only";

/// May a question leave over a channel of the alerts? Over one that is on, with
/// two exceptions. A question carries the link that answers it, and that link is
/// for the supplier and nobody else, so it goes
///   - nowhere on a server that keeps its channels (ADVENT_DESK_ALERTS_LOCKED):
///     there the e-mail and the Telegram chat are for the alerts alone;
///   - never to a public Telegram channel (a chat named as @channel), whatever
///     else is set: anybody reads it.
ClassMethod Over(channel As %String) As %Boolean
{
    if '##class(AdventDesk.Alerts.Channels).Enabled(channel) quit 0
    if ##class(AdventDesk.Alerts.Channels).Locked() quit 0
    if (channel = "telegram") && ($extract(##class(AdventDesk.Alerts.Channels).TelegramChat()) = "@") quit 0
    quit 1
}

/// Is a channel of the alerts that is on kept from the questions here?
ClassMethod AlertsOnly() As %Boolean
{
    set kept = 0
    for channel = "email", "telegram" {
        if ##class(AdventDesk.Alerts.Channels).Enabled(channel) && '..Over(channel) set kept = 1
    }
    quit kept
}

/// The ways a question can leave now, separated by commas: email, telegram, simulator
ClassMethod Ways() As %String
{
    set ways = ""
    for channel = "email", "telegram" {
        if ..Over(channel) set ways = ways_$listbuild(channel)
    }
    if ..Simulated() set ways = ways_$listbuild("simulator")
    quit $listtostring(ways)
}

/// Where the supplier answers. ADVENT_DESK_SUPPLIER_REPLY_URL names a page of the
/// web interface, with {token} where the token goes; without it the link is the
/// address of the API itself.
ClassMethod ReplyUrl(token As %String) As %String
{
    set template = ..Setting("ADVENT_DESK_SUPPLIER_REPLY_URL", "supplierReplyUrl")
    if template [ "{token}" quit $replace(template, "{token}", token)
    set public = ##class(AdventDesk.Alerts.Channels).PublicUrl()
    quit $select(public [ "://": $piece(public, "/", 1, 3), 1: "")_##class(AdventDesk.Supplier.PublicApi).#URL_"/reply/"_token
}

/// "2026-12-14 12:05:00", the time of the server in UTC
ClassMethod Now() As %String [ CodeMode = expression ]
{
$zdatetime($ztimestamp, 3, 1)
}

/// 40 random hex digits
ClassMethod NewToken(bytes As %Integer = 20) As %String
{
    set random = $system.Encryption.GenCryptRand(bytes), token = ""
    for i = 1:1:bytes {
        set token = token_$translate($justify($zhex($ascii(random, i)), 2), " ", "0")
    }
    quit $zconvert(token, "L")
}

/// Asks the supplier of a truck on the road. request is the row; started is 0
/// when the truck has an open question already, which is returned. wait is in
/// seconds, "" for the setting. held: the caller holds the link and answers as
/// the supplier himself, so the simulator leaves the question alone.
ClassMethod Start(shipmentId As %String, by As %String = "", wait As %String = "", held As %Boolean = 0, Output request As AdventDesk.Data.Request, Output started As %Boolean) As %Status
{
    set sc = $$$OK, request = "", started = 0
    if ##class(AdventDesk.Config).Preview() quit $$$ERROR($$$GeneralError, "A look ahead asks nobody")
    if '##class(AdventDesk.Core.Promises).Shipment(shipmentId, .info) || 'info("onTheRoad") quit $$$ERROR($$$GeneralError, "Shipment "_shipmentId_" is not on the road")
    set shipmentId = info("id")
    lock +^AdventDesk.Supplier("start", shipmentId):5
    if '$test quit $$$ERROR($$$GeneralError, "Somebody else is asking about shipment "_shipmentId)
    try {
        set active = ##class(AdventDesk.Data.Request).ActiveFor(shipmentId)
        if active {
            set request = ##class(AdventDesk.Data.Request).%OpenId(active)
            quit
        }
        set todayH = ##class(AdventDesk.Config).TodayH(), now = ..Now()
        set request = ##class(AdventDesk.Data.Request).%New()
        set request.shipmentId = shipmentId, request.supplierId = info("supplier")
        set request.token = ..NewToken(), request.code = $zconvert(..NewToken(3), "U")
        set request.held = ''held, request.askedOn = ##class(AdventDesk.Core.Dates).ToISO(todayH), request.askedAt = now, request.askedBy = by
        set request.waitSeconds = $select(wait = "": ..WaitSeconds(), 1: +wait)
        set request.expiresAt = $system.SQL.DATEADD("hh", ..#TOKENHOURS, now)
        set request.card = ..Card(.info, todayH).%ToJSON()
        $$$ThrowOnError(request.%Save())
        set sc = ##class(AdventDesk.Supplier.DeskService).Start(request.%Id(), .session)
        if $$$ISERR(sc) {
            set request.status = "failed", request.active = 0, request.closedAt = ..Now()
            do request.%Save()
            quit
        }
        set put("sessionId") = $get(session)
        $$$ThrowOnError(..Put(request, .put))
        set started = 1
    } catch ex {
        set sc = ex.AsStatus()
    }
    lock -^AdventDesk.Supplier("start", shipmentId)
    quit sc
}

/// What the page of the answer shows about a truck: who is asked, about what, and
/// what can be answered. Nothing of the plan of the warehouse is in it.
ClassMethod Card(ByRef info, todayH As %Integer) As %DynamicObject
{
    set committedH = info("committedH"), pastDue = (committedH '= "") && (committedH < todayH)
    set card = {"supplierId": (info("supplier")), "supplierName": (##class(AdventDesk.Core.Promises).SupplierName(info("supplier"))), "shipmentId": (info("id"))}
    do ##class(AdventDesk.API.Shipments).SetOrNull(card, "committedDeliveryDate", ##class(AdventDesk.Core.Dates).ToISO(committedH))
    do card.%Set("pastDue", pastDue, "boolean")
    do card.%Set("daysOverdue", $select(pastDue: todayH - committedH, 1: 0), "number")
    set card.truck = ##class(AdventDesk.Scenario.Desk).TruckLabel(committedH)
    set card.cargo = []
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .products)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, quantityShipped FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ? ORDER BY lineNumber", info("id"))
    while (rs.%SQLCODE = 0) && rs.%Next() {
        set line = {"item": (rs.%Get("productId")), "itemName": ($get(products($zconvert(rs.%Get("productId"), "U")), rs.%Get("productId")))}
        do line.%Set("quantity", +rs.%Get("quantityShipped"), "number")
        do card.cargo.%Push(line)
    }
    set card.warehouse = {"name": "the warehouse", "city": ""}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name, city FROM SC_Data.Location WHERE uid = ?", ##class(AdventDesk.Config).WarehouseId())
    if (rs.%SQLCODE = 0) && rs.%Next() set card.warehouse.name = rs.%Get("name"), card.warehouse.city = rs.%Get("city")
    set card.question = $select(pastDue: "Your "_$extract(card.truck, 5, *)_" is not here yet. When does it arrive?", committedH = "": "When does your truck arrive?", 1: "Is your "_$extract(card.truck, 5, *)_" on time?")
    // A truck past its date cannot be on time any more
    set card.answers = []
    for i = 1:1:$length(..#ANSWERS, ",") {
        set answer = $piece(..#ANSWERS, ",", i)
        if (answer = "on-time") && (pastDue || (committedH = "")) continue
        do card.answers.%Push(answer)
    }
    set card.earliestDate = ##class(AdventDesk.Core.Dates).ToISO(todayH)
    set card.latestDate = ##class(AdventDesk.Core.Dates).ToISO(todayH + ##class(AdventDesk.Core.Promises).#MAXDAYSAHEAD)
    quit card
}

/// The message a supplier gets: the subject and the text
ClassMethod Text(request As AdventDesk.Data.Request, Output subject As %String, Output text As %String)
{
    set card = {}.%FromJSON(request.card)
    set cargo = "", iterator = card.cargo.%GetIterator()
    while iterator.%GetNext(.index, .line) {
        set cargo = cargo_$listbuild(line.itemName_" x "_line.quantity)
    }
    set where = card.warehouse.name_$select(card.warehouse.city = "": "", 1: " in "_card.warehouse.city)
    set subject = card.warehouse.name_": "_card.question
    set nl = $char(10)
    set text = "Hello "_card.supplierName_","_nl_nl
    set text = text_"this is the receiving desk of "_where_". Your shipment "_card.shipmentId_$select(cargo = "": "", 1: " ("_$listtostring(cargo, ", ")_")")
    set text = text_$select(card.pastDue: " was due on "_..Day(card.committedDeliveryDate)_" and is not here yet.", card.committedDeliveryDate = "": " is on the road.", 1: " is due on "_..Day(card.committedDeliveryDate)_".")_nl_nl
    set text = text_"Please tell us when it arrives. One click is enough:"_nl_..ReplyUrl(request.token)_nl_nl
    set text = text_"Or answer in the chat of the warehouse with the code "_request.code_":"_nl
    set iterator = card.answers.%GetIterator()
    while iterator.%GetNext(.index, .answer) {
        set text = text_"  "_request.code_" "_$case(answer, "on-time": "on time", "new-date": card.earliestDate_"   (the day it arrives)", "not-coming": "not coming", : "don't know")_nl
    }
    set until = $system.SQL.DATEADD("s", request.waitSeconds, request.askedAt)
    set text = text_nl_"We wait for your answer until "_$extract(until, 12, 16)_" UTC on "_..Day($extract(until, 1, 10))_". After that our warehouse manager will call you."_nl
}

/// "Dec 15" for 2026-12-15
ClassMethod Day(date As %String) As %String [ CodeMode = expression ]
{
##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(date))
}

/// Sends the question of a row over every channel that is on. sent is 0 when it
/// left by no way at all: then nobody can answer it. The operation of the
/// production calls this.
ClassMethod Send(requestId As %Integer, Output sent As %Boolean) As %Status
{
    set sent = 0
    set request = ##class(AdventDesk.Data.Request).%OpenId(requestId)
    if '$isobject(request) quit $$$ERROR($$$GeneralError, "No question "_requestId)
    do ..Text(request, .subject, .text)
    set channels = {}
    for channel = "email", "telegram" {
        if '..Over(channel) {
            // Off, or on and kept for the alerts: said, not passed over in silence
            do channels.%Set(channel, $select(##class(AdventDesk.Alerts.Channels).Enabled(channel): ..#ALERTSONLY, 1: "off"))
            continue
        }
        set ok = ##class(AdventDesk.Alerts.Channels).Send(channel, subject, text, .error)
        do channels.%Set(channel, $select(ok: "sent", 1: "failed"))
        if ok set sent = 1
    }
    // The link went out with a message, is held by whoever asked, or went nowhere
    do channels.%Set("link", $select(request.held: "held", sent: "sent", 1: "none"))
    do channels.%Set("simulator", $select(..Simulated() && 'request.held: "on", 1: "off"))
    if ..Simulated() && 'request.held set sent = 1
    // Somebody holds the link: he is the way
    if request.held set sent = 1
    set put("channels") = channels.%ToJSON()
    set sc = ..Put(request, .put)
    set card = {}.%FromJSON(request.card)
    do ##class(AdventDesk.Events.Log).Publish("request.sent", "Asked "_card.supplierName_" about "_card.truck, "suppliers", ..Params(request), "request|"_requestId)
    quit sc
}

/// Writes properties of a question down without losing what another writer wrote.
/// In the first moments of a question three processes write to its row: the API
/// that asked (the session of the production), the operation that sent it (how it
/// left) and the process that waits (the token of its deferred response). Each
/// holds the row as it read it; saved as it is, that copy would put back what the
/// others have changed since. So under the lock of the row the row is read again,
/// and only then changed.
ClassMethod Put(request As AdventDesk.Data.Request, ByRef values) As %Status
{
    set id = request.%Id()
    lock +^AdventDesk.Supplier("row", id):30
    if '$test quit $$$ERROR($$$GeneralError, "Question "_id_" is busy")
    set sc = request.%Reload()
    if $$$ISOK(sc) {
        set name = ""
        for {
            set name = $order(values(name), 1, value)
            quit:name=""
            set $property(request, name) = value
        }
        set sc = request.%Save()
    }
    lock -^AdventDesk.Supplier("row", id)
    quit sc
}

/// The process waits now: the token of its deferred response is kept with the row
ClassMethod Deferred(requestId As %Integer, deferToken As %String) As %Status
{
    set request = ##class(AdventDesk.Data.Request).%OpenId(requestId)
    if '$isobject(request) quit $$$ERROR($$$GeneralError, "No question "_requestId)
    set put("deferToken") = deferToken
    quit ..Put(request, .put)
}

ClassMethod Params(request As AdventDesk.Data.Request) As %DynamicObject
{
    set params = {"supplier": (request.supplierId), "shipment": (request.shipmentId)}
    do params.%Set("request", +request.%Id(), "number")
    quit params
}

/// Is an answer one a truck can be given? "" when it is, the reason otherwise.
/// date comes back as the day the truck is promised for, YYYY-MM-DD or "".
ClassMethod Check(request As AdventDesk.Data.Request, answer As %String, ByRef date As %String, note As %String) As %String
{
    set card = {}.%FromJSON(request.card)
    set allowed = "", iterator = card.answers.%GetIterator()
    while iterator.%GetNext(.index, .each) {
        set allowed = allowed_$listbuild(each)
    }
    if '$listfind(allowed, answer) quit "'answer' is one of: "_$listtostring(allowed, ", ")_"."
    if $length(note) > 500 quit "'note' is longer than 500 characters."
    if answer '= "new-date" {
        if date '= "" quit "'date' goes with the answer new-date only."
        quit ""
    }
    set promisedH = $select(date ? 4N1"-"2N1"-"2N: ##class(AdventDesk.Core.Dates).ToH(date), 1: "")
    if promisedH = "" quit "With new-date, 'date' is the day the truck arrives, as YYYY-MM-DD."
    set todayH = ##class(AdventDesk.Config).ActualTodayH()
    if promisedH < todayH quit "'date' is "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH)_", before today ("_##class(AdventDesk.Core.Dates).ShortLabel(todayH)_")."
    if promisedH > (todayH + ##class(AdventDesk.Core.Promises).#MAXDAYSAHEAD) quit "'date' is more than "_##class(AdventDesk.Core.Promises).#MAXDAYSAHEAD_" days ahead."
    quit ""
}

/// Takes an answer in. reply names the question by its token or its code. What
/// has to happen in the production comes back for the service to do:
///   deferToken, answer   hand the answer to the process that waits
///   task                 complete the task of a question the desk had given up on
/// result says how it went: ok, unknown (no such question, or its link has
/// expired), invalid, or conflict (answered already).
ClassMethod Take(reply As AdventDesk.Supplier.ReplyRequest, Output deferToken As %String, Output answer As AdventDesk.Supplier.Answer, Output task As AdventDesk.Scenario.TaskRequest, Output result As AdventDesk.Supplier.ReplyResult)
{
    set deferToken = "", answer = "", task = ""
    set result = ##class(AdventDesk.Supplier.ReplyResult).%New()
    set result.Code = "unknown", result.Message = "This link is not valid, or it has expired."
    set id = $select(reply.Token '= "": ##class(AdventDesk.Data.Request).ByToken(reply.Token), 1: ##class(AdventDesk.Data.Request).ByCode(reply.Code))
    if 'id quit
    lock +^AdventDesk.Supplier("row", id):5
    if '$test {
        set result.Code = "conflict", result.Message = "Another answer is being taken in. Try again in a moment."
        quit
    }
    try {
        set request = ##class(AdventDesk.Data.Request).%OpenId(id)
        if '$isobject(request) quit
        // The answer of the warehouse manager himself needs no link that still works
        if (reply.Via '= "desk") && (request.expiresAt '= "") && (..Now() ] request.expiresAt) quit
        set result.RequestId = id
        if (request.answer '= "") || (request.status = "answered") || (request.status = "closed") || (request.status = "failed") {
            set result.Code = "conflict", result.Message = "This question is answered already."
            quit
        }
        set date = reply.Date, note = $zstrip(reply.Note, "<>W")
        set why = ..Check(request, reply.Answer, .date, note)
        if why '= "" {
            set result.Code = "invalid", result.Message = why
            quit
        }
        if request.status = "waiting" {
            if request.deferToken = "" {
                set result.Code = "conflict", result.Message = "The question is still on its way out. Try again in a moment."
                quit
            }
            set request.answer = reply.Answer, request.promisedDate = date, request.note = note, request.via = reply.Via, request.answeredAt = ..Now()
            $$$ThrowOnError(request.%Save())
            set deferToken = request.deferToken
            set answer = ##class(AdventDesk.Supplier.Answer).%New()
            set answer.RequestId = id, answer.Answer = reply.Answer, answer.Date = date, answer.Note = note, answer.Via = reply.Via
        } else {
            // The desk has stopped waiting and the warehouse manager has a task to call:
            // an answer that says when the truck comes, or that it does not, is his call made
            set run = ##class(AdventDesk.Data.Scenario).%OpenId(request.taskRunId)
            set request.answer = reply.Answer, request.promisedDate = date, request.note = note, request.via = reply.Via, request.answeredAt = ..Now(), request.late = 1
            $$$ThrowOnError(request.%Save())
            if (reply.Answer '= "dont-know") && $isobject(run) && (run.taskId '= "") && (run.taskStatus = "open") && (run.analysisId = (..#COMMAND_id)) {
                set run.answeredBy = ..By(request)
                $$$ThrowOnError(run.%Save())
                set task = ##class(AdventDesk.Scenario.TaskRequest).%New()
                set task.TaskId = run.taskId, task.Action = ##class(AdventDesk.Scenario.Desk).Action(reply.Answer), task.NewDate = date
                set task.Note = $select(note = "": "Answered by the supplier after the desk had stopped waiting.", 1: note), task.By = run.answeredBy
            }
        }
        set result.Code = "ok", result.Message = ..Thanks(reply.Answer, date)
    } catch ex {
        set result.Code = "error", result.Message = "The answer could not be written down."
        do ##class(AdventDesk.Alerts.Channels).Log("[supplier] "_$system.Status.GetOneErrorText(ex.AsStatus()))
    }
    lock -^AdventDesk.Supplier("row", id)
}

/// What the supplier reads after his answer
ClassMethod Thanks(answer As %String, date As %String) As %String
{
    quit $case(answer,
        "on-time": "Thank you. We expect the truck on its day.",
        "new-date": "Thank you. We expect the truck on "_..Day(date)_".",
        "not-coming": "Thank you for telling us. Our warehouse manager will call you.",
        : "Thank you. Our warehouse manager will call you.")
}

/// Who wrote an answer down, for a promise or a task: "supplier (link)"
ClassMethod By(request As AdventDesk.Data.Request) As %String [ CodeMode = expression ]
{
"supplier ("_$select(request.via = "": "link", 1: request.via)_")"
}

/// The process has waited: the answer is weighed, or its absence. Returns
/// "settled" when nothing is left to do, and "escalate" when the warehouse
/// manager has to call: subject and message are those of his Workflow task then.
/// "" when the question was decided already.
/// He has to call only when the answer settles nothing and baskets are at stake
/// for the truck by the count of the desk (AdventDesk.Core.Impact, the truck not
/// here by the horizon). A truck no basket waits for is worth no call and no
/// alert: its question is closed with noCall, and the reason stays written down.
/// The question is read and decided under the lock of its row. "" as well when
/// another process holds that for timeout seconds: the question is then neither
/// read nor changed, and the console log says so.
ClassMethod Decide(requestId As %Integer, Output subject As %String, Output message As %String, timeout As %Integer = 30) As %String
{
    set verdict = "", subject = "", message = ""
    lock +^AdventDesk.Supplier("row", requestId):timeout
    if '$test {
        do ##class(AdventDesk.Alerts.Channels).Log("[supplier] question "_requestId_" was not decided: its row is held by another process")
        quit ""
    }
    try {
        set request = ##class(AdventDesk.Data.Request).%OpenId(requestId)
        if '$isobject(request) || (request.status '= "waiting") quit
        set card = {}.%FromJSON(request.card), name = card.supplierName
        // A truck that has arrived meanwhile needs no answer
        if '##class(AdventDesk.Core.Promises).Shipment(request.shipmentId, .info) || 'info("onTheRoad") {
            set request.status = "closed", request.active = 0, request.closedAt = ..Now(), request.price = "The truck arrived before the question was answered."
            $$$ThrowOnError(request.%Save())
            set verdict = "settled"
            quit
        }
        set todayH = ##class(AdventDesk.Config).ActualTodayH(), committedH = info("committedH")
        do ##class(AdventDesk.Core.Baskets).Board(.board)
        do ##class(AdventDesk.API.Impact).Context(.board, .context)
        set answer = request.answer, channels = $select(request.channels = "": {}, 1: {}.%FromJSON(request.channels))

        // The day the answer stands for, and what it costs by the count of the desk
        set promisedH = $case(answer, "on-time": committedH, "new-date": ##class(AdventDesk.Core.Dates).ToH(request.promisedDate), : "")
        set from = ##class(AdventDesk.Core.Impact).From(committedH, todayH)
        set days = $select(promisedH = "": "", from = "": "", promisedH > from: promisedH - from, 1: 0)
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .context, request.shipmentId, days)
        set request.delayDays = days
        set impact = $select($isobject(option): option.impact, 1: "")
        if $isobject(impact) {
            set request.baskets = +impact.baskets, request.revenue = +impact.revenue
            set request.price = $extract($select(impact.summary = "": impact.display, 1: impact.summary), 1, 500)
        }

        set reason = $case(answer, "": $select((channels.email '= "sent") && (channels.telegram '= "sent") && (channels.simulator '= "on") && 'request.held: "not-sent", 1: "silent"), "not-coming": "not-coming", "dont-know": "dont-know", : "")
        if (promisedH '= "") && (promisedH > board("horizon")) set reason = "past-horizon"

        // A day the supplier stands for is a promise, unless the truck has an open one
        if promisedH '= "" {
            set promise = ##class(AdventDesk.Data.Promise).OpenFor(request.shipmentId)
            if 'promise && (promisedH >= todayH) {
                set said = $select(answer = "on-time": "On time, said by the supplier himself.", 1: "Named by the supplier himself.")
                do ##class(AdventDesk.Core.Promises).Make(request.supplierId, request.shipmentId, promisedH, $select(request.note = "": said, 1: request.note), ..By(request), .promise)
                if promise do ##class(AdventDesk.Data.Promise).SetSource(promise, "supplier")
            }
            set request.promiseId = +promise
        }
        // "What if it is late" with the new day, asked of SCO: its figures, no task of its own
        if (answer = "new-date") && (days > 0) && (days <= ##class(AdventDesk.Scenario.Desk).#MAXDAYS) && ##class(AdventDesk.Scenario.Template).Installed() && (##class(AdventDesk.Scenario.Desk).Remaining() > ..#SCORESERVE) {
            set sc = ##class(AdventDesk.Scenario.Desk).Ask(request.shipmentId, days, ..By(request), .run, .asked, 1)
            if $$$ISOK(sc) && $isobject(run) set request.scenarioId = +run.%Id()
        }

        set truck = card.truck, stake = $select(request.baskets > 0: ##class(AdventDesk.Scenario.Desk).Stake(request.baskets, request.revenue)_" at stake", 1: "no basket waits for it")
        if reason = "" {
            set request.status = "answered", request.active = 0, request.closedAt = ..Now()
            $$$ThrowOnError(request.%Save())
            set title = name_" answered: "_truck_$select(answer = "on-time": " is on time", 1: " arrives on "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH))_". No call needed."
            do ##class(AdventDesk.Events.Log).Publish("request.answered", title, "suppliers", ..Params(request), "request|"_requestId_"|answered")
            set verdict = "settled"
            quit
        }

        set request.reason = reason
        set what = $case(reason,
            "silent": "no answer to the question of the desk about "_truck,
            "not-sent": "the question of the desk about "_truck_" could not be sent",
            "dont-know": "it does not know when "_truck_" arrives",
            "not-coming": "it says "_truck_" is not coming",
            : "it named "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH)_" for "_truck_", after "_##class(AdventDesk.Core.Dates).ShortLabel(board("horizon")))
        set title = name_": "_what_", "_stake
        // No basket waits for the truck: nobody is asked to call, and nobody is alerted.
        // A count that could not be made is no such answer: then the call is asked for.
        if $isobject(impact) && (impact.kind = "revenue") && (request.baskets <= 0) {
            set request.status = "closed", request.noCall = 1, request.active = 0, request.closedAt = ..Now()
            $$$ThrowOnError(request.%Save())
            do ##class(AdventDesk.Events.Log).Publish("request.noCall", title_". No call needed.", "suppliers", ..Params(request), "request|"_requestId_"|noCall")
            set verdict = "settled"
            quit
        }
        set request.status = "escalated"
        // The warehouse manager is asked to call once about a truck: a task that is open stands
        set open = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).OpenTaskFor(request.shipmentId))
        if $isobject(open) {
            set request.taskRunId = +open.%Id(), request.active = 0, request.closedAt = ..Now()
            set verdict = "settled"
        } else {
            set subject = $extract("Call "_name_": "_what_", "_stake, 1, 255)
            set waited = $select(request.waitSeconds < 120: request.waitSeconds_" seconds", 1: (request.waitSeconds \ 60)_" minutes")
            // The truck by its day and what it carries, and no clock time in the words:
            // when the desk asked is `askedAt` of the task, which the screen formats
            set message = "The desk asked "_name_" about "_##class(AdventDesk.Scenario.Desk).TruckWords(request.shipmentId, committedH)
            set message = message_$case(reason, "silent": " and waited "_waited_": no answer.", "not-sent": ", but the question left by no channel.", "dont-know": ". The answer: don't know.", "not-coming": ". The answer: the truck is not coming.", : ". The answer: it arrives on "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH)_", after the horizon of the plan.")
            set message = message_$select(request.note = "": "", 1: " The supplier added: "_request.note)_$select(request.price = "": "", 1: " "_request.price)
            set message = $extract(message_" Ask "_name_" when the truck arrives and answer here: On time, New date (with the day they name, YYYY-MM-DD), Not coming or No answer.", 1, 2000)
            set run = ##class(AdventDesk.Data.Scenario).%New()
            set run.kind = "supplier-request", run.shipmentId = request.shipmentId, run.supplierId = request.supplierId
            set run.analysisId = ..#COMMAND_requestId, run.status = "complete", run.askedOn = ##class(AdventDesk.Core.Dates).ToISO(todayH)
            set run.horizon = ##class(AdventDesk.Core.Dates).ToISO(board("horizon")), run.askedAt = ..Now(), run.completedAt = run.askedAt, run.askedBy = "supplier desk"
            set run.baskets = request.baskets, run.revenue = request.revenue, run.followUp = "task", run.taskStatus = "open"
            set run.taskSubject = subject, run.taskMessage = message
            if request.promiseId, ##class(AdventDesk.Data.Promise).Row(request.promiseId, .row) set run.issueId = $list(row, 12)
            $$$ThrowOnError(run.%Save())
            set request.taskRunId = +run.%Id()
            set verdict = "escalate"
        }
        $$$ThrowOnError(request.%Save())
        do ##class(AdventDesk.Events.Log).Publish("request.escalated", title, "suppliers", ..Params(request), "request|"_requestId_"|escalated")
        // Sam hears of it wherever he is: an alert, over the channels that are on
        set carries = ##class(AdventDesk.Scenario.Desk).Carries(request.shipmentId)
        set body = "The desk asked "_name_" itself; "_what_"."_$select(carries = "": "", 1: " The truck carries "_carries_".")_$select(request.price = "": "", 1: " "_request.price)_" A task to call is with the warehouse manager."
        set severity = $select(request.baskets > 0: "high", 1: "low")
        set request.alertId = ##class(AdventDesk.Alerts.Rules).Raise("request.unanswered", severity, title, body, "suppliers", ..Params(request), impact, "request|"_requestId)
        do request.%Save()
        do ##class(AdventDesk.Alerts.Channels).Deliver(.delivery, $listbuild(request.alertId))
    } catch ex {
        do ##class(AdventDesk.Alerts.Channels).Log("[supplier] question "_requestId_": "_$system.Status.GetOneErrorText(ex.AsStatus()))
    }
    lock -^AdventDesk.Supplier("row", requestId)
    quit verdict
}

/// The call is made: the answer of the task is written down, as a promise when a
/// day was named and the truck has no open promise. The process calls this.
ClassMethod TaskDone(requestId As %Integer, action As %String, date As %String, note As %String, user As %String)
{
    set request = ##class(AdventDesk.Data.Request).%OpenId(requestId)
    if '$isobject(request) quit
    do ##class(AdventDesk.Scenario.Desk).Answered(..#COMMAND_requestId, action, date, note, user)
    set run = ##class(AdventDesk.Data.Scenario).%OpenId(request.taskRunId)
    if $isobject(run) {
        do run.%Reload()
        if run.promisedDate '= "" {
            set promisedH = ##class(AdventDesk.Core.Dates).ToH(run.promisedDate)
            set promise = ##class(AdventDesk.Data.Promise).OpenFor(run.shipmentId)
            set onTheRoad = ##class(AdventDesk.Core.Promises).Shipment(run.shipmentId, .info) && info("onTheRoad")
            if 'promise && onTheRoad && (promisedH >= ##class(AdventDesk.Config).ActualTodayH()) {
                do ##class(AdventDesk.Core.Promises).Make(run.supplierId, run.shipmentId, promisedH, $select(run.note = "": "From the call the desk asked for.", 1: run.note), run.answeredBy, .promise)
                if promise && ($extract(run.answeredBy, 1, 8) = "supplier") do ##class(AdventDesk.Data.Promise).SetSource(promise, "supplier")
            }
            set run.promiseId = +$get(promise)
            if 'request.promiseId set request.promiseId = run.promiseId
        }
        set run.active = 0
        do run.%Save()
        do ##class(AdventDesk.Events.Log).Publish("task.done", "Task done: "_##class(AdventDesk.Scenario.Desk).Said(run), "suppliers", {"supplier": (run.supplierId), "task": (run.taskId)}, "task|"_run.taskId_"|done")
    }
    set request.status = "closed", request.active = 0, request.closedAt = ..Now()
    do request.%Save()
}

/// The warehouse manager wrote a promise about a truck down himself: a question
/// about it that still waits is answered with that. Called by POST
/// /suppliers/{id}/promises.
ClassMethod PromisedByDesk(shipmentId As %String, date As %String, note As %String = "")
{
    set request = ##class(AdventDesk.Data.Request).%OpenId(##class(AdventDesk.Data.Request).ActiveFor(shipmentId))
    if '$isobject(request) || (request.status '= "waiting") || (request.answer '= "") quit
    do ##class(AdventDesk.Supplier.DeskService).Reply(request.token, "", "new-date", date, note, "desk", .result)
}

/// Is a truck at risk: past its committed date, or likely late by the model?
ClassMethod AtRisk(shipmentId As %String, committedH As %String, todayH As %Integer) As %Boolean
{
    if (committedH '= "") && (committedH < todayH) quit 1
    set chance = ##class(AdventDesk.ML.LateDelivery).ChancePct(shipmentId)
    quit (chance '= "") && (chance >= ##class(AdventDesk.ML.LateDelivery).LikelyLatePct())
}

/// How many questions can still be asked today
ClassMethod Remaining() As %Integer
{
    set limit = ##class(AdventDesk.Config).Get("supplierDailyLimit")
    set left = $select(limit ? 1.6N: +limit, 1: ..#DAILYLIMIT) - ##class(AdventDesk.Data.Request).AskedSince($zdate(+$ztimestamp, 3)_" 00:00:00")
    quit $select(left > 0: left, 1: 0)
}

/// The round of the production: asks about the trucks at risk that nobody was
/// asked about today. A truck with an open promise, an open question or an open
/// task to call is left alone. report is {"asked", "atRisk"}.
ClassMethod AskAll(Output report As %DynamicObject) As %Status
{
    set sc = $$$OK, report = {}
    do report.%Set("asked", 0, "number")
    do report.%Set("atRisk", 0, "number")
    if '..AutoAsk() || ##class(AdventDesk.Config).Preview() || '##class(AdventDesk.Setup.Dataset).IsLoaded() quit sc
    if ..Ways() = "" quit sc
    set todayH = ##class(AdventDesk.Config).ActualTodayH(), today = ##class(AdventDesk.Core.Dates).ToISO(todayH)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY committedTimeOfArrival, uid")
    if rs.%SQLCODE < 0 quit $$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = rs.%Get("uid")
        continue:'..AtRisk(id, ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival")), todayH)
        do report.%Set("atRisk", report.atRisk + 1, "number")
        continue:##class(AdventDesk.Data.Promise).OpenFor(id)
        continue:##class(AdventDesk.Data.Request).ActiveFor(id)
        continue:##class(AdventDesk.Data.Request).AskedOn(id, today)
        continue:##class(AdventDesk.Scenario.Desk).OpenTask(id)'=""
        quit:(report.asked>=..#PERROUND)||(..Remaining()=0)
        set one = ..Start(id, "desk", "", 0, .request, .started)
        if $$$ISERR(one) set sc = $system.Status.AppendStatus(sc, one)
        if started {
            do report.%Set("asked", report.asked + 1, "number")
            // The desk did it by itself: it goes into the journal of the night shift
            do ##class(AdventDesk.Night.Shift).Asked(request)
        }
    }
    quit sc
}

}
