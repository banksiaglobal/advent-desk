/// "Order now": the decision of the Baskets screen written back into SCO. A
/// basket that stays short even if every truck on the road arrives needs more of
/// a part; this class says what to order for it and from whom, places exactly
/// that as a purchase order in SCO, keeps a journal of it, and takes an order
/// back while SCO still has it open.
///
/// What is ordered is counted, never typed in:
///   units      for every part of the basket that is short on the board of
///              AdventDesk.Core.Baskets: what the plan needs less the shelf and
///              the trucks on the road, over every basket that uses the part.
///              It is the figure of the verdict of the basket and of the
///              "Order N more" line of Today.
///   supplier   of the suppliers that have delivered the part, one that can
///              have it here by the horizon, and of those the one with the best
///              record: by the reported days when it is judged by them, else by
///              all its deliveries (the rule of AdventDesk.Issues.Advice).
///   price      what a unit of the part costs in the purchase orders of SCO
///              (AdventDesk.Core.Impact.Costs), as the portfolio prices an order
///   days       the order leaves the supplier the day after it is placed (an
///              assumption of the portfolio) and is on the road for as long as
///              the trucks of that supplier were: the median of its deliveries
///   saves      the baskets the shelf, the trucks and the ordered units build,
///              less the baskets the shelf and the trucks build without them
///              (AdventDesk.Core.Impact), when the order comes by the horizon
///
/// The purchase order itself is written by the SCO Data API, in the production
/// (AdventDesk.Orders.Service). The board does not count a purchase order that
/// has not shipped: the order stands next to the basket until the supplier ships
/// it, and is a truck on the road from then on.
Class AdventDesk.Orders.Desk
{

/// The dataSource of a purchase order the desk placed. The daily feed ships such
/// an order on its requested ship day whatever else is waiting.
Parameter SOURCE = "advent-desk";

/// ADV-PO-1001, ADV-PO-1002, ...
Parameter PREFIX = "ADV-PO-";

/// The most purchase orders the desk places in a day (of the server, UTC) unless
/// ADVENT_DESK_ORDERS_DAILY or the setting ordersDailyLimit says otherwise. An
/// order is money, and the account of the online demo is public. 0 switches
/// ordering off.
Parameter DAILYLIMIT = 10;

/// The longest note a person can leave with an order
Parameter NOTELENGTH = 200;

/// Seconds a press of the button waits for another one to finish
Parameter LOCKSECONDS = 15;

ClassMethod DailyLimit() As %Integer
{
    set limit = ##class(AdventDesk.Alerts.Channels).Setting("ADVENT_DESK_ORDERS_DAILY", "ordersDailyLimit")
    quit $select(limit ? 1.4N: +limit, 1: ..#DAILYLIMIT)
}

/// Purchase orders placed today, taken back or not
ClassMethod PlacedToday() As %Integer
{
    quit ##class(AdventDesk.Data.Order).PlacedSince($zdate(+$ztimestamp, 3)_" 00:00:00")
}

/// How many purchase orders can still be placed today
ClassMethod Remaining() As %Integer
{
    set left = ..DailyLimit() - ..PlacedToday()
    quit $select(left > 0: left, 1: 0)
}

/// The id of a basket as the board has it, whatever the case of the request. ""
/// when the board has no such basket.
ClassMethod Find(ByRef board, id As %String) As %String
{
    set found = "", known = ""
    for {
        set known = $order(board("basket", known))
        quit:known=""
        if $zconvert(known, "U") = $zconvert(id, "U") set found = known
    }
    quit found
}

/// Where a purchase order stands, read from SCO now:
///   open       SCO has it as Open: the supplier has not shipped it
///   shipped    it is on a truck on the road
///   delivered  every truck that carried it has arrived
///   cancelled  SCO has it as Cancelled
///   missing    SCO has no such order
/// about("orderStatus") is the status in SCO, about("shipment") the first truck
/// that carries it, with about("committed") and about("arrived") as day numbers.
ClassMethod State(orderId As %String, Output about) As %String
{
    kill about
    set status = ##class(AdventDesk.Orders.Sco).Status(orderId)
    if status = "" quit "missing"
    set about("orderStatus") = status
    if $zconvert(status, "U") = "CANCELLED" quit "cancelled"
    set (trucks, onRoad) = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT s.uid, s.status, s.committedTimeOfArrival, s.actualTimeOfArrival FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE l.purchaseOrderId = ? ORDER BY s.uid", orderId)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set truck = rs.%Get("uid")
        continue:(truck="")||$data(seen(truck))
        set seen(truck) = "", trucks = trucks + 1
        if $zconvert(rs.%Get("status"), "U") = "SHIPPED" set onRoad = onRoad + 1
        if trucks = 1 {
            set about("shipment") = truck
            set about("committed") = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
            set about("arrived") = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival"))
        }
    }
    if trucks > 0 quit $select(onRoad > 0: "shipped", 1: "delivered")
    if $zconvert(status, "U") = "OPEN" quit "open"
    quit $select($zconvert(status, "U") = "CLOSED": "delivered", 1: "shipped")
}

/// The purchase orders of the desk that SCO still has open, oldest first:
///   open("order", orderId)                    the row of AdventDesk.Data.Order
///   open("order", orderId, "delivery")        the requested delivery day, a day number
///   open("list", n)                           the order ids, oldest first
///   open("part", item)                        the oldest open order with the part
///   open("part", item, "units")               units of the part on open orders
///   open("part", item, "order", orderId)      units of the part on that order
/// An order that has shipped is not here: its units are on the road, and the
/// board counts them.
ClassMethod OpenOrders(Output open)
{
    kill open
    do ##class(AdventDesk.Data.Order).Placed(.ids)
    for n = 1:1:+$get(ids) {
        set row = ##class(AdventDesk.Data.Order).%OpenId(ids(n))
        continue:'$isobject(row)
        continue:..State(row.orderId)'="open"
        set open("order", row.orderId) = ids(n)
        set open("order", row.orderId, "delivery") = ##class(AdventDesk.Core.Dates).ToH(row.requestedDeliveryDate)
        set open("list", $increment(open("list"))) = row.orderId
        set iterator = ..Lines(row).%GetIterator()
        while iterator.%GetNext(.index, .line) {
            continue:line.item=""
            if '$data(open("part", line.item)) set open("part", line.item) = row.orderId
            set open("part", line.item, "units") = $get(open("part", line.item, "units")) + line.units
            set open("part", line.item, "order", row.orderId) = $get(open("part", line.item, "order", row.orderId)) + line.units
        }
    }
}

/// The lines of a row of the journal: [{item, itemName, units, unitPrice, value}]
ClassMethod Lines(row As AdventDesk.Data.Order) As %DynamicArray
{
    set lines = ""
    try {
        set lines = [].%FromJSON($select(row.lines = "": "[]", 1: row.lines))
    } catch ex {
        set lines = ""
    }
    quit $select($isobject(lines) && lines.%IsA("%DynamicArray"): lines, 1: [])
}

/// What an order is counted from, read once:
///   facts("cost", UPPER(part))           what a unit costs in the purchase orders
///   facts("currency")
///   facts("price", ...)                  AdventDesk.Core.Impact.Prices()
///   facts("stats", ...)                  AdventDesk.API.Suppliers.Collect()
///   facts("name", UPPER(supplier))       the name of a supplier
///   facts("transit", supplier)           $listbuild(median days on the road, deliveries)
///   facts("delivers", part, supplier)    for every part that is short on the board
///   facts("assume", name)                the assumptions of the portfolio
///   facts("limit"), facts("placedToday") the daily limit and what it has seen today
ClassMethod Facts(ByRef board, Output facts)
{
    kill facts
    do ##class(AdventDesk.Core.Impact).Costs(.cost, .currency)
    merge facts("cost") = cost
    set facts("currency") = currency
    do ##class(AdventDesk.Core.Impact).Prices(.price)
    merge facts("price") = price
    do ##class(AdventDesk.API.Suppliers).Collect(.stats)
    merge facts("stats") = stats
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Supplier", .names)
    merge facts("name") = names
    set iterator = ##class(AdventDesk.Portfolio.Plan).Assumptions().%GetIterator()
    while iterator.%GetNext(.key, .one) {
        set facts("assume", one.name) = one.value
    }
    set facts("limit") = ..DailyLimit(), facts("placedToday") = ..PlacedToday()

    // How long the trucks of every supplier were on the road
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId, actualShipDate, actualTimeOfArrival FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL AND actualShipDate IS NOT NULL")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set supplier = rs.%Get("supplierId")
        set shipped = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualShipDate")), arrived = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival"))
        continue:(supplier="")||(shipped="")||(arrived="")||(arrived<shipped)
        set days(supplier, arrived - shipped) = $get(days(supplier, arrived - shipped)) + 1
        set days(supplier) = $get(days(supplier)) + 1
    }
    set supplier = ""
    for {
        set supplier = $order(days(supplier), 1, count)
        quit:supplier=""
        // The median: the day the middle delivery took
        set middle = (count + 1) \ 2, passed = 0, day = ""
        for {
            set day = $order(days(supplier, day), 1, trucks)
            quit:day=""
            set passed = passed + trucks
            quit:passed>=middle
        }
        set facts("transit", supplier) = $listbuild(+day, count)
    }

    // Who has delivered the parts that are short
    set item = ""
    for {
        set item = $order(board("part", item))
        quit:item=""
        continue:(board("part", item, "status") '= "short")
        // No DISTINCT: it would return the ids in upper case
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT s.supplierId FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE l.productId = ? AND s.status = 'Delivered'", item)
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        while rs.%Next() {
            if rs.%Get("supplierId") '= "" set facts("delivers", item, rs.%Get("supplierId")) = ""
        }
    }
}

