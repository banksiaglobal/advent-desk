/// GET /baskets and GET /baskets/{id}: the baskets at risk before Christmas Eve.
/// The counting is AdventDesk.Core.Baskets; this class puts it into the shapes of
/// the contract and into words. A basket also carries the purchase orders the desk
/// placed for its parts and that SCO still has open (AdventDesk.Orders.Desk): the
/// board does not count them until the supplier ships them, so every figure and
/// status of a basket is what it was, and the orders stand next to it.
Class AdventDesk.API.Baskets Extends AdventDesk.API.Base
{

ClassMethod List() As %Status
{
    quit ..Send(..ListBody())
}

ClassMethod Get(id As %String) As %Status
{
    set body = ..DetailBody(id)
    if '$isobject(body) quit ..NotFound("Basket '"_id_"' does not exist.")
    quit ..Send(body)
}

/// The BasketList of the contract, worst first
ClassMethod ListBody() As %DynamicObject
{
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    set body = {"today": (##class(AdventDesk.Core.Dates).ToISO(board("today"))), "horizon": (##class(AdventDesk.Core.Dates).ToISO(board("horizon")))}
    set body.summary = {}
    do body.summary.%Set("total", board("count", "short") + board("count", "trucks") + board("count", "covered"), "number")
    do body.summary.%Set("short", board("count", "short"), "number")
    do body.summary.%Set("dependOnTrucks", board("count", "trucks"), "number")
    do body.summary.%Set("covered", board("count", "covered"), "number")
    do ##class(AdventDesk.Orders.Desk).OpenOrders(.open)
    do body.summary.%Set("onOrder", ..OnOrder(.board, .open), "number")
    set body.baskets = []
    set n = ""
    for {
        set n = $order(board("order", n), 1, id)
        quit:n=""
        do body.baskets.%Push(..Basket(.board, id, .open))
    }
    quit body
}

/// The BasketDetail of the contract, "" when there is no such basket
ClassMethod DetailBody(id As %String) As %DynamicObject
{
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    // The id as the data has it, whatever the case of the request
    set found = "", known = ""
    for {
        set known = $order(board("basket", known))
        quit:known=""
        if $zconvert(known, "U") = $zconvert(id, "U") set found = known
    }
    if found = "" quit ""
    set id = found

    do ##class(AdventDesk.Orders.Desk).OpenOrders(.open)
    set body = ..Basket(.board, id, .open)
    set limiting = board("basket", id, "limiting")
    set trucks = []
    if limiting '= "" {
        do ##class(AdventDesk.API.Shipments).Names("SC_Data.Supplier", .suppliers)
        do ##class(AdventDesk.Core.Baskets).Trucks(limiting, .list)
        set n = ""
        for {
            set n = $order(list(n), 1, truck)
            quit:n=""
            set $listbuild(shipment, supplier, committedH, units) = truck
            set pastDue = (committedH '= "") && (committedH < board("today"))
            set row = {"shipmentId": (shipment), "supplierId": (supplier), "supplierName": ($get(suppliers($zconvert(supplier, "U")), supplier))}
            set row.committedDeliveryDate = ##class(AdventDesk.Core.Dates).ToISO(committedH)
            do row.%Set("quantity", units, "number")
            do row.%Set("pastDue", pastDue, "boolean")
            // A shipment past its committed date is late already, no chance to estimate
            set chance = $select(pastDue: "", 1: ##class(AdventDesk.ML.LateDelivery).ChancePct(shipment))
            if chance = "" { do row.%Set("lateChancePct", "", "null") } else { do row.%Set("lateChancePct", +chance, "number") }
            do trucks.%Push(row)
        }
    }
    set body.verdict = ..Verdict(.board, id, trucks, .open)

    set body.parts = []
    set item = ""
    for {
        set item = $order(board("basket", id, "part", item), 1, quantity)
        quit:item=""
        set part = {"item": (item), "itemName": (board("part", item, "name"))}
        do part.%Set("quantityPerBasket", quantity, "number")
        do part.%Set("needed", board("part", item, "needed"), "number")
        do part.%Set("onShelf", board("part", item, "onShelf"), "number")
        do part.%Set("onRoad", board("part", item, "onRoad"), "number")
        do part.%Set("onOrder", +$get(open("part", item, "units")), "number")
        set part.status = board("part", item, "status")
        do body.parts.%Push(part)
    }
    set body.trucks = trucks
    quit body
}

/// How many baskets that are short have their limiting part on an open order of the desk
ClassMethod OnOrder(ByRef board, ByRef open) As %Integer
{
    set count = 0, id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        set limiting = board("basket", id, "limiting")
        if (board("basket", id, "status") = "short") && (limiting '= "") && $data(open("part", limiting)) set count = count + 1
    }
    quit count
}

/// The open purchase orders of the desk that carry a part of a basket, oldest
/// first: the BasketOrder of the contract. open is AdventDesk.Orders.Desk.OpenOrders().
ClassMethod Orders(ByRef board, id As %String, ByRef open) As %DynamicArray
{
    set orders = []
    for n = 1:1:+$get(open("list")) {
        set orderId = open("list", n), units = 0, lines = []
        set row = ##class(AdventDesk.Data.Order).%OpenId(+open("order", orderId))
        continue:'$isobject(row)
        set iterator = ##class(AdventDesk.Orders.Desk).Lines(row).%GetIterator()
        while iterator.%GetNext(.index, .line) {
            continue:'$data(board("basket", id, "part", line.item))
            set units = units + line.units
            do lines.%Push(line)
        }
        continue:lines.%Size()=0
        set deliveryH = ##class(AdventDesk.Core.Dates).ToH(row.requestedDeliveryDate)
        set order = {"orderId": (orderId), "supplierId": (row.supplierId), "supplierName": (row.supplierName)}
        set order.requestedShipDate = row.requestedShipDate, order.requestedDeliveryDate = row.requestedDeliveryDate
        do order.%Set("arrivesByHorizon", (deliveryH '= "") && (deliveryH <= board("horizon")), "boolean")
        do order.%Set("units", units, "number")
        set order.lines = lines
        set order.placedFor = row.basketId, order.placedForName = row.basketName
        set order.placedOn = row.placedOn, order.placedBy = row.placedBy
        do orders.%Push(order)
    }
    quit orders
}

/// The Basket of the contract from the board, with the open orders of the desk
/// for its parts when open (AdventDesk.Orders.Desk.OpenOrders()) is given
ClassMethod Basket(ByRef board, id As %String, ByRef open) As %DynamicObject
{
    set basket = {"id": (id), "name": (board("basket", id, "name"))}
    for key = "demand", "canBuild", "withTrucks", "short" {
        do basket.%Set(key, board("basket", id, key), "number")
    }
    set basket.status = board("basket", id, "status")
    set limiting = board("basket", id, "limiting")
    if limiting = "" {
        do basket.%Set("limitingItem", "", "null")
        do basket.%Set("limitingItemName", "", "null")
    } else {
        set basket.limitingItem = limiting, basket.limitingItemName = board("part", limiting, "name")
    }
    do basket.%Set("limitingItemShared", board("basket", id, "shared"), "boolean")
    do basket.%Set("limitingItemOnOrder", $select(limiting = "": 0, 1: +$get(open("part", limiting, "units"))), "number")
    set basket.orders = ..Orders(.board, id, .open)
    quit basket
}

/// One or two sentences on where the basket stands and what to do. With open
/// (AdventDesk.Orders.Desk.OpenOrders()) a basket that is short and whose part is
/// on order already says so, with the order, instead of "Order more today."
ClassMethod Verdict(ByRef board, id As %String, trucks As %DynamicArray, ByRef open) As %String
{
    set demand = board("basket", id, "demand"), status = board("basket", id, "status")
    set by = ##class(AdventDesk.Core.Dates).ShortLabel(board("horizon"))
    if status = "covered" {
        if demand = 0 quit "The demand plan asks for none of these by "_by_"."
        quit "The shelves hold every part for all "_..Count(demand)_" baskets the demand plan asks for by "_by_"."
    }
    set limiting = board("basket", id, "limiting")
    set name = ##class(AdventDesk.API.Today).PlainName(board("part", limiting, "name"))
    set count = trucks.%Size(), (late, pastDue) = 0
    set iterator = trucks.%GetIterator()
    while iterator.%GetNext(.index, .truck) {
        if truck.pastDue { set pastDue = pastDue + 1 } elseif (truck.%GetTypeOf("lateChancePct") = "number") && (truck.lateChancePct >= ##class(AdventDesk.ML.LateDelivery).LikelyLatePct()) { set late = late + 1 }
    }
    set truckWord = $select(count = 1: "the truck", 1: "all "_count_" trucks")

    if status = "short" {
        set part = board("part", limiting, "needed") - board("part", limiting, "onShelf") - board("part", limiting, "onRoad")
        set whose = $select(board("basket", id, "shared"): "across every basket that uses them", 1: "for this basket")
        set todo = $select($data(open("part", limiting)): ..Ordered(.board, limiting, part, .open), 1: "Order more today.")
        if count = 0 quit "No truck with "_name_" is on the road, and the warehouse is "_..Count(part)_" units short "_whose_". "_todo
        quit "Even if "_truckWord_" with "_name_" arrive"_$select(count = 1: "s", 1: "")_" on time, the warehouse is "_..Count(part)_" units short "_whose_". "_todo
    }

    set text = "The shelves cover "_..Count(board("basket", id, "canBuild"))_" of "_..Count(demand)_" baskets. The rest wait"_$select(board("basket", id, "shared"): ", with other baskets,", 1: "")_" for "_$select(count = 1: "1 truck", 1: count_" trucks")_" with "_name
    if pastDue + late = 0 quit text_", none of them expected late."
    set text = text_": "
    if pastDue > 0 set text = text_pastDue_" already past the committed date"_$select(late > 0: ", ", 1: "")
    if late > 0 set text = text_late_" likely late"
    quit text_"."
}

/// What stands in place of "Order more today." when the part is on an open
/// order of the desk: "264 units are on order from Golden Oven Bakery
/// (ADV-PO-1001), requested for Dec 18, before the end of Dec 24."
/// missing is what the board says is short of the part.
ClassMethod Ordered(ByRef board, item As %String, missing As %Numeric, ByRef open) As %String
{
    set orderId = open("part", item), units = +$get(open("part", item, "units"))
    set row = ##class(AdventDesk.Data.Order).%OpenId(+$get(open("order", orderId)))
    set deliveryH = $get(open("order", orderId, "delivery")), by = ##class(AdventDesk.Core.Dates).ShortLabel(board("horizon"))
    set text = ..Count(units)_" unit"_$select(units = 1: " is", 1: "s are")_" on order"_$select($isobject(row): " from "_row.supplierName, 1: "")_" ("_orderId_")"
    if deliveryH '= "" set text = text_", requested for "_##class(AdventDesk.Core.Dates).ShortLabel(deliveryH)_", "_$select(deliveryH <= board("horizon"): "before the end of "_by, 1: "after "_by_": too late for this plan")
    set text = text_"."
    if units < missing set text = text_" "_..Count(missing - units)_" more are still missing."
    quit text
}

/// "1,054"
ClassMethod Count(value As %Numeric) As %String
{
    quit $fnumber(value, ",")
}

}
