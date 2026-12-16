/// GET /suppliers/{id}/call-sheet, GET and POST /suppliers/{id}/promises: following
/// a call through. The call sheet is what Sam holds when he calls a supplier: its
/// trucks on the road, what each of them costs if it is not here by the horizon
/// (the count of AdventDesk.Core.Impact, as on the to-do list), and how the
/// supplier has kept its promises so far. A promise he is given on the phone is
/// written down and into an issue of SCO Issue Management, and the desk checks it
/// with the daily feed (AdventDesk.Core.Promises).
Class AdventDesk.API.Promises Extends AdventDesk.API.Base
{

/// The longest note POST /suppliers/{id}/promises takes
Parameter NOTELENGTH = 500;

/// How many decided promises the call sheet shows
Parameter RECENT = 5;

ClassMethod CallSheet(id As %String) As %Status
{
    set body = ..CallSheetBody(id)
    if '$isobject(body) quit ..NotFound("Supplier '"_id_"' does not exist.")
    quit ..Send(body)
}

ClassMethod List(id As %String) As %Status
{
    set status = $zconvert($get(%request.Data("status", 1), "all"), "L")
    if '$listfind($listbuild("open", "kept", "broken", "all"), status) quit ..BadRequest("status is open, kept, broken or all.")
    set body = ..ListBody(id, status)
    if '$isobject(body) quit ..NotFound("Supplier '"_id_"' does not exist.")
    quit ..Send(body)
}

/// POST /suppliers/{id}/promises with {"shipmentId", "promisedDate", "note"}
ClassMethod Create(id As %String) As %Status
{
    if '..Supplier(id, .supplier, .name) quit ..NotFound("Supplier '"_id_"' does not exist.")
    set request = ..JsonBody(.given)
    if '$isobject(request) quit ..BadRequest("The body must be a JSON object with shipmentId and promisedDate.")
    set promise = ..Record(id, request, .refusal)
    if '$isobject(promise) quit ..Refused(refusal)
    quit ..Send(promise, "201 Created")
}

/// Writes down what a supplier promised about a truck, from {"shipmentId",
/// "promisedDate", "note"}: what POST /suppliers/{id}/promises does, for whoever
/// asks, over HTTP or not (the tool record_supplier_promise of
/// AdventDesk.Mcp.Tools). Returns the Promise of the contract, or "" and
/// refusal = $listbuild(code, message), as Refused() of AdventDesk.API.Base
/// answers it.
ClassMethod Record(id As %String, request As %DynamicObject, Output refusal As %List) As %DynamicObject
{
    set refusal = ""
    if '..Supplier(id, .supplier, .name) set refusal = $listbuild("not_found", "Supplier '"_id_"' does not exist.")  quit ""

    set shipmentId = $select(request.%GetTypeOf("shipmentId") = "string": $zstrip(request.shipmentId, "<>W"), 1: "")
    if shipmentId = "" set refusal = $listbuild("bad_request", "'shipmentId' names the truck the promise is about: the id of a shipment on the road.")  quit ""
    if '##class(AdventDesk.Core.Promises).Shipment(shipmentId, .info) set refusal = $listbuild("not_found", "Shipment '"_shipmentId_"' does not exist.")  quit ""
    if $zconvert(info("supplier"), "U") '= $zconvert(supplier, "U") set refusal = $listbuild("bad_request", "Shipment '"_info("id")_"' is a truck of "_##class(AdventDesk.Core.Promises).SupplierName(info("supplier"))_", not of "_name_".")  quit ""
    if 'info("onTheRoad") set refusal = $listbuild("bad_request", "Shipment '"_info("id")_"' is not on the road"_$select(info("arrivedH") = "": ".", 1: ": it arrived on "_##class(AdventDesk.Core.Dates).ShortLabel(info("arrivedH"))_"."))  quit ""

    set date = $select(request.%GetTypeOf("promisedDate") = "string": request.promisedDate, 1: "")
    set promisedH = $select(date ? 4N1"-"2N1"-"2N: ##class(AdventDesk.Core.Dates).ToH(date), 1: "")
    if promisedH = "" set refusal = $listbuild("bad_request", "'promisedDate' is the day the supplier named, as YYYY-MM-DD.")  quit ""
    set todayH = ##class(AdventDesk.Config).TodayH()
    if promisedH < todayH set refusal = $listbuild("bad_request", "'promisedDate' is "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH)_", before today ("_##class(AdventDesk.Core.Dates).ShortLabel(todayH)_"): a promise is for today or a later day.")  quit ""
    set ahead = ##class(AdventDesk.Core.Promises).#MAXDAYSAHEAD
    if promisedH > (todayH + ahead) set refusal = $listbuild("bad_request", "'promisedDate' is more than "_ahead_" days ahead.")  quit ""

    set type = request.%GetTypeOf("note")
    if (type '= "string") && (type '= "null") && (type '= "unassigned") set refusal = $listbuild("bad_request", "'note' is a string or null.")  quit ""
    set note = $select(type = "string": $zstrip(request.note, "<>W"), 1: "")
    if $length(note) > ..#NOTELENGTH set refusal = $listbuild("bad_request", "'note' is longer than "_..#NOTELENGTH_" characters.")  quit ""

    set open = ##class(AdventDesk.Data.Promise).OpenFor(info("id"))
    if open && ##class(AdventDesk.Data.Promise).Row(open, .row) {
        do ##class(AdventDesk.Core.Promises).State(row, todayH, .state)
        // A promise whose day has passed is broken, whether the check has run or not
        if state("status") = "open" set refusal = $listbuild("bad_request", "This truck has an open promise already, for "_##class(AdventDesk.Core.Dates).ShortLabel(state("promisedH"))_". The desk checks it on "_##class(AdventDesk.Core.Dates).ShortLabel(state("promisedH") + 1)_".")  quit ""
    }

    set sc = ##class(AdventDesk.Core.Promises).Make(supplier, info("id"), promisedH, note, $username, .promise, .issue)
    if 'promise set refusal = $listbuild("internal", $system.Status.GetOneErrorText(sc))  quit ""
    // The task to call about this truck is answered with it (AdventDesk.Scenario.Desk)
    set task = ##class(AdventDesk.Scenario.Desk).OpenTask(info("id"))
    if task '= "" do ##class(AdventDesk.Scenario.Desk).Complete(task, "new-date", ##class(AdventDesk.Core.Dates).ToISO(promisedH), note, $username)
    // A question to the supplier about this truck that still waits is answered with it too
    do ##class(AdventDesk.Supplier.Desk).PromisedByDesk(info("id"), ##class(AdventDesk.Core.Dates).ToISO(promisedH), note)
    // The other screens hear of a new issue now (GET /events)
    do ##class(AdventDesk.Events.Watch).Collect(1)
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .products)
    do ##class(AdventDesk.Data.Promise).Row(promise, .row)
    quit ..PromiseObject(row, todayH, name, .products)
}

/// The CallSheet of the contract, "" when SCO has no such supplier
ClassMethod CallSheetBody(id As %String) As %DynamicObject
{
    if '..Supplier(id, .supplier, .name) quit ""
    do ##class(AdventDesk.API.Suppliers).Collect(.stats)
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.API.Impact).Context(.board, .context)
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .products)
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Carrier", .carriers)
    set todayH = board("today")

    set body = {"today": (##class(AdventDesk.Core.Dates).ToISO(todayH)), "horizon": (##class(AdventDesk.Core.Dates).ToISO(board("horizon")))}
    set body.supplier = ##class(AdventDesk.API.Suppliers).SupplierObject(supplier, name, .stats)
    set body.headline = ""
    // What the trucks of the supplier are worth together: the figure of the to-do "Call ..."
    set body.impact = ##class(AdventDesk.API.Impact).Supplier(.board, .context, supplier, name)

    do ..Collect(supplier, name, todayH, .products, .promises, .standing)

    set (count, overdue) = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, carrierId, actualShipDate, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND supplierId = ?", supplier)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set shipment = rs.%Get("uid")
        set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        set truck = ##class(AdventDesk.API.Shipments).Truck(.board, .context, .products, shipment, supplier, committedH, .slack, .slackText)
        set late = $select(truck.pastDue: todayH - committedH, 1: 0)
        do truck.%Set("daysOverdue", late, "number")
        do ##class(AdventDesk.API.Shipments).SetOrNull(truck, "carrier", $get(carriers($zconvert(rs.%Get("carrierId"), "U")), rs.%Get("carrierId")))
        do ##class(AdventDesk.API.Shipments).SetOrNull(truck, "shipDate", ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualShipDate"))))
        set truck.purchaseOrders = []
        set orders = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT purchaseOrderId FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ? AND purchaseOrderId IS NOT NULL ORDER BY purchaseOrderId", shipment)
        while orders.%Next() { do truck.purchaseOrders.%Push(orders.%Get("purchaseOrderId")) }
        do truck.%Set("slackDays", slack, $select(slack = "": "null", 1: "number"))
        set truck.slack = slackText
        // What it costs when this truck is not here by the horizon, as GET /shipments/{id}/delay says
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .context, shipment, "")
        if '$isobject(option) set option = ##class(AdventDesk.API.Impact).NoLines(.board, .context)
        set truck.notHere = option
        // The newest promise about this truck: open, or broken and the truck still not here
        if $data(promises("truck", shipment), promise) { set truck.promise = promise } else { do truck.%Set("promise", "", "null") }
        // The open task to call about this truck, from a scenario analysis of SCO (GET /tasks)
        set run = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).OpenTaskFor(shipment))
        if $isobject(run) && (run.taskId '= "") { set truck.task = ##class(AdventDesk.API.Scenario).TaskObject(run) } else { do truck.%Set("task", "", "null") }
        // The newest question the desk sent the supplier about this truck, and whether a call is still needed
        set asked = ##class(AdventDesk.Data.Request).%OpenId(##class(AdventDesk.Data.Request).LatestFor(shipment))
        if $isobject(asked) { set truck.request = ##class(AdventDesk.API.Requests).RequestObject(asked) } else { do truck.%Set("request", "", "null") }
        do truck.%Set("needsCall", $isobject(truck.task) || ($isobject(asked) && (asked.status = "escalated")), "boolean")

        set count = count + 1, overdue = overdue + truck.pastDue
        // The truck that costs the most first, then the one promised the earliest
        set sorted(-(+option.impact.revenue), -(+option.impact.baskets), +committedH, shipment) = truck
    }

    set body.trucks = []
    set (a, b, c, d) = ""
    for {
        set a = $order(sorted(a))
        quit:a=""
        for {
            set b = $order(sorted(a, b))
            quit:b=""
            for {
                set c = $order(sorted(a, b, c))
                quit:c=""
                for {
                    set d = $order(sorted(a, b, c, d), 1, truck)
                    quit:d=""
                    do body.trucks.%Push(truck)
                }
            }
        }
    }

    if count = 0 {
        set body.headline = name_" has no truck on the road."
    } else {
        set body.headline = count_" truck"_$select(count = 1: "", 1: "s")_" on the road"_$select(overdue > 0: ", "_overdue_" past the committed date", 1: "")_". "_body.impact.summary
    }

    set body.openPromises = [], recent = []
    set iterator = promises("all").%GetIterator()
    while iterator.%GetNext(.index, .promise) {
        if promise.status = "open" { do body.openPromises.%Push(promise) } elseif recent.%Size() < ..#RECENT { do recent.%Push(promise) }
    }
    set body.history = {}
    do body.history.%Set("kept", standing("kept"), "number")
    do body.history.%Set("broken", standing("broken"), "number")
    set body.history.record = ##class(AdventDesk.Core.Promises).Record(.standing)
    set body.history.recent = recent
    quit body
}