/// What the desk would order for a basket now. 0 when the board has no such
/// basket. board is the board the plan was counted on.
///   plan("basket")                       the id of the basket as the data has it
///   plan("orderable")                    1 when the button can be pressed
///   plan("code"), plan("reason")         why not: nothing (the basket is not short),
///                                        onOrder (its short parts are on order already),
///                                        noSupplier, noPrice, off (the limit is 0),
///                                        limit (the day's orders are used up)
///   plan("order", n, ...)                one purchase order per supplier: "supplier",
///                                        "supplierName", "why", "ship", "delivery" (day
///                                        numbers), "days", "fromHistory", "inTime",
///                                        "units", "value"
///   plan("order", n, "line", m)          $listbuild(part, name, units, unit price, value)
///   plan("orders"), plan("units"), plan("value"), plan("currency")
///   plan("onOrder", part)                the open order that has the part already
///   plan("worth", ...)                   AdventDesk.Core.Impact.Worth() of the units
///                                        that come by the horizon
///   plan("inTime")                       1 when at least one order comes by the horizon
ClassMethod Plan(basketId As %String, Output plan, Output board, todayH As %Integer = "") As %Boolean
{
    kill plan, board
    do ##class(AdventDesk.Core.Baskets).Board(.board, todayH)
    set id = ..Find(.board, basketId)
    if id = "" quit 0
    do ..OpenOrders(.open)
    do ..Facts(.board, .facts)
    do ..PlanOn(.board, id, .open, .facts, .plan)
    quit 1
}

