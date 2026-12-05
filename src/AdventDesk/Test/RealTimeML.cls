/// Tests of the real-time IntegratedML utility (AdventDesk.RealTimeML) and of the
/// PMML import that turns the late-delivery model into an IntegratedML model.
Class AdventDesk.Test.RealTimeML Extends %UnitTest.TestCase
{

/// Names from settings go into SQL text, so only plain names are let through
Method TestNames()
{
    for name = "LateDelivery", "AdventDesk_ML.ShipmentFeatures", "shipmentId", "_private", "%Dictionary.ClassDefinition" {
        do $$$AssertTrue(##class(AdventDesk.RealTimeML.Engine).IsName(name), name_" is a name")
    }
    for name = "", "1abc", "a b", "t; DROP TABLE x", "a'b", "a--b", "a)", "SC_Data.SupplyShipment WHERE 1=1" {
        do $$$AssertTrue('##class(AdventDesk.RealTimeML.Engine).IsName(name), "'"_name_"' is not a name")
    }
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Engine).Literal("1"), "'1'", "a value as a literal")
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Engine).Literal("it's"), "'it''s'", "a quote is doubled")

    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Engine).TableOf("SELECT * FROM  AdventDesk_ML . ShipmentFeatures"), "AdventDesk_ML.ShipmentFeatures", "the table of a training query")
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Engine).TableOf("select a, b from Sales.Orders"), "Sales.Orders", "lower case keywords")
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Engine).TableOf("SELECT * FROM A JOIN B ON A.x = B.x"), "", "more than one table: no single source")
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Engine).TableOf(""), "", "no query")
}

/// Wrong settings give an error status, not an exception and not a query
Method TestWrongSettings()
{
    do $$$AssertStatusNotOK(##class(AdventDesk.RealTimeML.Engine).Ask("NoSuchModel", "x", "id", "1", "", .result), "a model that does not exist")
    do $$$AssertStatusNotOK(##class(AdventDesk.RealTimeML.Engine).Ask("bad name", "x", "id", "1", "", .result), "a model name that is not a name")
    do $$$AssertStatusNotOK(##class(AdventDesk.RealTimeML.Engine).Keep("bad table", "m", "k", "t", 1, .5), "a result table that is not a name")
    do $$$AssertStatusNotOK(##class(AdventDesk.RealTimeML.Engine).Waiting("NoSuchModel", "id", "", "", "", 0, .keys), "waiting records of a model that does not exist")
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Functions).MLProbability("NoSuchModel", "x", "id"), "", "a rule gets an empty value, not an error")
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Functions).MLPredict("NoSuchModel", "x", "id"), "", "the same for a prediction")
}

