/// The counting behind the portfolio of decisions: which of the things Sam can pay
/// for tonight are worth their money together, under a budget.
///
/// There is one rule, and it is the rule of the Baskets screen. A scenario is one
/// way the days to the horizon can go: every truck on the road arrives on its day
/// or late, the stores ask for a little more or less than the plan. In a scenario
/// the supply is the shelf and the trucks that are in by the horizon; what it
/// builds is counted by AdventDesk.Core.Baskets.Buildable(), each basket at its
/// price in the store orders. An action adds supply in the scenarios where it
/// changes something: a truck paid to come on time counts where it would have
/// been late past the horizon, a rush order counts where it arrives by the
/// horizon. What a set of actions saves in a scenario is the revenue built with
/// it less the revenue built without. Nothing else is estimated.
///
/// The scenarios follow from a seed: the same data and the same seed give the same
/// scenarios, the same sets and the same figures.
///
/// Everything here counts on arrays and reads no table, so a test can check it on
/// a board small enough to do by hand. The problem is p:
///   p("board")                       the board of AdventDesk.Core.Baskets
///   p("price", UPPER(basket))        what a basket sells for
///   p("cost", UPPER(part))           what a unit of a part costs to buy
///   p("truck", id)                   $listbuild(committed day, chance of a late arrival in percent or "")
///   p("truck", id, "units", part)    what it carries
///   p("late", days)                  how many trucks of the past came that many days late (1 and more)
///   p("lateShare")                   the percent of the trucks of the past that came late
///   p("transit", days)               how many trucks of the past were that many days on the road
///   p("seed"), p("scenarios")        the seed and how many scenarios
///   p("assume", name)                the assumptions (AdventDesk.Portfolio.Plan)
/// and, once Candidates() has run,
///   p("action")                      how many actions
///   p("action", k)                   $listbuild(id, kind, cost): kind is expedite or order
///   p("action", k, "truck")          the truck of an expedite
///   p("action", k, "units", part)    the units an action brings
///   p("action", k, "matters")        in how many scenarios it brings them
/// A set of actions is a number: action k is the bit 2 ** (k - 1).
Class AdventDesk.Portfolio.Count
{

/// With this many actions or fewer every set is counted; with more, sets are built by Greedy()
Parameter MAXEXACT = 12;

/// No more actions than this are weighed: a set is a number of that many bits
Parameter MAXACTIONS = 24;

/// A number from 0 to of - 1 that follows from the seed, the scenario and what the number is for
ClassMethod Draw(seed As %String, scenario As %Integer, what As %String, of As %Integer) As %Integer [ CodeMode = expression ]
{
$zabs($zlascii($system.Encryption.SHA1Hash(seed_"|"_scenario_"|"_what))) # of
}

/// A number of days from a history spread(days) = how many times, among the days
/// above a floor: the draw-th of them in the order of the days. "" when the
/// history has none.
ClassMethod Days(ByRef spread, above As %Integer, seed As %String, scenario As %Integer, what As %String) As %String
{
    set total = 0, days = above
    for {
        set days = $order(spread(days), 1, times)
        quit:days=""
        set total = total + times
    }
    if total = 0 quit ""
    set left = ..Draw(seed, scenario, what, total), days = above
    for {
        set days = $order(spread(days), 1, times)
        quit:days=""
        if left < times quit
        set left = left - times
    }
    quit days
}

/// The day a truck arrives in a scenario, "" for a truck without a committed date.
/// A truck that is past its date is late already: it comes after as many more
/// days as the trucks of the past that were late for longer than it is now, or
/// tomorrow when none was. Any other truck is late with the chance the model
/// gives it (the share of late trucks in the past when the model gives none), and
/// then by as many days as a late truck of the past.
ClassMethod Arrival(ByRef p, scenario As %Integer, truck As %String) As %String
{
    set about = p("truck", truck), committed = $list(about, 1), chance = $list(about, 2)
    if committed = "" quit ""
    set today = p("board", "today")
    merge spread = p("late")
    if committed < today {
        set days = ..Days(.spread, today - committed, p("seed"), scenario, "days|"_truck)
        quit $select(days = "": today + 1, 1: committed + days)
    }
    if chance = "" set chance = +$get(p("lateShare"))
    if ..Draw(p("seed"), scenario, "late|"_truck, 100) >= chance quit committed
    set days = ..Days(.spread, 0, p("seed"), scenario, "days|"_truck)
    quit committed + $select(days = "": 1, 1: days)
}

/// The day a truck arrives when it is paid to come on time: its committed day, or
/// tomorrow when that is past. "" for a truck without a committed date.
ClassMethod OnTime(ByRef p, truck As %String) As %String
{
    set committed = $list(p("truck", truck), 1), today = p("board", "today")
    quit $select(committed = "": "", committed < today: today + 1, 1: committed)
}

/// The scenarios, before anything is paid for:
///   sc                               how many
///   sc(s, "board", ...)              what Buildable() reads of a board, with the demand of the scenario
///   sc(s, "asked")                   the revenue of everything the stores ask for in it
///   sc(s, "arrival", truck)          the day the truck arrives, "" when it has no date
///   sc(s, "missing", truck)          for a truck that is not in by the horizon
///   sc(s, "supply", part)            the shelf and the trucks that are in by the horizon
///   sc(s, "base")                    $listbuild(revenue, baskets) that supply builds
ClassMethod Scenarios(ByRef p, Output sc)
{
    kill sc
    set sc = +p("scenarios"), seed = p("seed"), horizon = p("board", "horizon")
    set spread = +$get(p("assume", "demandSpreadPct"))
    for s = 1:1:sc {
        set sc(s, "asked") = 0
        set id = ""
        for {
            set id = $order(p("board", "basket", id))
            quit:id=""
            set demand = p("board", "basket", id, "demand")
            // The plan, a tenth of a percent at a time, within the spread on either side
            if spread > 0 set demand = $fnumber(demand * (1 + ((..Draw(seed, s, "demand|"_id, (spread * 20) + 1) - (spread * 10)) / 1000)), "", 0) + 0
            set sc(s, "board", "basket", id, "demand") = demand
            set sc(s, "asked") = sc(s, "asked") + (demand * +$get(p("price", $zconvert(id, "U"))))
            set item = ""
            for {
                set item = $order(p("board", "basket", id, "part", item), 1, quantity)
                quit:item=""
                set sc(s, "board", "basket", id, "part", item) = quantity
                set sc(s, "board", "part", item, "basket", id) = demand * quantity
                set sc(s, "board", "part", item, "needed") = $get(sc(s, "board", "part", item, "needed")) + (demand * quantity)
            }
        }
        set item = ""
        for {
            set item = $order(p("board", "part", item))
            quit:item=""
            set sc(s, "supply", item) = +$get(p("board", "part", item, "onShelf"))
        }
        set truck = ""
        for {
            set truck = $order(p("truck", truck))
            quit:truck=""
            set arrival = ..Arrival(.p, s, truck)
            set sc(s, "arrival", truck) = arrival
            if (arrival = "") || (arrival > horizon) {
                set sc(s, "missing", truck) = ""
                continue
            }
            set item = ""
            for {
                set item = $order(p("truck", truck, "units", item), 1, units)
                quit:item=""
                if $data(sc(s, "supply", item)) set sc(s, "supply", item) = sc(s, "supply", item) + units
            }
        }
        merge supply = sc(s, "supply")
        set sc(s, "base") = ..Built(.p, .sc, s, .supply)
        kill supply
    }
}

/// $listbuild(revenue, baskets) a supply builds in a scenario
ClassMethod Built(ByRef p, ByRef sc, s As %Integer, ByRef supply) As %List
{
    merge board = sc(s, "board")
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .supply, .built)
    set (revenue, baskets) = 0, id = ""
    for {
        set id = $order(built(id), 1, count)
        quit:id=""
        set baskets = baskets + count, revenue = revenue + (count * +$get(p("price", $zconvert(id, "U"))))
    }
    quit $listbuild(revenue, baskets)
}

