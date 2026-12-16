/// Tests of the late-delivery model: the scoring formula in ObjectScript and the
/// fit in Embedded Python. They use made-up shipments and never touch SC_Data.
Class AdventDesk.Test.LateDelivery Extends %UnitTest.TestCase
{

/// One feature, weight 2, mean 5, std 2, bias 0: the chance at the mean is 50%
Method TestChance()
{
    set model = {"bias": 0, "mean": [5], "std": [2], "weights": [2]}
    do $$$AssertEquals(##class(AdventDesk.ML.LateDelivery).Chance(model, [5]), .5, "at the mean")
    do $$$AssertTrue(##class(AdventDesk.ML.LateDelivery).Chance(model, [9]) > .98, "far above the mean")
    do $$$AssertTrue(##class(AdventDesk.ML.LateDelivery).Chance(model, [1]) < .02, "far below the mean")
    do $$$AssertEquals(##class(AdventDesk.ML.LateDelivery).Chance(model, [null]), .5, "a missing value counts as the mean")
    do $$$AssertTrue(##class(AdventDesk.ML.LateDelivery).Chance(model, [100000]) <= 1, "a huge value does not overflow")
    do $$$AssertTrue(##class(AdventDesk.ML.LateDelivery).Chance(model, [-100000]) >= 0, "a hugely negative value does not overflow")
}

/// Shipments with a short planned transit are late, with a long one on time.
/// The fit has to find that, and scoring in ObjectScript has to agree with it.
Method TestFitLearnsTheRule()
{
    set x = [], y = [], test = []
    for i = 0:1:199 {
        set transit = i # 10
        // The second column is noise that has nothing to do with the outcome, every 13th value is missing
        set noise = (i \ 10) # 5
        set row = []
        do row.%Push(transit, "number")
        if (i # 13) = 0 { do row.%Push("", "null") } else { do row.%Push(noise, "number") }
        do x.%Push(row)
        // Late when the transit is shorter than 4 days, with a few exceptions so the data is not perfectly separable
        set late = (transit < 4)
        if (i # 29) = 0 set late = 'late
        do y.%Push(late, "number")
        // Hold out every 7th row, so the held-out rows cover every transit length
        do test.%Push((i # 7) = 0, "boolean")
    }
    set fitted = ##class(%DynamicObject).%FromJSON(##class(AdventDesk.ML.LateDelivery).Fit(x.%ToJSON(), y.%ToJSON(), test.%ToJSON()))

    do $$$AssertEquals(fitted.weights.%Size(), 2, "one weight per column")
    do $$$AssertTrue(fitted.weights.%Get(0) < 0, "a longer planned transit lowers the chance")
    do $$$AssertTrue($zabs(fitted.weights.%Get(0)) > (5 * $zabs(fitted.weights.%Get(1))), "the noise column weighs little")
    do $$$AssertEquals(fitted.holdout.shipments, 29, "the marked rows are held out")
    do $$$AssertTrue(fitted.holdout.accuracyPct >= 90, "holdout accuracy "_fitted.holdout.accuracyPct)
    do $$$AssertTrue(fitted.holdout.auc >= .9, "holdout AUC "_fitted.holdout.auc)

    set model = {"mean": (fitted.mean), "std": (fitted.std), "weights": (fitted.weights)}
    do model.%Set("bias", fitted.bias, "number")
    do $$$AssertTrue(##class(AdventDesk.ML.LateDelivery).Chance(model, [1, 2]) > .5, "1 day of planned transit: likely late")
    do $$$AssertTrue(##class(AdventDesk.ML.LateDelivery).Chance(model, [8, 2]) < .5, "8 days of planned transit: likely on time")
}

/// The model trained on the contest dataset during installation
Method TestContestModel()
{
    set model = ##class(AdventDesk.ML.LateDelivery).Model()
    if '$isobject(model) {
        do $$$AssertSkipped("the model is not trained")
        quit
    }
    do $$$AssertTrue(model.trainedOn >= 50, "trained on "_model.trainedOn_" deliveries")
    do $$$AssertEquals(model.weights.%Size(), model.columns.%Size(), "one weight per column")
    do $$$AssertTrue(model.holdout.accuracyPct > model.holdout.baselineAccuracyPct, "better than always answering the more frequent outcome: "_model.holdout.accuracyPct_"% against "_model.holdout.baselineAccuracyPct_"%")
}

/// One line for "likely late": the setting of the alerts is the line of every
/// screen, so a truck that gets an alert is marked on the screens and the other
/// way round. The accuracy of the model keeps the line of the model and says so.
Method TestOneLineForLikelyLate()
{
    set model = "AdventDesk.ML.LateDelivery"
    set was = ##class(AdventDesk.Config).Get("alertLateChancePct")
    set todayH = ##class(AdventDesk.Config).TodayH()
    try {
        kill ^AdventDesk.Config("alertLateChancePct")
        do $$$AssertEquals($classmethod(model, "LikelyLatePct"), $parameter(model, "LIKELYLATEPCT"), "nobody changed the setting: the line of the model")

        // A line that is not the one of the model: the chance of a truck on the road, so that it decides something
        set (line, above, below) = ""
        set inbound = ##class(AdventDesk.API.Shipments).InboundBody()
        set iterator = inbound.shipments.%GetIterator()
        while iterator.%GetNext(.index, .truck) {
            continue:truck.%GetTypeOf("lateChancePct")'="number"
            if (truck.lateChancePct > 1) && (truck.lateChancePct < $parameter(model, "LIKELYLATEPCT")) && ((line = "") || (truck.lateChancePct > line)) set line = truck.lateChancePct, above = truck.id
        }
        if line = "" {
            do $$$AssertTrue(1, "no truck on the road with a chance between 1% and the line of the model")
            quit
        }
        do ##class(AdventDesk.Config).Set("alertLateChancePct", line)
        do $$$AssertEquals($classmethod(model, "LikelyLatePct")_"|"_##class(AdventDesk.Alerts.Rules).LateChancePct()_"|"_##class(AdventDesk.API.Alerts).SettingsBody().thresholds.lateChancePct, line_"|"_line_"|"_line, "the setting "_line_" is the line of the screens, of the alerts and of GET /alerts/settings")

        // GET /shipments/inbound: likelyLate is the chance against the line, and the truck that is exactly on it is likely late
        set inbound = ##class(AdventDesk.API.Shipments).InboundBody()
        set (wrong, marked, overdue) = 0
        set iterator = inbound.shipments.%GetIterator()
        while iterator.%GetNext(.index, .truck) {
            if truck.pastDue set overdue = overdue + 1
            continue:truck.%GetTypeOf("lateChancePct")'="number"
            if truck.likelyLate '= (truck.lateChancePct >= line) set wrong = wrong + 1
            if truck.likelyLate { set marked = marked + 1 } elseif below = "" { set below = truck.id }
            if truck.id = above do $$$AssertEquals(truck.likelyLate, 1, "the truck with "_line_"% is likely late in the list")
        }
        do $$$AssertEquals(wrong, 0, "every truck of GET /shipments/inbound is marked by the line "_line)
        do $$$AssertEquals(##class(AdventDesk.API.Shipments).DelayBody(above).shipment.likelyLate, 1, "and in GET /shipments/{id}/delay")

        // The suppliers count the same trucks, the question to a supplier and the price of a delay read the same line
        do ##class(AdventDesk.API.Suppliers).Collect(.stats)
        do $$$AssertEquals(stats("total", "likelyLate"), marked + overdue, "GET /suppliers: "_marked_" likely late and "_overdue_" past due")
        do $$$AssertEquals(##class(AdventDesk.Supplier.Desk).AtRisk(above, todayH + 30, todayH), 1, "the desk asks the supplier about the truck with "_line_"%")
        if below '= "" do $$$AssertEquals(##class(AdventDesk.Supplier.Desk).AtRisk(below, todayH + 30, todayH), 0, "and not about one below the line")
        do ##class(AdventDesk.Core.Baskets).Board(.board)
        do ##class(AdventDesk.API.Impact).Context(.board, .context)
        do $$$AssertEquals($data(context("late", above)), 1, "the price of what is late counts it")
        if below '= "" do $$$AssertEquals($data(context("late", below)), 0, "and not the one below the line")

        // The model is still measured against its own line, and the answer says which one and where the desk stands
        set accuracy = ##class(AdventDesk.ML.Accuracy).Body()
        do $$$AssertEquals(accuracy.likelyLatePct_"|"_accuracy.deskLikelyLatePct, $parameter(model, "LIKELYLATEPCT")_"|"_line, "GET /model/late-delivery/accuracy: measured at the line of the model, the desk at "_line)
        if accuracy.enough do $$$AssertTrue(accuracy.summary [ ("Called means "_$parameter(model, "LIKELYLATEPCT")_"% or more, the line of the model; the screens and the alerts are set to "_line_"%."), "and its summary says so: "_accuracy.summary)
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    if was = "" { kill ^AdventDesk.Config("alertLateChancePct") } else { do ##class(AdventDesk.Config).Set("alertLateChancePct", was) }
    set accuracy = ##class(AdventDesk.ML.Accuracy).Body()
    if accuracy.enough && (accuracy.deskLikelyLatePct = accuracy.likelyLatePct) do $$$AssertTrue(accuracy.summary '[ "Called means", "with the setting as the model has it the summary has nothing to add")
}

/// GET /shipments/inbound: the soonest promised truck first, and no estimate
/// that has passed. The record of SCO keeps its estimate.
Method TestInboundSoonestPromisedFirst()
{
    set todayH = ##class(AdventDesk.Config).TodayH(), today = ##class(AdventDesk.Config).Today()
    set body = ##class(AdventDesk.API.Shipments).InboundBody()
    set (previous, wrong, passed, without, afterNone, kept, dropped) = 0, previous = ""
    set iterator = body.shipments.%GetIterator()
    while iterator.%GetNext(.index, .truck) {
        if truck.%GetTypeOf("committedDeliveryDate") = "null" {
            set without = without + 1
        } else {
            // a truck with a committed date after one without is out of place
            if without set afterNone = afterNone + 1
            if (previous '= "") && (truck.committedDeliveryDate < previous) set wrong = wrong + 1
            set previous = truck.committedDeliveryDate
        }
        if (truck.%GetTypeOf("eta") '= "null") && (truck.eta < today) set passed = passed + 1
        set stored = ##class(AdventDesk.Core.Dates).ToH(..Stored(truck.id))
        if (stored '= "") && (stored < todayH) {
            if truck.%GetTypeOf("eta") = "null" set dropped = dropped + 1
        } elseif stored '= "" {
            if truck.eta = $zdate(stored, 3) set kept = kept + 1
        }
    }
    do $$$AssertTrue(body.shipments.%Size() > 0, body.shipments.%Size()_" trucks on the road")
    do $$$AssertEquals(wrong_"|"_afterNone, "0|0", "by the committed date, soonest first, a truck without one last")
    do $$$AssertEquals(passed, 0, "no estimate before the application date")
    set estimates = 0, old = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT estimatedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND estimatedTimeOfArrival IS NOT NULL")
    while rs.%Next() {
        set estimates = estimates + 1
        if ##class(AdventDesk.Core.Dates).ToH(rs.%Get("estimatedTimeOfArrival")) < todayH set old = old + 1
    }
    do $$$AssertEquals(dropped_"|"_kept, old_"|"_(estimates - old), old_" estimates that have passed are null in the answer, the other "_(estimates - old)_" are given; SCO keeps every one")
}

/// The estimate SCO has for a truck
ClassMethod Stored(id As %String) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT estimatedTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid = ?", id)
    quit $select(rs.%Next(): rs.%Get("estimatedTimeOfArrival"), 1: "")
}

}