/// The plan for a basket of a board, from what OpenOrders() and Facts() read.
/// Only counts: the tests hand it boards and facts of their own.
ClassMethod PlanOn(ByRef board, id As %String, ByRef open, ByRef facts, Output plan)
{
    kill plan
    set plan("basket") = id, plan("orderable") = 0, plan("code") = "", plan("reason") = ""
    set plan("orders") = 0, plan("units") = 0, plan("value") = 0, plan("inTime") = 0
    set plan("currency") = $get(facts("currency"), "USD")
    set horizonH = board("horizon"), by = ##class(AdventDesk.Core.Dates).ShortLabel(horizonH)
    set shipH = board("today") + $get(facts("assume", "orderHandlingDays"), 1)
    set name = board("basket", id, "name")

    // The parts of the basket that are short even if every truck arrives
    set item = ""
    for {
        set item = $order(board("basket", id, "part", item))
        quit:item=""
        continue:(board("part", item, "status") '= "short")
        if $data(open("part", item), order) set plan("onOrder", item) = order continue
        set short(item) = ..Gap(.board, item)
    }
    set status = board("basket", id, "status")
    if '$data(short) {
        if $data(plan("onOrder")) {
            set plan("code") = "onOrder", plan("reason") = ..OnOrder(.board, .plan, .open)
        } else {
            set plan("code") = "nothing"
            set plan("reason") = $select(status = "trucks": name_" is not short: the shelf and the trucks on the road bring every part for it. The trucks are what to watch, there is nothing to order.", 1: name_" is not short: the shelves hold every part for it. There is nothing to order.")
        }
        quit
    }

    set failed = 0, item = ""
    for {
        set item = $order(short(item), 1, units)
        quit:item=""
        set part = ##class(AdventDesk.API.Today).PlainName(board("part", item, "name"))
        set each = $get(facts("cost", $zconvert(item, "U")))
        if each = "" {
            set failed = 1, plan("code") = "noPrice", plan("reason") = "No purchase order in SCO prices "_part_", so the desk cannot value an order for it."
            quit
        }
        if '..Choose(item, part, shipH, horizonH, .facts, .choice) {
            set failed = 1, plan("code") = "noSupplier", plan("reason") = "No supplier has delivered "_part_" before, so the desk has nobody to order it from."
            quit
        }
        set supplier = choice("supplier")
        if '$data(bySupplier(supplier), n) {
            set n = $increment(plan("orders")), bySupplier(supplier) = n
            merge plan("order", n) = choice
            set plan("order", n, "ship") = shipH, plan("order", n, "units") = 0, plan("order", n, "value") = 0
        }
        set value = +$fnumber(units * each, "", 2)
        set plan("order", n, "line", $increment(plan("order", n, "line"))) = $listbuild(item, board("part", item, "name"), units, each, value)
        set plan("order", n, "units") = plan("order", n, "units") + units, plan("order", n, "value") = plan("order", n, "value") + value
        set plan("units") = plan("units") + units, plan("value") = plan("value") + value
        if choice("inTime") set ordered(item) = units, plan("inTime") = 1
    }
    if failed {
        kill plan("order")
        set plan("orders") = 0, plan("units") = 0, plan("value") = 0, plan("inTime") = 0
        quit
    }

    // What the units are worth. What is on order already and comes by the horizon
    // counts as there: the new units are not credited with its baskets.
    do ##class(AdventDesk.Core.Impact).Supply(.board, .full)
    set item = ""
    for {
        set item = $order(open("part", item))
        quit:item=""
        continue:'$data(full(item))
        set order = ""
        for {
            set order = $order(open("part", item, "order", order), 1, units)
            quit:order=""
            set deliveryH = $get(open("order", order, "delivery"))
            if (deliveryH '= "") && (deliveryH <= horizonH) set full(item) = full(item) + units
        }
    }
    merge with = full
    set item = ""
    for {
        set item = $order(ordered(item), 1, units)
        quit:item=""
        set with(item) = with(item) + units
    }
    merge price = facts("price")
    do ##class(AdventDesk.Core.Impact).Worth(.board, .with, .full, .price, .worth)
    do ##class(AdventDesk.Core.Impact).Parts(.board, .full, .ordered, .price, .worth, 1)
    merge plan("worth") = worth

    // The guardrail of the day
    set limit = +$get(facts("limit"), ..#DAILYLIMIT), placed = +$get(facts("placedToday"))
    if limit = 0 {
        set plan("code") = "off", plan("reason") = "Ordering from the desk is switched off on this server."
    } elseif (placed + plan("orders")) > limit {
        set plan("code") = "limit", plan("reason") = "The desk places at most "_limit_" purchase order"_$select(limit = 1: "", 1: "s")_" a day and has placed "_placed_" today. It can order again tomorrow."
    } else {
        set plan("orderable") = 1
    }
}

/// The units of a part that are missing even if every truck arrives, a whole number
ClassMethod Gap(ByRef board, item As %String) As %Integer
{
    set gap = board("part", item, "needed") - board("part", item, "onShelf") - board("part", item, "onRoad")
    if gap '> 0 quit 0
    quit (gap \ 1) + (gap > (gap \ 1))
}

/// Chooses the supplier of a part: 0 when nobody has delivered it.
///   choice("supplier"), choice("supplierName")
///   choice("days")           days on the road
///   choice("fromHistory")    1 when the days are the median of its deliveries, 0 for the assumption
///   choice("delivery")       the day it would be here, a day number
///   choice("inTime")         1 when that day is not after the horizon
///   choice("why")            the choice in a sentence or two, with its figures
ClassMethod Choose(item As %String, part As %String, shipH As %Integer, horizonH As %Integer, ByRef facts, Output choice) As %Boolean
{
    kill choice
    set count = 0, bestKey = "", supplier = ""
    for {
        set supplier = $order(facts("delivers", item, supplier))
        quit:supplier=""
        set count = count + 1
        set deliveries = +$get(facts("stats", supplier, "deliveries")), week = +$get(facts("stats", supplier, "weekDeliveries"))
        set judged = ##class(AdventDesk.API.Suppliers).Judged(week)
        // By the reported days when they are enough to judge by, else by the whole record
        set key = $select(judged: 2 + (+$get(facts("stats", supplier, "weekOnTime")) / week), deliveries > 0: +$get(facts("stats", supplier, "onTime")) / deliveries, 1: -1)
        if (bestKey = "") || (key > bestKey) set bestKey = key
        set transit = $get(facts("transit", supplier))
        set days = $select(transit = "": +$get(facts("assume", "orderTransitDays"), 3), 1: +$list(transit, 1))
        set inTime = ((shipH + days) <= horizonH)
        // One that can be here by the horizon first, and of those the best record;
        // when nobody can, the soonest. Then the more deliveries, then the id.
        set sorted('inTime, $select(inTime: 0, 1: days), -key, -deliveries, supplier) = $listbuild(days, transit '= "", judged, key)
    }
    if count = 0 quit 0
    set late = $order(sorted("")), days = $order(sorted(late, "")), key = $order(sorted(late, days, "")), deliveries = $order(sorted(late, days, key, ""))
    set supplier = $order(sorted(late, days, key, deliveries, ""), 1, about)
    set $listbuild(days, fromHistory, judged, key) = about
    set name = $get(facts("name", $zconvert(supplier, "U")), supplier)
    set choice("supplier") = supplier, choice("supplierName") = name
    set choice("days") = days, choice("fromHistory") = fromHistory
    set choice("delivery") = shipH + days, choice("inTime") = 'late

    set by = ##class(AdventDesk.Core.Dates).ShortLabel(horizonH)
    if judged {
        set record = (+$get(facts("stats", supplier, "weekOnTime")))_" of "_(+$get(facts("stats", supplier, "weekDeliveries")))_" trucks on time "_$get(facts("stats", "weekName"), "in the last 7 days")
    } elseif +$get(facts("stats", supplier, "deliveries")) > 0 {
        set record = $fnumber(+$get(facts("stats", supplier, "onTime")), ",")_" of "_$fnumber(+$get(facts("stats", supplier, "deliveries")), ",")_" trucks on time over its whole history"
    } else {
        set record = "no delivery yet to judge it by"
    }
    if late {
        set why = "No supplier that delivers "_part_" can have them here by "_by_". "_name_" is the soonest: "_record_"."
    } elseif count = 1 {
        set why = name_" is the only supplier that has delivered "_part_": "_record_"."
    } elseif key = bestKey {
        set why = name_" has the best record of the "_count_" suppliers that deliver "_part_": "_record_"."
    } else {
        set why = name_" has the best record of the suppliers that can have "_part_" here by "_by_": "_record_"."
    }
    if fromHistory {
        set why = why_" Its trucks are "_days_" day"_$select(days = 1: "", 1: "s")_" on the road, the median of its "_$fnumber($list(facts("transit", supplier), 2), ",")_" deliveries."
    } else {
        set why = why_" SCO holds no truck of its past to go by: "_days_" days on the road is an assumption."
    }
    set choice("why") = why
    quit 1
}

/// Why nothing is to order for a basket whose short parts are on order already
ClassMethod OnOrder(ByRef board, ByRef plan, ByRef open) As %String [ Private ]
{
    set text = "", item = ""
    for {
        set item = $order(plan("onOrder", item), 1, order)
        quit:item=""
        set row = ##class(AdventDesk.Data.Order).%OpenId(+$get(open("order", order)))
        set part = ##class(AdventDesk.API.Today).PlainName(board("part", item, "name"))
        set one = part_" are on order already: purchase order "_order
        if $isobject(row) set one = one_" from "_row.supplierName_", "_$fnumber(+$get(open("part", item, "order", order)), ",")_" units requested for "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(row.requestedDeliveryDate))
        set text = text_$select(text = "": "", 1: " ")_one_"."
    }
    quit text_" The desk keeps one open order for a part: take it back to order again."
}