/// The things worth weighing, as p("action", ...):
///   expedite   a truck that is not in by the horizon in some scenario where a part
///              it carries is short without it, and that would be in when paid to
///              come on time. It costs a share of what its load costs to buy, and
///              not less than a minimum (two assumptions).
///   order      for every part that is short in some scenario: the units missing in
///              half of the scenarios, and as an order of its own the rest of what
///              is missing in nine of ten, so that either or both can be taken. It costs what the part costs in the
///              purchase orders, and a premium for the rush (an assumption).
/// No other action can save a basket: actions only add supply, so a truck whose
/// parts are never short without it, or a part that is never short, changes
/// nothing whatever else is bought. A part without a price in the purchase orders
/// cannot be ordered here: p("unpriced", part). When there are more than
/// MAXACTIONS, the ones that save the least alone are left out: p("leftOut").
ClassMethod Candidates(ByRef p, ByRef sc)
{
    kill p("action"), p("unpriced"), p("leftOut")
    set horizon = p("board", "horizon"), n = 0
    set share = +$get(p("assume", "expediteSharePct")), least = +$get(p("assume", "expediteMinimum"))
    set truck = ""
    for {
        set truck = $order(p("truck", truck))
        quit:truck=""
        set onTime = ..OnTime(.p, truck)
        continue:(onTime="")||(onTime>horizon)
        set matters = 0
        for s = 1:1:sc {
            continue:'$data(sc(s, "missing", truck))
            set short = 0, item = ""
            for {
                set item = $order(p("truck", truck, "units", item))
                quit:item=""
                if $data(sc(s, "supply", item)) && (+$get(sc(s, "board", "part", item, "needed")) > sc(s, "supply", item)) set short = 1
            }
            set matters = matters + short
        }
        continue:matters=0
        set (load, unpriced) = 0, item = ""
        for {
            set item = $order(p("truck", truck, "units", item), 1, units)
            quit:item=""
            if $data(p("cost", $zconvert(item, "U")), each) { set load = load + (units * each) } else { set unpriced = unpriced + 1 }
        }
        set cost = +$fnumber(load * share / 100, "", 2)
        if cost < least set cost = least
        set n = n + 1
        set found(n) = $listbuild("expedite:"_truck, "expedite", cost), found(n, "truck") = truck
        set found(n, "matters") = matters, found(n, "load") = load, found(n, "unpricedLines") = unpriced
        merge found(n, "units") = p("truck", truck, "units")
    }
    set premium = +$get(p("assume", "rushPremiumPct"))
    set item = ""
    for {
        set item = $order(p("board", "part", item))
        quit:item=""
        kill sorted
        set matters = 0
        for s = 1:1:sc {
            set short = +$get(sc(s, "board", "part", item, "needed")) - sc(s, "supply", item)
            if short < 0 set short = 0
            if short > 0 set matters = matters + 1
            set sorted(short, s) = ""
        }
        continue:matters=0
        set half = ..Rank(.sorted, sc, 50), nine = ..Rank(.sorted, sc, 90)
        set half = -(-half \ 1), nine = -(-nine \ 1)
        if '$data(p("cost", $zconvert(item, "U")), each) {
            set p("unpriced", item) = nine
            continue
        }
        for level = 1, 2 {
            set units = $select(level = 1: $select(half > 0: half, 1: nine), half > 0: nine - half, 1: 0)
            continue:units'>0
            set n = n + 1
            set found(n) = $listbuild("order:"_item_":"_level, "order", +$fnumber(units * each * (1 + (premium / 100)), "", 2))
            set found(n, "units", item) = units, found(n, "each") = each
            set found(n, "level") = $select((level = 1) && (half > 0): "half", (level = 1): "nine", 1: "rest")
            set found(n, "short") = $listbuild(half, nine, matters)
        }
    }
    if n > ..#MAXACTIONS {
        // The ones that save the most alone stay
        set p("action") = n
        merge p("action") = found
        do ..Activate(.p, .sc)
        for k = 1:1:n {
            set alone(-..Value(.p, .sc, .memo, 2 ** (k - 1)), k) = ""
        }
        kill p("action"), memo
        set kept = 0, value = ""
        for {
            set value = $order(alone(value))
            quit:value=""
            set k = ""
            for {
                set k = $order(alone(value, k))
                quit:k=""
                set kept = kept + 1
                if kept <= ..#MAXACTIONS { set stay(k) = "" } else { set p("leftOut", $list(found(k), 1)) = -value }
            }
        }
        set n = 0, k = ""
        for {
            set k = $order(stay(k))
            quit:k=""
            set n = n + 1
            merge p("action", n) = found(k)
        }
        set p("action") = n
    } else {
        set p("action") = n
        merge p("action") = found
    }
    do ..Activate(.p, .sc)
}

