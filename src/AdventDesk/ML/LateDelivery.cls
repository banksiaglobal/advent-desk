/// The late-delivery model: the chance that a supply shipment on the road arrives
/// after its committed delivery date.
/// 
/// IntegratedML cannot train in the SCO Community image (no AutoML provider), but it
/// can import a model. So the model is a logistic regression fitted in Embedded
/// Python with numpy, which the image already has, then written as PMML and
/// imported as the IntegratedML model "LateDelivery" through the PMML provider.
/// From there on it is asked in SQL like any IntegratedML model:
/// 
///   SELECT PROBABILITY(LateDelivery FOR '1') FROM AdventDesk_ML.ShipmentFeatures WHERE shipmentId = ?
/// 
/// Shipments are scored by the real-time IntegratedML utility (AdventDesk.RealTimeML):
/// a service in the SCO production sends every shipment on the road that has no
/// answer yet to a scoring operation, and the answer is kept in
/// AdventDesk_RealTimeML.Score. The fitted numbers are also kept as JSON in
/// ^AdventDesk.ML, and Chance() scores with them in ObjectScript when the import
/// is not available.
Class AdventDesk.ML.LateDelivery
{

/// Name of the model, also the name of the IntegratedML model
Parameter NAME = "LateDelivery";

Parameter PROVIDER = "IntegratedML, PMML import of a logistic regression fitted in Embedded Python (numpy)";

/// Provider reported when the PMML import failed and scoring falls back to ObjectScript
Parameter FALLBACKPROVIDER = "Embedded Python (numpy logistic regression)";

/// The view the model learns from and scores
Parameter TABLE = "AdventDesk_ML.ShipmentFeatures";

/// Key of a shipment in the view
Parameter KEYCOLUMN = "shipmentId";

/// The target value whose probability is the chance of a late arrival
Parameter LATEVALUE = 1;

/// The shipments that get a chance: on the road, with their lines already there
Parameter FILTER = "status = 'Shipped' AND late IS NULL AND lineCount > 0";

/// Version marker of answers given by the ObjectScript fallback
Parameter FALLBACKVERSION = "objectscript";

/// The line of the model itself: the chance, percent, at or above which it
/// says "late" rather than "on time". The desk starts from it (LikelyLatePct()),
/// and the accuracy of the model is always measured against it (ML/Accuracy)
Parameter LIKELYLATEPCT = 50;

/// Numeric features, columns of the view AdventDesk_ML.ShipmentFeatures
Parameter NUMERIC = "plannedTransitDays,etaVsCommittedDays,committedVsRequestedDays,lineCount,quantity";

/// The one line of "likely late", percent: a truck on the road with this chance of
/// a late arrival or more is likely late on every screen (the inbound list, the
/// baskets, the suppliers, the calendar, the price of a delay, the advice of an
/// issue, the question to a supplier) and gets its alert. It is the setting
/// alertLateChancePct that PUT /alerts/settings changes, and the line of the
/// model (LIKELYLATEPCT) while nobody has changed it.
ClassMethod LikelyLatePct() As %Integer
{
    quit +##class(AdventDesk.Config).Get("alertLateChancePct", ..#LIKELYLATEPCT)
}

/// Trains the model when there is none yet, then makes sure every shipment on the
/// road has a chance from the current version of the model. The production is
/// given wait seconds to score them, what is left after that is scored here.
/// byProduction and direct say how many shipments each of the two scored.
ClassMethod Refresh(retrain As %Boolean = 0, wait As %Integer = 30, Output byProduction As %Integer, Output direct As %Integer) As %Status
{
    set sc = $$$OK, byProduction = 0, direct = 0
    try {
        // Also train when the stored model has not made it into IntegratedML: try the import again
        set model = ..Model()
        if retrain || '$isobject(model) || 'model.integratedML $$$ThrowOnError(..Train())
        $$$ThrowOnError(..Settle(wait, .byProduction, .direct))
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Waits until the production has scored the shipments on the road, at most wait
/// seconds, then scores the rest directly.
ClassMethod Settle(wait As %Integer = 30, Output byProduction As %Integer, Output direct As %Integer) As %Status
{
    set byProduction = 0, direct = 0
    set model = ..Model()
    if '$isobject(model) quit $$$ERROR($$$GeneralError, "The late-delivery model is not trained")
    if 'model.integratedML quit ..Score(.direct)

    set sc = ##class(AdventDesk.RealTimeML.Engine).Waiting(..#NAME, ..#KEYCOLUMN, ..#FILTER, ..#TABLE, , 0, .keys)
    if $$$ISERR(sc) quit sc
    set waiting = +$get(keys), left = waiting
    if (waiting > 0) && ##class(AdventDesk.Setup.Production).IsScoring() {
        for second = 1:1:wait {
            hang 1
            set sc = ##class(AdventDesk.RealTimeML.Engine).Waiting(..#NAME, ..#KEYCOLUMN, ..#FILTER, ..#TABLE, , 0, .keys)
            quit:$$$ISERR(sc)
            set left = +$get(keys)
            quit:left=0
        }
        if $$$ISERR(sc) quit sc
    }
    set byProduction = waiting - left
    if left > 0 set sc = ..Score(.direct)
    quit sc
}

/// The stored model, "" when it has not been trained
ClassMethod Model() As %DynamicObject
{
    set json = $get(^AdventDesk.ML(..#NAME))
    if json = "" quit ""
    quit ##class(%DynamicObject).%FromJSON(json)
}

/// Fits the model on every delivered shipment. A fifth of them is first held out
/// to measure how well the model does on shipments it has not seen.
ClassMethod Train() As %Status
{
    set sc = $$$OK
    try {
        // Categories for the one-hot columns
        for column = "supplierId", "carrierId" {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT "_column_" AS category FROM AdventDesk_ML.ShipmentFeatures WHERE late IS NOT NULL AND "_column_" IS NOT NULL ORDER BY "_column)
            if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
            set categories(column) = []
            while rs.%Next() {
                do categories(column).%Push(rs.%Get("category"))
            }
        }
        set layout = {"numeric": [], "suppliers": (categories("supplierId")), "carriers": (categories("carrierId"))}
        for i = 1:1:$length(..#NUMERIC, ",") {
            do layout.numeric.%Push($piece(..#NUMERIC, ",", i))
        }

        set x = [], y = [], test = [], rows = 0
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT * FROM AdventDesk_ML.ShipmentFeatures WHERE late IS NOT NULL ORDER BY shipmentId")
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        while rs.%Next() {
            do x.%Push(..Features(layout, rs))
            do y.%Push(+rs.%Get("late"), "number")
            // Every fifth shipment is held out
            do test.%Push((rows # 5) = 0, "boolean")
            set rows = rows + 1
        }
        if rows < 50 throw ##class(%Exception.General).%New("LateDelivery", 5001, , "Not enough delivered shipments to train on: "_rows)

        set fitted = ##class(%DynamicObject).%FromJSON(..Fit(x.%ToJSON(), y.%ToJSON(), test.%ToJSON()))

        set model = {"name": (..#NAME), "provider": (..#PROVIDER), "trainedAt": ($zdatetime($ztimestamp, 3, 1)_"Z")}
        set model.trainedAt = $translate(model.trainedAt, " ", "T")
        do model.%Set("trainedOn", rows, "number")
        set model.layout = layout
        set model.columns = ..ColumnNames(layout)
        set model.mean = fitted.mean, model.std = fitted.std, model.weights = fitted.weights
        do model.%Set("bias", fitted.bias, "number")
        set model.holdout = fitted.holdout

        // Import into IntegratedML. When that fails the model still works, scored in ObjectScript.
        set published = ..Publish(model, .trainedModel)
        do model.%Set("integratedML", $$$ISOK(published), "boolean")
        if $$$ISOK(published) {
            set model.sqlModel = ..#NAME, model.trainedModel = trainedModel
        } else {
            set model.provider = ..#FALLBACKPROVIDER
            set model.importError = $system.Status.GetOneErrorText(published)
        }
        set ^AdventDesk.ML(..#NAME) = model.%ToJSON()
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Scores, without the production, every shipment on the road that has no chance
/// from the current version of the model, and keeps the chance in
/// AdventDesk_RealTimeML.Score. Asks IntegratedML, or computes the chance in
/// ObjectScript when the model could not be imported.
ClassMethod Score(Output scored As %Integer) As %Status
{
    set sc = $$$OK, scored = 0
    try {
        set model = ..Model()
        if '$isobject(model) throw ##class(%Exception.General).%New("LateDelivery", 5001, , "The model is not trained")
        if model.integratedML {
            $$$ThrowOnError(##class(AdventDesk.RealTimeML.Engine).ScoreWaiting(..#NAME, ..#KEYCOLUMN, ..#LATEVALUE, ..#FILTER, ..#TABLE, , .scored))
            quit
        }
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT * FROM "_..#TABLE_" WHERE "_..#FILTER)
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        while rs.%Next() {
            set chance = ..Chance(model, ..Features(model.layout, rs))
            $$$ThrowOnError(##class(AdventDesk.RealTimeML.Engine).Keep(, ..#NAME, rs.%Get(..#KEYCOLUMN), ..#FALLBACKVERSION, chance >= .5, +$fnumber(chance, "", 6)))
            set scored = scored + 1
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// The chance kept for a shipment, in percent, "" when there is none
ClassMethod ChancePct(shipmentId As %String) As %String
{
    if '##class(AdventDesk.RealTimeML.Engine).Kept(..#NAME, shipmentId, .answer) quit ""
    quit $select(answer("probability") = "": "", 1: +$fnumber(answer("probability") * 100, "", 0))
}

/// Imports the fitted model into IntegratedML through the PMML provider: writes
/// the PMML file, creates the model "LateDelivery" on the feature view when it is
/// not there, and trains it, which for this provider means "read the file".
/// Training again adds a new trained version and makes it the one in use.
ClassMethod Publish(model As %DynamicObject, Output trainedModel As %String) As %Status
{
    set sc = $$$OK, trainedModel = ""
    try {
        // Lower case: the USING clause of CREATE MODEL does not keep the case of the file name
        set file = ##class(%File).NormalizeFilename("advent-desk-"_$zconvert(..#NAME, "L")_".pmml", $system.Util.ManagerDirectory())
        set stream = ##class(%Stream.FileCharacter).%New()
        set stream.TranslateTable = "UTF8"
        $$$ThrowOnError(stream.LinkToFile(file))
        $$$ThrowOnError(stream.Write(..Pmml(model)))
        $$$ThrowOnError(stream.%Save())
        kill stream

        do ..Sql("SET ML CONFIGURATION %PMML")
        if $$$ISERR(##class(AdventDesk.RealTimeML.Engine).Describe(..#NAME, .info)) {
            do ..Sql("CREATE MODEL "_..#NAME_" PREDICTING (late) FROM "_..#TABLE_" USING {""file_name"":"""_$replace(file, "\", "\\")_"""}")
        }
        do ..Sql("TRAIN MODEL "_..#NAME)
        $$$ThrowOnError(##class(AdventDesk.RealTimeML.Engine).Describe(..#NAME, .info))
        set trainedModel = info("trainedModel")
        if trainedModel = "" throw ##class(%Exception.General).%New("LateDelivery", 5001, , "TRAIN MODEL left no trained model")
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

ClassMethod Sql(statement As %String) [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, statement)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message_" ["_statement_"]")
}

/// The fitted model as a PMML regression model. The fit works on standardised
/// columns, PMML on the columns of the view as they are, so every weight is
/// divided by the standard deviation of its column and the means move into the
/// intercept. The one-hot supplier and carrier columns become categorical predictors.
ClassMethod Pmml(model As %DynamicObject) As %String
{
    set numeric = model.layout.numeric.%Size(), suppliers = model.layout.suppliers.%Size()
    set intercept = model.bias, fields = "", mining = "", predictors = ""
    for i = 0:1:model.weights.%Size() - 1 {
        set coefficient = model.weights.%Get(i) / model.std.%Get(i)
        set intercept = intercept - (coefficient * model.mean.%Get(i))
        if i < numeric {
            set name = model.layout.numeric.%Get(i)
            set fields = fields_"    <DataField name="""_name_""" optype=""continuous"" dataType=""double""/>"_$char(10)
            // A missing number counts as the mean, as in the fit
            set mining = mining_"      <MiningField name="""_name_""" missingValueReplacement="""_..Number(model.mean.%Get(i))_"""/>"_$char(10)
            set predictors = predictors_"      <NumericPredictor name="""_name_""" coefficient="""_..Number(coefficient)_"""/>"_$char(10)
        } else {
            set field = $select(i < (numeric + suppliers): "supplierId", 1: "carrierId")
            set category = $select(i < (numeric + suppliers): model.layout.suppliers.%Get(i - numeric), 1: model.layout.carriers.%Get(i - numeric - suppliers))
            set predictors = predictors_"      <CategoricalPredictor name="""_field_""" value="""_$zconvert(category, "O", "XML")_""" coefficient="""_..Number(coefficient)_"""/>"_$char(10)
        }
    }
    for field = "supplierId", "carrierId" {
        set fields = fields_"    <DataField name="""_field_""" optype=""categorical"" dataType=""string""/>"_$char(10)
        set mining = mining_"      <MiningField name="""_field_"""/>"_$char(10)
    }

    set pmml = "<?xml version=""1.0"" encoding=""UTF-8""?>"_$char(10)
    set pmml = pmml_"<PMML version=""4.4"" xmlns=""http://www.dmg.org/PMML-4_4"">"_$char(10)
    set pmml = pmml_"  <Header description=""Advent Desk: chance that a supply shipment arrives after its committed date""/>"_$char(10)
    set pmml = pmml_"  <DataDictionary numberOfFields="""_(numeric + 3)_""">"_$char(10)_fields
    // The value that is listed first wins a tie, so "on time" comes first
    set pmml = pmml_"    <DataField name=""late"" optype=""categorical"" dataType=""integer""><Value value=""0""/><Value value=""1""/></DataField>"_$char(10)
    set pmml = pmml_"  </DataDictionary>"_$char(10)
    set pmml = pmml_"  <RegressionModel modelName="""_..#NAME_""" functionName=""classification"" normalizationMethod=""softmax"">"_$char(10)
    set pmml = pmml_"    <MiningSchema>"_$char(10)_mining_"      <MiningField name=""late"" usageType=""target""/>"_$char(10)_"    </MiningSchema>"_$char(10)
    set pmml = pmml_"    <RegressionTable intercept="""_..Number(intercept)_""" targetCategory=""1"">"_$char(10)_predictors_"    </RegressionTable>"_$char(10)
    set pmml = pmml_"    <RegressionTable intercept=""0"" targetCategory=""0""/>"_$char(10)
    set pmml = pmml_"  </RegressionModel>"_$char(10)_"</PMML>"_$char(10)
    quit pmml
}

/// A number for the PMML file: plain decimal notation with a leading zero
ClassMethod Number(value As %Numeric) As %String
{
    set text = $fnumber(value, "", 15)
    // Drop the zeros at the end, keep at least one digit after the point
    for {
        quit:$extract(text, *)'="0"
        quit:$extract(text, *-1)="."
        set text = $extract(text, 1, *-1)
    }
    quit text
}

/// Feature row for the model: numeric columns first, then one column per supplier
/// and per carrier. A missing number is sent as null and replaced by the column mean.
/// row is a row of the view, or anything else that answers %Get(column).
ClassMethod Features(layout As %DynamicObject, row As %RegisteredObject) As %DynamicArray
{
    set features = []
    set iterator = layout.numeric.%GetIterator()
    while iterator.%GetNext(.index, .column) {
        set value = row.%Get(column)
        if value = "" { do features.%Push("", "null") } else { do features.%Push(+value, "number") }
    }
    set iterator = layout.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .category) {
        do features.%Push($zconvert(row.%Get("supplierId"), "U") = $zconvert(category, "U"), "number")
    }
    set iterator = layout.carriers.%GetIterator()
    while iterator.%GetNext(.index, .category) {
        do features.%Push($zconvert(row.%Get("carrierId"), "U") = $zconvert(category, "U"), "number")
    }
    quit features
}

ClassMethod ColumnNames(layout As %DynamicObject) As %DynamicArray
{
    set names = []
    set iterator = layout.numeric.%GetIterator()
    while iterator.%GetNext(.index, .column) { do names.%Push(column) }
    set iterator = layout.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .category) { do names.%Push("supplier "_category) }
    set iterator = layout.carriers.%GetIterator()
    while iterator.%GetNext(.index, .category) { do names.%Push("carrier "_category) }
    quit names
}

/// Probability of a late arrival, 0 to 1, for one feature row
ClassMethod Chance(model As %DynamicObject, features As %DynamicArray) As %Numeric
{
    set z = model.bias
    for i = 0:1:features.%Size() - 1 {
        set value = features.%Get(i)
        if features.%GetTypeOf(i) = "null" set value = model.mean.%Get(i)
        set z = z + (model.weights.%Get(i) * ((value - model.mean.%Get(i)) / model.std.%Get(i)))
    }
    // Keep the exponent inside what $zexp accepts
    if z > 30 set z = 30
    if z < -30 set z = -30
    quit 1 / (1 + $zexp(-z))
}

/// Logistic regression with L2 regularisation, fitted by Newton's method.
/// x: JSON array of rows, y: JSON array of 0 and 1, test: JSON array of booleans
/// marking the rows that are held out for the quality check. Returns JSON with
/// mean, std, weights and bias fitted on every row, the holdout quality, and in
/// "held" the chance each held-out row got from the fit that has not seen it.
ClassMethod Fit(x As %String, y As %String, test As %String) As %String [ Language = python ]
{
    import json
    import numpy as np

    X = np.array(json.loads(x), dtype=float)
    Y = np.array(json.loads(y), dtype=float)
    held = np.array(json.loads(test), dtype=bool)

    def scale(rows):
        mean = np.nanmean(rows, axis=0)
        std = np.nanstd(rows, axis=0)
        std[std == 0] = 1.0
        return mean, std

    def design(rows, mean, std):
        filled = np.where(np.isnan(rows), mean, rows)
        return np.hstack([np.ones((len(rows), 1)), (filled - mean) / std])

    def sigmoid(z):
        return 1.0 / (1.0 + np.exp(-np.clip(z, -30.0, 30.0)))

    def train(A, target, l2=1.0):
        w = np.zeros(A.shape[1])
        penalty = np.eye(A.shape[1]) * l2
        penalty[0, 0] = 0.0

        def loss(v):
            z = A @ v
            return float(np.sum(np.logaddexp(0.0, z) - target * z) + 0.5 * v @ penalty @ v)

        for _ in range(200):
            p = sigmoid(A @ w)
            gradient = A.T @ (p - target) + penalty @ w
            hessian = (A.T * (p * (1.0 - p))) @ A + penalty
            step = np.linalg.solve(hessian, gradient)
            # A full Newton step can overshoot, so halve it until the loss goes down
            size, current = 1.0, loss(w)
            while loss(w - size * step) > current and size > 1e-8:
                size /= 2.0
            w = w - size * step
            if np.abs(size * step).max() < 1e-9:
                break
        return w

    def auc(target, p):
        order = np.argsort(p, kind="mergesort")
        ranks = np.empty(len(p))
        i = 0
        while i < len(p):
            j = i
            while j + 1 < len(p) and p[order[j + 1]] == p[order[i]]:
                j += 1
            ranks[order[i:j + 1]] = (i + j) / 2.0 + 1.0
            i = j + 1
        positive = target == 1
        n1 = positive.sum()
        n0 = len(target) - n1
        if n1 == 0 or n0 == 0:
            return None
        return float((ranks[positive].sum() - n1 * (n1 + 1) / 2.0) / (n1 * n0))

    # Quality on shipments the model has not seen
    mean, std = scale(X[~held])
    w = train(design(X[~held], mean, std), Y[~held])
    p = sigmoid(design(X[held], mean, std) @ w)
    late_share = float(Y[held].mean())
    holdout = {
        "shipments": int(held.sum()),
        "accuracyPct": round(float(((p >= 0.5) == (Y[held] == 1)).mean()) * 100, 1),
        "baselineAccuracyPct": round(max(late_share, 1 - late_share) * 100, 1),
        "auc": None if auc(Y[held], p) is None else round(auc(Y[held], p), 3),
    }

    # The model that is used: fitted on every delivered shipment
    mean, std = scale(X)
    w = train(design(X, mean, std), Y)
    return json.dumps({
        "mean": [float(v) for v in mean],
        "std": [float(v) for v in std],
        "weights": [float(v) for v in w[1:]],
        "bias": float(w[0]),
        "holdout": holdout,
        "held": [float(v) for v in p],
    })
}

}
