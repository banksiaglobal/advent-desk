/// Tests of the baskets at risk: the demand of the demand plan, the board with its
/// shared parts, the answers of GET /baskets and GET /baskets/{id}, the coupon and
/// the to-do of the Today screen, the cube and the KPI in SCO, and what the desk
/// says about a basket in an issue. They only read.
Class AdventDesk.Test.Baskets Extends %UnitTest.TestCase
{

Method TestStatus()
{
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Status(100, 100, 100), "covered", "the shelf is enough")
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Status(100, 99, 100), "trucks", "enough only with the road")
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Status(100, 40, 99), "short", "not enough even then")
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Status(0, 0, 0), "covered", "nothing needed")
    for case = "2026-12-11 2026-12-24", "2026-12-24 2026-12-24", "2026-11-23 2026-12-24", "2026-11-22 2026-12-06", "2026-12-25 2027-01-08", "2027-07-01 2027-07-15" {
        do $$$AssertEquals($zdate(##class(AdventDesk.Core.Baskets).Horizon($zdateh($piece(case, " ", 1), 3)), 3), $piece(case, " ", 2), "on "_$piece(case, " ", 1)_" the board looks to "_$piece(case, " ", 2))
    }
    do $$$AssertEquals(##class(AdventDesk.API.Today).BasketName("Chocolate Deluxe Basket"), "Chocolate Deluxe", "a basket without the word")
    do $$$AssertEquals(##class(AdventDesk.API.Today).BasketName("Office Party Sharing Tray"), "Office Party Sharing Tray", "a tray stays a tray")
}

/// The demand plan of the contest dataset; the daily feed does not touch it
Method TestDemand()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    set from = $zdateh("2026-12-11", 3), to = $zdateh("2026-12-24", 3)
    // Dec 11-15 of a week of 400, the week of 140, Dec 23-24 of a week of 320
    do $$$AssertEquals($fnumber(##class(AdventDesk.Core.Baskets).Demand("PROD003", from, to), "", 2), "517.14", "Chocolate Deluxe, Dec 11 to 24")
    do $$$AssertEquals($fnumber(##class(AdventDesk.Core.Baskets).Demand("PROD001", from, to), "", 2), "145.71", "Classic Holiday Cookie, Dec 11 to 24")
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Demand("PROD003", $zdateh("2026-12-16", 3), $zdateh("2026-12-22", 3)), 140, "a whole week of the plan")
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Demand("PROD003", $zdateh("2026-12-16", 3), $zdateh("2026-12-16", 3)), 20, "one day of it")
    // The plan of the Fireside Snack Box starts on Dec 13
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Demand("PROD006", from, $zdateh("2026-12-12", 3)), 0, "days no plan covers")
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Demand("PROD003", to, from), 0, "an empty range")
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Demand("PROD999", from, to), 0, "a product without a plan")
}

/// What must hold for the board on any day
Method TestBoard()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do $$$AssertEquals(board("today"), ##class(AdventDesk.Config).TodayH(), "counted for the application date")
    do $$$AssertEquals(board("horizon"), ##class(AdventDesk.Core.Baskets).Horizon(board("today")), "up to the horizon, Christmas Eve in the weeks before it")

    set (baskets, wrong, listed) = 0, id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        set baskets = baskets + 1
        set demand = board("basket", id, "demand"), canBuild = board("basket", id, "canBuild"), withTrucks = board("basket", id, "withTrucks")
        set status = board("basket", id, "status"), limiting = board("basket", id, "limiting")
        if (canBuild < 0) || (canBuild > withTrucks) || (withTrucks > demand) set wrong = wrong + 1, why(id) = "shelf, road and demand out of order"
        if board("basket", id, "short") '= (demand - withTrucks) set wrong = wrong + 1, why(id) = "short is not demand less what shelf and road cover"
        if status '= ##class(AdventDesk.Core.Baskets).Status(demand, canBuild, withTrucks) set wrong = wrong + 1, why(id) = "status"
        if (status = "covered") '= (limiting = "") set wrong = wrong + 1, why(id) = "only a covered basket has no limiting part"
        if (limiting '= "") && '$data(board("basket", id, "part", limiting)) set wrong = wrong + 1, why(id) = "the limiting part is not in the recipe"
        // A basket that is short is held back by a part that is short for everybody
        if (status = "short") && (board("part", limiting, "status") '= "short") set wrong = wrong + 1, why(id) = "short without a short part"
        set item = ""
        for {
            set item = $order(board("basket", id, "part", item), 1, quantity)
            quit:item=""
            set usedShelf(item) = $get(usedShelf(item)) + (canBuild * quantity)
            set usedBoth(item) = $get(usedBoth(item)) + (withTrucks * quantity)
            set needed(item) = $get(needed(item)) + (demand * quantity)
        }
    }
    do $$$AssertTrue(baskets > 0, baskets_" baskets have a recipe")
    set id = ""
    for {
        set id = $order(why(id), 1, text)
        quit:id=""
        do $$$LogMessage(id_": "_text)
    }
    do $$$AssertEquals(wrong, 0, "every basket adds up")
    do $$$AssertEquals(board("count", "short") + board("count", "trucks") + board("count", "covered"), baskets, "and is counted once")

    // A shared part is never promised twice
    set (parts, over, off) = 0, item = ""
    for {
        set item = $order(board("part", item))
        quit:item=""
        set parts = parts + 1
        if board("part", item, "needed") '= $get(needed(item)) set off = off + 1
        if $get(usedShelf(item)) > board("part", item, "onShelf") set over = over + 1
        if $get(usedBoth(item)) > (board("part", item, "onShelf") + board("part", item, "onRoad")) set over = over + 1
        if board("part", item, "onShelf") '= ##class(AdventDesk.Core.Lots).ForItem(item).usableQuantity set off = off + 1
    }
    do $$$AssertTrue(parts > 0, parts_" parts are needed")
    do $$$AssertEquals(off, 0, "a part is needed for the sum of its baskets, and its shelf is what the next-lot rule can ship")
    do $$$AssertEquals(over, 0, "the baskets together never take more of a part than there is")

    // Worst first
    set (previous, sorted) = "", sorted = 1, n = ""
    for {
        set n = $order(board("order", n), 1, id)
        quit:n=""
        set listed = listed + 1
        set rank = $case(board("basket", id, "status"), "short": 1, "trucks": 2, : 3)
        if (previous '= "") && (rank < previous) set sorted = 0
        set previous = rank
    }
    do $$$AssertEquals(listed, baskets, "every basket is on the list")
    do $$$AssertTrue(sorted, "short ones first, covered ones last")

    if (##class(AdventDesk.Config).Today() '= ##class(AdventDesk.Config).#SNAPSHOTDATE) quit
    // The contest dataset as it came
    do $$$AssertEquals(board("count", "short")_" "_board("count", "trucks")_" "_board("count", "covered"), "2 4 2", "December 11: 2 short, 4 wait for trucks, 2 covered")
    do $$$AssertEquals(board("part", "PART008", "needed")_" "_board("part", "PART008", "onShelf")_" "_board("part", "PART008", "onRoad"), "4247 380 1898", "Dark Chocolate Santas: needed, on the shelf, on the road")
    do $$$AssertEquals(board("basket", "PROD003", "demand")_" "_board("basket", "PROD003", "canBuild")_" "_board("basket", "PROD003", "withTrucks")_" "_board("basket", "PROD003", "short"), "517 46 277 240", "Chocolate Deluxe: demand, shelf, with trucks, short")
    do $$$AssertEquals(board("basket", "PROD003", "limiting")_" "_board("basket", "PROD003", "shared"), "PART008 1", "held back by the Santas it shares")
    do $$$AssertEquals(board("order", 1), "PROD008", "the Office Party Sharing Tray misses the most")
}

Method TestApi()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    set list = ##class(AdventDesk.API.Baskets).ListBody()
    do $$$AssertEquals(list.today_" "_list.horizon, ##class(AdventDesk.Config).Today()_" "_##class(AdventDesk.Core.Dates).ToISO(board("horizon")), "today and the horizon")
    do $$$AssertEquals(list.summary.total, list.baskets.%Size(), "the summary counts the rows")
    do $$$AssertEquals(list.summary.short + list.summary.dependOnTrucks + list.summary.covered, list.summary.total, "in three groups")
    set first = list.baskets.%Get(0)
    do $$$AssertEquals(first.id, board("order", 1), "worst first")
    for key = "demand", "canBuild", "withTrucks", "short" {
        do $$$AssertEquals(first.%GetTypeOf(key), "number", key_" is a number")
    }
    do $$$AssertEquals(first.%GetTypeOf("limitingItemShared"), "boolean", "limitingItemShared is a boolean")

    set detail = ##class(AdventDesk.API.Baskets).DetailBody($zconvert(first.id, "L"))
    if '$$$AssertTrue($isobject(detail), "the card of the first basket, whatever the case of the id") quit
    do $$$AssertEquals(detail.id_" "_detail.demand_" "_detail.status, first.id_" "_first.demand_" "_first.status, "says what the list says")
    do $$$AssertTrue(detail.verdict '= "", "with a verdict: "_detail.verdict)
    set parts = 0, item = ""
    for {
        set item = $order(board("basket", first.id, "part", item))
        quit:item=""
        set parts = parts + 1
    }
    do $$$AssertEquals(detail.parts.%Size(), parts, "every part of the recipe")
    set part = detail.parts.%Get(0)
    do $$$AssertEquals(part.needed_" "_part.onShelf_" "_part.onRoad_" "_part.status, board("part", part.item, "needed")_" "_board("part", part.item, "onShelf")_" "_board("part", part.item, "onRoad")_" "_board("part", part.item, "status"), "with the numbers of the board")
    if first.status = "covered" {
        do $$$AssertEquals(detail.trucks.%Size(), 0, "a covered basket waits for no truck")
    } else {
        do ##class(AdventDesk.Core.Baskets).Trucks(first.limitingItem, .trucks)
        do $$$AssertEquals(detail.trucks.%Size(), +$order(trucks(""), -1), "the trucks with the limiting part")
        set units = 0, ordered = 1, previous = ""
        set iterator = detail.trucks.%GetIterator()
        while iterator.%GetNext(.index, .truck) {
            set units = units + truck.quantity
            if (previous '= "") && (truck.committedDeliveryDate < previous) set ordered = 0
            set previous = truck.committedDeliveryDate
            // The id as SCO has it, not in upper case
            if ..Text("SELECT COUNT(*) FROM SC_Data.SupplyShipment WHERE %EXACT(uid) = ? AND status = 'Shipped'", truck.shipmentId) '= 1 set ordered = 0
            if truck.pastDue && (truck.%GetTypeOf("lateChancePct") '= "null") set ordered = 0
        }
        do $$$AssertEquals(units, board("part", first.limitingItem, "onRoad"), "bring what the board counts on the road")
        do $$$AssertTrue(ordered, "soonest first, each a shipment on the road, no chance for one that is late already")
    }
    do $$$AssertEquals(##class(AdventDesk.API.Baskets).DetailBody("PROD999"), "", "no card for a basket that does not exist")
    do $$$AssertEquals(##class(AdventDesk.API.Baskets).DetailBody("PART008"), "", "nor for a part")

    if (##class(AdventDesk.Config).Today() '= ##class(AdventDesk.Config).#SNAPSHOTDATE) quit
    do $$$AssertEquals(##class(AdventDesk.API.Baskets).DetailBody("PROD003").verdict, "Even if all 8 trucks with Dark Chocolate Santas arrive on time, the warehouse is 1,969 units short across every basket that uses them. Order more today.", "December 11: the verdict of Chocolate Deluxe")
    do $$$AssertEquals(##class(AdventDesk.API.Baskets).DetailBody("PROD005").verdict, "The shelves hold every part for all 143 baskets the demand plan asks for by Dec 24.", "and of the Nutcracker Nut Sampler")
}

Method TestToday()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    set today = ##class(AdventDesk.API.Today).Body()
    set coupon = today.coupons.%Get(0)
    do $$$AssertEquals(coupon.code, "BSK", "the first coupon is the baskets")
    do $$$AssertEquals(coupon.value_" / "_coupon.total, board("count", "short")_" / "_(board("count", "short") + board("count", "trucks") + board("count", "covered")), "the baskets that stay short even if every truck arrives, out of all")
    do $$$AssertEquals($extract(coupon.label, 1, 17), "Baskets short by ", "the label says short, not at risk: "_coupon.label)
    do $$$AssertEquals(coupon.note, $case(board("count", "trucks"), 0: $select(board("count", "short") > 0: "the shelves cover the others", 1: "the shelves cover every one"), 1: "1 more waits for trucks on the road", : board("count", "trucks")_" more wait for trucks on the road"), "the note has the baskets that wait for trucks")
    do $$$AssertTrue($isobject(coupon.how) && ##class(AdventDesk.API.Today).Agrees(coupon, coupon.how), "and how it was counted agrees with the figure")
    do $$$AssertEquals(coupon.how.numerator.value_" of "_coupon.how.denominator.value_", "_coupon.how.terms.%Size()_" terms", coupon.value_" of "_coupon.total_", 0 terms", "the short ones out of all baskets")
    do $$$AssertEquals(coupon.display, coupon.value_" / "_coupon.total, "shown that way")
    do $$$AssertEquals(coupon.status, $select(board("count", "short") > 0: "warning", board("count", "trucks") > 0: "watching", 1: "ok"), "a warning when a basket is short")
    do $$$AssertEquals(coupon.target, "baskets", "opens the baskets screen")

    set todo = "", iterator = today.todos.%GetIterator()
    while iterator.%GetNext(.index, .one) {
        if one.target = "baskets" set todo = one
    }
    do $$$AssertEquals($isobject(todo), (board("count", "short") > 0), "a to-do when a basket is short even with every truck")
    if $isobject(todo) {
        do $$$AssertEquals($extract(todo.title, 1, 6), "Order ", "it says what to order: "_todo.title)
        do $$$AssertTrue($data(board("basket", todo.params.basket)), "and names a basket to open")
        do $$$AssertEquals(board("basket", todo.params.basket, "status"), "short", "one that is short")
    }
    if (##class(AdventDesk.Config).Today() '= ##class(AdventDesk.Config).#SNAPSHOTDATE) quit
    do $$$AssertEquals(coupon.label_": "_coupon.display_", "_coupon.note, "Baskets short by Dec 24: 2 / 8, 4 more wait for trucks on the road", "December 11: the coupon")
    do $$$AssertEquals(todo.title_" "_todo.why, "Order 1,969 more Dark Chocolate Santas today Office Party Sharing Tray and Chocolate Deluxe need 4,247 by Dec 24. Shelf plus every truck on the road gives 2,278.", "and the to-do")
    do $$$AssertEquals(todo.impact.display, "553 baskets, $31,609", "with what it is worth: its place on the list follows from that")
}

/// The cube says of every product what the board says, and the KPI counts the short ones
Method TestCubeAndKpi()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data, no KPIs")
        quit
    }
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do $$$AssertEquals(##class(AdventDesk.Core.Baskets).Standing("PART008"), "Not a basket", "a part is not a basket")
    set same = 1, id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        if ##class(AdventDesk.Core.Baskets).Standing(id) '= $case(board("basket", id, "status"), "short": "Short", "trucks": "Waiting for trucks", : "Covered") set same = 0
    }
    do $$$AssertTrue(same, "a basket stands as on the board")

    do $$$AssertStatusOK(##class(AdventDesk.Analytics.Kpi).Synchronize(), "cubes are up to date")
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("BasketsShort", .value), "the KPI BasketsShort has a value") do $$$AssertEquals(value, board("count", "short"), "the baskets that are short")
    do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Records(##class(AdventDesk.Analytics.Kpi).Definition("BasketsShort"), .record), "the records behind it")
    set same = 1, count = 0, id = ""
    for {
        set id = $order(record(id))
        quit:id=""
        set count = count + 1
        if $get(board("basket", id, "status")) '= "short" set same = 0
    }
    do $$$AssertEquals(count, board("count", "short"), "as many as the board has short")
    do $$$AssertTrue(same, "and the same ones: SCO raises an issue about each")
}

Method TestAdvice()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Basket("PROD999", .advice), 0, "nothing to say about a basket that does not exist")
    set id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        set status = board("basket", id, "status")
        continue:$data(seen(status))
        set seen(status) = id
        if '$$$AssertTrue(##class(AdventDesk.Issues.Advice).For("basket", id, .advice), "advice for a basket that is "_status) continue
        do $$$AssertEquals($piece(advice("title"), ":", 1), board("basket", id, "name"), "the title starts with its name: "_advice("title"))
        do $$$AssertTrue(($length(advice("recommendation")) > 0) && ($length(advice("recommendation")) <= ##class(AdventDesk.Issues.Advice).#RECOMMENDATIONLENGTH), "a recommendation SCO can keep: "_advice("recommendation"))
        do $$$AssertTrue(($length(advice("cause")) > 0) && ($length(advice("cause")) <= ##class(AdventDesk.Issues.Advice).#ANALYSISLENGTH), "a cause: "_advice("cause"))
        do $$$AssertTrue(($length(advice("impact")) > 0) && ($length(advice("impact")) <= ##class(AdventDesk.Issues.Advice).#ANALYSISLENGTH), "an impact: "_advice("impact"))
        do $$$AssertEquals($extract(advice("recommendation"), 1, 6) = "Order ", (status = "short"), "ordering is for a basket that is short")
    }
    // An issue that names no basket is about the one that misses the most
    if $data(board("order", 1), first) && $$$AssertTrue(##class(AdventDesk.Issues.Advice).For("basket", "", .advice), "advice without a basket") do $$$AssertEquals($piece(advice("title"), ":", 1), board("basket", first, "name"), "is about the first on the board")

    if (##class(AdventDesk.Config).Today() '= ##class(AdventDesk.Config).#SNAPSHOTDATE) quit
    do ##class(AdventDesk.Issues.Advice).Basket("PROD003", .advice)
    do $$$AssertEquals(advice("title"), "Chocolate Deluxe Basket: 240 of 517 short by Dec 24", "December 11: the title for Chocolate Deluxe")
    do $$$AssertEquals(advice("recommendation"), "Order 1,969 more Dark Chocolate Santas today. Shelf and 8 trucks on the road give 2,278 of 4,247.", "and what to do")
}

Method Text(sql As %String, args...) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    quit rs.%GetData(1)
}

}
