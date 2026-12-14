/// Tests of "what if it is late?" on the scenario analysis module of SCO: the
/// template and what the production needs for it, the rules of the template on
/// snapshots of SCO for every truck on the road, held against the count of the
/// desk itself (AdventDesk.Core.Impact.Delay, the one GET /shipments/{id}/delay
/// answers with), and how the API says where a figure is from.
///
/// The snapshots here are made in this process with the snapshot class of SCO,
/// the one its scenario analysis hands to a rule: the same isolated copy, without
/// waiting for the queue of the production (one analysis every half minute). The
/// whole way through the production, from POST /shipments/{id}/scenario to the
/// Workflow task and its answer, is walked by scripts/smoke-test.sh with SMOKE_WRITE=1.
/// The tests change no SCO data: a snapshot is dropped when it has been read, and
/// the one row the last test writes is its own.
Class AdventDesk.Test.Scenario Extends %UnitTest.TestCase
{

/// The day a delay is counted from, and the day it leads to
Method TestArrival()
{
    set today = $zdateh("2026-12-14", 3)
    do $$$AssertEquals(##class(AdventDesk.Core.Impact).From(today + 2, today), today + 2, "a truck due in two days is late from its committed day")
    do $$$AssertEquals(##class(AdventDesk.Core.Impact).From(today, today), today, "a truck due today from today")
    do $$$AssertEquals(##class(AdventDesk.Core.Impact).From(today - 3, today), today, "a truck past due from today: it is not here yet")
    do $$$AssertEquals(##class(AdventDesk.Core.Impact).From("", today), "", "without a committed date there is no day to count from")
    do $$$AssertEquals(##class(AdventDesk.Core.Impact).Arrival(today + 2, today, 3), today + 5, "three days late")
    do $$$AssertEquals(##class(AdventDesk.Core.Impact).Arrival(today - 3, today, 1), today + 1, "past due and one more day")
    do $$$AssertEquals(##class(AdventDesk.Core.Impact).Arrival(today + 2, today, ""), "", "not here by the horizon: no day")
    do $$$AssertEquals(##class(AdventDesk.Core.Impact).Arrival("", today, 2), "", "no committed date: no day")
}

/// The count behind both ways: the plan without a set of trucks, on the small
/// board of AdventDesk.Test.Impact
Method TestWithout()
{
    do ##class(AdventDesk.Test.Impact).Small(.board, .lines, .price)
    kill off
    do ##class(AdventDesk.Core.Impact).Without(.board, .lines, .off, .price, .none)
    do $$$AssertEquals(none("baskets")_" "_none("revenue"), "0 0", "no truck off: nothing lost")
    for truck = "T1", "T2" {
        kill off, without, direct
        set off(truck) = ""
        do ##class(AdventDesk.Core.Impact).Without(.board, .lines, .off, .price, .without)
        do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, truck, "", .price, .direct)
        do $$$AssertEquals(without("baskets")_" "_without("revenue"), direct("baskets")_" "_direct("revenue"), "without "_truck_" as when it does not arrive: "_direct("baskets")_" baskets, "_direct("revenue"))
        do $$$AssertTrue(without("baskets") > 0, truck_" costs baskets on the small board")
    }
    kill off, both
    set off("T1") = "", off("T2") = ""
    do ##class(AdventDesk.Core.Impact).Without(.board, .lines, .off, .price, .both)
    do $$$AssertTrue(both("baskets") >= without("baskets"), "without both trucks no less is lost than without one: "_both("baskets"))
}

/// The template is in SCO, with what it names in the production, and installing
/// it again changes nothing
Method TestTemplate()
{
    do $$$AssertTrue(##class(AdventDesk.Scenario.Template).Installed(), "SCO has the template "_##class(AdventDesk.Scenario.Template).#NAME)
    set body = ##class(AdventDesk.Scenario.Template).Definition()
    do $$$AssertEquals(body.name, ##class(AdventDesk.Scenario.Template).#NAME, "the definition is the one of that name")
    do $$$AssertEquals(body.recommendation, "AdventDesk.Scenario.Comparator", "its options are compared by the rule of the desk")
    do $$$AssertTrue(##class(%Dictionary.CompiledClass).%ExistsId(body.recommendation), "which is compiled: SCO shows a rule that is not as <UNDEFINED> only")

    set production = ##class(AdventDesk.Setup.Production).Name()
    set named = 0, iterator = body.transformation.rules.%GetIterator()
    while iterator.%GetNext(.index, .rule) {
        do $$$AssertEquals(rule.callAction, ##class(AdventDesk.Setup.Production).#TRUCKCALL, rule.name_" calls the action "_rule.callAction)
        set named = named + 1
    }
    do $$$AssertEquals(named, 2, "two transformations: arrives late, does not arrive")
    set bpl = "", iterator = body.impact.rules.%GetIterator()
    while iterator.%GetNext(.index, .rule) {
        if rule.type = "BPL" set bpl = rule.expression
    }
    do $$$AssertEquals(bpl, ##class(AdventDesk.Setup.Production).#BASKETSLOST, "one impact rule is a BPL process: "_bpl)
    for item = ##class(AdventDesk.Setup.Production).#BASKETSLOST, ##class(AdventDesk.Setup.Production).#TRUCKCALL, ##class(AdventDesk.Setup.Production).#WORKFLOW, ##class(AdventDesk.Setup.Production).#SCENARIOSERVICE, ##class(AdventDesk.Setup.Production).#TASKOPERATION, ##class(AdventDesk.Setup.Production).#TASKSERVICE {
        do $$$AssertTrue(##class(Ens.Config.Item).NameExists(production, item), "the production has the item "_item)
    }
    do $$$AssertEquals(##class(AdventDesk.Setup.Production).#WORKFLOW, ##class(AdventDesk.Scenario.Desk).#ROLE, "the Workflow item is named after its role")
    do $$$AssertTrue(##class(EnsLib.Workflow.RoleDefinition).%ExistsId(##class(AdventDesk.Scenario.Desk).#ROLE), "the Workflow role "_##class(AdventDesk.Scenario.Desk).#ROLE_" is there")

    do $$$AssertStatusOK(##class(AdventDesk.Scenario.Template).Install(.changed), "installing the template again")
    do $$$AssertEquals(changed, 0, "changes nothing")
}

/// For every truck on the road: the transformations of the template on a
/// snapshot of SCO, the impact rules on that snapshot, and the same figures from
/// the count of the desk. One day late, the first delay that carries the truck
/// past the horizon, and not here at all.
Method TestEveryTruck()
{
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.Core.Impact).Prices(.price)
    do ##class(AdventDesk.Core.Baskets).RoadLines(.lines)
    set todayH = board("today"), horizonH = board("horizon")

    set (trucks, options, same, lose) = 0, differ = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, committedTimeOfArrival, estimatedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY uid")
    while rs.%Next() {
        set id = rs.%Get("uid"), committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival")), eta = rs.%Get("estimatedTimeOfArrival")
        set trucks = trucks + 1
        set asked = $listbuild("")
        if committedH '= "" {
            set past = horizonH - ##class(AdventDesk.Core.Impact).From(committedH, todayH) + 1
            set asked = $listbuild(1, past, "")
        }
        for n = 1:1:$listlength(asked) {
            set days = $list(asked, n)
            kill direct
            do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, id, days, .price, .direct)
            set snapshot = ##class(SC.Core.Analytics.SAM.Data.Internal.Snapshot).%New()
            set sc = snapshot.%Save()
            if $$$ISOK(sc) set sc = $select(days = "": ##class(AdventDesk.Scenario.Rules).DoesNotArrive(id, {}, snapshot), 1: ##class(AdventDesk.Scenario.Rules).ArrivesLate(id, days, {}, snapshot))
            if $$$ISOK(sc) set sc = snapshot.FinalizeTransform()
            if $$$ISERR(sc) {
                set differ = differ_id_" +"_days_": "_$system.Status.GetOneErrorText(sc)_"; "
                do ##class(AdventDesk.Scenario.Desk).Drop(snapshot)
                continue
            }
            set baskets = ##class(AdventDesk.Scenario.Rules).BasketsLost(snapshot.uid)
            set revenue = ##class(AdventDesk.Scenario.Rules).RevenueLost(id, {}, snapshot)
            set late = ##class(AdventDesk.Scenario.Rules).DaysLate(id, {}, snapshot)
            do ##class(AdventDesk.Scenario.Desk).Drop(snapshot)
            set options = options + 1
            if (baskets = direct("baskets")) && (+revenue = +direct("revenue")) && (late = days) {
                set same = same + 1
                if baskets > 0 set lose = lose + 1
            } else {
                set differ = differ_id_" +"_days_": SCO snapshot "_baskets_"/"_revenue_" ("_late_" days), desk "_direct("baskets")_"/"_direct("revenue")_"; "
            }
        }
        // The data itself is as it was
        set now = ##class(%SQL.Statement).%ExecDirect(, "SELECT estimatedTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid = ? AND status = 'Shipped'", id)
        if 'now.%Next() || (now.%Get("estimatedTimeOfArrival") '= eta) set differ = differ_id_": the shipment itself has changed; "
    }
    do $$$AssertTrue(trucks > 0, trucks_" trucks on the road on "_##class(AdventDesk.Core.Dates).ToISO(todayH))
    do $$$AssertEquals(differ, "", "the rules on a snapshot of SCO and the count of the desk agree for every truck and delay")
    do $$$AssertEquals(same, options, same_" of "_options_" possibilities come out the same, "_lose_" of them lose baskets")
    set left = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Core_Analytics_SAM_Data_Internal.Snapshot WHERE active = 1 AND scenarioAnalysisId IS NULL")
    do left.%Next()
    do $$$AssertEquals(left.%Get("n"), 0, "no snapshot of the test is left")
}

/// The sentences of a run
Method TestTexts()
{
    set today = $zdateh("2026-12-14", 3)
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).IssueTitle("North Pole Confections", today + 1, today), "What if the truck due Dec 15 from North Pole Confections is late?", "the issue of a truck that is due")
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).IssueTitle("North Pole Confections", today - 2, today), "What if the truck due Dec 12 from North Pole Confections is later still?", "the issue of a truck past due")
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).IssueTitle("North Pole Confections", "", today), "What if the truck without a committed date from North Pole Confections is late?", "the issue of a truck without a date")
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Stake(81, 4629.4), "81 baskets, $4,629", "what is at stake")
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Stake(1, 57), "1 basket, $57", "one basket")
    do $$$AssertEquals(##class(AdventDesk.API.Scenario).Display(0, 0), "No baskets lost", "nothing at stake")
    for i = 1:1:4 {
        set outcome = $piece(##class(AdventDesk.Scenario.Desk).#OUTCOMES, ",", i), action = $piece(##class(AdventDesk.Scenario.Desk).#ACTIONS, ",", i)
        do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Action(outcome), action, outcome_" is the button "_action)
        do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Outcome(action), outcome, "and back")
    }
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Action("maybe"), "", "no button for an outcome nobody knows")
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Outcome("Shrug"), "no-answer", "a button nobody knows is no answer")
    do $$$AssertEquals(##class(AdventDesk.API.Scenario).Stamp("2026-12-14 12:20:01"), "2026-12-14T12:20:01Z", "a time of the API")
}

/// The desk asks SCO for so many analyses a day and no more
Method TestDailyLimit()
{
    set was = ##class(AdventDesk.Config).Get("scenarioDailyLimit")
    set asked = ##class(AdventDesk.Data.Scenario).AskedSince($zdate(+$ztimestamp, 3)_" 00:00:00")
    do ##class(AdventDesk.Config).Set("scenarioDailyLimit", "")
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).DailyLimit(), 60, "60 a day when nothing else is set")
    do ##class(AdventDesk.Config).Set("scenarioDailyLimit", asked + 2)
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Remaining(), 2, "two more today with a limit of "_(asked + 2)_" and "_asked_" asked for")
    do ##class(AdventDesk.Config).Set("scenarioDailyLimit", asked)
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Remaining(), 0, "none with a limit of "_asked)
    do ##class(AdventDesk.Config).Set("scenarioDailyLimit", 0)
    do $$$AssertEquals(##class(AdventDesk.Scenario.Desk).Remaining(), 0, "none with a limit of 0")
    do ##class(AdventDesk.Config).Set("scenarioDailyLimit", was)
    do $$$AssertEquals(##class(AdventDesk.Config).Get("scenarioDailyLimit"), was, "the setting is as it was")
}

/// Where a figure is from. The answer of GET /shipments/{id}/delay is from SCO
/// when SCO counted the same on the same day and it came out the same; a look
/// ahead, a different figure and a run that is not complete leave it with the desk.
Method TestSource()
{
    set id = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.SupplyShipment s WHERE status = 'Shipped' AND committedTimeOfArrival IS NOT NULL AND NOT EXISTS (SELECT 1 FROM AdventDesk_Data.Scenario r WHERE r.shipmentId = s.uid) ORDER BY uid")
    if rs.%Next() set id = rs.%Get("uid")
    if '$$$AssertNotEquals(id, "", "a truck on the road that SCO was not asked about: "_id) quit
    set run = ""
    try {
        set body = ##class(AdventDesk.API.Shipments).DelayBody(id)
        do ##class(AdventDesk.API.Scenario).Mark(body)
        do $$$AssertEquals(body.source_" "_body.%GetTypeOf("scenario")_" "_body.options.%Get(0).source_" "_body.options.%Get(0).%GetTypeOf("scenario"), "desk null desk null", "no run: the figures are from the desk")

        // A run as SCO answers it, with the figures of the desk
        set run = ##class(AdventDesk.Data.Scenario).%New()
        set run.shipmentId = id, run.supplierId = body.shipment.supplierId, run.issueId = "ISS-TEST", run.analysisId = "TEST-"_$job
        set run.askedOn = body.today, run.horizon = body.horizon, run.askedAt = $zdatetime($ztimestamp, 3, 1), run.active = 0
        set options = [], iterator = body.options.%GetIterator()
        while iterator.%GetNext(.index, .option) {
            set item = {"option": (index + 1), "snapshotId": ("SNAP-"_(index + 1)), "rule": ($select(option.days = "": "ShipmentDoesNotArrive", 1: "ShipmentArrivesLate"))}
            do item.%Set("days", option.days, $select(option.days = "": "null", 1: "number"))
            do item.%Set("baskets", option.impact.baskets, "number")
            do item.%Set("revenue", option.impact.revenue, "number")
            do options.%Push(item)
        }
        set run.options = options.%ToJSON(), run.status = "queued"
        do $$$AssertStatusOK(run.%Save(), "a run that waits")
        set body = ##class(AdventDesk.API.Shipments).DelayBody(id)
        do ##class(AdventDesk.API.Scenario).Mark(body)
        do $$$AssertEquals(body.source_" "_body.scenario.status_" "_body.scenario.fresh, "desk queued 0", "while SCO has not answered, the figures are from the desk and the run is shown")

        set run.status = "complete", run.completedAt = $zdatetime($ztimestamp, 3, 1)
        do run.%Save()
        set body = ##class(AdventDesk.API.Shipments).DelayBody(id)
        do ##class(AdventDesk.API.Scenario).Mark(body)
        do $$$AssertEquals(body.source_" "_body.scenario.fresh, "sco-scenario-analysis 1", "SCO has counted the same: the answer is from SCO")
        set last = body.options.%Get(body.options.%Size() - 1)
        do $$$AssertEquals(last.source_" "_last.scenario.option_" "_last.scenario.snapshotId, "sco-scenario-analysis "_body.options.%Size()_" SNAP-"_body.options.%Size(), "and each option names its snapshot")
        do $$$AssertEquals(body.scenario.issueId_" "_body.scenario.template_" "_body.scenario.options.%Size(), "ISS-TEST ShipmentDelay "_body.options.%Size(), "the run names its issue and its template")

        // A delay SCO was not asked about
        set body = ##class(AdventDesk.API.Shipments).DelayBody(id, 57)
        do ##class(AdventDesk.API.Scenario).Mark(body)
        do $$$AssertEquals(body.source_" "_body.options.%Get(0).source_" "_body.options.%Get(1).source, "desk desk sco-scenario-analysis", "a delay SCO was not asked about is from the desk, and so is the answer as a whole")

        // A figure that has moved since
        do options.%Get(0).%Set("baskets", options.%Get(0).baskets + 1, "number")
        set run.options = options.%ToJSON()
        do run.%Save()
        set body = ##class(AdventDesk.API.Shipments).DelayBody(id)
        do ##class(AdventDesk.API.Scenario).Mark(body)
        do $$$AssertEquals(body.source_" "_body.options.%Get(0).source_" "_body.options.%Get(1).source, "desk desk sco-scenario-analysis", "a figure that differs from the one of SCO is from the desk")

        // Another day
        do options.%Get(0).%Set("baskets", options.%Get(0).baskets - 1, "number")
        set run.options = options.%ToJSON(), run.askedOn = ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Core.Dates).ToH(body.today) - 1)
        do run.%Save()
        set body = ##class(AdventDesk.API.Shipments).DelayBody(id)
        do ##class(AdventDesk.API.Scenario).Mark(body)
        do $$$AssertEquals(body.source_" "_body.scenario.fresh, "desk 0", "a run of yesterday is history: the figures of today are from the desk")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "TestSource")
    }
    if $isobject(run) && (run.%Id() '= "") do ##class(AdventDesk.Data.Scenario).%DeleteId(run.%Id())
    do $$$AssertEquals(##class(AdventDesk.Data.Scenario).LatestFor(id), 0, "the row of the test is gone")
}

/// A query on a snapshot that the SQL engine fails for a moment does not fail the
/// analysis: the rule asks again, and gives up with the error when it fails every time
Method TestSnapshotQueryIsAskedAgain()
{
    set snapshot = ##class(SC.Core.Analytics.SAM.Data.Internal.Snapshot).%New()
    do $$$AssertStatusOK(snapshot.%Save(), "a snapshot that changes nothing")
    do ##class(AdventDesk.Scenario.Rules).Road(snapshot, .plain)
    set trucks = 0, id = ""
    for {
        set id = $order(plain(id))
        quit:id=""
        set trucks = trucks + 1
    }
    do $$$AssertTrue(trucks > 0, "has the "_trucks_" trucks on the road")

    set tries = ##class(AdventDesk.Scenario.Rules).#TRIES
    set %AdventDeskScenarioFails = tries - 1, error = ""
    try {
        do ##class(AdventDesk.Scenario.Rules).Road(snapshot, .there)
    } catch ex {
        set error = ex.DisplayString()
    }
    set again = 0, id = ""
    for {
        set id = $order(there(id))
        quit:id=""
        set again = again + 1
    }
    do $$$AssertEquals(error_"|"_again_"|"_%AdventDeskScenarioFails, "|"_trucks_"|0", "after "_(tries - 1)_" failures of the engine the query is answered: the same "_trucks_" trucks")

    set %AdventDeskScenarioFails = tries, error = ""
    try {
        do ##class(AdventDesk.Scenario.Rules).Road(snapshot, .there)
    } catch ex {
        set error = ex.DisplayString()
    }
    do $$$AssertTrue(error [ "a failure of the test", "a query that fails every time fails the rule with its error: "_error)
    kill %AdventDeskScenarioFails

    // Another error is not asked again
    set error = "", started = $zhorolog
    try {
        set rs = ##class(AdventDesk.Scenario.Rules).Ask(snapshot, "SELECT nothing FROM No_Such.Table", [])
        if rs.%SQLCODE < 0 set error = "SQLCODE "_rs.%SQLCODE
    } catch ex {
        set error = ex.DisplayString()
    }
    do $$$AssertTrue((error '= "") && (($zhorolog - started) < 1), "an error of the query itself goes on at once: "_$extract(error, 1, 120))
    do ##class(AdventDesk.Scenario.Desk).Drop(snapshot)
}

}
