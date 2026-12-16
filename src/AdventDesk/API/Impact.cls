/// The price of a decision in the shapes of the contract and in words: the
/// `impact` of every line of the to-do list of GET /today, and the cost of a late
/// truck of GET /shipments/{id}/delay. The counting is AdventDesk.Core.Impact;
/// this class says what was counted, with the baskets, parts and trucks behind
/// every figure, so no figure stands without its explanation.
Class AdventDesk.API.Impact Extends AdventDesk.API.Base
{

/// How a part is shared and what a basket counts for: the end of every "how"
Parameter RULE = "A part that several baskets use is divided between them in proportion to what each needs, as on the Baskets screen. A basket counts at its average price in the store orders.";

/// The order of the to-do list, in one sentence
Parameter ORDER = "Safety lines first (expired stock on the shelves, a damp dock): they carry no revenue figure and no sum outranks them. Then the lines by the revenue that depends on them, largest first.";

/// What the figures of one answer are counted from, read once:
///   ctx("price", ...)          AdventDesk.Core.Impact.Prices()
///   ctx("line", n)             AdventDesk.Core.Baskets.RoadLines()
///   ctx("supplier", UPPER(id)) the name of a supplier
///   ctx("truck", shipment)     $listbuild(past due, chance of a late arrival in percent or "")
///   ctx("late", shipment)      for a shipment past its committed date or likely late by the model
///   ctx("by")                  the horizon of the board, "Dec 24"
ClassMethod Context(ByRef board, Output ctx)
{
    kill ctx
    do ##class(AdventDesk.Core.Impact).Prices(.price)
    merge ctx("price") = price
    do ##class(AdventDesk.Core.Baskets).RoadLines(.lines)
    merge ctx("line") = lines
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Supplier", .names)
    merge ctx("supplier") = names
    set ctx("by") = ##class(AdventDesk.Core.Dates).ShortLabel(board("horizon"))
    set n = ""
    for {
        set n = $order(lines(n), 1, line)
        quit:n=""
        set shipment = $list(line, 1), committedH = $list(line, 3)
        continue:$data(ctx("truck", shipment))
        set pastDue = (committedH '= "") && (committedH < board("today"))
        // A shipment past its committed date is late already, no chance to estimate
        set chance = $select(pastDue: "", 1: ##class(AdventDesk.ML.LateDelivery).ChancePct(shipment))
        set ctx("truck", shipment) = $listbuild(pastDue, chance)
        if pastDue || ((chance '= "") && (chance >= ##class(AdventDesk.ML.LateDelivery).#LIKELYLATEPCT)) set ctx("late", shipment) = ""
    }
}

/// "Call X": the baskets that wait for the trucks of the supplier
ClassMethod Supplier(ByRef board, ByRef ctx, supplier As %String, name As %String) As %DynamicObject
{
    if '$data(board("basket")) quit ..None()
    merge price = ctx("price"), lines = ctx("line"), late = ctx("late")
    do ##class(AdventDesk.Core.Impact).Supplier(.board, .lines, supplier, .price, .worth, .late)
    set impact = ..Figure(.board, .ctx, .worth)
    set by = ctx("by"), trucks = worth("trucks")
    if worth("baskets") = 0 {
        set impact.summary = $select(trucks = 0: "No truck of "_name_" is on the road, so no basket waits for one.", 1: "No basket waits for "_name_": the shelf and the other trucks cover every part its "_..Plural(trucks, "truck")_" on the road "_$select(trucks = 1: "brings", 1: "bring")_".")
    } else {
        set impact.summary = ..Plural(worth("baskets"), "basket")_" of the plan to "_by_" can be built only if the trucks of "_name_" that are on the road arrive."
        set item = ""
        for {
            set item = $order(worth("part", item), 1, part)
            quit:item=""
            kill carrying
            set n = ""
            for {
                set n = $order(worth("truck", n))
                quit:n=""
                if $list(ctx("line", n), 4) = item set carrying($list(ctx("line", n), 1)) = ""
            }
            do impact.explain.steps.%Push(..PartLine(.board, item)_", of which "_..Count($list(part, 1))_" are on "_..Plural(..Size(.carrying), "truck")_" of "_name_".")
        }
        // The trucks listed below that are late already or likely to be
        kill listed
        set n = ""
        for {
            set n = $order(worth("truck", n))
            quit:n=""
            if $data(ctx("late", $list(ctx("line", n), 1))) set listed($list(ctx("line", n), 1)) = ""
        }
        set lateTrucks = ..Size(.listed)
        if (worth("late", "baskets") > 0) && (lateTrucks > 0) {
            do impact.explain.steps.%Push(..Count(worth("late", "baskets"))_" of the "_..Count(worth("baskets"))_" wait for the "_$select(lateTrucks = 1: "truck that is", 1: lateTrucks_" trucks that are")_" past the committed date or likely late by the model.")
        } else {
            do impact.explain.steps.%Push("None of these trucks is past its committed date or likely late by the model.")
        }
        set impact.late = {}
        do impact.late.%Set("baskets", worth("late", "baskets"), "number")
        do impact.late.%Set("revenue", worth("late", "revenue"), "number")
    }
    do ..Unpriced(.board, .worth, impact)
    set impact.how = "The baskets that the shelf and every truck on the road build, less the baskets they build without the trucks of "_name_". "_..#RULE
    quit impact
}

/// "Call X" about one truck, for an open task to call: the baskets that wait for
/// that truck alone, as GET /shipments/{id}/delay counts a truck that is not here
/// by the horizon.
ClassMethod Truck(ByRef board, ByRef ctx, shipment As %String, name As %String) As %DynamicObject
{
    if '$data(board("basket")) quit ..None()
    merge price = ctx("price"), lines = ctx("line")
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, shipment, "", .price, .worth)
    set impact = ..Figure(.board, .ctx, .worth)
    if 'worth("found") {
        set impact.summary = "No basket waits for shipment "_shipment_" of "_name_": it is no longer on the road."
    } elseif worth("baskets") = 0 {
        set impact.summary = "No basket waits for this truck of "_name_": the shelf and the other trucks cover every part it brings."
    } else {
        set impact.summary = ..Plural(worth("baskets"), "basket")_" of the plan to "_ctx("by")_" can be built only if this truck of "_name_" arrives by then."
        set item = ""
        for {
            set item = $order(worth("part", item), 1, part)
            quit:item=""
            do impact.explain.steps.%Push(..PartLine(.board, item)_", of which "_..Count($list(part, 1))_" are on this truck.")
        }
    }
    do ..Unpriced(.board, .worth, impact)
    set impact.how = "The baskets that the shelf and every truck on the road build, less the baskets they build without this truck. "_..#RULE
    quit impact
}

/// "Order N more X": the baskets the ordered units add
ClassMethod Order(ByRef board, ByRef ctx, item As %String, units As %Numeric) As %DynamicObject
{
    if '$data(board("basket")) quit ..None()
    merge price = ctx("price")
    do ##class(AdventDesk.Core.Impact).Order(.board, item, units, .price, .worth)
    set impact = ..Figure(.board, .ctx, .worth)
    set name = ##class(AdventDesk.API.Today).PlainName(board("part", item, "name"))
    if worth("baskets") = 0 {
        set impact.summary = "Ordering "_..Count(units)_" more "_name_" adds no basket by itself: another part holds the same baskets back."
    } else {
        set impact.summary = "Ordering "_..Count(units)_" more "_name_" lets the warehouse build "_..Plural(worth("baskets"), "more basket")_" of the plan to "_ctx("by")_", if they arrive by then."
        do impact.explain.steps.%Push(..PartLine(.board, item)_", so "_..Count(units)_" are missing even if every truck arrives.")
    }
    do ..Unpriced(.board, .worth, impact)
    set impact.how = "The baskets that the shelf, every truck on the road and the ordered units build, less the baskets the shelf and the trucks build without them. "_..#RULE
    quit impact
}

/// "Pack X from LOT-...": the baskets that need the units of the lot. lot is a Lot
/// of the contract (lotCode, quantity, expirationDate).
ClassMethod Lot(ByRef board, ByRef ctx, item As %String, itemName As %String, lot As %DynamicObject) As %DynamicObject
{
    if '$data(board("basket")) quit ..None()
    merge price = ctx("price")
    set units = +lot.quantity, expH = ##class(AdventDesk.Core.Dates).ToH(lot.expirationDate)
    set window = ##class(AdventDesk.Config).ShipWindowDays()
    // The lot is too close to ship once fewer days than the window are left
    set lastShipH = $select(expH = "": "", 1: expH - window)
    do ##class(AdventDesk.Core.Impact).Lot(.board, item, units, lastShipH, .price, .worth)
    set impact = ..Figure(.board, .ctx, .worth)
    set name = ##class(AdventDesk.API.Today).PlainName(itemName), by = ctx("by")
    set last = $select(lastShipH = "": "", 1: ##class(AdventDesk.Core.Dates).ShortLabel(lastShipH))
    set weeks = window / 7
    set line = $select(weeks = (weeks \ 1): weeks_" week"_$select(weeks = 1: "", 1: "s"), 1: window_" days")
    if worth("stays") {
        set impact.summary = $select(last = "": lot.lotCode_" has no expiration date", lastShipH = board("horizon"): lot.lotCode_" can ship until "_last_", the last day of the plan", 1: lot.lotCode_" can ship until "_last_", past the plan to "_by)_": no basket of the plan depends on packing it first."
        set impact.protects = "Packing the oldest lot first keeps its "_..Count(units)_" units from running out of time later."
    } elseif worth("baskets") = 0 {
        if $data(board("part", item)) {
            set left = board("part", item, "onShelf") + board("part", item, "onRoad") - units
            set impact.summary = "No basket depends on this lot: without it the shelf and the trucks on the road still give "_..Count(left)_" "_name_", and the plan to "_by_" needs "_..Count(board("part", item, "needed"))_"."
        } else {
            set impact.summary = "No basket depends on this lot: no basket of the plan to "_by_" needs "_name_"."
        }
        set impact.protects = "Packing it first keeps its "_..Count(units)_" units from being lost: after "_last_" the lot is less than "_line_" from its date and can no longer reach a store in time."
    } else {
        set impact.summary = ..Plural(worth("baskets"), "basket")_" of the plan to "_by_" can be built only if "_lot.lotCode_" is packed by "_last_", the last day it can still ship."
        do impact.explain.steps.%Push(..PartLine(.board, item)_"; "_..Count(units)_" of the shelf are this lot.")
    }
    do ..Unpriced(.board, .worth, impact)
    set impact.how = "The baskets that the shelf and every truck on the road build, less the baskets they build without the "_..Count(units)_" units of this lot. "_..#RULE
    quit impact
}

/// "Pull N expired lots": no basket, and what it protects. writeoff is the body of GET /writeoff.
ClassMethod Expired(writeoff As %DynamicObject) As %DynamicObject
{
    set impact = ..Safety()
    set impact.summary = "No basket figure: expired lots are already left out of every count, so pulling them changes no basket."
    set impact.protects = "It keeps "_..Count(writeoff.totalQuantity)_" expired units in "_..Plural(writeoff.lotCount, "lot")_" out of the boxes that go to the stores."
    quit impact
}

/// "Clear the loading dock": no honest basket figure, and what it protects.
/// humidity is the body of GET /humidity.
ClassMethod Dock(humidity As %DynamicObject) As %DynamicObject
{
    set impact = ..Safety()
    set units = 0
    set iterator = humidity.softGoods.%GetIterator()
    while iterator.%GetNext(.index, .item) {
        set units = units + item.quantity
    }
    set impact.summary = "No honest basket figure: the desk knows the "_..Count(units)_" units of soft goods in the warehouse, not which of them stand on the dock."
    set impact.protects = "Clearing the dock keeps soft goods out of the damp air on the "_..Plural(humidity.daysAbove, "damp day")_" of the forecast."
    quit impact
}

/// One answer of "what if this truck is late": days after the committed date, ""
/// for a truck that does not arrive by the horizon. "" when the shipment is not on the road.
ClassMethod Delay(ByRef board, ByRef ctx, shipment As %String, days As %String) As %DynamicObject
{
    merge price = ctx("price"), lines = ctx("line")
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, shipment, days, .price, .worth)
    if 'worth("found") quit ""
    set by = ctx("by")
    set option = {}
    do option.%Set("days", days, $select(days = "": "null", 1: "number"))
    if worth("arrival") = "" { do option.%Set("arrival", "", "null") } else { set option.arrival = ##class(AdventDesk.Core.Dates).ToISO(worth("arrival")) }
    do option.%Set("arrivesInTime", worth("inTime"), "boolean")
    // A truck past its committed date is late already: the days are counted from today
    set pastDue = (worth("committed") '= "") && (worth("committed") < board("today"))
    set late = $select(days = "": "", pastDue: days_" more day"_$select(days = 1: "", 1: "s"), 1: ..Plural(days, "day")_" late")
    set option.label = $select(days = "": "Not here by "_by, 1: late)

    set impact = $select($data(board("basket")): ..Figure(.board, .ctx, .worth), 1: ..None())
    set when = $select(days = "": "does not arrive by then", pastDue: "takes "_late_" and arrives on "_##class(AdventDesk.Core.Dates).ShortLabel(worth("arrival")), 1: "is "_late_" and arrives on "_##class(AdventDesk.Core.Dates).ShortLabel(worth("arrival")))
    if worth("inTime") {
        set impact.display = "No baskets lost"
        set impact.summary = $select(pastDue: "After "_late, 1: late)_" it arrives on "_##class(AdventDesk.Core.Dates).ShortLabel(worth("arrival"))_", still by "_by_": no basket of the plan changes."
        set impact.summary = $zconvert($extract(impact.summary), "U")_$extract(impact.summary, 2, *)
    } elseif impact.kind = "none" {
    } elseif worth("baskets") = 0 {
        set impact.display = "No baskets lost"
        set impact.summary = "No basket waits for this truck: the shelf and the other trucks cover every part it brings."
    } else {
        set impact.summary = ..Plural(worth("baskets"), "basket")_" of the plan to "_by_" cannot be built if this truck "_when_"."
        set item = ""
        for {
            set item = $order(worth("part", item), 1, part)
            quit:item=""
            do impact.explain.steps.%Push(..PartLine(.board, item)_", of which "_..Count($list(part, 1))_" are on this truck.")
        }
    }
    do ..Unpriced(.board, .worth, impact)
    set impact.how = "The baskets that the shelf and every truck on the road build, less the baskets they build without this truck. A delay counts only when it carries the truck past "_by_": the board counts what can be built by then, not day by day. "_..#RULE
    set option.impact = impact
    quit option
}

/// The one answer for a shipment on the road that has no lines: it brings nothing the board counts
ClassMethod NoLines(ByRef board, ByRef ctx) As %DynamicObject
{
    set option = {"label": ("Not here by "_ctx("by"))}
    do option.%Set("days", "", "null")
    do option.%Set("arrival", "", "null")
    do option.%Set("arrivesInTime", 0, "boolean")
    set worth("baskets") = 0, worth("revenue") = 0, worth("currency") = "USD", worth("unpriced") = 0
    set impact = $select($data(board("basket")): ..Figure(.board, .ctx, .worth), 1: ..None())
    if impact.kind '= "none" {
        set impact.display = "No baskets lost"
        set impact.summary = "No basket waits for this truck: it has no lines, so it brings nothing the plan counts."
        set impact.how = "The baskets that the shelf and every truck on the road build, less the baskets they build without this truck. "_..#RULE
    }
    set option.impact = impact
    quit option
}

/// The impact of a figure: the numbers, the short form, and the baskets, parts
/// and trucks behind it. The sentences are added by the caller.
ClassMethod Figure(ByRef board, ByRef ctx, ByRef worth) As %DynamicObject
{
    set impact = {"kind": "revenue"}
    do impact.%Set("baskets", worth("baskets"), "number")
    do impact.%Set("revenue", worth("revenue"), "number")
    set impact.currency = worth("currency")
    set impact.display = "No baskets at stake"
    if worth("baskets") > 0 {
        set impact.display = ..Plural(worth("baskets"), "basket")
        if worth("unpriced") < worth("baskets") set impact.display = impact.display_", "_..Money(worth("revenue"), worth("currency"))
    }
    set impact.summary = "", impact.how = ""
    set impact.explain = {"steps": [], "baskets": [], "parts": [], "trucks": []}

    set n = ""
    for {
        set n = $order(worth("order", n), 1, id)
        quit:n=""
        set $listbuild(with, without, each) = worth("basket", id)
        set row = {"id": (id), "name": (board("basket", id, "name"))}
        do row.%Set("with", with, "number")
        do row.%Set("without", without, "number")
        do row.%Set("baskets", with - without, "number")
        if each = "" {
            do row.%Set("price", "", "null")
            do row.%Set("revenue", "", "null")
        } else {
            do row.%Set("price", each, "number")
            do row.%Set("revenue", +$fnumber((with - without) * each, "", 2), "number")
        }
        do impact.explain.baskets.%Push(row)
    }

    set item = ""
    for {
        set item = $order(worth("part", item), 1, part)
        quit:item=""
        set row = {"item": (item), "itemName": (board("part", item, "name"))}
        do row.%Set("needed", board("part", item, "needed"), "number")
        do row.%Set("onShelf", board("part", item, "onShelf"), "number")
        do row.%Set("onRoad", board("part", item, "onRoad"), "number")
        do row.%Set("units", $list(part, 1), "number")
        do row.%Set("baskets", $list(part, 2), "number")
        do impact.explain.parts.%Push(row)
    }

    set n = ""
    for {
        set n = $order(worth("truck", n))
        quit:n=""
        set $listbuild(shipment, supplier, committedH, item, units) = ctx("line", n)
        set $listbuild(pastDue, chance) = $get(ctx("truck", shipment), $listbuild(0, ""))
        set row = {"shipmentId": (shipment), "supplierId": (supplier), "supplierName": ($get(ctx("supplier", $zconvert(supplier, "U")), supplier))}
        do ##class(AdventDesk.API.Shipments).SetOrNull(row, "committedDeliveryDate", ##class(AdventDesk.Core.Dates).ToISO(committedH))
        set row.item = item, row.itemName = board("part", item, "name")
        do row.%Set("quantity", units, "number")
        do row.%Set("pastDue", pastDue, "boolean")
        if chance = "" { do row.%Set("lateChancePct", "", "null") } else { do row.%Set("lateChancePct", +chance, "number") }
        do impact.explain.trucks.%Push(row)
    }
    quit impact
}

/// A line that is about the goods themselves: no figure, and it goes first
ClassMethod Safety() As %DynamicObject
{
    set impact = {"kind": "safety", "currency": "USD", "display": "Safety first", "summary": ""}
    do impact.%Set("baskets", "", "null")
    do impact.%Set("revenue", "", "null")
    set impact.how = "A safety line: it is about what goes into the boxes, not about how many. It stands above the lines with a revenue figure."
    set impact.explain = {"steps": [], "baskets": [], "parts": [], "trucks": []}
    quit impact
}

/// A line the desk cannot put a figure on: the data has no basket to count
ClassMethod None() As %DynamicObject
{
    set impact = {"kind": "none", "currency": "USD", "display": "No basket figure"}
    do impact.%Set("baskets", "", "null")
    do impact.%Set("revenue", "", "null")
    set impact.summary = "No basket figure: the data has no basket with a recipe to count."
    set impact.how = "The figure of a line is counted from the demand plan, the recipes, the shelf and the trucks on the road."
    set impact.explain = {"steps": [], "baskets": [], "parts": [], "trucks": []}
    quit impact
}

/// Puts the lines of a to-do list in order and numbers them: safety lines first,
/// the worst status first among them; then the lines with a figure, the most
/// revenue first, then the most baskets; a line without any figure last. Lines
/// that are equal stay as they came.
ClassMethod Sort(todos As %DynamicArray) As %DynamicArray
{
    set iterator = todos.%GetIterator()
    while iterator.%GetNext(.index, .todo) {
        set kind = $select($isobject(todo.impact): todo.impact.kind, 1: "none")
        if kind = "safety" {
            set sorted(1, $case(todo.status, "warning": 1, "watching": 2, : 3), 0, index) = todo
        } elseif kind = "revenue" {
            set sorted(2, -todo.impact.revenue, -todo.impact.baskets, index) = todo
        } else {
            set sorted(3, 0, 0, index) = todo
        }
    }
    set list = [], group = ""
    for {
        set group = $order(sorted(group))
        quit:group=""
        set first = ""
        for {
            set first = $order(sorted(group, first))
            quit:first=""
            set second = ""
            for {
                set second = $order(sorted(group, first, second))
                quit:second=""
                set index = ""
                for {
                    set index = $order(sorted(group, first, second, index), 1, todo)
                    quit:index=""
                    do todo.%Set("rank", list.%Size() + 1, "number")
                    do list.%Push(todo)
                }
            }
        }
    }
    quit list
}

/// "Dark Chocolate Santas: the plan needs 3,202, the shelf holds 1,758 and the trucks on the road bring 1,180"
ClassMethod PartLine(ByRef board, item As %String) As %String
{
    quit ##class(AdventDesk.API.Today).PlainName(board("part", item, "name"))_": the plan needs "_..Count(board("part", item, "needed"))_", the shelf holds "_..Count(board("part", item, "onShelf"))_" and the trucks on the road bring "_..Count(board("part", item, "onRoad"))
}

/// A basket that no store has ordered yet has no price: say that it adds no revenue
ClassMethod Unpriced(ByRef board, ByRef worth, impact As %DynamicObject)
{
    quit:+$get(worth("unpriced"))=0
    set names = "", id = ""
    for {
        set id = $order(worth("basket", id), 1, row)
        quit:id=""
        if $list(row, 3) = "" set names = names_$listbuild(board("basket", id, "name"))
    }
    do impact.explain.steps.%Push("No store order gives a price to "_$listtostring(names, ", ")_": "_..Plural(worth("unpriced"), "basket")_" counted without revenue.")
}

ClassMethod Size(ByRef set) As %Integer
{
    set count = 0, key = ""
    for {
        set key = $order(set(key))
        quit:key=""
        set count = count + 1
    }
    quit count
}

/// "1,054"
ClassMethod Count(value As %Numeric) As %String
{
    quit $fnumber(value, ",")
}

/// "1 basket", "74 baskets"
ClassMethod Plural(count As %Numeric, one As %String) As %String
{
    quit ..Count(count)_" "_one_$select(count = 1: "", 1: "s")
}

/// "$4,214", "$4,214.26" with decimals, "4,214 EUR" for another currency
ClassMethod Money(value As %Numeric, currency As %String = "USD", decimals As %Integer = 0) As %String
{
    quit $select(currency = "USD": "$"_$fnumber(value, ",", decimals), 1: $fnumber(value, ",", decimals)_" "_currency)
}

}
