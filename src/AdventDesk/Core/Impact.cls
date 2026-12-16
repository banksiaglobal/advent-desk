/// The price of a decision: how many gift baskets, and how much revenue, depend on
/// one thing Sam can do or on one thing that can go wrong.
///
/// There is one rule. Take the board of AdventDesk.Core.Baskets (the demand plan to
/// the horizon, the recipes, the shelf, the trucks on the road) and count what can
/// be built twice with the board's own Buildable(): once with a supply, once with
/// the same supply less (or plus) the units the question is about. The baskets
/// built in the first count and not in the second are what the question is worth,
/// each at the price it has in the store orders:
///   a supplier   the supply without the trucks of that supplier
///   an order     the supply plus the units to order
///   a lot        the supply without the units of that lot
///   a late truck the supply without the truck, when it comes after the horizon
/// Nothing is estimated and nothing is weighed by a chance: it is the plain
/// dependency, and every figure comes with the baskets, parts and trucks it is
/// made of. Everything here only reads.
Class AdventDesk.Core.Impact
{

/// What one basket sells for: price(UPPER(product)) = the revenue of its lines in
/// the store orders divided by the units sold, price(UPPER(product), "currency").
/// A product that no store has ordered has no price.
ClassMethod Prices(Output price)
{
    kill price
    // GROUP BY returns the ids in upper case, which is how they are looked up
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, SUM(""value"") AS revenue, SUM(quantity) AS units, MAX(valueCurrency) AS currency FROM SC_Data.SalesOrderLine GROUP BY productId")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = $zconvert(rs.%Get("productId"), "U")
        continue:(id="")||(+rs.%Get("units")'>0)
        set price(id) = +$fnumber(rs.%Get("revenue") / rs.%Get("units"), "", 2)
        set price(id, "currency") = $select(rs.%Get("currency") = "": "USD", 1: rs.%Get("currency"))
    }
}

/// What a unit of a part costs to buy: cost(UPPER(part)) = the value of its lines
/// in the purchase orders divided by their units. A part that no purchase order
/// prices has no cost. The one place the desk reads it: the portfolio prices an
/// order and an expedite with it (AdventDesk.Portfolio.Plan), and the to-do list
/// the stock a line is about (AdventDesk.API.Impact.Stock).
ClassMethod Costs(Output cost, Output currency As %String)
{
    kill cost
    set currency = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, SUM(""value"") AS spent, SUM(quantity) AS units, MAX(valueCurrency) AS currency FROM SC_Data.PurchaseOrderLine WHERE ""value"" > 0 AND quantity > 0 GROUP BY productId")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        if +rs.%Get("units") > 0 set cost($zconvert(rs.%Get("productId"), "U")) = +$fnumber(rs.%Get("spent") / rs.%Get("units"), "", 2)
        if currency = "" set currency = rs.%Get("currency")
    }
    if currency = "" set currency = "USD"
}

/// supply(item) = the shelf and every truck on the road, for every part of the board
ClassMethod Supply(ByRef board, Output supply)
{
    kill supply
    set item = ""
    for {
        set item = $order(board("part", item))
        quit:item=""
        set supply(item) = board("part", item, "onShelf") + board("part", item, "onRoad")
    }
}

/// Takes the road lines chosen(n) off a supply. taken(item) = the units taken.
ClassMethod Take(ByRef supply, ByRef lines, ByRef chosen, Output taken)
{
    kill taken
    set n = ""
    for {
        set n = $order(chosen(n))
        quit:n=""
        continue:'$data(lines(n), line)
        set item = $list(line, 4), units = +$list(line, 5)
        // A part no basket needs is on no board
        continue:'$data(supply(item))
        set supply(item) = supply(item) - units, taken(item) = $get(taken(item)) + units
    }
}

