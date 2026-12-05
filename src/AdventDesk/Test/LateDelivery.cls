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

}