/// An answer is kept once per model and record, and a later answer replaces it.
/// Runs in a transaction that is rolled back, so the table is left as it was.
Method TestKeepReplaces()
{
    tstart
    try {
        do $$$AssertStatusOK(##class(AdventDesk.RealTimeML.Engine).Keep(, "UnitTestModel", "record-1", "UnitTestModel_t1", 0, .25), "first answer")
        do $$$AssertTrue(##class(AdventDesk.RealTimeML.Engine).Kept("UnitTestModel", "record-1", .answer), "it is kept")
        do $$$AssertEquals(answer("probability"), .25, "probability")
        do $$$AssertEquals(answer("trainedModel"), "UnitTestModel_t1", "trained version")

        do $$$AssertStatusOK(##class(AdventDesk.RealTimeML.Engine).Keep(, "UnitTestModel", "record-1", "UnitTestModel_t2", 1, .75), "second answer about the same record")
        do $$$AssertTrue(##class(AdventDesk.RealTimeML.Engine).Kept("UnitTestModel", "record-1", .answer), "still kept")
        do $$$AssertEquals(answer("probability"), .75, "the later answer wins")
        do $$$AssertEquals(answer("predicted"), 1, "prediction")
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS answers FROM AdventDesk_RealTimeML.Score WHERE model = 'UnitTestModel'")
        do $$$AssertTrue(rs.%Next() && (rs.%Get("answers") = 1), "one row per model and record")
        do $$$AssertTrue('##class(AdventDesk.RealTimeML.Engine).Kept("UnitTestModel", "record-2", .answer), "nothing kept about another record")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no exception")
    }
    trollback
}

/// Numbers in the PMML file are plain decimals with a leading zero
Method TestNumber()
{
    do $$$AssertEquals(##class(AdventDesk.ML.LateDelivery).Number(.5), "0.5")
    do $$$AssertEquals(##class(AdventDesk.ML.LateDelivery).Number(-.25), "-0.25")
    do $$$AssertEquals(##class(AdventDesk.ML.LateDelivery).Number(3), "3.0")
    do $$$AssertEquals(##class(AdventDesk.ML.LateDelivery).Number(0), "0.0")
    do $$$AssertEquals(##class(AdventDesk.ML.LateDelivery).Number(-.000080192945342), "-0.000080192945342")
}

/// The fit works on standardised columns, PMML on the columns as they are.
/// One number, one supplier, one carrier: weight 8 on a column with mean 2 and
/// deviation 4 becomes coefficient 2, and the means move into the intercept:
/// 1 - 2*2 - 2*0.5 + 2*0.5 = -3.
Method TestPmml()
{
    set model = {"bias": 1, "mean": [2, 0.5, 0.5], "std": [4, 0.5, 0.5], "weights": [8, 1, -1], "layout": {"numeric": ["transit"], "suppliers": ["S&1"], "carriers": ["C1"]}}
    set pmml = ##class(AdventDesk.ML.LateDelivery).Pmml(model)

    do $$$AssertTrue(pmml [ "<NumericPredictor name=""transit"" coefficient=""2.0""/>", "numeric weight divided by the deviation")
    do $$$AssertTrue(pmml [ "<RegressionTable intercept=""-3.0"" targetCategory=""1"">", "means moved into the intercept")
    do $$$AssertTrue(pmml [ "<CategoricalPredictor name=""supplierId"" value=""S&amp;1"" coefficient=""2.0""/>", "supplier as a categorical predictor, escaped for XML")
    do $$$AssertTrue(pmml [ "<CategoricalPredictor name=""carrierId"" value=""C1"" coefficient=""-2.0""/>", "carrier as a categorical predictor")
    do $$$AssertTrue(pmml [ "<MiningField name=""transit"" missingValueReplacement=""2.0""/>", "a missing number counts as the mean")
    do $$$AssertTrue(pmml [ "<Value value=""0""/><Value value=""1""/>", "on time is listed first")

    do $$$AssertStatusOK(##class(%XML.TextReader).ParseString(pmml, .reader), "the document is well-formed XML")

    // The same shipment through both formulas: 6 days of transit, supplier S&1, another carrier
    set z = -3 + (2 * 6) + 2
    set features = [6, 1, 0]
    do $$$AssertTrue($zabs(##class(AdventDesk.ML.LateDelivery).Chance(model, features) - (1 / (1 + $zexp(-z)))) < 1E-12, "the PMML coefficients give the chance of the fitted model")
}

/// The model of the installation, as IntegratedML sees it: PROBABILITY() in SQL
/// gives the chance of the fitted model for every shipment on the road, and the
/// rule function gives the same number.
Method TestContestModelInIntegratedML()
{
    set model = ##class(AdventDesk.ML.LateDelivery).Model()
    if '$isobject(model) || 'model.integratedML {
        do $$$AssertSkipped("the model is not trained or not imported into IntegratedML")
        quit
    }
    do $$$AssertStatusOK(##class(AdventDesk.RealTimeML.Engine).Describe("latedelivery", .info), "IRIS knows the model, whatever the case of the name")
    do $$$AssertEquals(info("model"), "LateDelivery", "model name")
    do $$$AssertEquals($zconvert(info("predicting"), "L"), "late", "target column")
    do $$$AssertEquals(info("table"), "AdventDesk_ML.ShipmentFeatures", "the table it was created on")
    do $$$AssertEquals(info("trainedModel"), model.trainedModel, "the trained version in use is the one the installer imported")

    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT f.*, PROBABILITY(LateDelivery FOR '1') AS chance, PREDICT(LateDelivery) AS predicted FROM AdventDesk_ML.ShipmentFeatures f WHERE status = 'Shipped' AND late IS NULL AND lineCount > 0")
    do $$$AssertTrue(rs.%SQLCODE >= 0, "PROBABILITY() runs: "_rs.%Message)
    set rows = 0, worst = 0, wrong = 0, sample = ""
    while rs.%Next() {
        set expected = ##class(AdventDesk.ML.LateDelivery).Chance(model, ##class(AdventDesk.ML.LateDelivery).Features(model.layout, rs))
        set difference = $zabs(expected - rs.%Get("chance")), rows = rows + 1
        if difference > worst set worst = difference
        if rs.%Get("predicted") '= (expected >= .5) set wrong = wrong + 1
        if sample = "" set sample = rs.%Get("shipmentId"), sampleChance = rs.%Get("chance"), samplePredicted = rs.%Get("predicted")
    }
    if rows = 0 {
        do $$$AssertSkipped("no shipment is on the road")
        quit
    }
    do $$$AssertTrue(worst < 1E-9, "PROBABILITY() equals the fitted model on "_rows_" shipments, largest difference "_worst)
    do $$$AssertEquals(wrong, 0, "PREDICT() says late exactly when the chance is 50% or more")

    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Functions).MLProbability("LateDelivery", sample, "shipmentId"), sampleChance, "MLProbability() for a rule or a transformation")
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Functions).MLPredict("LateDelivery", sample, "shipmentId"), samplePredicted, "MLPredict()")
    do $$$AssertEquals(##class(AdventDesk.RealTimeML.Functions).MLProbability("LateDelivery", "no-such-shipment", "shipmentId"), "", "a record that does not exist")
    do $$$AssertTrue($zabs(##class(AdventDesk.RealTimeML.Functions).MLProbability("LateDelivery", sample, "shipmentId", "0") - (1 - sampleChance)) < 1E-9, "the probability of the other value")
}

/// After the installation every shipment on the road has an answer from the
/// trained version in use, and the API reads the chance from it
Method TestEveryShipmentOnTheRoadIsScored()
{
    set model = ##class(AdventDesk.ML.LateDelivery).Model()
    if '$isobject(model) || 'model.integratedML {
        do $$$AssertSkipped("the model is not trained or not imported into IntegratedML")
        quit
    }
    // The production may be in the middle of a round: give it a few seconds
    for attempt = 1:1:20 {
        do $$$AssertStatusOK(##class(AdventDesk.RealTimeML.Engine).Waiting("LateDelivery", "shipmentId", ##class(AdventDesk.ML.LateDelivery).#FILTER, , , 0, .keys), "waiting records")
        quit:+$get(keys)=0
        hang 1
    }
    do $$$AssertEquals(+$get(keys), 0, "no shipment on the road waits for a chance")

    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 shipmentId FROM AdventDesk_ML.ShipmentFeatures WHERE status = 'Shipped' AND late IS NULL AND lineCount > 0 ORDER BY shipmentId")
    if 'rs.%Next() quit
    set shipment = rs.%Get("shipmentId")
    do $$$AssertTrue(##class(AdventDesk.RealTimeML.Engine).Kept("LateDelivery", shipment, .answer), "an answer is kept for a shipment")
    do $$$AssertEquals(answer("trainedModel"), model.trainedModel, "it comes from the trained version in use")
    do $$$AssertEquals(##class(AdventDesk.ML.LateDelivery).ChancePct(shipment), +$fnumber(answer("probability") * 100, "", 0), "the API reads the chance from it")
}

/// The service and the operation are in the SCO production, with the settings of the model
Method TestProductionItems()
{
    set name = ##class(AdventDesk.Setup.Production).Name()
    if name = "" {
        do $$$AssertSkipped("the namespace has no production")
        quit
    }
    set production = ##class(Ens.Config.Production).%OpenId(name)
    set operation = production.FindItemByConfigName(##class(AdventDesk.Setup.Production).#OPERATION)
    set service = production.FindItemByConfigName(##class(AdventDesk.Setup.Production).#SERVICE)
    do $$$AssertTrue($isobject(operation), "the scoring operation is in "_name)
    do $$$AssertTrue($isobject(service), "the watching service is in "_name)
    if '$isobject(operation) || '$isobject(service) quit
    do $$$AssertEquals(operation.ClassName, "AdventDesk.RealTimeML.ScoreOperation")
    do $$$AssertEquals(service.ClassName, "AdventDesk.RealTimeML.NewRecordService")
    do $$$AssertEquals(##class(Ens.Director).GetItemSettingValue(operation.Name, "Host", "Model", .sc), "LateDelivery", "the operation asks the late-delivery model")
    do $$$AssertEquals(##class(Ens.Director).GetItemSettingValue(operation.Name, "Host", "KeyColumn", .sc), "shipmentId", "by shipment id")
    do $$$AssertEquals(##class(Ens.Director).GetItemSettingValue(service.Name, "Host", "TargetConfigName", .sc), operation.Name, "the service sends to the operation")
}

}