/// The value at a percent of the way through sorted(value, key), by the nearest rank
ClassMethod Rank(ByRef sorted, count As %Integer, percent As %Numeric) As %Numeric
{
    set rank = -(-(count * percent / 100) \ 1), seen = 0, value = "", found = 0
    if rank < 1 set rank = 1
    for {
        set value = $order(sorted(value))
        quit:value=""
        set key = ""
        for {
            set key = $order(sorted(value, key))
            quit:key=""
            set seen = seen + 1
            if seen >= rank set found = 1 quit
        }
        quit:found
    }
    quit +value
}

/// Where every action changes something:
///   sc(s, "act")                     the set of the actions that add supply in the scenario
///   sc(s, "add", k, part)            the units action k adds there
/// An expedite adds the load of its truck where the truck is not in by the
/// horizon. An order adds its units where it arrives by the horizon: it leaves
/// after the days it takes to place it (an assumption) and is on the road for as
/// long as a truck of the past (the assumed days when there is no history).
ClassMethod Activate(ByRef p, ByRef sc)
{
    set today = p("board", "today"), horizon = p("board", "horizon")
    merge spread = p("transit")
    for k = 1:1:+$get(p("action")) {
        if $list(p("action", k), 2) = "order" set p("action", k, "matters") = 0
    }
    for s = 1:1:sc {
        kill sc(s, "add")
        set act = 0
        for k = 1:1:+$get(p("action")) {
            set action = p("action", k), on = 0
            if $list(action, 2) = "expedite" {
                set on = $data(sc(s, "missing", p("action", k, "truck"))) > 0
            } else {
                set days = ..Days(.spread, -1, p("seed"), s, "transit|"_$list(action, 1))
                if days = "" set days = +$get(p("assume", "orderTransitDays"))
                set on = (today + +$get(p("assume", "orderHandlingDays")) + days) <= horizon
            }
            continue:'on
            set any = 0, item = ""
            for {
                set item = $order(p("action", k, "units", item), 1, units)
                quit:item=""
                if $data(sc(s, "supply", item)) set sc(s, "add", k, item) = units, any = 1
            }
            if any {
                set act = act + (2 ** (k - 1))
                // An order matters where it arrives; where an expedite matters was counted with the candidates
                if $list(action, 2) = "order" set p("action", k, "matters") = $get(p("action", k, "matters")) + 1
            }
        }
        set sc(s, "act") = act
    }
}

