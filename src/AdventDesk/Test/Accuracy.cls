/// Tests of the comparison of the late-delivery model with what happened
/// (AdventDesk.ML.Accuracy). The first ones use made-up deliveries, the last one
/// reads the deliveries of the stack and writes nothing.
Class AdventDesk.Test.Accuracy Extends %UnitTest.TestCase
{

/// The first made-up day, 2026-11-20
Parameter DAY0 = 67894;

/// Made-up deliveries: perDay of them on each of days days, one feature (a transit
/// of 0 to 9 days). A short transit arrives late, and from day flip on it is the
/// other way round.
ClassMethod Made(Output rows, days As %Integer, perDay As %Integer = 10, flip As %Integer = 0)
{
    kill rows
    set rows = 0
    for day = 1:1:days {
        for i = 0:1:perDay - 1 {
            set transit = i # 10
            set late = (transit < 4)
            if flip && (day >= flip) set late = 'late
            set rows = rows + 1
            set rows(rows) = $listbuild(..#DAY0 + day, late, "made-"_day_"-"_i)
            set rows(rows, "x") = [(transit)]
        }
    }
}

/// A day is judged by a fit that has seen only the days before it. On the day the
/// rule turns round the replay is still wrong the old way, and it must be: a fit
/// that had seen that day would have called it right.
Method TestReplayNeverLooksAhead()
{
    do ..Made(.rows, 20, 10, 15)
    do ##class(AdventDesk.ML.Accuracy).Replay(.rows, ..#DAY0 + 3, ..#DAY0 + 20, .chance, .replay)

    // Days 1 and 2 are before the period, days 3 to 5 have fewer than 50 earlier deliveries
    set early = 0
    for n = 1:1:50 { set early = early + $data(chance(n)) }
    do $$$AssertEquals(early, 0, "no chance for a day with fewer than 50 earlier deliveries")
    do $$$AssertEquals(replay("fits"), 15, "days 6 to 20 are replayed")
    do $$$AssertEquals(replay("least"), 50, "the first fit learned from 50 deliveries")
    do $$$AssertEquals(replay("most"), 190, "the last one from 190")

    // Day 14, the old rule still holds: the short transits are called
    set right = 0
    for n = 131:1:140 { set right = right + ((chance(n) >= .5) = $list(rows(n), 2)) }
    do $$$AssertEquals(right, 10, "day 14 is called right")
    // Day 15, the rule has turned round and the fit could not know
    set right = 0, oldWay = 0
    for n = 141:1:150 {
        set right = right + ((chance(n) >= .5) = $list(rows(n), 2))
        set oldWay = oldWay + ((chance(n) >= .5) = ((n - 141) < 4))
    }
    do $$$AssertEquals(right, 0, "day 15 is called wrong in every delivery")
    do $$$AssertEquals(oldWay, 10, "because it is called by the rule of the days before")
}

/// Deliveries that all ended the same way teach nothing, no day is replayed
Method TestReplayNeedsBothOutcomes()
{
    do ..Made(.rows, 10)
    for n = 1:1:rows { set $list(rows(n), 2) = 0 }
    do ##class(AdventDesk.ML.Accuracy).Replay(.rows, ..#DAY0 + 1, ..#DAY0 + 10, .chance, .replay)
    do $$$AssertEquals(replay("fits"), 0, "nothing replayed")
    do $$$AssertEquals($data(chance), 0, "and no chance given")
}

/// The chances the desk kept are used when there are enough of them, and the
/// figures are plain counts of them
Method TestKeptChances()
{
    // 40 deliveries on the 4 days of the period, 10 a day; 4 of 10 are late
    do ..Made(.rows, 4)
    // The desk kept a chance for the first 8 of each day
    for day = 1:1:4 {
        for i = 0:1:7 {
            // Late ones are transits 0 to 3. Called: transits 0 to 4, so one call a day is wrong,
            // and on day 4 transit 0 is missed
            set value = $select(i < 3: .9, i < 5: .6, 1: .1)
            if (day = 4) && (i = 0) set value = .3
            set kept("made-"_day_"-"_i) = value
        }
    }
    // A chance for a truck that is still on the road changes nothing
    set kept("on-the-road") = .99
    set body = ##class(AdventDesk.ML.Accuracy).Compare(.rows, .kept, 1, ..#DAY0 + 1, ..#DAY0 + 7, 30)

    do $$$AssertEquals(body.basis.kind, "live", "the kept chances are the sample")
    do $$$AssertEquals(body.delivered, 40, "40 deliveries in the period")
    do $$$AssertEquals(body.basis.rows, 32, "32 of them compared")
    do $$$AssertEquals(body.basis.leftOut, 8, "8 without a kept chance are left out")
    do $$$AssertTrue(body.basis.text [ "8 deliveries of the period have no kept chance", "and the words say so: "_body.basis.text)
    do $$$AssertEquals(body.basis.from_" "_body.basis.to, "2026-11-21 2026-11-24", "the days of the compared deliveries")
    do $$$AssertEquals(body.enough, 1, "enough to judge")
    do $$$AssertEquals(body.%GetTypeOf("reason"), "null", "no reason then")
    do $$$AssertEquals(body.overall.%ToJSON(), {"shipments": 32, "late": 16, "latePct": 50}.%ToJSON(), "overall")
    do $$$AssertEquals(body.called.%ToJSON(), {"shipments": 19, "late": 15, "latePct": 78.9}.%ToJSON(), "called likely late")
    do $$$AssertEquals(body.notCalled.%ToJSON(), {"shipments": 13, "late": 1, "latePct": 7.7}.%ToJSON(), "not called")
    do $$$AssertEquals(body.bands.%Size(), 4, "four bands")
    do $$$AssertEquals(body.bands.%Get(0).%ToJSON(), {"fromPct": 0, "toPct": 24, "shipments": 12, "chancePct": 10, "late": 0, "latePct": 0}.%ToJSON(), "0 to 24%")
    do $$$AssertEquals(body.bands.%Get(1).%ToJSON(), {"fromPct": 25, "toPct": 49, "shipments": 1, "chancePct": 30, "late": 1, "latePct": 100}.%ToJSON(), "25 to 49%")
    do $$$AssertEquals(body.bands.%Get(2).%ToJSON(), {"fromPct": 50, "toPct": 74, "shipments": 8, "chancePct": 60, "late": 4, "latePct": 50}.%ToJSON(), "50 to 74%")
    do $$$AssertEquals(body.bands.%Get(3).%ToJSON(), {"fromPct": 75, "toPct": 100, "shipments": 11, "chancePct": 90, "late": 11, "latePct": 100}.%ToJSON(), "75 to 100%")
    do $$$AssertEquals(body.summary, "Nov 21 to Nov 24: the model called 19 of 32 deliveries likely late, and 15 of them were late (78.9%). Of the 13 it did not call, 1 was late (7.7%). Overall 50% arrived late.", "the sentence")
}

/// A chance counts as "likely late" the way the desk shows it: rounded to a whole percent
Method TestCalledAsTheDeskShowsIt()
{
    set rows = 2, rows(1) = $listbuild(..#DAY0, 1, "a"), rows(2) = $listbuild(..#DAY0, 0, "b")
    set chance(1) = .495, chance(2) = .494
    do ##class(AdventDesk.ML.Accuracy).Tally(.rows, .chance, .tally)
    do $$$AssertEquals(tally("called"), 1, "49.5% shows as 50% and is called, 49.4% is not")
    do $$$AssertEquals(tally("band", 3)_" "_tally("band", 2), "1 1", "and they fall into the bands on both sides of the mark")
}

/// Too few deliveries to compare: the answer says so and gives no figures
Method TestTooFew()
{
    // 12 deliveries, a kept chance for 5 of them, and no earlier days to replay from
    do ..Made(.rows, 2, 6)
    for i = 0:1:4 { set kept("made-1-"_i) = .8 }
    set body = ##class(AdventDesk.ML.Accuracy).Compare(.rows, .kept, 1, ..#DAY0 + 1, ..#DAY0 + 7, 30)
    do $$$AssertEquals(body.enough, 0, "not enough")
    do $$$AssertEquals(body.basis.kind, "replay", "five kept chances are too few, the days are replayed")
    do $$$AssertEquals(body.basis.rows, 0, "and nothing can be replayed either")
    do $$$AssertEquals(body.basis.leftOut, 12, "all 12 are left out")
    do $$$AssertTrue(body.basis.text [ "only 5 of these deliveries", "the words: "_body.basis.text)
    do $$$AssertEquals(body.reason, "None of the 12 deliveries of Nov 21 to Nov 27 can be compared honestly. Below 30 the percentages would mean nothing.", "the reason")
    do $$$AssertEquals(body.%GetTypeOf("overall")_" "_body.%GetTypeOf("called")_" "_body.%GetTypeOf("notCalled"), "null null null", "no figures")
    do $$$AssertEquals(body.bands.%Size(), 0, "no bands")
    do $$$AssertEquals(body.basis.%GetTypeOf("from")_" "_body.basis.%GetTypeOf("to"), "null null", "and no days of a sample")

    // Nothing arrived at all
    kill rows, kept
    set rows = 0
    set body = ##class(AdventDesk.ML.Accuracy).Compare(.rows, .kept, 1, ..#DAY0 + 1, ..#DAY0 + 7, 30)
    do $$$AssertEquals(body.basis.kind, "none", "nothing to compare")
    do $$$AssertEquals(body.enough, 0, "not enough")
    do $$$AssertEquals(body.reason, "No delivery arrived from Nov 21 to Nov 27, so there is nothing to compare.", "the reason")
}

/// The deliveries of the stack: the figures add up, and a feature row is the one
/// the model itself makes of the shipment
Method TestContestData()
{
    set model = ##class(AdventDesk.ML.LateDelivery).Model()
    if '$isobject(model) {
        do $$$AssertSkipped("the model is not trained")
        quit
    }
    do ##class(AdventDesk.ML.Accuracy).Load(.rows)
    do $$$AssertEquals(rows, model.trainedOn, "every delivery the model was trained on is there: "_rows)
    set same = 0, checked = 0
    for n = 1:37:rows {
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT * FROM AdventDesk_ML.ShipmentFeatures WHERE shipmentId = ?", $list(rows(n), 3))
        if 'rs.%Next() continue
        set checked = checked + 1
        set same = same + (##class(AdventDesk.ML.LateDelivery).Features(model.layout, rs).%ToJSON() = rows(n, "x").%ToJSON())
    }
    do $$$AssertTrue((checked > 0) && (same = checked), "the feature rows are the model's own: "_same_" of "_checked)

    set body = ##class(AdventDesk.ML.Accuracy).Body()
    do $$$AssertEquals(body.weeks, 1, "a week when none is named")
    do $$$AssertEquals(body.period.to, $zdate(##class(AdventDesk.Config).ActualTodayH(), 3), "up to today")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.SupplyShipment WHERE status = 'Delivered' AND actualTimeOfArrival >= ? AND actualTimeOfArrival < ?", body.period.from_" 00:00:00", $zdate($zdateh(body.period.to, 3) + 1, 3)_" 00:00:00")
    do rs.%Next()
    do $$$AssertEquals(body.delivered, rs.%Get("n"), "the deliveries of the period: "_body.delivered)
    do $$$AssertEquals(body.basis.rows + body.basis.leftOut, body.delivered, "compared and left out make the deliveries")
    do $$$AssertTrue(body.basis.text '= "", "the sample in words: "_body.basis.text)
    if body.enough {
        do $$$AssertEquals(body.overall.shipments, body.basis.rows, "the figures are about the compared deliveries: "_body.basis.rows)
        do $$$AssertEquals(body.called.shipments + body.notCalled.shipments, body.overall.shipments, "called and not called make all")
        do $$$AssertEquals(body.called.late + body.notCalled.late, body.overall.late, "and so do their late ones")
        set shipments = 0, late = 0
        for b = 0:1:3 { set shipments = shipments + body.bands.%Get(b).shipments, late = late + body.bands.%Get(b).late }
        do $$$AssertEquals(shipments_" "_late, body.overall.shipments_" "_body.overall.late, "the bands make all")
        do $$$AssertEquals(body.bands.%Get(2).shipments + body.bands.%Get(3).shipments, body.called.shipments, "the two upper bands are the called ones")
        do $$$AssertTrue(body.summary [ ("called "_$fnumber(body.called.shipments, ",")_" of "), "the sentence: "_body.summary)
    } else {
        do $$$AssertTrue(body.reason '= "", "not enough, and it says why: "_body.reason)
    }

    // With a bar nothing reaches there are no figures
    set body = ##class(AdventDesk.ML.Accuracy).Body(1, 1000000)
    do $$$AssertEquals(body.enough, 0, "not enough under a bar of a million")
    do $$$AssertEquals(body.%GetTypeOf("overall"), "null", "and no figures")
    do $$$AssertTrue(body.summary [ "Too early to judge the model", "the sentence: "_body.summary)
}

}