/// The PromiseList of the contract, "" when SCO has no such supplier
ClassMethod ListBody(id As %String, status As %String = "all") As %DynamicObject
{
    if '..Supplier(id, .supplier, .name) quit ""
    set todayH = ##class(AdventDesk.Config).TodayH()
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .products)
    do ..Collect(supplier, name, todayH, .products, .promises, .standing)

    set body = {"today": (##class(AdventDesk.Core.Dates).ToISO(todayH)), "supplier": {"id": (supplier), "name": (name)}}
    set body.counts = {}
    for each = "open", "kept", "broken" { do body.counts.%Set(each, standing(each), "number") }
    set body.record = ##class(AdventDesk.Core.Promises).Record(.standing)
    set body.promises = []
    set iterator = promises("all").%GetIterator()
    while iterator.%GetNext(.index, .promise) {
        if (status = "all") || (promise.status = status) do body.promises.%Push(promise)
    }
    quit body
}

/// The promises of a supplier as they stand on a day, newest first:
/// promises("all") = the array, promises("truck", shipment) = the newest promise
/// about a truck. standing is that of AdventDesk.Core.Promises.Standing().
ClassMethod Collect(supplier As %String, name As %String, todayH As %Integer, ByRef products, Output promises, Output standing)
{
    kill promises
    set promises("all") = []
    do ##class(AdventDesk.Core.Promises).Standing(supplier, todayH, .standing)
    $$$ThrowOnError(##class(AdventDesk.Data.Promise).Rows(supplier, .rows))
    for n = 1:1:+$get(rows) {
        set promise = ..PromiseObject(rows(n), todayH, name, .products)
        do promises("all").%Push(promise)
        if '$data(promises("truck", promise.shipmentId)) set promises("truck", promise.shipmentId) = promise
    }
}

/// The Promise of the contract from a row of AdventDesk.Data.Promise.Row()
ClassMethod PromiseObject(row As %List, todayH As %Integer, name As %String, ByRef products) As %DynamicObject
{
    do ##class(AdventDesk.Core.Promises).State(row, todayH, .state)
    set promise = {}
    do promise.%Set("id", +$list(row, 1), "number")
    set promise.supplierId = $list(row, 2), promise.supplierName = name, promise.shipmentId = $list(row, 3)
    set promise.promisedDate = $list(row, 4)
    do ..SetOrNull(promise, "committedDeliveryDate", $list(row, 5))
    do ..SetOrNull(promise, "note", $list(row, 6))
    set promise.status = state("status")
    set promise.verdict = ##class(AdventDesk.Core.Promises).Verdict(state("status"), state("promisedH"), state("arrivedH"), todayH)
    set promise.madeOn = $list(row, 7)
    set promise.madeAt = $translate($piece($list(row, 8), ".", 1), " ", "T")_"Z"
    do ..SetOrNull(promise, "arrivalDate", ##class(AdventDesk.Core.Dates).ToISO(state("arrivedH")))
    do promise.%Set("daysLate", state("days"), $select(state("days") = "": "null", 1: "number"))
    // The day the check decided it; null while it is open, and in a look ahead that only shows what the day would bring
    do ..SetOrNull(promise, "checkedOn", $list(row, 11))
    do ..SetOrNull(promise, "issueId", $list(row, 12))
    set promise.lines = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, quantityShipped FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ? ORDER BY lineNumber", $list(row, 3))
    while (rs.%SQLCODE = 0) && rs.%Next() {
        set line = {"item": (rs.%Get("productId")), "itemName": ($get(products($zconvert(rs.%Get("productId"), "U")), rs.%Get("productId")))}
        do line.%Set("quantity", +rs.%Get("quantityShipped"), "number")
        do promise.lines.%Push(line)
    }
    // desk: written down from a call; supplier: the supplier answered a question of the desk himself
    set promise.source = $listget(row, 15, "desk")
    quit promise
}

/// The supplier as SCO has it: its uid and its name. 0 when there is none.
ClassMethod Supplier(id As %String, Output supplier As %String, Output name As %String) As %Boolean
{
    set (supplier, name) = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Supplier WHERE uid = ?", id)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit 0
    set supplier = rs.%Get("uid"), name = $select(rs.%Get("name") = "": supplier, 1: rs.%Get("name"))
    quit 1
}

ClassMethod SetOrNull(object As %DynamicObject, key As %String, value As %String) [ Private ]
{
    if value = "" { do object.%Set(key, "", "null") } else { do object.%Set(key, value) }
}

}