/// $listbuild(revenue, baskets) a set of actions saves in a scenario: what the
/// supply builds with the actions of the set that change something there, less
/// what it builds without. Kept in memo(s, set) for the next time.
ClassMethod In(ByRef p, ByRef sc, ByRef memo, s As %Integer, chosen As %Integer) As %List
{
    set on = $zboolean(+chosen, sc(s, "act"), 1)
    if on = 0 quit $listbuild(0, 0)
    if $data(memo(s, on), kept) quit kept
    merge supply = sc(s, "supply")
    set k = ""
    for {
        set k = $order(sc(s, "add", k))
        quit:k=""
        continue:'$zboolean(on, 2 ** (k - 1), 1)
        set item = ""
        for {
            set item = $order(sc(s, "add", k, item), 1, units)
            quit:item=""
            set supply(item) = supply(item) + units
        }
    }
    set with = ..Built(.p, .sc, s, .supply), base = sc(s, "base")
    set kept = $listbuild($list(with, 1) - $list(base, 1), $list(with, 2) - $list(base, 2))
    set memo(s, on) = kept
    quit kept
}

/// The revenue a set of actions saves, on average over the scenarios; baskets is
/// the same count in baskets
ClassMethod Value(ByRef p, ByRef sc, ByRef memo, chosen As %Integer, Output baskets As %Numeric) As %Numeric
{
    set (revenue, baskets) = 0
    for s = 1:1:sc {
        set saved = ..In(.p, .sc, .memo, s, chosen)
        set revenue = revenue + $list(saved, 1), baskets = baskets + $list(saved, 2)
    }
    set baskets = baskets / sc
    quit revenue / sc
}