/// The baskets one supply builds and another does not, and what they sell for:
///   worth("baskets")                 how many, over all baskets
///   worth("revenue")                 at their prices, two decimals
///   worth("currency")
///   worth("unpriced")                how many of them have no price and add no revenue
///   worth("basket", id)              $listbuild(built with, built without, price or "")
///   worth("order", n)                the ids of those baskets, the most revenue first
/// A basket the second supply builds as well is not listed.
ClassMethod Worth(ByRef board, ByRef with, ByRef without, ByRef price, Output worth)
{
    kill worth
    set worth("baskets") = 0, worth("revenue") = 0, worth("currency") = "USD", worth("unpriced") = 0
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .with, .builtWith)
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .without, .builtWithout)
    set id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        set count = builtWith(id) - builtWithout(id)
        continue:count'>0
        set each = $get(price($zconvert(id, "U")))
        set worth("basket", id) = $listbuild(builtWith(id), builtWithout(id), each)
        set worth("baskets") = worth("baskets") + count
        if each = "" {
            set worth("unpriced") = worth("unpriced") + count
        } else {
            set worth("revenue") = worth("revenue") + (count * each)
            set worth("currency") = $get(price($zconvert(id, "U"), "currency"), "USD")
        }
        set sorted(-(count * each), -count, id) = ""
    }
    set worth("revenue") = +$fnumber(worth("revenue"), "", 2)
    set (revenue, n) = ""
    for {
        set revenue = $order(sorted(revenue))
        quit:revenue=""
        set count = ""
        for {
            set count = $order(sorted(revenue, count))
            quit:count=""
            set id = ""
            for {
                set id = $order(sorted(revenue, count, id))
                quit:id=""
                set worth("order", $increment(n)) = id
            }
        }
    }
}

/// The parts behind a difference: worth("part", item) = $listbuild(units, baskets),
/// for every part of units(item) whose units alone, taken off the full supply (or,
/// with adding, put on top of it), change what can be built.
ClassMethod Parts(ByRef board, ByRef full, ByRef units, ByRef price, ByRef worth, adding As %Boolean = 0)
{
    set item = ""
    for {
        set item = $order(units(item), 1, count)
        quit:item=""
        continue:count'>0
        merge other = full
        set other(item) = full(item) + $select(adding: count, 1: -count)
        if adding { do ..Worth(.board, .other, .full, .price, .alone) } else { do ..Worth(.board, .full, .other, .price, .alone) }
        if alone("baskets") > 0 set worth("part", item) = $listbuild(count, alone("baskets"))
        kill other
    }
}

/// What the trucks of one supplier are worth: the baskets that the shelf and every
/// truck on the road build, and that the same supply without the trucks of the
/// supplier does not. lines is RoadLines() of the board's day.
///   worth("trucks")                  shipments of the supplier on the road
///   worth("truck", n)                the lines(n) that carry a part of worth("part")
///   worth("late", ...)               the same count for only the shipments named in
///                                    late(shipment id): "baskets", "revenue", "trucks"
ClassMethod Supplier(ByRef board, ByRef lines, supplier As %String, ByRef price, Output worth, ByRef late)
{
    do ..Supply(.board, .full)
    set n = ""
    for {
        set n = $order(lines(n), 1, line)
        quit:n=""
        continue:$zconvert($list(line, 2), "U")'=$zconvert(supplier, "U")
        set chosen(n) = "", shipments($list(line, 1)) = ""
        if $data(late($list(line, 1))) set chosenLate(n) = "", lateShipments($list(line, 1)) = ""
    }
    merge without = full
    do ..Take(.without, .lines, .chosen, .taken)
    do ..Worth(.board, .full, .without, .price, .worth)
    do ..Parts(.board, .full, .taken, .price, .worth)
    set worth("trucks") = ..Count(.shipments)
    set n = ""
    for {
        set n = $order(chosen(n))
        quit:n=""
        if $data(worth("part", $list(lines(n), 4))) set worth("truck", n) = ""
    }

    merge withoutLate = full
    do ..Take(.withoutLate, .lines, .chosenLate, .takenLate)
    do ..Worth(.board, .full, .withoutLate, .price, .lateWorth)
    set worth("late", "baskets") = lateWorth("baskets"), worth("late", "revenue") = lateWorth("revenue")
    set worth("late", "trucks") = ..Count(.lateShipments)
}

/// What ordering units of a part is worth: the baskets that the shelf, every truck
/// on the road and the ordered units build, and that the shelf and the trucks
/// alone do not. It holds if the order arrives by the horizon.
ClassMethod Order(ByRef board, item As %String, units As %Numeric, ByRef price, Output worth)
{
    do ..Supply(.board, .full)
    merge with = full
    if $data(with(item)) set with(item) = with(item) + units, ordered(item) = units
    do ..Worth(.board, .with, .full, .price, .worth)
    do ..Parts(.board, .full, .ordered, .price, .worth, 1)
}

