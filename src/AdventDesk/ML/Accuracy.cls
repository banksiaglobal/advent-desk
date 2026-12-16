/// How the late-delivery model did against what happened: the chance it gave a
/// shipment before the shipment arrived, set against the arrival.
///
/// The model in use is fitted on every delivered shipment (AdventDesk.ML.LateDelivery),
/// so asking it about those shipments would flatter it: it has seen the answers.
/// Two samples are honest, and the answer says which one it used:
///
///   live    the chances the desk kept in AdventDesk_RealTimeML.Score while the
///           trucks were on the road. Only a shipment on the road is ever given a
///           chance, by a model fitted before it arrived, and the row stays after
///           the arrival.
///   replay  a stack that was installed today has kept no such chances: the
///           installer trains once, when the whole history is there. Then the days
///           of the period are replayed the way the nightly task works: the same
///           fit, on the deliveries that arrived before a day and on nothing else,
///           is asked about the deliveries of that day.
///
/// With fewer than MINROWS deliveries to compare the answer says so and gives no
/// figures.
Class AdventDesk.ML.Accuracy Extends %RegisteredObject
{

/// The period when the request names none, weeks
Parameter DEFAULTWEEKS = 1;

/// The longest period, weeks
Parameter MAXWEEKS = 12;

/// Fewer compared deliveries than this are not worth a percentage
Parameter MINROWS = 30;

/// A day is replayed when this many deliveries arrived before it, the same number
/// AdventDesk.ML.LateDelivery asks for before it trains
Parameter MINTRAIN = 50;

/// Upper ends of the chance bands, percent. The second one ends where "likely late" begins.
Parameter BANDS = "24,49,74,100";

/// The answer of GET /model/late-delivery/accuracy for the last weeks weeks.
/// minRows is there for the tests.
ClassMethod Body(weeks As %Integer = "", minRows As %Integer = "") As %DynamicObject
{
    if weeks = "" set weeks = ..#DEFAULTWEEKS
    if minRows = "" set minRows = ..#MINROWS
    // What has arrived, whatever day a request looks at
    set toH = ##class(AdventDesk.Config).ActualTodayH(), fromH = toH - (7 * weeks) + 1
    do ..Load(.rows)
    do ..Kept(.kept)
    quit ..Compare(.rows, .kept, weeks, fromH, toH, minRows)
}

/// The delivered shipments, the earliest arrival first:
///   rows = how many, rows(n) = $listbuild(day of arrival, late, shipment), rows(n, "x") = feature row
/// Nothing without a trained model: its layout says what a feature row is.
/// The SQL is embedded, so the user of the desk needs no privilege on the view.
ClassMethod Load(Output rows)
{
    kill rows
    set rows = 0
    set model = ##class(AdventDesk.ML.LateDelivery).Model()
    if '$isobject(model) quit
    &sql(DECLARE delivered CURSOR FOR
        SELECT f.shipmentId, f.supplierId, f.carrierId, f.plannedTransitDays, f.etaVsCommittedDays,
               f.committedVsRequestedDays, f.lineCount, f.quantity, f.late, s.actualTimeOfArrival
        INTO :id, :supplier, :carrier, :transit, :eta, :committed, :lines, :quantity, :late, :arrivedAt
        FROM AdventDesk_ML.ShipmentFeatures f
        JOIN SC_Data.SupplyShipment s ON s.uid = f.shipmentId
        WHERE f.late IS NOT NULL AND s.actualTimeOfArrival IS NOT NULL
        ORDER BY s.actualTimeOfArrival, f.shipmentId)
    &sql(OPEN delivered)
    if SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE, $get(%msg))
    for {
        &sql(FETCH delivered)
        if SQLCODE '= 0 quit
        // The columns of the view by name, the way AdventDesk.ML.LateDelivery reads them
        set row = {"supplierId": (supplier), "carrierId": (carrier)}
        do ..Number(row, "plannedTransitDays", transit)
        do ..Number(row, "etaVsCommittedDays", eta)
        do ..Number(row, "committedVsRequestedDays", committed)
        do ..Number(row, "lineCount", lines)
        do ..Number(row, "quantity", quantity)
        set rows = rows + 1
        set rows(rows) = $listbuild($zdateh($piece(arrivedAt, " "), 3), +late, id)
        set rows(rows, "x") = ##class(AdventDesk.ML.LateDelivery).Features(model.layout, row)
    }
    set failed = SQLCODE, message = $get(%msg)
    &sql(CLOSE delivered)
    if failed < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(failed, message)
}

