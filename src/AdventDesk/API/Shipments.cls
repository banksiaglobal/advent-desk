/// GET /shipments/inbound: supply shipments on the road with the chance of a late
/// arrival from the late-delivery model (AdventDesk.ML.LateDelivery).
/// GET /shipments/{id}/delay: what it costs when one of them is late, counted the
/// way the to-do list counts its lines (AdventDesk.Core.Impact). It only reads.
Class AdventDesk.API.Shipments Extends AdventDesk.API.Base
{

/// The longest delay GET /shipments/{id}/delay answers for, in days
Parameter MAXDELAYDAYS = 60;

ClassMethod Inbound() As %Status
{
    quit ..Send(..InboundBody($get(%request.Data("supplier", 1)), $get(%request.Data("item", 1))))
}

/// The answer of GET /shipments/inbound: the shipments on the road, of one supplier
/// or with one item when given
ClassMethod InboundBody(supplier As %String = "", item As %String = "") As %DynamicObject
{
    set todayH = ##class(AdventDesk.Config).TodayH()
    do ..Names("SC_Data.Supplier", .suppliers)
    do ..Names("SC_Data.Carrier", .carriers)
    do ..Names("SC_Data.Product", .products)

    set sql = "SELECT uid, supplierId, carrierId, actualShipDate, estimatedTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped'"
    if supplier = "" {
        set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
    } else {
        set rs = ##class(%SQL.Statement).%ExecDirect(, sql_" AND supplierId = ?", supplier)
    }
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)

    while rs.%Next() {
        set id = rs.%Get("uid")
        set lines = [], hasItem = (item = "")
        set lineRs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, quantityShipped FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ? ORDER BY lineNumber", id)
        while lineRs.%Next() {
            set product = lineRs.%Get("productId")
            if $zconvert(product, "U") = $zconvert(item, "U") set hasItem = 1
            set line = {"item": (product), "itemName": ($get(products($zconvert(product, "U")), product))}
            do line.%Set("quantity", +lineRs.%Get("quantityShipped"), "number")
            do lines.%Push(line)
        }
        continue:'hasItem

        set shipH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualShipDate"))
        set etaH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("estimatedTimeOfArrival"))
        set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        set pastDue = (committedH '= "") && (committedH < todayH)

        set shipment = {"id": (id), "supplierId": (rs.%Get("supplierId")), "supplierName": ($get(suppliers($zconvert(rs.%Get("supplierId"), "U")), rs.%Get("supplierId")))}
        do ..SetOrNull(shipment, "carrier", $get(carriers($zconvert(rs.%Get("carrierId"), "U")), rs.%Get("carrierId")))
        do ..SetOrNull(shipment, "shipDate", ##class(AdventDesk.Core.Dates).ToISO(shipH))
        // An estimate that has passed says nothing any more: the truck is not here.
        // The record of SCO keeps it (the map and the late-delivery model read it there)
        do ..SetOrNull(shipment, "eta", $select((etaH '= "") && (etaH < todayH): "", 1: ##class(AdventDesk.Core.Dates).ToISO(etaH)))
        do ..SetOrNull(shipment, "committedDeliveryDate", ##class(AdventDesk.Core.Dates).ToISO(committedH))
        do shipment.%Set("pastDue", pastDue, "boolean")

        // A shipment past its committed date is late already, no chance to estimate
        set chance = $select(pastDue: "", 1: ##class(AdventDesk.ML.LateDelivery).ChancePct(id))
        if chance = "" {
            do shipment.%Set("lateChancePct", "", "null")
            if pastDue { do shipment.%Set("likelyLate", 1, "boolean") } else { do shipment.%Set("likelyLate", "", "null") }
        } else {
            do shipment.%Set("lateChancePct", +chance, "number")
            do shipment.%Set("likelyLate", chance >= ##class(AdventDesk.ML.LateDelivery).LikelyLatePct(), "boolean")
        }
        // When the model was asked about the shipment, UTC
        if ##class(AdventDesk.RealTimeML.Engine).Kept(##class(AdventDesk.ML.LateDelivery).#NAME, id, .answer) && (answer("scoredAt") '= "") {
            set shipment.scoredAt = $translate(answer("scoredAt"), " ", "T")_"Z"
        } else {
            do shipment.%Set("scoredAt", "", "null")
        }
        set shipment.lines = lines

        // Soonest promised first: by the committed date, the day the warehouse plans
        // with. A truck without one comes last, by its estimate.
        set sorted(committedH = "", +$select(committedH '= "": committedH, 1: etaH), id) = shipment
    }

    set body = {"today": (##class(AdventDesk.Config).Today())}
    set model = ##class(AdventDesk.ML.LateDelivery).Model()
    if $isobject(model) {
        set body.model = {"name": (model.name), "provider": (model.provider), "trainedAt": (model.trainedAt)}
        do body.model.%Set("trainedOn", model.trainedOn, "number")
        // The IntegratedML model behind PROBABILITY() in SQL, null when the import failed
        do body.model.%Set("integratedML", +model.integratedML, "boolean")
        do ..SetOrNull(body.model, "sqlModel", model.sqlModel)
        do ..SetOrNull(body.model, "trainedModel", model.trainedModel)
        set body.model.holdout = model.holdout
    } else {
        do body.%Set("model", "", "null")
    }
    set body.shipments = []
    for last = 0, 1 {
        set day = ""
        for {
            set day = $order(sorted(last, day))
            quit:day=""
            set id = ""
            for {
                set id = $order(sorted(last, day, id), 1, shipment)
                quit:id=""
                do body.shipments.%Push(shipment)
            }
        }
    }
    quit body
}

ClassMethod Delay(id As %String) As %Status
{
    set days = $get(%request.Data("days", 1))
    if (days '= "") && ((days '? 1.3N) || (days < 1) || (days > ..#MAXDELAYDAYS)) quit ..BadRequest("'days' is a delay in whole days, from 1 to "_..#MAXDELAYDAYS_".")
    set body = ..DelayBody(id, days)
    if '$isobject(body) quit ..NotFound("Shipment '"_id_"' is not on the road.")
    // Where the figures are from: SCO scenario analysis, when it has counted the same
    do ##class(AdventDesk.API.Scenario).Mark(body)
    quit ..Send(body)
}

/// "What if it is late?" for a shipment on the road: the gift baskets that can no
/// longer be built by the horizon, and their revenue, when the truck is 1, 2 or 3
/// days late and when it does not arrive by then at all, next to the chance of a
/// late arrival from the model. With days the first answers are replaced by the
/// one for that delay. "" when no such shipment is on the road.
ClassMethod DelayBody(id As %String, days As %String = "") As %DynamicObject
{
    set asked = $select(days = "": $listbuild(1, 2, 3, ""), 1: $listbuild(+days, ""))
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid = ? AND status = 'Shipped'", id)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    if 'rs.%Next() quit ""
    set id = rs.%Get("uid"), supplier = rs.%Get("supplierId")
    set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))

    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.API.Impact).Context(.board, .context)
    do ..Names("SC_Data.Product", .products)
    set by = context("by")

    set shipment = ..Truck(.board, .context, .products, id, supplier, committedH, .slack, .slackText)
    set body = {"today": (##class(AdventDesk.Core.Dates).ToISO(board("today"))), "horizon": (##class(AdventDesk.Core.Dates).ToISO(board("horizon")))}
    set body.shipment = shipment
    do body.%Set("slackDays", slack, $select(slack = "": "null", 1: "number"))
    set body.slack = slackText
    set body.options = []
    for n = 1:1:$listlength(asked) {
        set days = $list(asked, n)
        // Without a committed date there is no day to count a delay from
        continue:(days'="")&&(committedH="")
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .context, id, days)
        if $isobject(option) do body.options.%Push(option)
    }
    // A shipment without lines brings nothing the board counts
    if body.options.%Size() = 0 do body.options.%Push(##class(AdventDesk.API.Impact).NoLines(.board, .context))
    quit body
}

/// A shipment on the road as the delay answer and the call sheet of its supplier
/// show it: whose it is, when it was promised, the chance of a late arrival from
/// the model and its lines. slack is how many days late it can be and still be
/// here by the horizon ("" without a committed date), slackText the same in words.
/// board and context are those of AdventDesk.Core.Baskets and AdventDesk.API.Impact,
/// products the names of Names("SC_Data.Product").
ClassMethod Truck(ByRef board, ByRef context, ByRef products, id As %String, supplier As %String, committedH As %String, Output slack As %String, Output slackText As %String) As %DynamicObject
{
    set by = context("by")
    set pastDue = (committedH '= "") && (committedH < board("today"))
    set shipment = {"id": (id), "supplierId": (supplier), "supplierName": ($get(context("supplier", $zconvert(supplier, "U")), supplier))}
    do ..SetOrNull(shipment, "committedDeliveryDate", ##class(AdventDesk.Core.Dates).ToISO(committedH))
    do shipment.%Set("pastDue", pastDue, "boolean")
    // A shipment past its committed date is late already, no chance to estimate
    set chance = $select(pastDue: "", 1: ##class(AdventDesk.ML.LateDelivery).ChancePct(id))
    if chance = "" {
        do shipment.%Set("lateChancePct", "", "null")
        if pastDue { do shipment.%Set("likelyLate", 1, "boolean") } else { do shipment.%Set("likelyLate", "", "null") }
    } else {
        do shipment.%Set("lateChancePct", +chance, "number")
        do shipment.%Set("likelyLate", chance >= ##class(AdventDesk.ML.LateDelivery).LikelyLatePct(), "boolean")
    }
    set shipment.lines = []
    set n = ""
    for {
        set n = $order(context("line", n), 1, line)
        quit:n=""
        continue:$list(line, 1)'=id
        set row = {"item": ($list(line, 4)), "itemName": ($get(products($zconvert($list(line, 4), "U")), $list(line, 4)))}
        do row.%Set("quantity", +$list(line, 5), "number")
        do shipment.lines.%Push(row)
    }

    // How late it can be and still be here by the horizon
    if committedH = "" {
        set slack = ""
        set slackText = "The shipment has no committed date, so only the last answer applies: what if it is not here by "_by_"."
    } else {
        // For a truck that is past its date the days are counted from today
        set from = $select(pastDue: board("today"), 1: committedH)
        set slack = $select(board("horizon") < from: 0, 1: board("horizon") - from)
        set promised = "Promised for "_##class(AdventDesk.Core.Dates).ShortLabel(committedH)_$select(pastDue: " and not here yet", 1: "")
        set room = slack_$select(pastDue: " more", 1: "")_" day"_$select(slack = 1: "", 1: "s")
        set slackText = promised_$select(slack = 0: ": any delay carries it past "_by_".", pastDue: ": it can take "_room_" and still be here by "_by_".", 1: ": it can be "_room_" late and still be here by "_by_".")
    }
    quit shipment
}

/// names(UPPER(uid)) = name for a table of the SCO data model
ClassMethod Names(table As %String, Output names)
{
    kill names
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM "_table)
    while rs.%Next() {
        set names($zconvert(rs.%Get("uid"), "U")) = rs.%Get("name")
    }
}

ClassMethod SetOrNull(object As %DynamicObject, key As %String, value As %String)
{
    if value = "" { do object.%Set(key, "", "null") } else { do object.%Set(key, value) }
}

}