/// What a set of actions saves over the scenarios:
/// $listbuild(the average revenue, the revenue in the scenario a tenth of the way
/// up and nine tenths of the way up, by the nearest rank, the average baskets)
ClassMethod Stats(ByRef p, ByRef sc, ByRef memo, chosen As %Integer) As %List
{
    set (revenue, baskets) = 0
    for s = 1:1:sc {
        set saved = ..In(.p, .sc, .memo, s, chosen)
        set revenue = revenue + $list(saved, 1), baskets = baskets + $list(saved, 2)
        set sorted(+$list(saved, 1), s) = ""
    }
    quit $listbuild(revenue / sc, ..Rank(.sorted, sc, 10), ..Rank(.sorted, sc, 90), baskets / sc)
}

/// What the actions of a set cost together
ClassMethod Cost(ByRef p, chosen As %Integer) As %Numeric
{
    set cost = 0
    for k = 1:1:+$get(p("action")) {
        if $zboolean(+chosen, 2 ** (k - 1), 1) set cost = cost + $list(p("action", k), 3)
    }
    quit cost
}

/// The sets worth their money, cheapest first: front(n) = $listbuild(set, cost,
/// average revenue saved), every one saving more than every cheaper set that was
/// counted. method says how the sets were found:
///   exact    every set of the actions was counted (MAXEXACT actions or fewer)
///   greedy   for a row of budgets, Greedy() built a set; nothing proves that no
///            better set exists
///   none     there is no action
ClassMethod Frontier(ByRef p, ByRef sc, ByRef memo, Output front, Output method As %String, Output counted As %Integer)
{
    kill front
    set front = 0, n = +$get(p("action")), counted = 0
    if n = 0 {
        set method = "none"
        quit
    }
    if n <= ..#MAXEXACT {
        set method = "exact"
        for chosen = 1:1:((2 ** n) - 1) {
            set sorted(..Cost(.p, chosen), -..Value(.p, .sc, .memo, chosen), chosen) = "", counted = counted + 1
        }
    } else {
        set method = "greedy"
        // The budgets: what every action costs alone, and 24 even steps to what all of them cost
        set all = ..Cost(.p, (2 ** n) - 1)
        for k = 1:1:n {
            set budgets($list(p("action", k), 3)) = ""
        }
        for step = 1:1:24 {
            set budgets(+$fnumber(all * step / 24, "", 2)) = ""
        }
        set budget = ""
        for {
            set budget = $order(budgets(budget))
            quit:budget=""
            set chosen = ..Greedy(.p, .sc, .memo, budget)
            continue:chosen=0
            if '$data(seen(chosen)) set seen(chosen) = "", sorted(..Cost(.p, chosen), -..Value(.p, .sc, .memo, chosen), chosen) = "", counted = counted + 1
        }
    }
    set best = 0, cost = ""
    for {
        set cost = $order(sorted(cost))
        quit:cost=""
        // At one cost the set that saves the most; of two that save the same, the lower number
        set value = $order(sorted(cost, "")), chosen = $order(sorted(cost, value, ""))
        continue:(-value)<=(best+0.005)
        set best = -value, front = front + 1, front(front) = $listbuild(chosen, cost, best)
    }
}