ClassMethod Number(row As %DynamicObject, column As %String, value As %String) [ Private ]
{
    if value '= "" do row.%Set(column, +value, "number")
}

/// The chances the desk has kept: kept(shipment) = chance, 0 to 1
ClassMethod Kept(Output kept)
{
    kill kept
    set model = ##class(AdventDesk.ML.LateDelivery).#NAME
    &sql(DECLARE chances CURSOR FOR
        SELECT recordKey, probability INTO :key, :probability
        FROM AdventDesk_RealTimeML.Score WHERE model = :model AND probability IS NOT NULL)
    &sql(OPEN chances)
    if SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE, $get(%msg))
    for {
        &sql(FETCH chances)
        if SQLCODE '= 0 quit
        set kept(key) = +probability
    }
    set failed = SQLCODE, message = $get(%msg)
    &sql(CLOSE chances)
    if failed < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(failed, message)
}

/// Picks the sample and builds the answer. rows as Load() gives them,
/// kept as Kept() gives them, the period is fromH to toH.
ClassMethod Compare(ByRef rows, ByRef kept, weeks As %Integer, fromH As %Integer, toH As %Integer, minRows As %Integer) As %DynamicObject
{
    // The deliveries of the period, and the ones the desk has its own chance for
    set delivered = 0, live = 0
    for n = 1:1:+$get(rows) {
        set day = $list(rows(n), 1)
        if (day < fromH) || (day > toH) continue
        set delivered = delivered + 1
        if $data(kept($list(rows(n), 3)), value) set live = live + 1, chance(n) = value
    }
    set kind = "live"
    if live < minRows {
        kill chance
        set kind = "replay"
        do ..Replay(.rows, fromH, toH, .chance, .replay)
    }
    do ..Tally(.rows, .chance, .tally)

    set body = {"today": ($zdate(toH, 3))}
    do body.%Set("weeks", weeks, "number")
    set body.period = {"from": ($zdate(fromH, 3)), "to": ($zdate(toH, 3))}
    do body.%Set("delivered", delivered, "number")
    // The model is measured against its own line, whatever line the desk is set to:
    // a moved setting changes what the screens call likely late, not how good the model is
    do body.%Set("likelyLatePct", ##class(AdventDesk.ML.LateDelivery).#LIKELYLATEPCT, "number")
    do body.%Set("deskLikelyLatePct", ##class(AdventDesk.ML.LateDelivery).LikelyLatePct(), "number")
    set compared = tally("n"), enough = (compared >= minRows)
    do body.%Set("enough", enough, "boolean")

    set period = ##class(AdventDesk.Core.Dates).ShortLabel(fromH)_" to "_##class(AdventDesk.Core.Dates).ShortLabel(toH)
    if enough {
        do body.%Set("reason", "", "null")
    } elseif delivered = 0 {
        set kind = "none"
        set body.reason = "No delivery arrived from "_period_", so there is nothing to compare."
    } else {
        set body.reason = $select(compared = 0: "None", 1: "Only "_..Count(compared))_" of the "_..Deliveries(delivered)_" of "_period_" can be compared honestly. Below "_minRows_" the percentages would mean nothing."
    }

    set basis = {"kind": (kind), "text": (..Words(kind, live, delivered, compared, .replay))}
    do basis.%Set("rows", compared, "number")
    do basis.%Set("leftOut", delivered - compared, "number")
    do basis.%Set("minRows", minRows, "number")
    do ..SetOrNull(basis, "from", $select(compared = 0: "", 1: $zdate(tally("first"), 3)))
    do ..SetOrNull(basis, "to", $select(compared = 0: "", 1: $zdate(tally("last"), 3)))
    set body.basis = basis

    if enough {
        set body.overall = ..Share(tally("n"), tally("late"))
        set body.called = ..Share(tally("called"), tally("called", "late"))
        set body.notCalled = ..Share(tally("n") - tally("called"), tally("late") - tally("called", "late"))
        set body.bands = []
        set from = 0
        for b = 1:1:$length(..#BANDS, ",") {
            set band = ..Share(+$get(tally("band", b)), +$get(tally("band", b, "late")))
            // What the model said about these shipments on average, next to what happened
            set mean = $select(band.shipments = 0: "", 1: +$fnumber(tally("band", b, "sum") / band.shipments, "", 1))
            set row = {}
            do row.%Set("fromPct", from, "number")
            do row.%Set("toPct", +$piece(..#BANDS, ",", b), "number")
            do row.%Set("shipments", band.shipments, "number")
            if mean = "" { do row.%Set("chancePct", "", "null") } else { do row.%Set("chancePct", mean, "number") }
            do row.%Set("late", band.late, "number")
            if band.%GetTypeOf("latePct") = "null" { do row.%Set("latePct", "", "null") } else { do row.%Set("latePct", band.latePct, "number") }
            do body.bands.%Push(row)
            set from = $piece(..#BANDS, ",", b) + 1
        }
        // The sentence names the days of the compared deliveries, which can be fewer than the period
        set body.summary = ..Summary(##class(AdventDesk.Core.Dates).ShortLabel(tally("first"))_" to "_##class(AdventDesk.Core.Dates).ShortLabel(tally("last")), body)
    } else {
        do body.%Set("overall", "", "null")
        do body.%Set("called", "", "null")
        do body.%Set("notCalled", "", "null")
        set body.bands = []
        set body.summary = "Too early to judge the model. "_body.reason
    }

    set model = ##class(AdventDesk.ML.LateDelivery).Model()
    if $isobject(model) {
        set body.model = {"name": (model.name), "trainedAt": (model.trainedAt)}
        do body.model.%Set("trainedOn", model.trainedOn, "number")
        do ..SetOrNull(body.model, "trainedModel", model.trainedModel)
    } else {
        do body.%Set("model", "", "null")
    }
    quit body
}

/// Replays the days fromH to toH. For each of them the model is fitted on the
/// deliveries that arrived before that day and asked about the deliveries of that
/// day: chance(n) = its chance for rows(n), 0 to 1. A day with too few earlier
/// deliveries, or with earlier deliveries that all ended the same way, is left out.
///   replay("fits") = days replayed, replay("least") and replay("most") = the
///   smallest and the largest number of deliveries a fit learned from
ClassMethod Replay(ByRef rows, fromH As %Integer, toH As %Integer, Output chance, Output replay)
{
    kill chance, replay
    set replay("fits") = 0, replay("least") = "", replay("most") = ""
    set x = [], y = [], seen = 0, seenLate = 0, n = 1
    while n <= +$get(rows) {
        set day = $list(rows(n), 1)
        if day > toH quit
        // The deliveries of this day are rows n to last
        set last = n
        while (last < rows) && ($list(rows(last + 1), 1) = day) { set last = last + 1 }
        for i = n:1:last {
            do x.%Push(rows(i, "x"))
            do y.%Push($list(rows(i), 2), "number")
        }
        if (day >= fromH) && (seen >= ..#MINTRAIN) && (seenLate > 0) && (seenLate < seen) {
            // Held out: the deliveries of the day. The fit sees what arrived before it.
            set held = []
            for i = 1:1:last { do held.%Push(i >= n, "boolean") }
            set fitted = ##class(%DynamicObject).%FromJSON(##class(AdventDesk.ML.LateDelivery).Fit(x.%ToJSON(), y.%ToJSON(), held.%ToJSON()))
            for i = n:1:last { set chance(i) = fitted.held.%Get(i - n) }
            set replay("fits") = replay("fits") + 1
            if replay("least") = "" set replay("least") = seen
            set replay("most") = seen
        }
        for i = n:1:last { set seenLate = seenLate + $list(rows(i), 2) }
        set seen = last, n = last + 1
    }
}

/// Counts the compared deliveries, the rows that have a chance:
///   tally("n"), tally("late"), tally("called"), tally("called", "late"),
///   tally("band", b), tally("band", b, "late"), tally("band", b, "sum") = sum of the chances in percent,
///   tally("first") and tally("last") = the first and the last day of arrival
/// A delivery is "called" when its chance, rounded the way the desk shows it, is
/// at or above the "likely late" mark of the model.
ClassMethod Tally(ByRef rows, ByRef chance, Output tally)
{
    kill tally
    set tally("n") = 0, tally("late") = 0, tally("called") = 0, tally("called", "late") = 0
    set n = ""
    for {
        set n = $order(chance(n), 1, value)
        if n = "" quit
        set late = $list(rows(n), 2), day = $list(rows(n), 1)
        set pct = +$fnumber(value * 100, "", 0)
        set tally("n") = tally("n") + 1, tally("late") = tally("late") + late
        if pct >= ##class(AdventDesk.ML.LateDelivery).#LIKELYLATEPCT {
            set tally("called") = tally("called") + 1, tally("called", "late") = tally("called", "late") + late
        }
        for b = 1:1:$length(..#BANDS, ",") {
            if pct <= $piece(..#BANDS, ",", b) quit
        }
        set tally("band", b) = $get(tally("band", b)) + 1
        set tally("band", b, "late") = $get(tally("band", b, "late")) + late
        set tally("band", b, "sum") = $get(tally("band", b, "sum")) + (value * 100)
        if '$data(tally("first")) || (day < tally("first")) set tally("first") = day
        if '$data(tally("last")) || (day > tally("last")) set tally("last") = day
    }
}

/// {"shipments": 121, "late": 93, "latePct": 76.9}, latePct null without shipments
ClassMethod Share(shipments As %Integer, late As %Integer) As %DynamicObject
{
    set share = {}
    do share.%Set("shipments", shipments, "number")
    do share.%Set("late", late, "number")
    if shipments = 0 { do share.%Set("latePct", "", "null") } else { do share.%Set("latePct", +$fnumber(late / shipments * 100, "", 1), "number") }
    quit share
}

/// What the figures were computed on, in words
ClassMethod Words(kind As %String, live As %Integer, delivered As %Integer, compared As %Integer, ByRef replay) As %String
{
    if kind = "none" quit "Nothing arrived in the period."
    set left = delivered - compared
    if kind = "live" {
        set text = "The chances the desk kept while these trucks were on the road, set against how they arrived. Every chance was given before the arrival, by a model fitted without that delivery."
        if left > 0 set text = text_" "_..Deliveries(left)_" of the period "_$select(left = 1: "has", 1: "have")_" no kept chance and "_$select(left = 1: "is", 1: "are")_" left out."
        quit text
    }
    set text = $select(live = 0: "The desk has kept no chances of its own for these deliveries", 1: "The desk has kept chances of its own for only "_..Count(live)_" of these deliveries")
    set text = text_", so the days are replayed the way the nightly task works: for each day the model is fitted only on the deliveries that arrived before it"
    if replay("fits") > 0 set text = text_" ("_$select(replay("least") = replay("most"): ..Count(replay("least")), 1: ..Count(replay("least"))_" to "_..Count(replay("most")))_" of them)"
    set text = text_" and asked about the trucks that arrived that day. The model in use today is not the one compared: it has learned from these deliveries."
    if left > 0 set text = text_" "_..Deliveries(left)_" "_$select(left = 1: "is", 1: "are")_" left out: on "_$select(left = 1: "its day", 1: "their days")_" fewer than "_..#MINTRAIN_" earlier deliveries were there to learn from, or they had all ended the same way."
    quit text
}

/// The figures in one sentence or two, for the screen. period is the days of the
/// compared deliveries, "Dec 8 to Dec 14".
ClassMethod Summary(period As %String, body As %DynamicObject) As %String
{
    set called = body.called, missed = body.notCalled, all = body.overall
    if called.shipments = 0 {
        set text = period_": the model called none of the "_..Deliveries(all.shipments)_" likely late."
    } else {
        set text = period_": the model called "_..Count(called.shipments)_" of "_..Deliveries(all.shipments)_" likely late, and "_..Count(called.late)_" of them "_$select(called.late = 1: "was", 1: "were")_" late ("_called.latePct_"%)."
    }
    if missed.shipments > 0 set text = text_" Of the "_..Count(missed.shipments)_" it did not call, "_..Count(missed.late)_" "_$select(missed.late = 1: "was", 1: "were")_" late ("_missed.latePct_"%)."
    set text = text_" Overall "_all.latePct_"% arrived late."
    // Measured against the line of the model. When the desk was set to another one, say so:
    // the screens then call other trucks likely late than this sentence counts
    if body.deskLikelyLatePct '= body.likelyLatePct set text = text_" Called means "_body.likelyLatePct_"% or more, the line of the model; the screens and the alerts are set to "_body.deskLikelyLatePct_"%."
    quit text
}

/// "1 delivery", "1,708 deliveries"
ClassMethod Deliveries(count As %Integer) As %String
{
    quit ..Count(count)_" "_$select(count = 1: "delivery", 1: "deliveries")
}

/// "1,708"
ClassMethod Count(value As %Numeric) As %String
{
    quit $fnumber(value, ",")
}

ClassMethod SetOrNull(object As %DynamicObject, name As %String, value As %String) [ Private ]
{
    if value = "" { do object.%Set(name, "", "null") } else { do object.%Set(name, value) }
}

}
