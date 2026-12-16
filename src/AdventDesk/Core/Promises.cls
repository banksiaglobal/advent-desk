/// Following a call through. Sam calls a supplier about a truck on the road, the
/// supplier names a day, and the desk writes the promise down
/// (AdventDesk.Data.Promise) and into an issue of SCO Issue Management. With the
/// daily feed it looks again:
///
///   kept     the truck arrived on or before the promised day
///   broken   the promised day has passed and the truck is not here, or it arrived
///            after that day
///   open     the promised day has not passed and the truck is on the road
///
/// A promise that was decided stays decided: a truck that arrives after a broken
/// promise does not mend it. The check tells the screens (events promise.kept and
/// promise.broken) and has the issue say what to do next.
Class AdventDesk.Core.Promises
{

/// How far ahead a promise may reach, in days
Parameter MAXDAYSAHEAD = 60;

/// open, kept or broken: a promise for a day, a truck that arrived on a day or
/// not yet (""), and the day it is asked on
ClassMethod Evaluate(promisedH As %Integer, arrivedH As %String, todayH As %Integer) As %String
{
    if arrivedH '= "" quit $select(arrivedH <= promisedH: "kept", 1: "broken")
    quit $select(todayH > promisedH: "broken", 1: "open")
}

/// A supply shipment: info("supplier"), info("onTheRoad"), info("committedH"),
/// info("arrivedH") ("" until it is delivered). 0 when SCO has no such shipment.
ClassMethod Shipment(id As %String, Output info) As %Boolean
{
    kill info
    if id = "" quit 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, status, committedTimeOfArrival, actualTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid = ?", id)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    if 'rs.%Next() quit 0
    set status = $zconvert(rs.%Get("status"), "U")
    set info("id") = rs.%Get("uid"), info("supplier") = rs.%Get("supplierId")
    set info("onTheRoad") = (status = "SHIPPED")
    set info("committedH") = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
    set info("arrivedH") = $select(status = "DELIVERED": ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival")), 1: "")
    quit 1
}

/// A promise as it stands on a day: state("status"), state("promisedH"),
/// state("arrivedH"), and state("days"): how many days after the promised day the
/// truck arrived, or has been missing so far ("" while nothing is late).
/// row is the row of AdventDesk.Data.Promise.Row(). A promise the check has
/// decided keeps its status; an open one is evaluated for the day asked, so a
/// look ahead (?today=) shows what the day would bring and stores nothing.
ClassMethod State(row As %List, todayH As %Integer, Output state)
{
    kill state
    set promisedH = ##class(AdventDesk.Core.Dates).ToH($list(row, 4)), stored = $list(row, 10)
    set arrivedH = ""
    if ..Shipment($list(row, 3), .info) set arrivedH = info("arrivedH")
    set state("promisedH") = promisedH, state("arrivedH") = arrivedH
    set state("status") = $select(stored '= "open": stored, 1: ..Evaluate(promisedH, arrivedH, todayH))
    set state("days") = ""
    if state("status") = "broken" set state("days") = $select(arrivedH '= "": arrivedH - promisedH, todayH > promisedH: todayH - promisedH, 1: "")
}

/// Writes a promise down and into SCO Issue Management: into the open issue about
/// the truck or its supplier when there is one, into a new issue otherwise. The issue gets a
/// fresh analysis, which names the promise in its recommendation
/// (AdventDesk.Issues.Advice). id is the promise, issueId the issue.
/// A promise for the committed day of its truck, or an earlier one, opens no new
/// issue: a truck that is promised on time is nothing to act on. It is written
/// down and checked like any other, and issueId is "" unless an issue was open.
/// The promise is kept also when SCO does not take the issue: issueId is "" then
/// and the status says why. analyse = 0 leaves the analysis out, for the tests:
/// the production would answer after a test has taken its issue away.
ClassMethod Make(supplierId As %String, shipmentId As %String, promisedH As %Integer, note As %String = "", by As %String = "", Output id As %Integer, Output issueId As %String, analyse As %Boolean = 1) As %Status
{
    set id = 0, issueId = ""
    if '..Shipment(shipmentId, .info) quit $$$ERROR($$$GeneralError, "No shipment "_shipmentId)
    set id = ##class(AdventDesk.Data.Promise).Add(supplierId, info("id"), ##class(AdventDesk.Core.Dates).ToISO(promisedH), ##class(AdventDesk.Core.Dates).ToISO(info("committedH")), note, ##class(AdventDesk.Config).Today(), by, .sc)
    if 'id quit sc
    set sc = ..Home(id, .issueId)
    // The recommendation of the issue is written by the analysis process of the SCO production
    if analyse && (issueId '= "") do ##class(AdventDesk.Issues.Sco).Analyse(issueId)
    quit sc
}

/// Gives a promise its issue of SCO Issue Management: the open issue about its
/// truck or about its supplier when there is one, a new issue otherwise.
/// No new issue is opened for a promise whose day is on or before the committed
/// day of its truck (OnTime()), unless it is broken by now: the supplier says the
/// plan holds, and an issue is something to act on. Once such a promise is broken
/// and its truck is not here, the daily check comes back and it gets its issue.
ClassMethod Home(id As %Integer, Output issueId As %String) As %Status
{
    set issueId = ""
    if '##class(AdventDesk.Data.Promise).Row(id, .row) quit $$$ERROR($$$GeneralError, "No promise "_id)
    set supplier = $list(row, 2), shipment = $list(row, 3)
    set sc = $$$OK, opened = 0
    set issueId = ##class(AdventDesk.Issues.Sco).OpenAbout("SupplyShipment", shipment)
    // The issue of a scenario analysis that still runs is not a home: SCO closes it with the analysis
    if (issueId '= "") && ##class(AdventDesk.Scenario.Desk).Holds(issueId) set issueId = ""
    if issueId = "" set issueId = ##class(AdventDesk.Issues.Sco).OpenAbout("Supplier", supplier, "supplier")
    if (issueId = "") && ..OnTime($list(row, 4), $list(row, 5)) {
        do ..State(row, ##class(AdventDesk.Config).TodayH(), .state)
        if state("status") '= "broken" quit $$$OK
    }
    if issueId = "" {
        set title = ..IssueTitle(..SupplierName(supplier), ##class(AdventDesk.Core.Dates).ToH($list(row, 5)), ##class(AdventDesk.Core.Dates).ToH($list(row, 4)))
        set sc = ##class(AdventDesk.Issues.Sco).Create(title, "supplier", 3, "Supplier", supplier, .issueId)
        if $$$ISERR(sc) set issueId = ""
        set opened = (issueId '= "")
    }
    if issueId '= "" set sc = $system.Status.AppendStatus(sc, ##class(AdventDesk.Data.Promise).SetIssue(id, issueId, opened))
    quit sc
}

/// Is a promise for the committed day of its truck or an earlier one? Days as
/// YYYY-MM-DD. A truck without a committed day has nothing to be on time for.
ClassMethod OnTime(promised As %String, committed As %String) As %Boolean
{
    set promisedH = ##class(AdventDesk.Core.Dates).ToH(promised), committedH = ##class(AdventDesk.Core.Dates).ToH(committed)
    quit (promisedH '= "") && (committedH '= "") && (promisedH <= committedH)
}

/// The daily look at the promises, called with the daily feed. An open promise
/// that was kept or broken is decided and the screens are told (one event per
/// promise). Its issue follows:
///   - a promise that is still open, or broken with its truck not here, and whose
///     issue is closed by now (SCO closes an issue of a KPI by itself when the KPI
///     recovers) gets an issue again, by the rule of Home();
///   - an issue that was opened for promises is closed once each of them is
///     decided and each of their trucks is here: nothing is left to do about it;
///   - any other issue of a promise that moved gets a fresh analysis, which says
///     what to do next.
/// Nothing happens in a look ahead.
/// report is {"checked", "kept", "broken", "issuesOpened", "issuesClosed"};
/// analyse as for Make().
ClassMethod Check(Output report As %DynamicObject, analyse As %Boolean = 1) As %Status
{
    set report = {"checked": 0, "kept": 0, "broken": 0, "issuesOpened": 0, "issuesClosed": 0}
    if ##class(AdventDesk.Config).Preview() quit $$$OK
    set sc = $$$OK
    try {
        set todayH = ##class(AdventDesk.Config).TodayH(), today = ##class(AdventDesk.Config).Today()
        $$$ThrowOnError(##class(AdventDesk.Data.Promise).Rows("", .rows))
        // The oldest first, so that the events come in the order of the promises
        for n = +$get(rows):-1:1 {
            set row = rows(n), id = $list(row, 1), supplier = $list(row, 2), issue = $list(row, 12)
            set status = $list(row, 10), awaiting = $list(row, 14), moved = 0
            do ..State(row, todayH, .state)
            if status = "open" {
                set report.checked = report.checked + 1
                if state("status") '= "open" {
                    set status = state("status"), awaiting = (status = "broken") && (state("arrivedH") = ""), moved = 1
                    $$$ThrowOnError(##class(AdventDesk.Data.Promise).Decide(id, status, today, awaiting))
                    if status = "kept" { set report.kept = report.kept + 1 } else { set report.broken = report.broken + 1 }
                    set about = "promise|"_id
                    set title = ..EventTitle(status, ..SupplierName(supplier), state("promisedH"), state("arrivedH"))
                    if '##class(AdventDesk.Data.Event).Has(about) {
                        do ##class(AdventDesk.Events.Log).Publish("promise."_status, title, "suppliers", {"supplier": (supplier)}, about)
                    }
                    // A broken promise is an alert too: it reaches Sam when the desk is closed
                    if status = "broken" do ##class(AdventDesk.Alerts.Rules).PromiseBroken(row, title, state("arrivedH"))
                }
            } elseif awaiting && (state("arrivedH") '= "") {
                // The truck of a broken promise is here
                $$$ThrowOnError(##class(AdventDesk.Data.Promise).Arrived(id))
                set awaiting = 0, moved = 1
            }
            // Something is still to come, and the issue is gone
            if ((status = "open") || awaiting) && ((issue = "") || (##class(AdventDesk.Issues.Sco).Status(issue) '= "open")) {
                set had = issue
                do ..Home(id, .issue)
                do ##class(AdventDesk.Data.Promise).Row(id, .row)
                if (issue '= "") && (issue '= had) && $list(row, 13) set report.issuesOpened = report.issuesOpened + 1
                set moved = 1
            }
            if issue '= "" {
                if moved set touched(issue) = ""
                if $list(row, 13) set own(issue) = ""
            }
        }

        // The issues that were opened for promises, and those of the promises that moved just now
        merge look = own, look = touched
        set issue = ""
        for {
            set issue = $order(look(issue))
            quit:issue=""
            continue:##class(AdventDesk.Issues.Sco).Status(issue)'="open"
            if ..Settled(issue, todayH, .comment) {
                // SCO refuses while an analysis of the issue is on its way: the next check closes it then
                if $$$ISOK(##class(AdventDesk.Issues.Sco).Close(issue, comment, 1)) set report.issuesClosed = report.issuesClosed + 1
            } elseif analyse && $data(touched(issue)) {
                do ##class(AdventDesk.Issues.Sco).Analyse(issue)
            }
        }
        if (report.issuesOpened + report.issuesClosed) > 0 do ##class(AdventDesk.Events.Watch).Collect(1)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Is nothing left to do about an issue that was opened for promises: is each of
/// its promises decided and each of their trucks here? comment says how it ended.
/// An issue that was open before the promise (one SCO raised from a KPI, or one
/// Sam logged) is never settled by a promise.
ClassMethod Settled(issueId As %String, todayH As %Integer, Output comment As %String) As %Boolean
{
    set comment = ""
    if issueId = "" quit 0
    do ##class(AdventDesk.Data.Promise).Rows("", .rows)
    set (opened, count, kept) = 0, settled = 1
    for n = 1:1:+$get(rows) {
        continue:$list(rows(n), 12)'=issueId
        do ..State(rows(n), todayH, .state)
        set count = count + 1, kept = kept + (state("status") = "kept")
        if $list(rows(n), 13) set opened = 1
        if (state("status") = "open") || (state("arrivedH") = "") set settled = 0
        set verdict = ..Verdict(state("status"), state("promisedH"), state("arrivedH"), todayH)
    }
    if 'count || 'opened || 'settled quit 0
    set comment = $select(count = 1: "Promise "_$zconvert($extract(verdict), "L")_$extract(verdict, 2, *), 1: "Every promised truck is here: "_kept_" of "_count_" promises kept.")
    quit 1
}

/// Where a supplier stands with its promises on a day:
///   standing("open"), ("kept"), ("broken")   how many
///   standing("waiting")                       broken ones whose truck is still not here
///   standing("waitingDay")                    the latest promised day among those
///   standing("nextDay")                       the earliest promised day among the open ones
ClassMethod Standing(supplierId As %String, todayH As %Integer, Output standing)
{
    kill standing
    set (standing("open"), standing("kept"), standing("broken"), standing("waiting")) = 0
    set standing("waitingDay") = "", standing("nextDay") = ""
    do ##class(AdventDesk.Data.Promise).Rows(supplierId, .rows)
    for n = 1:1:+$get(rows) {
        do ..State(rows(n), todayH, .state)
        set standing(state("status")) = standing(state("status")) + 1
        if (state("status") = "broken") && (state("arrivedH") = "") {
            set standing("waiting") = standing("waiting") + 1
            if state("promisedH") > standing("waitingDay") set standing("waitingDay") = state("promisedH")
        }
        if (state("status") = "open") && ((standing("nextDay") = "") || (state("promisedH") < standing("nextDay"))) set standing("nextDay") = state("promisedH")
    }
}

/// "Kept 2 of 3 promises so far, 1 more is open."
ClassMethod Record(ByRef standing) As %String
{
    set decided = standing("kept") + standing("broken"), open = standing("open")
    if (decided = 0) && (open = 0) quit "No promises written down yet."
    if decided = 0 quit open_" promise"_$select(open = 1: " is", 1: "s are")_" open, none checked yet."
    set text = "Kept "_standing("kept")_" of "_decided_" promise"_$select(decided = 1: "", 1: "s")_" so far"
    quit text_$select(open = 0: ".", 1: ", "_open_" more "_$select(open = 1: "is", 1: "are")_" open.")
}

/// The title of the issue a promise opens
ClassMethod IssueTitle(name As %String, committedH As %String, promisedH As %Integer) As %String
{
    set truck = $select(committedH = "": "a truck", 1: "its truck due "_##class(AdventDesk.Core.Dates).ShortLabel(committedH))
    quit name_" promised "_truck_" for "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH)
}

/// The title of the event promise.kept or promise.broken
ClassMethod EventTitle(status As %String, name As %String, promisedH As %Integer, arrivedH As %String) As %String
{
    set promised = ##class(AdventDesk.Core.Dates).ShortLabel(promisedH)
    if status = "kept" quit name_" kept its promise: the truck arrived on "_##class(AdventDesk.Core.Dates).ShortLabel(arrivedH)_", promised for "_promised
    if arrivedH '= "" quit name_" broke its promise: the truck arrived on "_##class(AdventDesk.Core.Dates).ShortLabel(arrivedH)_", promised for "_promised
    quit name_" broke its promise: the truck promised for "_promised_" is not here"
}

/// One sentence on a promise as it stands
ClassMethod Verdict(status As %String, promisedH As %Integer, arrivedH As %String, todayH As %Integer) As %String
{
    set promised = ##class(AdventDesk.Core.Dates).ShortLabel(promisedH)
    if status = "open" quit "Promised for "_$select(promisedH = todayH: "today", 1: promised)_". The desk checks it on "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH + 1)_"."
    if status = "kept" {
        if arrivedH = "" quit "Kept: here by the promised "_promised_"."
        set early = promisedH - arrivedH
        quit "Kept: arrived on "_##class(AdventDesk.Core.Dates).ShortLabel(arrivedH)_$select(early = 0: ", the promised day.", 1: ", "_early_" day"_$select(early = 1: "", 1: "s")_" before the promised "_promised_".")
    }
    if arrivedH '= "" {
        set late = arrivedH - promisedH
        quit "Broken: arrived on "_##class(AdventDesk.Core.Dates).ShortLabel(arrivedH)_$select(late > 0: ", "_late_" day"_$select(late = 1: "", 1: "s")_" after the promised "_promised_".", 1: ", promised for "_promised_".")
    }
    quit "Broken: promised for "_promised_" and not here on "_##class(AdventDesk.Core.Dates).ShortLabel(todayH)_"."
}

/// The name of a supplier, its id when SCO has no name for it
ClassMethod SupplierName(supplierId As %String) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name FROM SC_Data.Supplier WHERE uid = ?", supplierId)
    if (rs.%SQLCODE = 0) && rs.%Next() && (rs.%Get("name") '= "") quit rs.%Get("name")
    quit supplierId
}

}
