/// GET /shipments/inbound: supply shipments on the road with the chance of a late
/// arrival from the late-delivery model (AdventDesk.ML.LateDelivery).
Class AdventDesk.API.Shipments Extends AdventDesk.API.Base
{

ClassMethod Inbound() As %Status
{
    set supplier = $get(%request.Data("supplier", 1)), item = $get(%request.Data("item", 1))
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
        do ..SetOrNull(shipment, "eta", ##class(AdventDesk.Core.Dates).ToISO(etaH))
        do ..SetOrNull(shipment, "committedDeliveryDate", ##class(AdventDesk.Core.Dates).ToISO(committedH))
        do shipment.%Set("pastDue", pastDue, "boolean")

        // A shipment past its committed date is late already, no chance to estimate
        set chance = $select(pastDue: "", 1: ##class(AdventDesk.ML.LateDelivery).ChancePct(id))
        if chance = "" {
            do shipment.%Set("lateChancePct", "", "null")
            if pastDue { do shipment.%Set("likelyLate", 1, "boolean") } else { do shipment.%Set("likelyLate", "", "null") }
        } else {
            do shipment.%Set("lateChancePct", +chance, "number")
            do shipment.%Set("likelyLate", chance >= ##class(AdventDesk.ML.LateDelivery).#LIKELYLATEPCT, "boolean")
        }
        // When the model was asked about the shipment, UTC
        if ##class(AdventDesk.RealTimeML.Engine).Kept(##class(AdventDesk.ML.LateDelivery).#NAME, id, .answer) && (answer("scoredAt") '= "") {
            set shipment.scoredAt = $translate(answer("scoredAt"), " ", "T")_"Z"
        } else {
            do shipment.%Set("scoredAt", "", "null")
        }
        set shipment.lines = lines

        // Soonest first: by the estimated arrival, or the committed date without one
        set sorted(+$select(etaH '= "": etaH, 1: committedH), id) = shipment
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
    set day = ""
    for {
        set day = $order(sorted(day))
        quit:day=""
        set id = ""
        for {
            set id = $order(sorted(day, id), 1, shipment)
            quit:id=""
            do body.shipments.%Push(shipment)
        }
    }
    quit ..Send(body)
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