/// ADV-PO-1001, ADV-PO-1002, ...: an id neither SCO nor the journal has
ClassMethod NewUid() As %String
{
    for {
        set uid = ..#PREFIX_(1000 + $increment(^AdventDesk.Config("orderNumber")))
        quit:('##class(AdventDesk.Orders.Sco).Exists(uid))&&('##class(AdventDesk.Data.Order).ByOrder(uid))
    }
    quit uid
}

/// A day number as SCO wants a date: 2026-12-15T00:00:00Z
ClassMethod Stamp(h As %Integer) As %String [ CodeMode = expression ]
{
##class(AdventDesk.Core.Dates).ToISO(h)_"T00:00:00Z"
}

/// The bodies of the SCO Data API for the orders of a plan: bodies(n) with its
/// lines in lineItems, under a new id each
ClassMethod Bodies(ByRef plan, ByRef board, Output bodies)
{
    kill bodies
    set warehouse = ##class(AdventDesk.Config).WarehouseId()
    for n = 1:1:plan("orders") {
        set uid = ..NewUid()
        set body = {"uid": (uid), "supplierId": (plan("order", n, "supplier")), "orderStatus": "Open", "orderCurrency": (plan("currency")), "shipToLocationId": (warehouse), "dataSource": (..#SOURCE)}
        set body.orderPlacedDate = ..Stamp(board("today"))
        set body.requestedShipDate = ..Stamp(plan("order", n, "ship")), body.requestedDeliveryDate = ..Stamp(plan("order", n, "delivery"))
        do body.%Set("orderValue", +$fnumber(plan("order", n, "value"), "", 2), "number")
        set body.lineItems = []
        for m = 1:1:plan("order", n, "line") {
            set $listbuild(item, name, units, each, value) = plan("order", n, "line", m)
            set line = {"uid": (uid_"-"_(m * 10)), "lineNumber": (""_(m * 10)), "productId": (item), "unitOfMeasure": "Each", "valueCurrency": (plan("currency")), "status": "Active"}
            do line.%Set("quantity", units, "number")
            do line.%Set("value", value, "number")
            set line.requestedShipDate = body.requestedShipDate, line.requestedDeliveryDate = body.requestedDeliveryDate
            do body.lineItems.%Push(line)
        }
        set bodies(n) = body
    }
}

/// The press of the button: places what Plan() proposes for the basket now, all
/// of its purchase orders or none, writes the journal, closes the open issue
/// about the basket and tells the log. 1 when it did, with
///   placed(n)        the rows of AdventDesk.Data.Order, one per purchase order
///   placed("basket") the id of the basket as the data has it
/// Otherwise code is not_found, conflict (nothing to order, or on order
/// already), rate_limited (the limit of the day), sco_unavailable (SCO or its
/// production did not take the order) or internal, and why says it in a sentence.
ClassMethod Place(basketId As %String, note As %String = "", by As %String = "", Output placed, Output code As %String, Output why As %String) As %Boolean
{
    kill placed
    set code = "", why = ""
    // One press at a time: the second one must see the order of the first
    lock +^AdventDesk.Orders:..#LOCKSECONDS
    if '$test {
        set code = "conflict", why = "Another order is being placed right now. Try again in a moment."
        quit 0
    }
    try {
        do ..PlaceLocked(basketId, note, by, .placed, .code, .why)
    } catch ex {
        while $tlevel > 0 { trollback 1 }
        set code = "internal", why = $system.Status.GetOneErrorText(ex.AsStatus())
    }
    lock -^AdventDesk.Orders
    quit code=""
}

ClassMethod PlaceLocked(basketId As %String, note As %String, by As %String, Output placed, Output code As %String, Output why As %String) [ Private ]
{
    do ..Settle()
    if '..Plan(basketId, .plan, .board) {
        set code = "not_found", why = "Basket '"_basketId_"' does not exist."
        quit
    }
    set id = plan("basket")
    if 'plan("orderable") {
        set code = $case(plan("code"), "limit": "rate_limited", "off": "rate_limited", : "conflict"), why = plan("reason")
        quit
    }

    do ..Bodies(.plan, .board, .bodies)
    set orders = [], ids = []
    for n = 1:1:plan("orders") {
        do orders.%Push(bodies(n)), ids.%Push(bodies(n).uid)
    }
    set sc = ##class(AdventDesk.Orders.Service).Ask("place", {"orders": (orders)}, by, .answer)
    if $$$ISOK(sc) && ('$isobject(answer.orders) || (answer.orders.%Size() '= plan("orders"))) set sc = $$$ERROR($$$GeneralError, "SCO gave back fewer orders than were sent")
    if $$$ISERR(sc) {
        do ..Undo(ids, by, .left)
        set code = "sco_unavailable", why = "SCO did not take the order: "_##class(AdventDesk.Orders.Operation).Reason(sc)_". "_$select(left = "": "Nothing was ordered.", 1: "Still in SCO, to be looked at there: "_left_".")
        quit
    }

    // The journal: what SCO has no place for
    set issue = ##class(AdventDesk.Issues.Sco).OpenAbout("Product", id, "basket")
    set issueNote = $select(issue = "": "", 1: ..IssueNote(.plan, .bodies, note))
    set stamp = $zdatetime($ztimestamp, 3, 1), horizon = ##class(AdventDesk.Core.Dates).ToISO(board("horizon"))
    set saved = $$$OK
    tstart
    for n = 1:1:plan("orders") {
        set row = ##class(AdventDesk.Data.Order).%New()
        set row.orderId = bodies(n).uid, row.basketId = id, row.basketName = board("basket", id, "name")
        set row.supplierId = plan("order", n, "supplier"), row.supplierName = plan("order", n, "supplierName"), row.why = $extract(plan("order", n, "why"), 1, 1000)
        set lines = []
        for m = 1:1:plan("order", n, "line") {
            set $listbuild(item, name, units, each, value) = plan("order", n, "line", m)
            set line = {"item": (item), "itemName": (name)}
            do line.%Set("units", units, "number"), line.%Set("unitPrice", each, "number"), line.%Set("value", value, "number")
            do lines.%Push(line)
        }
        set row.lines = lines.%ToJSON(), row.units = plan("order", n, "units"), row.orderValue = +$fnumber(plan("order", n, "value"), "", 2), row.currency = plan("currency")
        set row.requestedShipDate = ##class(AdventDesk.Core.Dates).ToISO(plan("order", n, "ship")), row.requestedDeliveryDate = ##class(AdventDesk.Core.Dates).ToISO(plan("order", n, "delivery"))
        set row.arrivesByHorizon = plan("order", n, "inTime"), row.horizon = horizon
        set row.baskets = plan("worth", "baskets"), row.revenue = plan("worth", "revenue"), row.display = ..Display(.plan)
        set row.note = note, row.placedOn = ##class(AdventDesk.Core.Dates).ToISO(board("today")), row.placedAt = stamp, row.placedBy = by
        set row.issueId = issue, row.issueState = $select(issue = "": "", 1: "pending"), row.issueNote = issueNote
        set saved = row.%Save()
        quit:$$$ISERR(saved)
        set placed(n) = row.%Id()
    }
    if $$$ISERR(saved) {
        trollback
        kill placed
        do ..Undo(ids, by, .left)
        set code = "internal", why = "The desk could not write its journal: "_##class(AdventDesk.Orders.Operation).Reason(saved)_". "_$select(left = "": "Nothing was ordered.", 1: "Still in SCO, to be looked at there: "_left_".")
        quit
    }
    tcommit
    set placed("basket") = id

    // The order answers the issue about the basket. While SCO analyses an issue it
    // closes none: the order stands, and the issue is closed at the next look.
    do ..Settle()

    for n = 1:1:plan("orders") {
        do ##class(AdventDesk.Events.Log).Publish("order.placed", ..Title(.plan, n, bodies(n).uid, board("basket", id, "name")), "baskets", {"basket": (id), "order": (bodies(n).uid)}, "order|"_bodies(n).uid)
    }
    do ##class(AdventDesk.Events.Watch).Collect(1)
    do ..Refresh(.board, .plan, id)
}

