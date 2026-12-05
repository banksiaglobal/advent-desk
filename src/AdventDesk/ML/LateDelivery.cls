/// The late-delivery model: the chance that a supply shipment on the road arrives
/// after its committed delivery date.
/// 
/// IntegratedML cannot train in the SCO Community image (no ML provider), so the
/// model is a logistic regression fitted in Embedded Python with numpy, which the
/// image already has. ObjectScript prepares the features and scores shipments,
/// Python only does the fit, and the fitted model is kept as JSON in ^AdventDesk.ML.
Class AdventDesk.ML.LateDelivery
{

Parameter NAME = "LateDelivery";

Parameter PROVIDER = "Embedded Python (numpy logistic regression)";

/// A shipment is "likely late" at or above this chance, percent
Parameter LIKELYLATEPCT = 50;

/// Numeric features, columns of the view AdventDesk_ML.ShipmentFeatures
Parameter NUMERIC = "plannedTransitDays,etaVsCommittedDays,committedVsRequestedDays,lineCount,quantity";

/// Trains the model when there is none yet and scores the shipments on the road
ClassMethod Refresh(retrain As %Boolean = 0) As %Status
{
    set sc = $$$OK
    try {
        if retrain || '$isobject(..Model()) $$$ThrowOnError(..Train())
        $$$ThrowOnError(..Score())
    } catch ex {
        set sc = ex.AsStatus()
    }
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
        set ^AdventDesk.ML(..#NAME) = model.%ToJSON()
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Scores every shipment that is on the road and stores the chance in AdventDesk_ML.LatePrediction
ClassMethod Score() As %Status
{
    set sc = $$$OK
    try {
        set model = ..Model()
        if '$isobject(model) throw ##class(%Exception.General).%New("LateDelivery", 5001, , "The model is not trained")
        set now = $zdatetime($ztimestamp, 3, 1)
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT * FROM AdventDesk_ML.ShipmentFeatures WHERE late IS NULL AND status = 'Shipped'")
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        while rs.%Next() {
            set chance = ..Chance(model, ..Features(model.layout, rs))
            set id = rs.%Get("shipmentId")
            set prediction = ##class(AdventDesk.ML.LatePrediction).ShipmentIndexOpen(id)
            if '$isobject(prediction) {
                set prediction = ##class(AdventDesk.ML.LatePrediction).%New()
                set prediction.shipmentId = id
            }
            set prediction.supplierId = rs.%Get("supplierId")
            set prediction.lateChancePct = $fnumber(chance * 100, "", 0)
            set prediction.likelyLate = (prediction.lateChancePct >= ..#LIKELYLATEPCT)
            set prediction.scoredAt = now
            $$$ThrowOnError(prediction.%Save())
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// The stored prediction for a shipment: chance in percent, "" when there is none
ClassMethod ChancePct(shipmentId As %String) As %String
{
    set prediction = ##class(AdventDesk.ML.LatePrediction).ShipmentIndexOpen(shipmentId)
    quit $select($isobject(prediction): prediction.lateChancePct, 1: "")
}

/// Feature row for the model: numeric columns first, then one column per supplier
/// and per carrier. A missing number is sent as null and replaced by the column mean.
ClassMethod Features(layout As %DynamicObject, row As %SQL.StatementResult) As %DynamicArray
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
/// mean, std, weights and bias fitted on every row, and the holdout quality.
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
    })
}

}
