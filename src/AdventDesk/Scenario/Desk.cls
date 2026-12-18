/// "What if it is late?", asked of SCO. For a truck on the road the desk opens an
/// issue of SCO Issue Management and has SCO analyse it with the template
/// "ShipmentDelay" of its scenario analysis module (AdventDesk.Scenario.Template):
///
///   1. Ask()       POST /shipments/{id}/scenario. The issue, and a run of the
///                  issue analysis with the template: SCO first has the analysis
///                  process of the desk write its recommendation, then builds one
///                  snapshot per delay, counts what each costs and recommends one.
///                  SCO does this in its production, within a minute or so.
///   2. Follow()    the production looks every few seconds whether SCO is done
///                  (AdventDesk.Scenario.WatchService). The figures are kept in
///                  AdventDesk.Data.Scenario. No basket at stake: the issue is
///                  closed. Baskets at stake: the desk chooses the possibility SCO
///                  recommends, and SCO starts the call action of the template,
///                  AdventDesk.Scenario.TruckCall, which hands the warehouse
///                  manager a Workflow task: call the supplier.
///   3. Complete()  POST /tasks/{id}/complete. What the supplier said goes back
///                  into the waiting process, which writes it down (a promise,
///                  when a day was named) and tells SCO: SCO closes the issue.
///
/// A truck has one such issue and one task at a time: asking again while one is
/// open gives the open one.
Class AdventDesk.Scenario.Desk
{

/// The issue analysis process that runs before the scenarios
Parameter PROCESS = "Advent Desk issue analysis";

/// The role of the Workflow task, and the item of the production that hands it out
Parameter ROLE = "Warehouse manager";

/// The answers of the Workflow task, as its buttons
Parameter ACTIONS = "On time,New date,Not coming,No answer";

/// The fields of the Workflow task
Parameter FORMFIELDS = "NewDate,Note";

/// The same answers in the API
Parameter OUTCOMES = "on-time,new-date,not-coming,no-answer";

/// How many analyses the desk asks SCO for in a day (UTC), unless the setting
/// scenarioDailyLimit says otherwise. Each one is an issue of SCO and a few
/// seconds of its production, and the account of the online demo is public.
Parameter DAILYLIMIT = 60;

/// The longest delay a run tries, in days: that of GET /shipments/{id}/delay
Parameter MAXDAYS = 60;

/// Seconds SCO gets to answer. Its production analyses one issue every half
/// minute, so a run waits behind the issues that came before it.
Parameter TIMEOUT = 1800;

/// Asks SCO about a truck on the road. run is the row of AdventDesk.Data.Scenario;
/// started is 0 when the truck has an active run already, which is returned.
/// extra is one more delay to try, in days, next to those of the template and
/// the first delay that carries the truck past the horizon.
/// quiet asks for the figures only: such a run never leads to a task, does not
/// hold the truck, and is started whatever else is open about it.
ClassMethod Ask(shipmentId As %String, extra As %String = "", by As %String = "", Output run As AdventDesk.Data.Scenario, Output started As %Boolean, quiet As %Boolean = 0) As %Status
{
    set sc = $$$OK, run = "", started = 0
    try {
        if '##class(AdventDesk.Core.Promises).Shipment(shipmentId, .info) || 'info("onTheRoad") {
            set sc = $$$ERROR($$$GeneralError, "Shipment "_shipmentId_" is not on the road")
            quit
        }
        set shipmentId = info("id")
        set active = $select(quiet: 0, 1: ##class(AdventDesk.Data.Scenario).ActiveFor(shipmentId))
        if active {
            set run = ##class(AdventDesk.Data.Scenario).%OpenId(active)
            // A task that waits for its call stands as long as it takes
            if $isobject(run) && ((run.status '= "queued") || '..TimedOut(run)) quit
            if $isobject(run) do ..Fail(run, "SCO did not answer within "_(..#TIMEOUT \ 60)_" minutes.")
            set run = ""
        }

        set todayH = ##class(AdventDesk.Config).TodayH(), horizonH = ##class(AdventDesk.Core.Baskets).Horizon(todayH)
        set days = ##class(AdventDesk.Scenario.Template).#DAYS
        // The first delay that carries the truck past the horizon is always tried
        set fromH = ##class(AdventDesk.Core.Impact).From(info("committedH"), todayH)
        for delay = $select((fromH '= "") && (horizonH >= fromH): horizonH - fromH + 1, 1: ""), extra {
            if (delay '= "") && (delay <= ..#MAXDAYS) && '$listfind($listfromstring(days), +delay) set days = days_","_(+delay)
        }
        set name = ##class(AdventDesk.Core.Promises).SupplierName(info("supplier"))

        // Always an issue of its own: SCO closes the issue of a scenario analysis
        // when the analysis is resolved, and no other issue should end that way
        $$$ThrowOnError(##class(AdventDesk.Issues.Sco).Create(..IssueTitle(name, info("committedH"), todayH), "supplier", 3, "SupplyShipment", shipmentId, .issueId))
        set opened = 1
        set body = {"processName": (..#PROCESS), "templateName": (##class(AdventDesk.Scenario.Template).#NAME), "contexts": [{"parameterName": "shipmentId", "value": (shipmentId)}, {"parameterName": "days", "value": (days)}]}
        set answer = ..Sco("RunIssueAnalysis", issueId, body)
        if '$isobject(answer) || (answer.scenarioAnalysisId = "") {
            // An issue opened for a run that SCO did not take is of no use to anybody
            if opened do ##class(AdventDesk.Issues.Sco).Close(issueId, "SCO did not take the scenario analysis.", 1)
            set sc = $$$ERROR($$$GeneralError, "SCO did not queue the scenario analysis"_$select($isobject(answer) && (answer.Message '= ""): ": "_answer.Message, 1: ""))
            quit
        }

        set run = ##class(AdventDesk.Data.Scenario).%New()
        set run.shipmentId = shipmentId, run.supplierId = info("supplier"), run.issueId = issueId, run.issueOpened = opened
        set run.analysisId = answer.scenarioAnalysisId, run.days = days
        set run.askedOn = ##class(AdventDesk.Core.Dates).ToISO(todayH), run.horizon = ##class(AdventDesk.Core.Dates).ToISO(horizonH)
        set run.askedAt = $zdatetime($ztimestamp, 3, 1), run.askedBy = by
        if quiet set run.quiet = 1, run.active = 0
        $$$ThrowOnError(run.%Save())
        set started = 1
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

ClassMethod DailyLimit() As %Integer
{
    set limit = ##class(AdventDesk.Config).Get("scenarioDailyLimit")
    quit $select(limit ? 1.6N: +limit, 1: ..#DAILYLIMIT)
}

/// How many analyses can still be asked for today
ClassMethod Remaining() As %Integer
{
    set left = ..DailyLimit() - ##class(AdventDesk.Data.Scenario).AskedSince($zdate(+$ztimestamp, 3)_" 00:00:00")
    quit $select(left > 0: left, 1: 0)
}

/// The title of the issue a run opens
ClassMethod IssueTitle(name As %String, committedH As %String, todayH As %String = "") As %String
{
    if todayH = "" set todayH = ##class(AdventDesk.Config).TodayH()
    quit "What if "_..TruckLabel(committedH)_" from "_name_" is "_$select((committedH '= "") && (committedH < todayH): "later still", 1: "late")_"?"
}

/// "the truck due Dec 15"
ClassMethod TruckLabel(committedH As %String) As %String
{
    quit "the truck "_$select(committedH = "": "without a committed date", 1: "due "_##class(AdventDesk.Core.Dates).ShortLabel(committedH))
}

/// A truck as a sentence for the warehouse manager names it: by its committed day
/// and what it carries, next to the name of its supplier, and never by its id:
/// "the truck due Dec 12 with 290 Dark Chocolate Santas"
ClassMethod TruckWords(shipmentId As %String, committedH As %String) As %String
{
    set cargo = ..Carries(shipmentId)
    quit ..TruckLabel(committedH)_$select(cargo = "": "", 1: " with "_cargo)
}

/// What a truck carries, in words: "290 Dark Chocolate Santas", "300 Gingerbread
/// House Kit and 120 Peppermint Bark"; of more than two parts the two with the
/// most units "and N more parts". "" when SCO has no line of it.
ClassMethod Carries(shipmentId As %String) As %String
{
    set count = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT l.productId, l.quantityShipped, p.name FROM SC_Data.SupplyShipmentLine l LEFT JOIN SC_Data.Product p ON p.uid = l.productId WHERE l.supplyShipmentId = ? ORDER BY l.quantityShipped DESC, l.lineNumber", shipmentId)
    while (rs.%SQLCODE = 0) && rs.%Next() {
        set count = count + 1
        if count <= 2 set part(count) = $fnumber(+rs.%Get("quantityShipped"), ",")_" "_##class(AdventDesk.API.Today).PlainName($select(rs.%Get("name") = "": rs.%Get("productId"), 1: rs.%Get("name")))
    }
    if count = 0 quit ""
    if count = 1 quit part(1)
    if count = 2 quit part(1)_" and "_part(2)
    quit part(1)_", "_part(2)_" and "_(count - 2)_" more part"_$select(count = 3: "", 1: "s")
}

/// The look of the production at the runs that wait: has SCO answered, and is
/// the Workflow task of a run there? AdventDesk.Scenario.WatchService calls it
/// every few seconds. report is {"looked", "completed", "failed", "tasks", "closed"}.
ClassMethod Follow(Output report As %DynamicObject) As %Status
{
    set sc = $$$OK, report = {}
    for key = "looked", "completed", "failed", "tasks", "closed" {
        do report.%Set(key, 0, "number")
    }
    do ##class(AdventDesk.Data.Scenario).Pending(.ids)
    for n = 1:1:+$get(ids) {
        try {
            set run = ##class(AdventDesk.Data.Scenario).%OpenId(ids(n))
            continue:'$isobject(run)
            do report.%Set("looked", report.looked + 1, "number")
            if run.status = "queued" {
                do ..Look(run, report)
            } else {
                do ..FindTask(run, report)
            }
        } catch ex {
            set sc = $system.Status.AppendStatus(sc, ex.AsStatus())
        }
    }
    quit sc
}

/// Has SCO answered a run? When it has, the figures are kept and the run goes on:
/// to its task, or to its end.
ClassMethod Look(run As AdventDesk.Data.Scenario, report As %DynamicObject) [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status, message FROM SC_Core_Analytics_SAM_Data.ScenarioAnalysis WHERE uid = ?", run.analysisId)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    set status = $select(rs.%Next(): $zconvert(rs.%Get("status"), "L"), 1: "gone"), message = $select(status = "gone": "", 1: rs.%Get("message"))

    if status = "complete" {
        // SCO completes the scenarios a moment before it hands them to the issue
        if ..IssueStatus(run.issueId) '= "workflow" {
            if ..TimedOut(run) do ..Fail(run, "SCO completed the scenario analysis but did not hand it to the issue."), report.%Set("failed", report.failed + 1, "number")
            quit
        }
        do ..Keep(run)
        do report.%Set("completed", report.completed + 1, "number")
        // A run asked for its figures leads to no task, and neither does one whose
        // truck has an open task to call already: the manager is asked once
        set other = ##class(AdventDesk.Data.Scenario).OpenTaskFor(run.shipmentId)
        set asked = other && (other '= run.%Id())
        if (run.baskets > 0) && (run.recommended '= "") && 'run.quiet && 'asked {
            // The possibility SCO recommends is chosen: SCO starts the call action of the template
            set answer = ..Sco("CompleteWorkflow", run.issueId, {"comment": (..ChoiceComment(run)), "selectedOption": (run.recommended)})
            if $isobject(answer) && (answer.Status = "Success") {
                set run.followUp = "task", run.taskStatus = "open"
                $$$ThrowOnError(run.%Save())
            } else {
                do ..Fail(run, "SCO did not start the call action"_$select($isobject(answer) && (answer.Message '= ""): ": "_answer.Message, 1: "."), 0)
                do report.%Set("failed", report.failed + 1, "number")
            }
        } else {
            set run.followUp = "none", run.active = 0
            $$$ThrowOnError(run.%Save())
            do ##class(AdventDesk.Issues.Sco).Close(run.issueId, $select(run.baskets > 0: ..FiguresComment(run, asked), 1: ..NoRiskComment(run)), 1)
            do ..CleanUp(run.analysisId)
            do report.%Set("closed", report.closed + 1, "number")
        }
    } elseif (status = "error") || (status = "gone") || (status = "abandon") {
        do ..Fail(run, $select(status = "gone": "SCO no longer has the scenario analysis.", status = "abandon": "The scenario analysis was abandoned: its issue was closed.", message '= "": "SCO: "_message, 1: "The scenario analysis failed in SCO."))
        do report.%Set("failed", report.failed + 1, "number")
    } elseif ..TimedOut(run) {
        do ..Fail(run, "SCO did not answer within "_(..#TIMEOUT \ 60)_" minutes.")
        do report.%Set("failed", report.failed + 1, "number")
    }
}

/// Keeps what SCO answered: one option per possibility, the recommended one and
/// what it costs
ClassMethod Keep(run As AdventDesk.Data.Scenario) [ Private ]
{
    set analysis = ##class(SC.Core.Analytics.SAM.API.ScenarioAnalysisApiImpl).GetScenarioAnalysisById(run.analysisId, .code)
    if '$isobject(analysis) && ($extract(analysis) = "{") set analysis = {}.%FromJSON(analysis)
    if '$isobject(analysis) || '$isobject(analysis.report) throw ##class(%Exception.General).%New("Scenario", 5001, , "SCO gave no report for the scenario analysis "_run.analysisId)

    set options = [], recommended = "", (baskets, revenue) = 0
    set iterator = analysis.report.%GetIterator()
    while iterator.%GetNext(.index, .item) {
        set option = {"option": (item.optionNumber), "snapshotId": (item.snapshotId), "rule": ($zstrip($piece(item.transformationRuleName, "(", 1), "<>W"))}
        set (days, lost, worth) = ""
        set results = item.impactResultItems.%GetIterator()
        while results.%GetNext(.at, .result) {
            if result.impactName = "DaysLate" set days = result.impactResult
            if result.impactName = "BasketsLost" set lost = result.impactResult
            if result.impactName = "RevenueLost" set worth = result.impactResult
        }
        do option.%Set("days", days, $select(days = "": "null", 1: "number"))
        do option.%Set("baskets", +lost, "number")
        do option.%Set("revenue", +worth, "number")
        do options.%Push(option)
        if (item.snapshotId = analysis.recommendation) && (+lost > 0) set recommended = item.optionNumber, baskets = +lost, revenue = +worth
    }
    set run.status = "complete", run.completedAt = $zdatetime($ztimestamp, 3, 1)
    set run.options = options.%ToJSON(), run.recommended = recommended, run.baskets = baskets, run.revenue = revenue
    $$$ThrowOnError(run.%Save())
}

/// The Workflow task the call action of a run made, once it is there
ClassMethod FindTask(run As AdventDesk.Data.Scenario, report As %DynamicObject) [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT r.ID AS id, r.%Subject AS subject, r.%Message AS message FROM EnsLib_Workflow.TaskResponse r JOIN EnsLib_Workflow.TaskRequest q ON q.ID = r.TaskStatus_Request WHERE q.%Command = ? ORDER BY r.ID DESC", run.analysisId)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    if 'rs.%Next() {
        if ..TimedOut(run) do ..Fail(run, "The production did not make the Workflow task.", 0), report.%Set("failed", report.failed + 1, "number")
        quit
    }
    set run.taskId = rs.%Get("id"), run.taskSubject = rs.%Get("subject"), run.taskMessage = rs.%Get("message")
    set run.taskCreatedAt = $zdatetime($ztimestamp, 3, 1)
    $$$ThrowOnError(run.%Save())
    do report.%Set("tasks", report.tasks + 1, "number")
    do ##class(AdventDesk.Events.Log).Publish("task.opened", "New task: "_run.taskSubject, "suppliers", {"supplier": (run.supplierId), "task": (run.taskId)}, "task|"_run.taskId)
}

/// What the Workflow task of a run says: the call to make and the figures of SCO
/// behind it. The call action process asks for it.
ClassMethod TaskText(analysisId As %String, Output subject As %String, Output message As %String)
{
    set subject = "Call the supplier about a truck on the road", message = ""
    set run = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).ByAnalysis(analysisId))
    if '$isobject(run) quit
    set name = ##class(AdventDesk.Core.Promises).SupplierName(run.supplierId)
    do ##class(AdventDesk.Core.Promises).Shipment(run.shipmentId, .info)
    set committedH = $get(info("committedH")), by = ##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(run.horizon))
    set subject = $extract("Call "_name_" about "_..TruckLabel(committedH)_": "_..Stake(run.baskets, run.revenue)_" at stake", 1, 255)

    set pastDue = (committedH '= "") && (committedH < ##class(AdventDesk.Core.Dates).ToH(run.askedOn))
    set lines = ""
    set options = [].%FromJSON(run.options), iterator = options.%GetIterator()
    while iterator.%GetNext(.index, .option) {
        set label = $select(option.days = "": "Not here by "_by, pastDue: option.days_" more day"_$select(option.days = 1: "", 1: "s"), 1: option.days_" day"_$select(option.days = 1: "", 1: "s")_" late")
        set lines = lines_label_": "_$select(option.baskets > 0: ..Stake(option.baskets, option.revenue)_" lost", 1: "no baskets lost")_". "
    }
    set message = "SCO counted what a late arrival of "_..TruckWords(run.shipmentId, committedH)_" of "_name_" costs the plan to "_by_" (issue "_run.issueId_"). "_lines
    set message = message_"Ask "_name_" when the truck arrives and answer here: On time, New date (with the day they name, YYYY-MM-DD), Not coming or No answer."
    set message = $extract(message, 1, 2000)
}

/// "81 baskets, $4,629"
ClassMethod Stake(baskets As %Numeric, revenue As %Numeric) As %String
{
    quit ##class(AdventDesk.API.Impact).Plural(baskets, "basket")_$select(revenue > 0: ", "_##class(AdventDesk.API.Impact).Money(revenue), 1: "")
}

/// Answers the Workflow task of a run with what the supplier said: outcome is one
/// of OUTCOMES, date the day the supplier named (YYYY-MM-DD, with new-date). The
/// answer goes into the production (AdventDesk.Scenario.TaskService), where the
/// process that waits for the task takes it from there.
ClassMethod Complete(taskId As %String, outcome As %String, date As %String = "", note As %String = "", by As %String = "") As %Status
{
    set run = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).ByTask(taskId))
    if '$isobject(run) quit $$$ERROR($$$GeneralError, "No task "_taskId)
    if run.taskStatus '= "open" quit $$$ERROR($$$GeneralError, "Task "_taskId_" is answered already")
    // Who answered is known here, not in the production
    set run.answeredBy = by
    set sc = run.%Save()
    if $$$ISERR(sc) quit sc
    quit ##class(AdventDesk.Scenario.TaskService).Answer(taskId, ..Action(outcome), date, note, by)
}

/// The open task about a truck, "" when there is none
ClassMethod OpenTask(shipmentId As %String) As %String
{
    set run = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).OpenTaskFor(shipmentId))
    quit $select($isobject(run) && (run.taskId '= ""): run.taskId, 1: "")
}

/// Is this the issue of a run that is not over yet? Such an issue belongs to the
/// run: SCO closes it with the scenario analysis.
ClassMethod Holds(issueId As %String) As %Boolean
{
    quit ##class(AdventDesk.Data.Scenario).ActiveIssue(issueId) > 0
}

/// The call action process has the answer of its task: it is written down
ClassMethod Answered(analysisId As %String, action As %String, date As %String, note As %String, user As %String)
{
    set run = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).ByAnalysis(analysisId))
    if '$isobject(run) quit
    set run.outcome = ..Outcome(action), run.note = $extract(note, 1, 500)
    set run.promisedDate = $select((run.outcome = "new-date") && (date ? 4N1"-"2N1"-"2N) && (##class(AdventDesk.Core.Dates).ToH(date) '= ""): date, 1: "")
    if run.answeredBy = "" set run.answeredBy = user
    set run.answeredAt = $zdatetime($ztimestamp, 3, 1), run.taskStatus = "done"
    do run.%Save()
}

/// The call action process is done: SCO is told, and closes the issue. A day the
/// supplier named is written down as a promise, which the desk checks with the
/// daily feed (AdventDesk.Core.Promises), unless the truck has an open promise
/// already: then that one stands.
ClassMethod Done(analysisId As %String)
{
    set run = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).ByAnalysis(analysisId))
    if '$isobject(run) quit
    set said = ..Said(run)
    do ##class(SC.Core.Analytics.SAM.API.ScenarioAnalysisApiImpl).CallActionStatus(analysisId, $$$OK, $extract(said, 1, 200))
    // SCO 1.7.3 leaves the close time and the user of the issue empty, and its
    // resolution note is the one of the choice: the answer belongs there
    try {
        set issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", run.issueId)
        if $isobject(issue) && ($zconvert(issue.status, "L") = "closed") {
            set issue.resolutionNote = $extract(said, 1, 512)
            if issue.closeTime = "" set issue.closeTime = $zdatetime($ztimestamp, 3, 1, 3)
            if issue.resolutionUser = "" set issue.resolutionUser = run.answeredBy
            do issue.%Save()
        }
    } catch ex {
    }
    if run.promisedDate '= "" {
        set promisedH = ##class(AdventDesk.Core.Dates).ToH(run.promisedDate)
        set promise = ##class(AdventDesk.Data.Promise).OpenFor(run.shipmentId)
        // A truck that has arrived meanwhile needs no promise
        set onTheRoad = ##class(AdventDesk.Core.Promises).Shipment(run.shipmentId, .info) && info("onTheRoad")
        if 'promise && onTheRoad && (promisedH >= ##class(AdventDesk.Config).TodayH()) {
            do ##class(AdventDesk.Core.Promises).Make(run.supplierId, run.shipmentId, promisedH, $select(run.note = "": "From the call the desk asked for.", 1: run.note), run.answeredBy, .promise)
        }
        set run.promiseId = +$get(promise)
    }
    set run.active = 0
    do run.%Save()
    do ..CleanUp(analysisId)
    do ##class(AdventDesk.Events.Log).Publish("task.done", "Task done: "_said, "suppliers", {"supplier": (run.supplierId), "task": (run.taskId)}, "task|"_run.taskId_"|done")
}

/// "North Pole Confections said the truck due Dec 15 arrives on Dec 17."
ClassMethod Said(run As AdventDesk.Data.Scenario) As %String
{
    set name = ##class(AdventDesk.Core.Promises).SupplierName(run.supplierId)
    do ##class(AdventDesk.Core.Promises).Shipment(run.shipmentId, .info)
    set truck = ..TruckLabel($get(info("committedH")))
    set said = $case(run.outcome,
        "on-time": name_" said "_truck_" is on time.",
        "new-date": $select(run.promisedDate = "": name_" named a new day for "_truck_".", 1: name_" said "_truck_" arrives on "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(run.promisedDate))_"."),
        "not-coming": name_" said "_truck_" is not coming.",
        : "No answer from "_name_" about "_truck_".")
    quit said_$select(run.note = "": "", 1: " "_run.note)
}

/// on-time for "On time", and so on: "no-answer" for anything unknown
ClassMethod Outcome(action As %String) As %String
{
    set at = $listfind($listfromstring(..#ACTIONS), action)
    quit $select(at: $list($listfromstring(..#OUTCOMES), at), 1: "no-answer")
}

/// "On time" for on-time, and so on: "" for anything unknown
ClassMethod Action(outcome As %String) As %String
{
    set at = $listfind($listfromstring(..#OUTCOMES), outcome)
    quit $select(at: $list($listfromstring(..#ACTIONS), at), 1: "")
}

/// Ends a run that did not work out. Its issue is closed when it was opened for
/// the run and nothing else happened to it.
ClassMethod Fail(run As AdventDesk.Data.Scenario, message As %String, close As %Boolean = 1)
{
    set run.status = $select(run.status = "queued": "failed", 1: run.status), run.message = $extract(message, 1, 500), run.active = 0
    do run.%Save()
    if close && run.issueOpened && (##class(AdventDesk.Issues.Sco).Status(run.issueId) = "open") do ##class(AdventDesk.Issues.Sco).Close(run.issueId, "The scenario analysis did not work out. "_message, 1)
}

ClassMethod TimedOut(run As AdventDesk.Data.Scenario) As %Boolean
{
    if run.askedAt = "" quit 1
    quit $system.SQL.DATEDIFF("s", run.askedAt, $zdatetime($ztimestamp, 3, 1)) > ..#TIMEOUT
}

/// The status SCO has for an issue, in lower case
ClassMethod IssueStatus(uid As %String) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status FROM SC_Data.Issue WHERE uid = ?", uid)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    quit $zconvert(rs.%Get("status"), "L")
}

ClassMethod ChoiceComment(run As AdventDesk.Data.Scenario) As %String [ Private ]
{
    quit "Advent Desk plans for option "_run.recommended_" of the scenario analysis: "_..Stake(run.baskets, run.revenue)_" at stake. The warehouse manager is asked to call the supplier."
}

/// The note of an issue whose analysis found baskets at stake and was asked for
/// its figures only, or about a truck the manager is asked to call about already
ClassMethod FiguresComment(run As AdventDesk.Data.Scenario, asked As %Boolean) As %String [ Private ]
{
    quit "SCO scenario analysis: "_..Stake(run.baskets, run.revenue)_" at stake by option "_run.recommended_". "_$select(asked || (run.kind '= "scenario"): "The warehouse manager has a task to call about this truck already.", 1: "Counted for the answer the supplier gave the desk; no call is asked for by this analysis.")
}

ClassMethod NoRiskComment(run As AdventDesk.Data.Scenario) As %String [ Private ]
{
    quit "SCO scenario analysis: no basket of the plan to "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(run.horizon))_" is lost in any of the delays asked about, also when this truck does not arrive."
}

/// Drops the snapshots of a run: SCO keeps three tables per changed table and
/// possibility in the schema SAM until its own daily task clears them
ClassMethod CleanUp(analysisId As %String)
{
    try {
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %ID AS id FROM SC_Core_Analytics_SAM_Data_Internal.Snapshot WHERE scenarioAnalysisId = ?", analysisId)
        while (rs.%SQLCODE = 0) && rs.%Next() {
            do ..Drop(##class(SC.Core.Analytics.SAM.Data.Internal.Snapshot).%OpenId(rs.%Get("id")))
        }
    } catch ex {
    }
}

/// Drops one snapshot with its tables
ClassMethod Drop(snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot)
{
    if '$isobject(snapshot) quit
    try {
        set key = ""
        for {
            set table = snapshot.snapshotTables.GetNext(.key)
            quit:key=""
            if $isobject(table) do table.CleanUp()
        }
        do snapshot.SoftDelete()
    } catch ex {
    }
}

/// Calls the issue API of SCO in process: RunIssueAnalysis or CompleteWorkflow
ClassMethod Sco(method As %String, issueId As %String, body As %DynamicObject) As %DynamicAbstractObject
{
    // The SCO code sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
    set answer = ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.API.KPI.IssueApiImpl).%New(), method, issueId, body)
    if '$isobject(answer) && ($extract(answer) = "{") set answer = {}.%FromJSON(answer)
    quit answer
}

}
