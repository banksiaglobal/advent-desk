/// What the desk notices by looking: SCO raises and closes issues by itself, every
/// minute and from its own task, and the daily feed brings the deliveries of a new
/// day. Collect() compares SCO with what it saw the last time and writes the
/// difference into the log of events (AdventDesk.Events.Log):
///
///   issue.opened    an issue of SC_Data.Issue is new, or open again
///   issue.closed    an issue that was open is closed
///   delivery.late   supply deliveries of a day the desk has not seen yet arrived
///                   after their committed day: one event per supplier and day
///
/// What it saw is kept in ^AdventDesk.Events. The first look only remembers: what
/// was there before the desk started watching is not news.
/// GET /events and every open WebSocket call Collect(); it looks at most once in a
/// few seconds, and one process at a time.
Class AdventDesk.Events.Watch
{

/// Seconds between two looks, unless one is forced
Parameter EVERY = 3;

/// Looks, and writes what is new into the log. force: look now, whenever the last
/// look was. published is the number of new events.
ClassMethod Collect(force As %Boolean = 0, Output published As %Integer) As %Status
{
    set published = 0, sc = $$$OK
    // The clock of a container can jump back: an old stamp from "the future" is no reason to wait
    if 'force && ($zabs(..Seconds() - $get(^AdventDesk.Events("collected"))) < ..#EVERY) quit $$$OK
    lock +^AdventDesk.Events("collect"):$select(force: 5, 1: 0)
    // Somebody else is looking
    if '$test quit $$$OK
    try {
        set ^AdventDesk.Events("collected") = ..Seconds()
        set first = '$data(^AdventDesk.Events("since"))
        // An issue that an order answered while SCO was analysing it is closed now
        do ##class(AdventDesk.Orders.Desk).Settle()
        do ..Issues(first, .published)
        do ..Deliveries(first, .published)
        if first set ^AdventDesk.Events("since") = $zdatetime($ztimestamp, 3, 1)
    } catch ex {
        set sc = ex.AsStatus()
    }
    lock -^AdventDesk.Events("collect")
    quit sc
}

/// The issues of SCO against the issues of the last look
ClassMethod Issues(first As %Boolean, ByRef published As %Integer) [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, status FROM SC_Data.Issue")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set uid = rs.%Get("uid")
        continue:uid=""
        set now(uid) = $select($zconvert(rs.%Get("status"), "L") = "closed": "closed", 1: "open")
    }

    set uid = ""
    for {
        set uid = $order(now(uid), 1, status)
        quit:uid=""
        set was = $get(^AdventDesk.Events("issue", uid))
        continue:was=status
        set change = $select(first: "", 1: ..IssueChange(was, status))
        if change '= "" {
            set issue = ##class(AdventDesk.API.Issues).IssueBody(uid)
            if $isobject(issue) {
                set type = $select(change = "closed": "issue.closed", 1: "issue.opened")
                set id = ##class(AdventDesk.Events.Log).Publish(type, ..IssueTitle(change, issue.title), "issues", {"issue": (uid)}, "issue|"_uid)
                if id set published = published + 1
            }
        }
        set ^AdventDesk.Events("issue", uid) = status
    }

    // An issue SCO no longer has was never there: a test deleted it, or the desk did
    // because SCO had raised it twice (AdventDesk.Issues.Sco.RemoveDuplicates)
    set uid = ""
    for {
        set uid = $order(^AdventDesk.Events("issue", uid))
        quit:uid=""
        continue:$data(now(uid))
        do ##class(AdventDesk.Data.Event).Forget("issue|"_uid)
        kill ^AdventDesk.Events("issue", uid)
    }
}

/// What happened to an issue between two looks: opened, reopened, closed, or ""
/// for nothing to tell. was is "" for an issue seen for the first time; an issue
/// that is closed when it is first seen was opened and closed between two looks.
ClassMethod IssueChange(was As %String, now As %String) As %String
{
    if was = now quit ""
    if now = "open" quit $select(was = "closed": "reopened", 1: "opened")
    quit $select(was = "open": "closed", 1: "")
}

ClassMethod IssueTitle(change As %String, title As %String) As %String
{
    quit $case(change, "closed": "Closed: ", "reopened": "Open again: ", : "New issue: ")_title
}

/// The supply deliveries of the days after the last one the desk has seen
ClassMethod Deliveries(first As %Boolean, ByRef published As %Integer) [ Private ]
{
    set end = ##class(AdventDesk.Config).DataEndH()
    set seen = $get(^AdventDesk.Events("lateDay"))
    if first || (seen = "") {
        set ^AdventDesk.Events("lateDay") = end
        quit
    }
    quit:end'>seen

    do ..Late(seen, end, .late)
    set supplier = ""
    for {
        set supplier = $order(late(supplier))
        quit:supplier=""
        set name = supplier
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name FROM SC_Data.Supplier WHERE uid = ?", supplier)
        if (rs.%SQLCODE = 0) && rs.%Next() && (rs.%Get("name") '= "") set name = rs.%Get("name")
        set day = ""
        for {
            set day = $order(late(supplier, day), 1, row)
            quit:day=""
            set about = "late|"_supplier_"|"_day
            continue:##class(AdventDesk.Data.Event).Has(about)
            set id = ##class(AdventDesk.Events.Log).Publish("delivery.late", ..LateTitle(name, $list(row, 1), $list(row, 2), day), "suppliers", {"supplier": (supplier)}, about)
            if id set published = published + 1
        }
    }
    set ^AdventDesk.Events("lateDay") = end
}

/// The supply deliveries that arrived after their committed day, on the days
/// after one day and up to another:
///   late(supplier, day) = $listbuild(deliveries, the most days one was late)
/// Late as the Suppliers screen counts it: by the day, not by the hour.
ClassMethod Late(after As %Integer, upTo As %Integer, Output late)
{
    kill late
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId, actualTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Delivered' AND actualTimeOfArrival > ?", $zdate(after, 3)_" 23:59:59")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set supplier = rs.%Get("supplierId")
        set arrived = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival"))
        set committed = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        continue:(supplier="")||(arrived="")||(committed="")||(arrived>upTo)||(arrived'>committed)
        set row = $get(late(supplier, arrived), $listbuild(0, 0))
        set days = arrived - committed
        set late(supplier, arrived) = $listbuild($list(row, 1) + 1, $select(days > $list(row, 2): days, 1: $list(row, 2)))
    }
}

/// "North Pole Confections: 3 deliveries arrived late on Dec 12, up to 4 days late"
ClassMethod LateTitle(name As %String, deliveries As %Integer, worst As %Integer, day As %Integer) As %String
{
    set on = ##class(AdventDesk.Core.Dates).ShortLabel(day), days = worst_" day"_$select(worst = 1: "", 1: "s")
    if deliveries = 1 quit name_": a delivery arrived "_days_" late on "_on
    quit name_": "_deliveries_" deliveries arrived late on "_on_", up to "_days_" late"
}

/// Seconds of the server clock, UTC
ClassMethod Seconds() As %Integer
{
    set now = $ztimestamp
    quit ($piece(now, ",", 1) * 86400) + ($piece(now, ",", 2) \ 1)
}

}