/// What a lot on the shelf is worth: the baskets that the shelf and every truck on
/// the road build, and that the same supply without the units of the lot does not.
/// lastShipH is the last day the lot can still ship (its expiration date less the
/// ship window). A lot that can ship through the horizon is at no risk before it:
/// worth("stays") = 1 and no basket is counted.
ClassMethod Lot(ByRef board, item As %String, units As %Numeric, lastShipH As %Integer, ByRef price, Output worth)
{
    do ..Supply(.board, .full)
    merge without = full
    set stays = (lastShipH = "") || (lastShipH >= board("horizon"))
    if 'stays && $data(without(item)) set without(item) = without(item) - units, taken(item) = units
    do ..Worth(.board, .full, .without, .price, .worth)
    set worth("stays") = stays
    do ..Parts(.board, .full, .taken, .price, .worth)
}

/// What a truck on the road costs when it is late: the baskets that the shelf and
/// every truck build, and that the same supply without this truck does not, when
/// the delay carries it past the horizon. days is whole days after the committed
/// date, "" for a truck that does not arrive by the horizon at all. For a truck
/// that is past its date already the days are counted from today: it is not here.
///   worth("found")                   0 when no such shipment is on the road
///   worth("arrival")                 the day it would arrive, "" when it does not
///   worth("inTime")                  1 when that day is not after the horizon: nothing changes
///   worth("slack")                   days it can be late, counted the same way, and still be in time
///   worth("truck", n)                its lines(n) that carry a part of worth("part")
ClassMethod Delay(ByRef board, ByRef lines, shipment As %String, days As %String, ByRef price, Output worth)
{
    set committedH = "", found = 0, n = ""
    for {
        set n = $order(lines(n), 1, line)
        quit:n=""
        continue:$zconvert($list(line, 1), "U")'=$zconvert(shipment, "U")
        set found = 1, committedH = $list(line, 3)
    }
    set arrival = ..Arrival(committedH, board("today"), days)
    set inTime = (arrival '= "") && (arrival <= board("horizon"))
    if found && 'inTime set off($zconvert(shipment, "U")) = ""
    do ..Without(.board, .lines, .off, .price, .worth)
    set from = ..From(committedH, board("today"))
    set worth("found") = found, worth("arrival") = arrival, worth("inTime") = inTime
    set worth("committed") = committedH
    set worth("slack") = $select(from = "": "", board("horizon") < from: 0, 1: board("horizon") - from)
}

/// The day a delay is counted from: the committed day, or today for a truck that
/// is past its date already. "" for a truck without a committed date.
ClassMethod From(committedH As %String, todayH As %Integer) As %String
{
    quit $select(committedH = "": "", committedH < todayH: todayH, 1: committedH)
}

/// The day a truck arrives when it is days late, "" when it has no committed date
/// to count from or when days is "": it does not arrive at all
ClassMethod Arrival(committedH As %String, todayH As %Integer, days As %String) As %String
{
    set from = ..From(committedH, todayH)
    quit $select((days '= "") && (from '= ""): from + days, 1: "")
}

/// What it costs when some trucks on the road are not here by the horizon: the
/// baskets that the shelf and every truck build, and that the same supply without
/// the trucks named in off(UPPER(shipment id)) does not. The one count behind
/// Delay() and behind the impact rules of the scenario analysis in SCO
/// (AdventDesk.Scenario.Rules), which name the trucks a scenario has moved past
/// the horizon or taken off the road.
///   worth("truck", n)                the lines(n) of those trucks that carry a part of worth("part")
ClassMethod Without(ByRef board, ByRef lines, ByRef off, ByRef price, Output worth)
{
    do ..Supply(.board, .full)
    set n = ""
    for {
        set n = $order(lines(n), 1, line)
        quit:n=""
        if $data(off($zconvert($list(line, 1), "U"))) set chosen(n) = ""
    }
    merge without = full
    do ..Take(.without, .lines, .chosen, .taken)
    do ..Worth(.board, .full, .without, .price, .worth)
    do ..Parts(.board, .full, .taken, .price, .worth)
    set n = ""
    for {
        set n = $order(chosen(n))
        quit:n=""
        if $data(worth("part", $list(lines(n), 4))) set worth("truck", n) = ""
    }
}

ClassMethod Count(ByRef set) As %Integer [ Private ]
{
    set count = 0, key = ""
    for {
        set key = $order(set(key))
        quit:key=""
        set count = count + 1
    }
    quit count
}

}