/// Takes orders away again after a placement that failed: SCO may hold one when
/// its production answered too late. left names what could not be taken away.
ClassMethod Undo(ids As %DynamicArray, by As %String, Output left As %String) [ Private ]
{
    set left = "", there = []
    set iterator = ids.%GetIterator()
    while iterator.%GetNext(.index, .uid) {
        if ##class(AdventDesk.Orders.Sco).Exists(uid) do there.%Push(uid)
    }
    quit:there.%Size()=0
    do ##class(AdventDesk.Orders.Service).Ask("remove", {"orderIds": (there)}, by)
    set iterator = there.%GetIterator()
    while iterator.%GetNext(.index, .uid) {
        if ##class(AdventDesk.Orders.Sco).Exists(uid) set left = left_$select(left = "": "", 1: ", ")_uid
    }
}

/// "553 baskets, $31,609" of a plan, or why none
ClassMethod Display(ByRef plan) As %String
{
    if 'plan("inTime") quit "Arrives after the horizon"
    if plan("worth", "baskets") = 0 quit "No baskets by itself"
    set display = $fnumber(plan("worth", "baskets"), ",")_" basket"_$select(plan("worth", "baskets") = 1: "", 1: "s")
    if plan("worth", "unpriced") < plan("worth", "baskets") set display = display_", "_##class(AdventDesk.API.Impact).Money(plan("worth", "revenue"), plan("worth", "currency"))
    quit display
}

