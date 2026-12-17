/// "Order now" over HTTP: the decision of the Baskets screen written back into SCO.
///   GET  /baskets/{id}/order    what the desk would order for the basket, and why
///   POST /baskets/{id}/order    orders exactly that: a purchase order in SCO
///   GET  /orders                the journal of the orders, where each stands in SCO now
///   POST /orders/{id}/cancel    takes an order back while SCO still has it open
/// The counting and the writing are AdventDesk.Orders.Desk; this class puts them
/// into the shapes of the contract and into words.
Class AdventDesk.API.Orders Extends AdventDesk.API.Base
{

ClassMethod Proposal(id As %String) As %Status
{
    set body = ..ProposalBody(id)
    if '$isobject(body) quit ..NotFound("Basket '"_id_"' does not exist.")
    quit ..Send(body)
}

ClassMethod Place(id As %String) As %Status
{
    set note = ""
    set request = ..JsonBody(.given)
    if given {
        if '$isobject(request) quit ..BadRequest("The body must be a JSON object with a 'note', or empty.")
        // The desk orders what it counted: nothing else can be sent along
        set other = "", iterator = request.%GetIterator()
        while iterator.%GetNext(.key, .value) {
            if key '= "note" set other = key
        }
        if other '= "" quit ..BadRequest("The desk orders what GET /baskets/{id}/order proposes: the units, the supplier and the days are counted, not sent. Only a 'note' can go with the order, not '"_other_"'.")
        if request.%IsDefined("note") && (request.%GetTypeOf("note") '= "null") {
            if request.%GetTypeOf("note") '= "string" quit ..BadRequest("'note' must be a text.")
            set note = $zstrip(request.note, "<>W")
            if $length(note) > ##class(AdventDesk.Orders.Desk).#NOTELENGTH quit ..BadRequest("'note' is at most "_##class(AdventDesk.Orders.Desk).#NOTELENGTH_" characters long.")
        }
    }
    if '##class(AdventDesk.Orders.Desk).Place(id, note, $username, .placed, .code, .why) quit ..Refuse(code, why)

    set body = {"orders": []}
    set n = ""
    for {
        set n = $order(placed(n), 1, row)
        quit:n=""
        continue:n'?1.N
        do body.orders.%Push(..Order(row))
    }
    do ..SetIssue(body, body.orders.%Get(0))
    set body.basket = ##class(AdventDesk.API.Baskets).DetailBody(placed("basket"))
    quit ..Send(body, "201 Created")
}

ClassMethod List() As %Status
{
    quit ..Send(..ListBody())
}

ClassMethod Cancel(id As %String) As %Status
{
    if '##class(AdventDesk.Orders.Desk).Cancel(id, $username, .row, .code, .why) quit ..Refuse(code, why)
    set body = {"order": (..Order(row))}
    do ..SetIssue(body, body.order)
    set basket = ##class(AdventDesk.API.Baskets).DetailBody(body.order.basketId)
    if $isobject(basket) { set body.basket = basket } else { do body.%Set("basket", "", "null") }
    quit ..Send(body)
}

/// The answer to a press that did nothing, by its code
ClassMethod Refuse(code As %String, why As %String) As %Status
{
    if code = "not_found" quit ..NotFound(why)
    if code = "conflict" quit ..SendError("409 Conflict", "conflict", why)
    if code = "rate_limited" quit ..SendError("429 Too Many Requests", "rate_limited", why)
    if code = "sco_unavailable" quit ..SendError("503 Service Unavailable", "sco_unavailable", why)
    quit ..SendError("500 Internal Server Error", "internal", why)
}

/// The issue of an order on top of an answer, null when the order answered none
ClassMethod SetIssue(body As %DynamicObject, order As %DynamicObject) [ Private ]
{
    if $isobject(order) && $isobject(order.issue) { set body.issue = order.issue } else { do body.%Set("issue", "", "null") }
}

/// The OrderProposal of the contract, "" when there is no such basket
ClassMethod ProposalBody(id As %String) As %DynamicObject
{
    if '##class(AdventDesk.Orders.Desk).Plan(id, .plan, .board) quit ""
    set id = plan("basket")
    set by = ##class(AdventDesk.Core.Dates).ShortLabel(board("horizon"))
    set body = {"today": (##class(AdventDesk.Core.Dates).ToISO(board("today"))), "horizon": (##class(AdventDesk.Core.Dates).ToISO(board("horizon")))}
    do ##class(AdventDesk.Orders.Desk).OpenOrders(.open)
    set body.basket = ##class(AdventDesk.API.Baskets).Basket(.board, id, .open)
    do body.%Set("orderable", plan("orderable"), "boolean")
    do ##class(AdventDesk.API.Shipments).SetOrNull(body, "reasonCode", plan("code"))
    do ##class(AdventDesk.API.Shipments).SetOrNull(body, "reason", plan("reason"))

    set body.orders = []
    for n = 1:1:plan("orders") {
        set order = {"supplierId": (plan("order", n, "supplier")), "supplierName": (plan("order", n, "supplierName")), "why": (plan("order", n, "why"))}
        set order.requestedShipDate = ##class(AdventDesk.Core.Dates).ToISO(plan("order", n, "ship"))
        set order.requestedDeliveryDate = ##class(AdventDesk.Core.Dates).ToISO(plan("order", n, "delivery"))
        do order.%Set("transitDays", plan("order", n, "days"), "number")
        do order.%Set("transitFromHistory", plan("order", n, "fromHistory"), "boolean")
        do order.%Set("arrivesByHorizon", plan("order", n, "inTime"), "boolean")
        set order.lines = []
        for m = 1:1:plan("order", n, "line") {
            set $listbuild(item, name, units, each, value) = plan("order", n, "line", m)
            set line = {"item": (item), "itemName": (name)}
            do line.%Set("units", units, "number")
            do line.%Set("unitPrice", each, "number")
            do line.%Set("value", value, "number")
            do line.%Set("needed", board("part", item, "needed"), "number")
            do line.%Set("onShelf", board("part", item, "onShelf"), "number")
            do line.%Set("onRoad", board("part", item, "onRoad"), "number")
            do order.lines.%Push(line)
        }
        do order.%Set("units", plan("order", n, "units"), "number")
        do order.%Set("value", +$fnumber(plan("order", n, "value"), "", 2), "number")
        set order.currency = plan("currency")
        do body.orders.%Push(order)
    }
    do body.%Set("units", plan("units"), "number")
    do body.%Set("value", +$fnumber(plan("value"), "", 2), "number")
    set body.currency = plan("currency")

    // The parts that are short and on an open order of the desk already
    set body.onOrder = []
    set item = ""
    for {
        set item = $order(plan("onOrder", item), 1, orderId)
        quit:item=""
        set row = {"item": (item), "itemName": (board("part", item, "name")), "orderId": (orderId)}
        do row.%Set("units", +$get(open("part", item, "units")), "number")
        do body.onOrder.%Push(row)
    }

    if plan("orders") = 0 {
        set body.summary = plan("reason")
        do body.%Set("saves", "", "null")
    } else {
        set first = ##class(AdventDesk.Orders.Desk).Goods(.plan, 1)_" from "_plan("order", 1, "supplierName")
        set when = "requested for "_##class(AdventDesk.Core.Dates).ShortLabel(plan("order", 1, "delivery"))_", "_$select(plan("order", 1, "inTime"): "before the end of "_by, 1: "after "_by_": too late for this plan")
        if plan("orders") = 1 {
            set body.summary = "Order "_first_" for "_##class(AdventDesk.API.Impact).Money(plan("value"), plan("currency"), 2)_", "_when_"."
        } else {
            set body.summary = plan("orders")_" purchase orders, "_$fnumber(plan("units"), ",")_" units for "_##class(AdventDesk.API.Impact).Money(plan("value"), plan("currency"), 2)_": the first is "_first_", "_when_"."
        }
        set body.saves = ..Saves(.board, .plan)
    }

    set body.limits = ..Limits()
    set body.assumptions = ..Assumptions()
    set body.fromData = ..FromData()
    quit body
}

/// What the units of a plan are worth, as the Impact of the contract
ClassMethod Saves(ByRef board, ByRef plan) As %DynamicObject
{
    merge worth = plan("worth")
    set ctx("by") = ##class(AdventDesk.Core.Dates).ShortLabel(board("horizon"))
    set impact = ##class(AdventDesk.API.Impact).Figure(.board, .ctx, .worth)
    if 'plan("inTime") {
        set impact.display = "No baskets by "_ctx("by")
        set impact.summary = "The order would be here after "_ctx("by")_": it adds no basket to this plan."
    } elseif worth("baskets") = 0 {
        set impact.summary = "The ordered units add no basket by themselves: another part holds the same baskets back."
    } else {
        set impact.summary = "With the ordered units the warehouse can build "_##class(AdventDesk.API.Impact).Plural(worth("baskets"), "more basket")_" of the plan to "_ctx("by")_", if they are here by then."
        set item = ""
        for {
            set item = $order(worth("part", item), 1, part)
            quit:item=""
            do impact.explain.steps.%Push(##class(AdventDesk.API.Impact).PartLine(.board, item)_", so "_##class(AdventDesk.API.Impact).Count($list(part, 1))_" are missing even if every truck arrives.")
        }
    }
    do ##class(AdventDesk.API.Impact).Unpriced(.board, .worth, impact)
    set impact.how = "The baskets that the shelf, every truck on the road and the ordered units build, less the baskets the shelf and the trucks build without them. Units that are on order already and come by "_ctx("by")_" count as there. "_##class(AdventDesk.API.Impact).#RULE
    quit impact
}

/// {daily, placedToday, remaining}: the guardrail of the day
ClassMethod Limits() As %DynamicObject
{
    set limits = {}
    do limits.%Set("daily", ##class(AdventDesk.Orders.Desk).DailyLimit(), "number")
    do limits.%Set("placedToday", ##class(AdventDesk.Orders.Desk).PlacedToday(), "number")
    do limits.%Set("remaining", ##class(AdventDesk.Orders.Desk).Remaining(), "number")
    quit limits
}

/// What an order leans on that the data does not hold: the assumptions of the
/// portfolio about an order, and what the desk leaves out
ClassMethod Assumptions() As %DynamicArray
{
    set all = []
    set iterator = ##class(AdventDesk.Portfolio.Plan).Assumptions().%GetIterator()
    while iterator.%GetNext(.key, .one) {
        if $listfind($listbuild("orderHandlingDays", "orderTransitDays"), one.name) do all.%Push(one)
    }
    do all.%Push({"name": "noRushPremium", "value": 0, "unit": "percent", "about": "The order is valued at the price of the part in the purchase orders of SCO. What a supplier adds for an order that has to leave at once is not in the data and is not added here; the portfolio adds an assumed premium when it weighs an order against other decisions."})
    do all.%Push({"name": "supplierAccepts", "value": 1, "unit": "yes", "about": "A purchase order in SCO is a request. The supplier ships it on the requested day in the daily feed of the demo; the committed day of the truck is the supplier's own."})
    quit all
}

ClassMethod FromData() As %DynamicArray
{
    set all = []
    do all.%Push("The units: what the demand plan to the horizon needs of the part, less the lots on the shelf that can still ship and the trucks on the road, over every basket that uses it (the board of GET /baskets).")
    do all.%Push("The supplier: one that has delivered the part before (SC_Data.SupplyShipment), by its deliveries on time, as GET /suppliers counts them.")
    do all.%Push("The price: the value of the lines of the part in the purchase orders of SCO divided by their units (SC_Data.PurchaseOrderLine).")
    do all.%Push("The days on the road: the median of the delivered trucks of that supplier, from ship date to arrival.")
    do all.%Push("What it saves: the baskets at their average price in the store orders (SC_Data.SalesOrderLine).")
    quit all
}

/// The OrderList of the contract: the journal, newest first, and where every
/// order stands in SCO now
ClassMethod ListBody() As %DynamicObject
{
    if '##class(AdventDesk.Config).Preview() do ##class(AdventDesk.Orders.Desk).Settle()
    set body = {"today": (##class(AdventDesk.Config).Today())}
    set body.summary = {}
    for state = "total", "open", "shipped", "delivered", "cancelled", "missing" {
        set count(state) = 0
    }
    set orders = []
    do ##class(AdventDesk.Data.Order).All(.ids)
    for n = 1:1:+$get(ids) {
        set order = ..Order(ids(n))
        continue:'$isobject(order)
        do orders.%Push(order)
        set count("total") = count("total") + 1, count(order.state) = $get(count(order.state)) + 1
    }
    for state = "total", "open", "shipped", "delivered", "cancelled", "missing" {
        do body.summary.%Set(state, count(state), "number")
    }
    set body.limits = ..Limits()
    set body.orders = orders
    quit body
}

/// The DeskOrder of the contract for a row of the journal: what the desk
/// remembers, and what SCO says now
ClassMethod Order(rowId As %Integer) As %DynamicObject
{
    set row = ##class(AdventDesk.Data.Order).%OpenId(rowId)
    if '$isobject(row) quit ""
    set state = ##class(AdventDesk.Orders.Desk).State(row.orderId, .about)
    // Taken back at the desk: that is what it is, whatever SCO was told since
    if row.status = "cancelled" set state = "cancelled"

    set order = {"orderId": (row.orderId), "state": (state)}
    do order.%Set("cancellable", (state = "open"), "boolean")
    set order.basketId = row.basketId, order.basketName = row.basketName
    set order.supplierId = row.supplierId, order.supplierName = row.supplierName, order.why = row.why
    set order.lines = ##class(AdventDesk.Orders.Desk).Lines(row)
    do order.%Set("units", +row.units, "number")
    do order.%Set("value", +row.orderValue, "number")
    set order.currency = row.currency
    set order.requestedShipDate = row.requestedShipDate, order.requestedDeliveryDate = row.requestedDeliveryDate
    do order.%Set("arrivesByHorizon", +row.arrivesByHorizon, "boolean")
    set order.horizon = row.horizon
    set order.saves = {"display": (row.display), "currency": (row.currency)}
    do order.saves.%Set("baskets", +row.baskets, "number")
    do order.saves.%Set("revenue", +row.revenue, "number")
    do ##class(AdventDesk.API.Shipments).SetOrNull(order, "note", row.note)
    set order.placedOn = row.placedOn, order.placedAt = ..Stamp(row.placedAt), order.placedBy = row.placedBy
    do ##class(AdventDesk.API.Shipments).SetOrNull(order, "cancelledBy", row.cancelledBy)
    do ##class(AdventDesk.API.Shipments).SetOrNull(order, "cancelledAt", ..Stamp(row.cancelledAt))

    if row.issueId = "" {
        do order.%Set("issue", "", "null")
    } else {
        set order.issue = {"id": (row.issueId), "state": ($select(row.issueState = "": "open", 1: row.issueState)), "note": (row.issueNote)}
        set order.issue.status = ##class(AdventDesk.Issues.Sco).Status(row.issueId)
    }

    if $get(about("shipment")) = "" {
        do order.%Set("shipment", "", "null")
    } else {
        set order.shipment = {"shipmentId": (about("shipment")), "status": ($select(state = "delivered": "delivered", 1: "on the road"))}
        do ##class(AdventDesk.API.Shipments).SetOrNull(order.shipment, "committedDeliveryDate", ##class(AdventDesk.Core.Dates).ToISO($get(about("committed"))))
        do ##class(AdventDesk.API.Shipments).SetOrNull(order.shipment, "arrivalDate", ##class(AdventDesk.Core.Dates).ToISO($get(about("arrived"))))
    }

    set sco = ..Sco(row.orderId)
    if $isobject(sco) { set order.sco = sco } else { do order.%Set("sco", "", "null") }

    set goods = "", iterator = order.lines.%GetIterator()
    while iterator.%GetNext(.index, .line) {
        set goods = goods_$select(goods = "": "", 1: ", ")_$fnumber(line.units, ",")_" "_##class(AdventDesk.API.Today).PlainName(line.itemName)
    }
    set where = $case(state, "open": "open in SCO, requested for "_..Day(row.requestedDeliveryDate), "shipped": "on the road"_$select($get(about("committed")) = "": "", 1: ", due "_##class(AdventDesk.Core.Dates).ShortLabel(about("committed"))), "delivered": "delivered"_$select($get(about("arrived")) = "": "", 1: " on "_##class(AdventDesk.Core.Dates).ShortLabel(about("arrived"))), "cancelled": "taken back"_$select(row.cancelledBy = "": "", 1: " by "_row.cancelledBy), : "no longer in SCO")
    set order.summary = goods_" from "_row.supplierName_" for "_row.basketName_": "_where_"."
    quit order
}

/// The purchase order as SCO holds it now, read from SC_Data. "" when SCO has none.
ClassMethod Sco(orderId As %String) As %DynamicObject
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, orderStatus, supplierId, orderPlacedDate, requestedShipDate, requestedDeliveryDate, changeOrderDate, orderValue, orderCurrency, shipToLocationId, dataSource FROM SC_Data.PurchaseOrder WHERE uid = ?", orderId)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    set sco = {"uid": (rs.%Get("uid")), "orderStatus": (rs.%Get("orderStatus")), "supplierId": (rs.%Get("supplierId"))}
    for key = "orderPlacedDate", "requestedShipDate", "requestedDeliveryDate", "changeOrderDate" {
        do ##class(AdventDesk.API.Shipments).SetOrNull(sco, key, ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Core.Dates).ToH(rs.%Get(key))))
    }
    do sco.%Set("orderValue", +rs.%Get("orderValue"), "number")
    set sco.orderCurrency = rs.%Get("orderCurrency"), sco.shipToLocationId = rs.%Get("shipToLocationId"), sco.dataSource = rs.%Get("dataSource")
    set sco.lines = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, lineNumber, productId, quantity, unitOfMeasure, ""value"" AS lineValue, valueCurrency, status FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ? ORDER BY uid", orderId)
    while (rs.%SQLCODE = 0) && rs.%Next() {
        set line = {"uid": (rs.%Get("uid")), "lineNumber": (rs.%Get("lineNumber")), "productId": (rs.%Get("productId"))}
        do line.%Set("quantity", +rs.%Get("quantity"), "number")
        set line.unitOfMeasure = rs.%Get("unitOfMeasure")
        do line.%Set("value", +rs.%Get("lineValue"), "number")
        set line.valueCurrency = rs.%Get("valueCurrency"), line.status = rs.%Get("status")
        do sco.lines.%Push(line)
    }
    quit sco
}

/// "2026-12-14T09:30:12Z" for a timestamp of the journal, "" for none
ClassMethod Stamp(value As %String) As %String [ CodeMode = expression ]
{
$select(value = "": "", 1: $translate($piece(value, ".", 1), " ", "T")_"Z")
}

/// "Dec 18" for YYYY-MM-DD
ClassMethod Day(date As %String) As %String [ CodeMode = expression ]
{
##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(date))
}

}
