/// The code behind the template "ShipmentDelay" of the SCO scenario analysis
/// module (AdventDesk.Scenario.Template): "what if this truck is late?".
///
/// SCO runs these methods, in this order, for every possibility of a run:
///   preprocessor    Delays()             the delays to try: one possibility each
///   transformation  ArrivesLate()        moves the arrival of the truck, in the snapshot
///                   DoesNotArrive()      takes the truck off the road, in the snapshot
///   validation      OnTheRoad(), HasCommittedDate()
///   impact          BasketsLost() (called by the BPL AdventDesk.Scenario.BasketsLost),
///                   RevenueLost(), DaysLate()
///
/// A snapshot is the copy of the SCO data that belongs to one possibility. The
/// transformations write only there, through snapshot.Query(), so the data model
/// itself never changes. The impact rules read the snapshot, see which trucks the
/// scenario moved past the horizon or took off the road, and count with
/// AdventDesk.Core.Impact.Without(): the same code that answers
/// GET /shipments/{id}/delay directly, so the two cannot count differently.
Class AdventDesk.Scenario.Rules
{

/// A truck that is some days late arrives by the end of that day
Parameter ARRIVALTIME = "23:59:59";

/// How often a query on a snapshot is asked before its error stands
Parameter TRIES = 3;

/// The preprocessor of ArrivesLate: "1,2,3" as a list, one possibility per delay
ClassMethod Delays(days As %String, samRunContext As %DynamicObject) As %ListOfDataTypes
{
    set list = ##class(%ListOfDataTypes).%New()
    for i = 1:1:$length(days, ",") {
        set delay = $zstrip($piece(days, ",", i), "<>W")
        if (delay ? 1.3N) && (delay > 0) do list.Insert(+delay)
    }
    quit list
}

/// Transformation: the truck arrives delayDays after its committed date, or after
/// today when it is past that date already (AdventDesk.Core.Impact.Arrival()).
/// The estimated arrival of the shipment is moved in the snapshot. A truck
/// without a committed date is left as it is: the validation discards it.
ClassMethod ArrivesLate(shipmentId As %String, delayDays As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %Status
{
    set sc = $$$OK
    try {
        set rs = ..Ask(snapshot, "SELECT committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid = ? AND status = 'Shipped'", [(shipmentId)])
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        if 'rs.%Next() quit
        set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        set arrivalH = ##class(AdventDesk.Core.Impact).Arrival(committedH, ##class(AdventDesk.Config).TodayH(), delayDays)
        if arrivalH = "" quit
        set arrival = ##class(AdventDesk.Core.Dates).ToISO(arrivalH)_" "_..#ARRIVALTIME
        set rs = ..Ask(snapshot, "UPDATE SC_Data.SupplyShipment SET estimatedTimeOfArrival = ? WHERE uid = ?", [(arrival), (shipmentId)])
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        do ..Log(samRunContext, snapshot, "Shipment "_shipmentId_" arrives "_delayDays_" day"_$select(delayDays = 1: "", 1: "s")_" late, on "_arrival)
    } catch ex {
        set sc = ex.AsStatus()
        do ..Log(samRunContext, snapshot, "ArrivesLate: "_$system.Status.GetOneErrorText(sc), 1)
    }
    quit sc
}

/// Transformation: the truck does not arrive. The shipment and its lines are
/// deleted in the snapshot.
ClassMethod DoesNotArrive(shipmentId As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %Status
{
    set sc = $$$OK
    try {
        set rs = ..Ask(snapshot, "DELETE FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ?", [(shipmentId)])
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        set rs = ..Ask(snapshot, "DELETE FROM SC_Data.SupplyShipment WHERE uid = ?", [(shipmentId)])
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        do ..Log(samRunContext, snapshot, "Shipment "_shipmentId_" does not arrive")
    } catch ex {
        set sc = ex.AsStatus()
        do ..Log(samRunContext, snapshot, "DoesNotArrive: "_$system.Status.GetOneErrorText(sc), 1)
    }
    quit sc
}

/// Validation: the scenario is about a truck that is on the road now
ClassMethod OnTheRoad(shipmentId As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %Boolean
{
    quit ..Live(shipmentId)
}

/// Validation: a delay in days needs a committed date to count from
ClassMethod HasCommittedDate(shipmentId As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %Boolean
{
    quit ..Live(shipmentId, .committedH) && (committedH '= "")
}

/// Impact: the gift baskets of the plan that cannot be built by the horizon in
/// this scenario. The BPL AdventDesk.Scenario.BasketsLost calls it with the id of
/// the snapshot, as SCO hands it to a BPL impact rule.
ClassMethod BasketsLost(snapshotId As %String) As %String
{
    set snapshot = ..Snapshot(snapshotId)
    if '$isobject(snapshot) quit ""
    do ..Figures(snapshot, .baskets, .revenue)
    quit baskets
}

/// Impact: what those baskets sell for, at their prices in the store orders
ClassMethod RevenueLost(shipmentId As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %String
{
    do ..Figures(snapshot, .baskets, .revenue)
    quit revenue
}

/// Impact: both in words, "80 baskets, $4,554" or "No baskets lost". SCO shows
/// the last impact of a scenario with the issue, and keeps 50 characters of it.
ClassMethod AtStake(shipmentId As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %String
{
    do ..Figures(snapshot, .baskets, .revenue)
    quit $extract($select(baskets > 0: ##class(AdventDesk.Scenario.Desk).Stake(baskets, revenue), 1: "No baskets lost"), 1, 50)
}

/// The baskets and the revenue a scenario costs. SCO asks one impact rule after
/// the other about the same snapshot, which no longer changes by then: the count
/// of the last snapshot asked about is remembered by the process.
ClassMethod Figures(snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot, Output baskets As %Numeric, Output revenue As %Numeric)
{
    set last = $get(^||AdventDesk.Scenario("lost"))
    if (snapshot.uid '= "") && ($listget(last, 1) = snapshot.uid) {
        set baskets = $list(last, 2), revenue = $list(last, 3)
        quit
    }
    do ..Lost(snapshot, .worth)
    set baskets = worth("baskets"), revenue = worth("revenue")
    if snapshot.uid '= "" set ^||AdventDesk.Scenario("lost") = $listbuild(snapshot.uid, baskets, revenue)
}

/// Impact: how many days late the truck is in this scenario, counted as the delay
/// is (from the committed date, or from today when that has passed). "" when the
/// truck does not arrive.
ClassMethod DaysLate(shipmentId As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %String
{
    do ..Road(snapshot, .there)
    set arrival = $get(there($zconvert(shipmentId, "U")))
    if (arrival = "") || '..Live(shipmentId, .committedH) quit ""
    set fromH = ##class(AdventDesk.Core.Impact).From(committedH, ##class(AdventDesk.Config).TodayH())
    if fromH = "" quit ""
    quit ##class(AdventDesk.Core.Dates).ToH(arrival) - fromH
}

/// What a scenario costs: the baskets that the shelf and every truck on the road
/// build, less what they build without the trucks the scenario moved past the
/// horizon or took off the road. worth is that of AdventDesk.Core.Impact.Without().
ClassMethod Lost(snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot, Output worth)
{
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.Core.Impact).Prices(.price)
    do ##class(AdventDesk.Core.Baskets).RoadLines(.lines)
    do ..Moved(snapshot, board("horizon"), .off)
    do ##class(AdventDesk.Core.Impact).Without(.board, .lines, .off, .price, .worth)
}

/// The trucks on the road that a scenario keeps from arriving by the horizon:
/// off(UPPER(shipment id)). A truck counts as not here when the snapshot no longer
/// has it on the road, or when the snapshot gives it another estimated arrival
/// than the data has and that day is after the horizon. A truck the scenario did
/// not touch is counted as the board counts it: it arrives.
ClassMethod Moved(snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot, horizonH As %Integer, Output off)
{
    kill off
    do ..Road(snapshot, .there)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, estimatedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped'")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = $zconvert(rs.%Get("uid"), "U")
        if '$data(there(id), arrival) {
            set off(id) = ""
        } elseif (arrival '= rs.%Get("estimatedTimeOfArrival")) && (##class(AdventDesk.Core.Dates).ToH(arrival) > horizonH) {
            set off(id) = ""
        }
    }
}

/// The trucks a snapshot has on the road: there(UPPER(shipment id)) = estimated
/// arrival. The ids in upper case: a snapshot returns the strings of a table it
/// has changed in upper case (see docs/sco-notes.md).
ClassMethod Road(snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot, Output there)
{
    kill there
    set rs = ..Ask(snapshot, "SELECT uid, estimatedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped'", [])
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set there($zconvert(rs.%Get("uid"), "U")) = rs.%Get("estimatedTimeOfArrival")
    }
}

/// A query on a snapshot, asked again when the SQL engine fails it.
///
/// SCO answers such a query now and then with an error that is not about the
/// query: "Unexpected error occurred: <INVALID OREF>%OnNew+41^%sqlcq.SC.cls307.1"
/// (SQLCODE -400), from inside the cached query of the delta view of the
/// snapshot. It shows on machines with one or two cores (the runners of GitHub;
/// this machine held to one core: one analysis in eight), and it failed the whole
/// scenario analysis. The same query asked a moment later is answered. So a query
/// that ends this way is asked up to TRIES times, and every failed try is in the
/// log of the scenario analysis module. Any other error, and this one every time,
/// goes on to the caller as it came: thrown by SCO, or in the result. Asking
/// again is safe for the statements of this class: the SELECTs read, the UPDATE
/// sets a value and the DELETEs delete by key.
ClassMethod Ask(snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot, sql As %String, args As %DynamicArray) As %SQL.StatementResult
{
    for attempt = 1:1:..#TRIES {
        set (rs, thrown, why) = ""
        try {
            // A test has the engine fail so many times first
            if $get(%AdventDeskScenarioFails) > 0 {
                set %AdventDeskScenarioFails = %AdventDeskScenarioFails - 1
                throw ##class(%Exception.General).%New("Query execution failed", 999999, , "SQL error: Unexpected error occurred: a failure of the test -400")
            }
            set rs = snapshot.Query(sql, args)
            if $isobject(rs) && (rs.%SQLCODE = -400) set why = rs.%Message
        } catch ex {
            set thrown = ex, why = ex.DisplayString()
        }
        // The error of the engine, not of the query
        if (why = "") || '((why [ "Unexpected error occurred") || (why [ "<INVALID OREF>")) quit
        do ..Log({}, snapshot, "A query on the snapshot failed, try "_attempt_" of "_..#TRIES_": "_$extract(why, 1, 300)_" ("_$extract(sql, 1, 60)_")", 1)
        if attempt < ..#TRIES hang attempt
    }
    if $isobject(thrown) throw thrown
    quit rs
}

/// Is the shipment on the road in the data model now? committedH is its committed day.
ClassMethod Live(shipmentId As %String, Output committedH As %String) As %Boolean
{
    set committedH = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid = ? AND status = 'Shipped'", shipmentId)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit 0
    set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
    quit 1
}

/// The snapshot SCO knows under a uid, "" when it has none
ClassMethod Snapshot(snapshotId As %String) As SC.Core.Analytics.SAM.Data.Internal.Snapshot
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %ID AS id FROM SC_Core_Analytics_SAM_Data_Internal.Snapshot WHERE uid = ?", snapshotId)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    quit ##class(SC.Core.Analytics.SAM.Data.Internal.Snapshot).%OpenId(rs.%Get("id"))
}

/// A line in the log of the scenario analysis module (the Event Log of the production)
ClassMethod Log(samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot, message As %String, error As %Boolean = 0)
{
    try {
        set uid = $select($isobject(snapshot): snapshot.uid, 1: "")
        if error { do ##class(SC.Core.Analytics.SAM.Util.SAMLogger).LogError(samRunContext, uid, message) } else { do ##class(SC.Core.Analytics.SAM.Util.SAMLogger).LogInfo(samRunContext, uid, message) }
    } catch ex {
    }
}

}