/// "264 Dark Chocolate Santas" for the lines of an order of a plan
ClassMethod Goods(ByRef plan, n As %Integer) As %String
{
    set goods = ""
    for m = 1:1:plan("order", n, "line") {
        set $listbuild(item, name, units) = plan("order", n, "line", m)
        set goods = goods_$select(goods = "": "", m = plan("order", n, "line"): " and ", 1: ", ")_$fnumber(units, ",")_" "_##class(AdventDesk.API.Today).PlainName(name)
    }
    quit goods
}

/// The line of the log for an order
ClassMethod Title(ByRef plan, n As %Integer, uid As %String, basket As %String) As %String
{
    quit "Ordered "_..Goods(.plan, n)_" from "_plan("order", n, "supplierName")_" for "_basket_": purchase order "_uid_", requested for "_##class(AdventDesk.Core.Dates).ShortLabel(plan("order", n, "delivery"))
}

/// What closes the issue about the basket:
/// "Ordered 264 Dark Chocolate Santas from Golden Oven Bakery: purchase order ADV-PO-1001, requested for Dec 18."
ClassMethod IssueNote(ByRef plan, ByRef bodies, note As %String = "") As %String
{
    set text = ""
    for n = 1:1:plan("orders") {
        set text = text_$select(text = "": "Ordered ", 1: "; ")_..Goods(.plan, n)_" from "_plan("order", n, "supplierName")_": purchase order "_bodies(n).uid_", requested for "_##class(AdventDesk.Core.Dates).ShortLabel(plan("order", n, "delivery"))
    }
    set text = text_"."
    if (note '= "") && ($length(text_" "_note) <= ##class(AdventDesk.Issues.Sco).#DATALENGTH) set text = text_" "_note
    quit $extract(text, 1, ##class(AdventDesk.Issues.Sco).#DATALENGTH)
}

/// The other baskets that need a part of the plan have an issue of their own,
/// and its advice has changed with the order: SCO is asked for a fresh analysis.
/// Never more than that: an issue without a fresh recommendation is still an issue.
ClassMethod Refresh(ByRef board, ByRef plan, id As %String) [ Private ]
{
    for n = 1:1:plan("orders") {
        for m = 1:1:plan("order", n, "line") {
            set item = $list(plan("order", n, "line", m), 1), other = ""
            for {
                set other = $order(board("part", item, "basket", other), 1, need)
                quit:other=""
                if (other '= id) && (need > 0) set others(other) = ""
            }
        }
    }
    do ..Analyse(.others)
}

ClassMethod Analyse(ByRef baskets) [ Private ]
{
    set basket = ""
    for {
        set basket = $order(baskets(basket))
        quit:basket=""
        set issue = ##class(AdventDesk.Issues.Sco).OpenAbout("Product", basket, "basket")
        if issue '= "" do ##class(AdventDesk.Issues.Sco).Analyse(issue)
    }
}

/// Closes the issues that an order answered and that SCO would not close at the
/// time, because it was analysing them. Returns how many it closed. Called at
/// every press and every look at the orders, and by the daily feed.
ClassMethod Settle() As %Integer
{
    set closed = 0
    do ##class(AdventDesk.Data.Order).Pending(.ids)
    for n = 1:1:+$get(ids) {
        set row = ##class(AdventDesk.Data.Order).%OpenId(ids(n))
        continue:'$isobject(row)
        // An order that was taken back answers nothing
        if (row.status '= "placed") || (row.issueId = "") {
            set row.issueState = ""
            do row.%Save()
            continue
        }
        set status = ##class(AdventDesk.Issues.Sco).Status(row.issueId)
        if status = "open" {
            continue:$$$ISERR(##class(AdventDesk.Issues.Sco).Close(row.issueId, row.issueNote))
            // The one who ordered closed it, whoever is looking now
            set issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", row.issueId)
            if $isobject(issue) && (row.placedBy '= "") && (issue.resolutionUser '= row.placedBy) {
                set issue.resolutionUser = row.placedBy
                do issue.%Save()
            }
            set closed = closed + 1
        }
        // closed: by this, by another order of the same press, or by somebody meanwhile
        set row.issueState = $select(status = "": "", 1: "closed")
        do row.%Save()
    }
    quit closed
}

/// Takes a purchase order back while SCO still has it open: the status Cancelled
/// in SCO, who and when in the journal, and the issue the order had closed is
/// open again with a fresh analysis. 1 when it did, with row the row of the
/// journal. Otherwise code is not_found (the desk placed no such order),
/// conflict (taken back already, shipped, delivered or gone from SCO),
/// sco_unavailable or internal, and why says it in a sentence.
ClassMethod Cancel(orderId As %String, by As %String = "", Output row As %Integer, Output code As %String, Output why As %String) As %Boolean
{
    set row = 0, code = "", why = ""
    lock +^AdventDesk.Orders:..#LOCKSECONDS
    if '$test {
        set code = "conflict", why = "Another order is being placed right now. Try again in a moment."
        quit 0
    }
    try {
        do ..CancelLocked(orderId, by, .row, .code, .why)
    } catch ex {
        set code = "internal", why = $system.Status.GetOneErrorText(ex.AsStatus())
    }
    lock -^AdventDesk.Orders
    quit code=""
}

ClassMethod CancelLocked(orderId As %String, by As %String, Output rowId As %Integer, Output code As %String, Output why As %String) [ Private ]
{
    do ..Settle()
    set rowId = ##class(AdventDesk.Data.Order).ByOrder(orderId)
    set row = $select(rowId: ##class(AdventDesk.Data.Order).%OpenId(rowId), 1: "")
    if '$isobject(row) {
        set code = "not_found", why = "The desk placed no purchase order '"_orderId_"'."
        quit
    }
    set orderId = row.orderId
    if row.status = "cancelled" {
        set code = "conflict", why = "Purchase order "_orderId_" was taken back already"_$select(row.cancelledBy = "": "", 1: " by "_row.cancelledBy)_"."
        quit
    }
    set why = ..Refusal(orderId, ..State(orderId, .about), .about)
    if why '= "" {
        set code = "conflict"
        quit
    }

    set sc = ##class(AdventDesk.Orders.Service).Ask("cancel", {"orderId": (orderId)}, by, .answer)
    if $$$ISERR(sc) {
        // It may have shipped between the look and the request
        set why = ..Refusal(orderId, ..State(orderId, .about), .about)
        if why '= "" {
            set code = "conflict"
        } else {
            set code = "sco_unavailable", why = "SCO did not cancel the order: "_##class(AdventDesk.Orders.Operation).Reason(sc)_". It stands as it was."
        }
        quit
    }

    set row.status = "cancelled", row.cancelledBy = by, row.cancelledAt = $zdatetime($ztimestamp, 3, 1)
    // The issue the order answered is a question again, unless somebody else has
    // closed it since in words of their own, or the basket is no longer short
    set reopened = 0
    if (row.issueId '= "") && (row.issueState = "closed") && ..StillOurs(row) {
        do ##class(AdventDesk.Core.Baskets).Board(.board)
        if (..Find(.board, row.basketId) '= "") && (board("basket", ..Find(.board, row.basketId), "status") = "short") && $$$ISOK(##class(AdventDesk.Issues.Sco).OpenAgain(row.issueId)) set reopened = 1
    }
    set row.issueState = $select(reopened: "reopened", row.issueState = "pending": "", 1: row.issueState)
    $$$ThrowOnError(row.%Save())
    if reopened do ##class(AdventDesk.Issues.Sco).Analyse(row.issueId)

    do ##class(AdventDesk.Events.Log).Publish("order.cancelled", "Purchase order "_orderId_" taken back"_$select(by = "": "", 1: " by "_by)_": "_$fnumber(row.units, ",")_" units from "_row.supplierName_" for "_row.basketName, "baskets", {"basket": (row.basketId), "order": (orderId)}, "order|"_orderId)
    do ##class(AdventDesk.Events.Watch).Collect(1)

    // The other baskets that need its parts hear of it too
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    set iterator = ..Lines(row).%GetIterator()
    while iterator.%GetNext(.index, .line) {
        set other = ""
        for {
            set other = $order(board("part", line.item, "basket", other), 1, need)
            quit:other=""
            if ($zconvert(other, "U") '= $zconvert(row.basketId, "U")) && (need > 0) set others(other) = ""
        }
    }
    do ..Analyse(.others)
}

/// Why an order can no longer be taken back, "" while SCO has it open
ClassMethod Refusal(orderId As %String, state As %String, ByRef about) As %String
{
    if state = "open" quit ""
    if state = "shipped" quit "Purchase order "_orderId_" has shipped"_$select($get(about("shipment")) = "": "", 1: ": truck "_about("shipment")_" is on the road"_$select($get(about("committed")) = "": "", 1: ", due "_##class(AdventDesk.Core.Dates).ShortLabel(about("committed"))))_". It can no longer be taken back."
    if state = "delivered" quit "Purchase order "_orderId_" was delivered"_$select($get(about("arrived")) = "": "", 1: " on "_##class(AdventDesk.Core.Dates).ShortLabel(about("arrived")))_". It can no longer be taken back."
    if state = "cancelled" quit "SCO has purchase order "_orderId_" as cancelled already."
    quit "SCO no longer has purchase order "_orderId_"."
}

/// Is the issue of a row still closed with the note of its order?
ClassMethod StillOurs(row As AdventDesk.Data.Order) As %Boolean [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status, resolutionNote FROM SC_Data.Issue WHERE uid = ?", row.issueId)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit 0
    quit ($zconvert(rs.%Get("status"), "L") = "closed") && (rs.%Get("resolutionNote") = row.issueNote)
}

}