/// A set that fits a budget: again and again the action that saves the most for
/// its cost on top of what is taken already, while one fits and saves anything;
/// then, while it helps, one action of the set is exchanged for one outside it
/// and the set is filled again.
ClassMethod Greedy(ByRef p, ByRef sc, ByRef memo, budget As %Numeric) As %Integer
{
    set n = +$get(p("action")), (chosen, cost, value) = 0
    do ..Fill(.p, .sc, .memo, budget, .chosen, .cost, .value)
    for round = 1:1:100 {
        set changed = 0
        for out = 1:1:n {
            continue:'$zboolean(chosen, 2 ** (out - 1), 1)
            for in = 1:1:n {
                continue:$zboolean(chosen, 2 ** (in - 1), 1)
                set other = chosen - (2 ** (out - 1)) + (2 ** (in - 1))
                set otherCost = cost - $list(p("action", out), 3) + $list(p("action", in), 3)
                continue:otherCost>budget
                set otherValue = ..Value(.p, .sc, .memo, other)
                if otherValue > (value + 0.005) {
                    set chosen = other, cost = otherCost, value = otherValue, changed = 1
                    quit
                }
            }
            quit:changed
        }
        quit:'changed
        do ..Fill(.p, .sc, .memo, budget, .chosen, .cost, .value)
    }
    quit chosen
}

/// Adds to a set, while one fits the budget and saves anything, the action that saves the most for its cost
ClassMethod Fill(ByRef p, ByRef sc, ByRef memo, budget As %Numeric, ByRef chosen As %Integer, ByRef cost As %Numeric, ByRef value As %Numeric)
{
    set n = +$get(p("action"))
    for {
        set best = "", bestRate = 0
        for k = 1:1:n {
            continue:$zboolean(chosen, 2 ** (k - 1), 1)
            set each = $list(p("action", k), 3)
            continue:(cost+each)>budget
            set gain = ..Value(.p, .sc, .memo, chosen + (2 ** (k - 1))) - value
            continue:gain'>0.005
            set rate = $select(each > 0: gain / each, 1: 1E12)
            if rate > bestRate set best = k, bestRate = rate, bestGain = gain
        }
        quit:best=""
        set chosen = chosen + (2 ** (best - 1)), cost = cost + $list(p("action", best), 3), value = value + bestGain
    }
}

/// The pairs of actions that are not worth together what they are worth apart,
/// the largest difference first: pairs(n) = $listbuild(k, other k, what the first
/// saves alone, the second alone, the two together). Two actions that bring the
/// same part save less together when one of them is enough; two that bring
/// different parts of one basket save more together than apart. A difference
/// under a dollar, or under a hundredth of what the two save apart, is none.
ClassMethod Pairs(ByRef p, ByRef sc, ByRef memo, Output pairs)
{
    kill pairs
    set pairs = 0, n = +$get(p("action"))
    for k = 1:1:n {
        set alone(k) = ..Value(.p, .sc, .memo, 2 ** (k - 1))
    }
    for k = 1:1:n {
        for other = (k + 1):1:n {
            set both = ..Value(.p, .sc, .memo, (2 ** (k - 1)) + (2 ** (other - 1)))
            set apart = alone(k) + alone(other), difference = both - apart
            continue:$zabs(difference)<1
            continue:$zabs(difference)<(apart/100)
            set sorted(-$zabs(difference), k, other) = $listbuild(k, other, alone(k), alone(other), both)
        }
    }
    set size = ""
    for {
        set size = $order(sorted(size))
        quit:size=""
        set k = ""
        for {
            set k = $order(sorted(size, k))
            quit:k=""
            set other = ""
            for {
                set other = $order(sorted(size, k, other), 1, pair)
                quit:other=""
                set pairs = pairs + 1, pairs(pairs) = pair
            }
        }
    }
}

}
