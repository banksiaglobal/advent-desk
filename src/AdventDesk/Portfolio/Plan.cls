/// The portfolio of decisions of the day: what Sam can pay for tonight, what every
/// set of those things costs and saves, and which set to take under a budget.
///
/// The counting is AdventDesk.Portfolio.Count. This class reads what it counts
/// from (the board of the Baskets screen, the trucks on the road with the chance
/// the late-delivery model gives each, the prices in the store orders and in the
/// purchase orders, how late and how long on the road the trucks of the past
/// were), names the assumptions for what the data does not hold, builds the
/// answer once and keeps it: the daily task builds it at night, and so does the
/// first question of a day that has none yet. A question about a budget is
/// answered from what is kept, without counting anything again.
Class AdventDesk.Portfolio.Plan
{

/// The seed of the scenarios unless ADVENT_DESK_PORTFOLIO_SEED says otherwise
Parameter SEED = "advent-desk";

/// How many scenarios unless ADVENT_DESK_PORTFOLIO_SCENARIOS says otherwise
Parameter SCENARIOS = 300;

ClassMethod Seed() As %String [ CodeMode = expression ]
{
##class(AdventDesk.Alerts.Channels).Setting("ADVENT_DESK_PORTFOLIO_SEED", "portfolioSeed", ..#SEED)
}

/// From 50 to 2000 scenarios; anything else is the usual number
ClassMethod Scenarios() As %Integer
{
    set count = ##class(AdventDesk.Alerts.Channels).Setting("ADVENT_DESK_PORTFOLIO_SCENARIOS", "portfolioScenarios", ..#SCENARIOS)
    quit $select((count?1.4N) && (count >= 50) && (count <= 2000): +count, 1: ..#SCENARIOS)
}

/// What the data does not hold, and what the desk takes for it. Every figure of
/// the portfolio that leans on one of these says so.
ClassMethod Assumptions() As %DynamicArray
{
    set all = []
    do all.%Push({"name": "expediteSharePct", "value": 15, "unit": "percent of what the load of the truck costs in the purchase orders", "about": "What a carrier is paid to bring a truck in on its committed day. SCO holds no price of an expedite (SC_Data.ShippingCost is empty)."})
    do all.%Push({"name": "expediteMinimum", "value": 150, "unit": "USD", "about": "An expedite costs at least this much, however small the load."})
    do all.%Push({"name": "rushPremiumPct", "value": 30, "unit": "percent on top of the price of the part in the purchase orders", "about": "What a supplier adds for an order that has to leave at once. The price of the part itself is data."})
    do all.%Push({"name": "orderHandlingDays", "value": 1, "unit": "days", "about": "A rush order leaves the supplier the day after it is placed. It is then on the road for as long as a truck of the past: that is data."})
    do all.%Push({"name": "orderTransitDays", "value": 3, "unit": "days", "about": "Days a rush order is on the road when the data holds no truck of the past to go by."})
    do all.%Push({"name": "demandSpreadPct", "value": 10, "unit": "percent either side of the demand plan", "about": "How far the stores may ask for more or less than the plan, evenly, each basket on its own."})
    do all.%Push({"name": "paidTruckOnTime", "value": 1, "unit": "yes", "about": "A truck paid to come on time arrives on its committed day, or tomorrow when that day is past."})
    quit all
}

/// The problem of AdventDesk.Portfolio.Count as the data has it now. Without
/// history the trucks of the past are not read: enough for Signature().
ClassMethod Read(Output p, history As %Boolean = 1)
{
    kill p
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    merge p("board") = board
    do ##class(AdventDesk.Core.Impact).Prices(.price)
    merge p("price") = price
    set p("seed") = ..Seed(), p("scenarios") = ..Scenarios()
    set iterator = ..Assumptions().%GetIterator()
    while iterator.%GetNext(.key, .one) {
        set p("assume", one.name) = one.value
    }
    do ##class(AdventDesk.Core.Baskets).RoadLines(.lines)
    set n = ""
    for {
        set n = $order(lines(n), 1, line)
        quit:n=""
        set truck = $list(line, 1), committed = $list(line, 3), item = $list(line, 4)
        if '$data(p("truck", truck)) {
            // A truck past its date is late already: the model has no chance to give
            set pastDue = (committed '= "") && (committed < board("today"))
            set p("truck", truck) = $listbuild(committed, $select(pastDue: "", 1: ##class(AdventDesk.ML.LateDelivery).ChancePct(truck)), $list(line, 2))
        }
        set p("truck", truck, "units", item) = $get(p("truck", truck, "units", item)) + $list(line, 5)
    }
    // What a unit of a part costs: the value of its purchase order lines by their units
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, SUM(""value"") AS spent, SUM(quantity) AS units FROM SC_Data.PurchaseOrderLine WHERE ""value"" > 0 AND quantity > 0 GROUP BY productId")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        if +rs.%Get("units") > 0 set p("cost", $zconvert(rs.%Get("productId"), "U")) = +$fnumber(rs.%Get("spent") / rs.%Get("units"), "", 2)
    }
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .names)
    merge p("name", "product") = names
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Supplier", .names)
    merge p("name", "supplier") = names
    quit:'history
    // The trucks of the past: how many days after the committed day, how many days on the road
    set (late, dated) = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT committedTimeOfArrival, actualTimeOfArrival, actualShipDate FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set arrived = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival"))
        set committed = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        set shipped = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualShipDate"))
        continue:arrived=""
        if committed '= "" {
            set dated = dated + 1
            if arrived > committed set late = late + 1, p("late", arrived - committed) = $get(p("late", arrived - committed)) + 1
        }
        if (shipped '= "") && (arrived >= shipped) set p("transit", arrived - shipped) = $get(p("transit", arrived - shipped)) + 1
    }
    set p("lateShare") = $select(dated > 0: +$fnumber(late * 100 / dated, "", 0), 1: 0)
    set p("history") = $listbuild(dated, late)
}

/// What the answer was counted from, in one short text: the day, the horizon, the
/// demand, the shelf, the trucks with their chances, the prices and the settings.
/// Two readings of the data that give the same text give the same answer.
ClassMethod Signature(ByRef p) As %String
{
    set text = p("board", "today")_"|"_p("board", "horizon")_"|"_p("seed")_"|"_p("scenarios")
    for branch = "assume", "price", "cost" {
        set key = ""
        for {
            set key = $order(p(branch, key), 1, value)
            quit:key=""
            set text = text_"|"_key_"="_value
        }
    }
    set id = ""
    for {
        set id = $order(p("board", "basket", id))
        quit:id=""
        set text = text_"|"_id_"="_p("board", "basket", id, "demand")
        set item = ""
        for {
            set item = $order(p("board", "basket", id, "part", item), 1, quantity)
            quit:item=""
            set text = text_","_item_"*"_quantity
        }
    }
    set item = ""
    for {
        set item = $order(p("board", "part", item))
        quit:item=""
        set text = text_"|"_item_"="_p("board", "part", item, "onShelf")
    }
    set truck = ""
    for {
        set truck = $order(p("truck", truck), 1, about)
        quit:truck=""
        set text = text_"|"_truck_"="_$list(about, 1)_"/"_$list(about, 2)
        set item = ""
        for {
            set item = $order(p("truck", truck, "units", item), 1, units)
            quit:item=""
            set text = text_","_item_"*"_units
        }
    }
    quit $system.Encryption.Base64Encode($system.Encryption.SHA1Hash(text))
}

/// The whole answer for a problem: the scenarios, the actions, the sets worth
/// their money and how they were found. Counts everything; nothing is kept here.
ClassMethod Build(ByRef p) As %DynamicObject
{
    set started = $zhorolog
    do ##class(AdventDesk.Portfolio.Count).Scenarios(.p, .sc)
    do ##class(AdventDesk.Portfolio.Count).Candidates(.p, .sc)
    do ##class(AdventDesk.Portfolio.Count).Frontier(.p, .sc, .memo, .front, .method, .counted)
    set today = p("board", "today"), horizon = p("board", "horizon"), n = +$get(p("action"))
    set by = ##class(AdventDesk.Core.Dates).ShortLabel(horizon)
    set currency = "USD", id = $order(p("price", ""))
    if id '= "" set currency = $get(p("price", id, "currency"), "USD")

    set doc = {}
    set doc.today = ##class(AdventDesk.Core.Dates).ToISO(today), doc.horizon = ##class(AdventDesk.Core.Dates).ToISO(horizon)
    set doc.currency = currency
    set doc.signature = ..Signature(.p)

    set doc.scenarios = {}
    do doc.scenarios.%Set("count", sc, "number")
    set doc.scenarios.seed = p("seed")
    set history = $get(p("history"), $listbuild(0, 0))
    set doc.scenarios.note = "In every scenario each truck on the road comes on its committed day or late: late with the chance the late-delivery model gives it ("_$select($list(history, 1) > 0: +$get(p("lateShare"))_"%, the share of the "_$fnumber($list(history, 1), ",")_" trucks of the past, when the model gives none", 1: "none when the model gives none")_"), and then by as many days as a late truck of the past. A truck past its date comes after as many more days as the trucks that were late for longer. The stores ask for the demand plan, "_+$get(p("assume", "demandSpreadPct"))_"% more or less. The same seed gives the same scenarios."

    // Before anything is paid for
    set (asked, built, baskets) = 0
    for s = 1:1:sc {
        set asked = asked + sc(s, "asked"), built = built + $list(sc(s, "base"), 1), baskets = baskets + $list(sc(s, "base"), 2)
        set sorted(+$list(sc(s, "base"), 1), s) = ""
    }
    set doc.baseline = {}
    do doc.baseline.%Set("asked", ..Money(asked / sc), "number")
    do doc.baseline.%Set("expected", ..Money(built / sc), "number")
    do doc.baseline.%Set("p10", ..Money(##class(AdventDesk.Portfolio.Count).Rank(.sorted, sc, 10)), "number")
    do doc.baseline.%Set("p90", ..Money(##class(AdventDesk.Portfolio.Count).Rank(.sorted, sc, 90)), "number")
    do doc.baseline.%Set("lost", ..Money((asked - built) / sc), "number")
    do doc.baseline.%Set("baskets", +$fnumber(baskets / sc, "", 1), "number")
    set doc.baseline.note = "With nothing paid for: the revenue of the baskets the shelf and the trucks that are in by "_by_" build, on average over the scenarios and in the scenario a tenth and nine tenths of the way up. `asked` is the revenue of everything the stores ask for, `lost` what of it is not built: no set of actions can save more."

    set doc.actions = []
    for k = 1:1:n {
        do doc.actions.%Push(..Action(.p, .sc, .memo, k, by))
    }

    // The curve: nothing, then every set worth its money, cheapest first
    set doc.points = [], bestNet = 0, bestAt = 0, before = 0
    do doc.points.%Push(..Point(.p, .sc, .memo, 0, 0, .net))
    for i = 1:1:front {
        set chosen = $list(front(i), 1)
        set point = ..Point(.p, .sc, .memo, chosen, before, .net)
        do doc.points.%Push(point)
        if net > (bestNet + 0.005) set bestNet = net, bestAt = i
        set before = chosen
    }
    do doc.%Set("best", bestAt, "number")

    set doc.method = {"name": (method)}
    do doc.method.%Set("actions", n, "number")
    do doc.method.%Set("sets", counted, "number")
    set doc.method.note = $case(method,
        "exact": "Every one of the "_$fnumber(counted, ",")_" sets of the "_n_" action"_$select(n = 1: "", 1: "s")_" was counted in every scenario: for each budget the set that saves the most is the best there is.",
        "greedy": "There are "_n_" actions, too many to count every set. For "_$fnumber(counted, ",")_" budgets a set was built by taking, again and again, the action that saves the most for its cost, and then exchanging one action for another while that helped. Nothing proves that no better set exists.",
        : "There is nothing to choose from.")

    set doc.interactions = []
    do ##class(AdventDesk.Portfolio.Count).Pairs(.p, .sc, .memo, .pairs)
    for i = 1:1:$select(pairs > 4: 4, 1: pairs) {
        do doc.interactions.%Push(..Pair(.p, pairs(i), doc.actions))
    }
    set doc.interactionsNote = $select(n < 2: "Fewer than two actions: nothing can interact.", pairs = 0: "No two actions interact here: every pair saves together what the two save apart, to within a dollar or a hundredth.", n = 2: "The two actions do not save together what they save apart.", 1: pairs_" of the "_(n * (n - 1) / 2)_" pairs of actions do not save together what the two save apart"_$select(pairs > 4: "; the four largest differences are shown.", 1: "."))

    // Is there a curve at all?
    set steps = front, shape = ""
    if n = 0 {
        set shape = $select((asked - built) < 0.005: "In no scenario is a basket of the plan to "_by_" left unbuilt, so there is nothing to save.", 1: "Baskets are lost in some scenarios, but nothing the desk can price would save one: no truck that a part waits for would be in time when paid for, and no short part has a price in the purchase orders.")
    } elseif steps = 0 {
        set shape = "No action saves anything in any scenario: the curve is flat at zero."
    } elseif steps = 1 {
        set shape = "The curve has one step: a single set is worth its money, and a larger budget buys nothing more."
    }
    do doc.%Set("degenerate", (steps < 2), "boolean")
    if shape '= "" set doc.degenerateNote = shape
    // One part behind everything: the sets differ only in how much of it they bring
    set (parts, item) = ""
    for k = 1:1:n {
        for {
            set item = $order(p("action", k, "units", item))
            quit:item=""
            if $data(p("board", "part", item)) set seen(item) = ""
        }
    }
    for {
        set item = $order(seen(item))
        quit:item=""
        set parts = parts + 1, last = item
    }
    if (n > 1) && (parts = 1) set doc.shapeNote = "Every action brings the same part, "_..Part(.p, last)_": the sets differ only in how many units of it arrive by "_by_", and what each unit is worth falls once the baskets it goes into are built."

    set doc.leftOut = []
    set id = ""
    for {
        set id = $order(p("leftOut", id), 1, value)
        quit:id=""
        do doc.leftOut.%Push({"id": (id), "note": ("Left out: only "_##class(AdventDesk.Portfolio.Count).#MAXACTIONS_" actions are weighed, and alone this one saves "_..Dollars(value, currency)_", less than each of them.")})
    }
    set item = ""
    for {
        set item = $order(p("unpriced", item), 1, units)
        quit:item=""
        do doc.leftOut.%Push({"id": ("order:"_item), "note": (..Part(.p, item)_" is short by up to "_$fnumber(units, ",")_" units in nine scenarios of ten, but no purchase order gives it a price, so an order of it cannot be weighed.")})
    }
    set trucks = 0, truck = ""
    for {
        set truck = $order(p("truck", truck))
        quit:truck=""
        set trucks = trucks + 1
    }
    set expedites = 0
    for k = 1:1:n {
        if $list(p("action", k), 2) = "expedite" set expedites = expedites + 1
    }
    set doc.trucksNote = $select(trucks = 0: "No truck is on the road.", 1: trucks_" truck"_$select(trucks = 1: " is", 1: "s are")_" on the road. "_$select(expedites = 0: "None is worth paying for", 1: expedites_" "_$select(expedites = 1: "is", 1: "are")_" weighed; for the others it holds that")_": in every scenario the truck is in by "_by_" anyway, or the parts it carries are not short without it.")

    set doc.assumptions = ..Assumptions()
    set doc.fromData = []
    do doc.fromData.%Push("The demand, the recipes, the shelf and the trucks on the road: the board of the Baskets screen (SC_Data.DemandPlan, BOM, ProductInventory, SupplyShipment).")
    do doc.fromData.%Push("What a basket sells for: its average price in the store orders (SC_Data.SalesOrderLine).")
    do doc.fromData.%Push("What a unit of a part costs: its average price in the purchase orders (SC_Data.PurchaseOrderLine).")
    do doc.fromData.%Push("The chance that a truck is late: the late-delivery model (IntegratedML).")
    do doc.fromData.%Push("By how many days a late truck is late, and how long a truck is on the road: the "_$fnumber($list(history, 1), ",")_" delivered supply shipments of SC_Data.SupplyShipment, "_$fnumber($list(history, 2), ",")_" of them late.")
    do doc.%Set("seconds", +$fnumber($zhorolog - started, "", 1), "number")
    quit doc
}

/// One action as the answer shows it
ClassMethod Action(ByRef p, ByRef sc, ByRef memo, k As %Integer, by As %String) As %DynamicObject
{
    set about = p("action", k), kind = $list(about, 2), cost = $list(about, 3)
    set action = {"id": ($list(about, 1)), "kind": (kind)}
    if kind = "expedite" {
        set truck = p("action", k, "truck"), info = p("truck", truck), committed = $list(info, 1)
        set supplier = $listget(info, 3), name = $get(p("name", "supplier", $zconvert(supplier, "U")), supplier)
        set pastDue = committed < p("board", "today")
        set action.title = "Pay to bring truck "_..Short(truck)_$select(name = "": "", 1: " of "_name)_" in on time"
        set action.shipmentId = truck
        set action.supplier = {"id": (supplier), "name": (name)}
        set action.committed = ##class(AdventDesk.Core.Dates).ToISO(committed)
        do action.%Set("pastDue", pastDue, "boolean")
        if $list(info, 2) = "" { do action.%Set("lateChancePct", "", "null") } else { do action.%Set("lateChancePct", $list(info, 2), "number") }
        set action.parts = [], carried = "", item = ""
        for {
            set item = $order(p("action", k, "units", item), 1, units)
            quit:item=""
            continue:'$data(p("board", "part", item))
            set part = {"id": (item), "name": ($get(p("name", "product", $zconvert(item, "U")), item))}
            do part.%Set("units", units, "number")
            do action.parts.%Push(part)
            set carried = carried_$select(carried = "": "", 1: ", ")_$fnumber(units, ",")_" units of "_..Part(.p, item)
        }
        set load = p("action", k, "load"), share = +$get(p("assume", "expediteSharePct")), least = +$get(p("assume", "expediteMinimum"))
        set action.costHow = $select(cost > least: share_"% of the "_..Dollars(load, "USD", 2)_" its load costs in the purchase orders (the share is an assumption).", 1: "The least an expedite costs (an assumption): "_share_"% of the "_..Dollars(load, "USD", 2)_" its load costs in the purchase orders would be less.")
        set action.why = "It carries "_carried_", committed for "_##class(AdventDesk.Core.Dates).ShortLabel(committed)_$select(pastDue: " and not here yet", 1: "")_". In "_p("action", k, "matters")_" of "_sc_" scenarios it comes after "_by_" while a part it carries is short without it."
    } else {
        set item = $order(p("action", k, "units", "")), units = p("action", k, "units", item), each = p("action", k, "each")
        set level = p("action", k, "level"), short = p("action", k, "short")
        set action.title = "Rush-order "_$fnumber(units, ",")_" units of "_..Part(.p, item)
        set action.part = {"id": (item), "name": ($get(p("name", "product", $zconvert(item, "U")), item))}
        do action.%Set("units", units, "number")
        set action.level = level
        set action.costHow = $fnumber(units, ",")_" units at "_..Dollars(each, "USD", 2)_", the price in the purchase orders, and "_+$get(p("assume", "rushPremiumPct"))_"% for the rush (the premium is an assumption)."
        set action.why = $case(level,
            "half": "In half of the scenarios at least "_$fnumber($list(short, 1), ",")_" units are missing by "_by_".",
            "nine": "The part is short in "_$list(short, 3)_" of "_sc_" scenarios: in one of ten by "_$fnumber($list(short, 2), ",")_" units or more.",
            : "With the order of "_$fnumber($list(short, 1), ",")_" units it makes "_$fnumber($list(short, 2), ",")_": in one scenario of ten that many or more are missing by "_by_".")_" The order arrives by "_by_" in "_+$get(p("action", k, "matters"))_" of "_sc_" scenarios."
    }
    do action.%Set("cost", ..Money(cost), "number")
    do action.%Set("scenarios", +$get(p("action", k, "matters")), "number")
    set action.alone = ..Saved(.p, .sc, .memo, 2 ** (k - 1))
    quit action
}

/// {expected, p10, p90, baskets} a set saves
ClassMethod Saved(ByRef p, ByRef sc, ByRef memo, chosen As %Integer) As %DynamicObject
{
    set stats = ##class(AdventDesk.Portfolio.Count).Stats(.p, .sc, .memo, chosen)
    set saved = {}
    do saved.%Set("expected", ..Money($list(stats, 1)), "number")
    do saved.%Set("p10", ..Money($list(stats, 2)), "number")
    do saved.%Set("p90", ..Money($list(stats, 3)), "number")
    do saved.%Set("baskets", +$fnumber($list(stats, 4), "", 1), "number")
    quit saved
}

/// One point of the curve: a set, what it costs and saves, and how it differs from the point before
ClassMethod Point(ByRef p, ByRef sc, ByRef memo, chosen As %Integer, before As %Integer, Output net As %Numeric) As %DynamicObject
{
    set cost = ##class(AdventDesk.Portfolio.Count).Cost(.p, chosen)
    set point = {}
    do point.%Set("cost", ..Money(cost), "number")
    set point.saved = ..Saved(.p, .sc, .memo, chosen)
    set net = point.saved.expected - cost
    do point.%Set("net", ..Money(net), "number")
    set point.actions = [], point.adds = [], point.drops = []
    for k = 1:1:+$get(p("action")) {
        set in = $zboolean(+chosen, 2 ** (k - 1), 1) > 0, was = $zboolean(+before, 2 ** (k - 1), 1) > 0
        if in do point.actions.%Push($list(p("action", k), 1))
        if in && 'was do point.adds.%Push($list(p("action", k), 1))
        if was && 'in do point.drops.%Push($list(p("action", k), 1))
    }
    quit point
}

/// Two actions that are not worth together what they are worth apart
ClassMethod Pair(ByRef p, pair As %List, actions As %DynamicArray) As %DynamicObject
{
    set first = actions.%Get($list(pair, 1) - 1), second = actions.%Get($list(pair, 2) - 1)
    set apart = $list(pair, 3) + $list(pair, 4), together = $list(pair, 5)
    set one = {"actions": [(first.id), (second.id)]}
    set one.kind = $select(together < apart: "overlap", 1: "together")
    do one.%Set("first", ..Money($list(pair, 3)), "number")
    do one.%Set("second", ..Money($list(pair, 4)), "number")
    do one.%Set("together", ..Money(together), "number")
    do one.%Set("difference", ..Money(together - apart), "number")
    set one.note = """"_first.title_""" saves "_..Dollars($list(pair, 3))_" alone and """_second.title_""" "_..Dollars($list(pair, 4))_"; together they save "_..Dollars(together)_$select(together < apart: ", "_..Dollars(apart - together)_" less than the sum: where one of them is enough, the other brings what no basket needs any more.", 1: ", "_..Dollars(together - apart)_" more than the sum: a basket needs what both bring, and one without the other leaves it unbuilt.")
    quit one
}

/// Counts the portfolio from the data as it is now and keeps it for the day.
/// On a previewed date nothing is kept.
ClassMethod Run(Output doc As %DynamicObject) As %Status
{
    set sc = $$$OK
    lock +^AdventDesk.Portfolio("run"):120
    if '$test quit $$$ERROR($$$GeneralError, "The portfolio is being counted by another process")
    try {
        do ..Read(.p)
        set doc = ..Build(.p)
        set doc.computedAt = $translate($zdatetime($ztimestamp, 3, 1), " ", "T")_"Z"
        if '##class(AdventDesk.Config).Preview() {
            kill ^AdventDesk.Portfolio("kept")
            set ^AdventDesk.Portfolio("kept") = doc.today
            set ^AdventDesk.Portfolio("kept", "settings") = p("seed")_"|"_p("scenarios")
            set ^AdventDesk.Portfolio("kept", "doc") = doc.%ToJSON()
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    lock -^AdventDesk.Portfolio("run")
    quit sc
}

/// The portfolio of the day: what is kept, or counted now when nothing is kept
/// for this day and these settings. stale says that the data has changed since
/// (another demand, shelf, truck, chance or price); the answer stays what it was
/// until the night or until Run().
ClassMethod Kept(Output doc As %DynamicObject, Output stale As %Boolean) As %Status
{
    set stale = 0
    if ##class(AdventDesk.Config).Preview() quit ..Run(.doc)
    set today = ##class(AdventDesk.Config).Today(), settings = ..Seed()_"|"_..Scenarios()
    if ($get(^AdventDesk.Portfolio("kept")) '= today) || ($get(^AdventDesk.Portfolio("kept", "settings")) '= settings) quit ..Run(.doc)
    set doc = {}.%FromJSON(^AdventDesk.Portfolio("kept", "doc"))
    try {
        do ..Read(.p, 0)
        set stale = (..Signature(.p) '= doc.signature)
    } catch ex {
    }
    quit $$$OK
}

/// Two decimals
ClassMethod Money(value As %Numeric) As %Numeric [ CodeMode = expression ]
{
+$fnumber(value, "", 2)
}

/// "$4,214", "$4,214.26" with decimals
ClassMethod Dollars(value As %Numeric, currency As %String = "USD", decimals As %Integer = 0) As %String [ CodeMode = expression ]
{
##class(AdventDesk.API.Impact).Money(value, currency, decimals)
}

/// "Milk chocolate (PART008)", or the id alone when the part has no name
ClassMethod Part(ByRef p, item As %String) As %String
{
    set name = $get(p("name", "product", $zconvert(item, "U")))
    quit $select((name = "") || (name = item): item, 1: name_" ("_item_")")
}

/// The first eight characters of a long id
ClassMethod Short(id As %String) As %String [ CodeMode = expression ]
{
$select($length(id) > 13: $extract(id, 1, 8), 1: id)
}

}
