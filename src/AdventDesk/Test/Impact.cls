/// Tests of the price of a decision: the counting on a board small enough to check
/// by hand, the order of the to-do list, and what must hold for the to-do list of
/// GET /today and for GET /shipments/{id}/delay on the data. They only read.
///
/// The small board. Two baskets share the part P:
///   A   10 asked for, 2 P and 1 Q each, sells for 10.00
///   B    5 asked for, 4 P each, sells for 30.00
///   P   40 needed (20 for A, 20 for B): 20 on the shelf, 12 on the road
///   Q   10 needed: 10 on the shelf
/// On the road: truck T1 of supplier S1 with 8 P, promised for yesterday, and
/// truck T2 of supplier S2 with 4 P, promised in two days. The horizon is in four days.
/// Each basket gets half of P. With all 32 P: A 16 \ 2 = 8, B 16 \ 4 = 4.
Class AdventDesk.Test.Impact Extends %UnitTest.TestCase
{

/// The small board of the class comment, its road lines and its prices
ClassMethod Small(Output board, Output lines, Output price)
{
    kill board, lines, price
    set t = ..T()
    set board("today") = t, board("horizon") = t + 4
    set board("basket", "A", "name") = "Basket A", board("basket", "A", "demand") = 10
    set board("basket", "A", "part", "P") = 2, board("basket", "A", "part", "Q") = 1
    set board("basket", "B", "name") = "Basket B", board("basket", "B", "demand") = 5
    set board("basket", "B", "part", "P") = 4
    set board("part", "P", "name") = "Part P (12 ct)", board("part", "P", "needed") = 40
    set board("part", "P", "basket", "A") = 20, board("part", "P", "basket", "B") = 20
    set board("part", "P", "onShelf") = 20, board("part", "P", "onRoad") = 12
    set board("part", "Q", "name") = "Part Q", board("part", "Q", "needed") = 10
    set board("part", "Q", "basket", "A") = 10
    set board("part", "Q", "onShelf") = 10, board("part", "Q", "onRoad") = 0
    set lines(1) = $listbuild("T1", "S1", t - 1, "P", 8)
    set lines(2) = $listbuild("T2", "S2", t + 2, "P", 4)
    set price("A") = 10, price("A", "currency") = "USD"
    set price("B") = 30, price("B", "currency") = "USD"
}

/// Today on the small board: December 20, 2026, so the horizon is Christmas Eve
ClassMethod T() As %Integer
{
    quit +$zdateh("2026-12-20", 3)
}

/// "baskets revenue" of a count
ClassMethod Sum(ByRef worth) As %String
{
    quit worth("baskets")_" "_worth("revenue")
}

/// "with-without" of one basket of a count, "" when it is not in it
ClassMethod Row(ByRef worth, id As %String) As %String
{
    if '$data(worth("basket", id), row) quit ""
    quit $list(row, 1)_"-"_$list(row, 2)
}

Method TestBuildable()
{
    do ..Small(.board, .lines, .price)
    set supply("P") = 20, supply("Q") = 10
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .supply, .built)
    do $$$AssertEquals(built("A")_" "_built("B"), "5 2", "the shelf: 10 P each, 5 of A and 2 of B")
    do $$$AssertEquals(built("A", "limiting")_" "_built("B", "limiting"), "P P", "both held back by P")
    set supply("P") = 32
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .supply, .built)
    do $$$AssertEquals(built("A")_" "_built("B"), "8 4", "the shelf and the road: 16 P each, 8 of A and 4 of B")
    // 3,202 needed, 2,164 of them for one basket that takes 4: dividing first would give 540
    set supply("P") = 40
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .supply, .built)
    do $$$AssertEquals(built("A")_" "_built("B")_" "_built("A", "limiting"), "10 5 ", "exactly what is needed builds exactly the demand")
    set supply("P") = 400
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .supply, .built)
    do $$$AssertEquals(built("A")_" "_built("B"), "10 5", "never more than the demand")
    set supply("Q") = 7
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .supply, .built)
    do $$$AssertEquals(built("A")_" "_built("A", "limiting")_" "_built("B"), "7 Q 5", "a part of one basket holds only that basket back")
    kill supply
    set supply("P") = -5
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .supply, .built)
    do $$$AssertEquals(built("A")_" "_built("B"), "0 0", "a part that is not there, or less than nothing, builds nothing")

    kill thirds
    set thirds("basket", "X", "demand") = 541, thirds("basket", "X", "part", "S") = 4
    set thirds("basket", "Y", "demand") = 346, thirds("basket", "Y", "part", "S") = 3
    set thirds("part", "S", "needed") = 3202, thirds("part", "S", "basket", "X") = 2164, thirds("part", "S", "basket", "Y") = 1038
    kill supply
    set supply("S") = 3202
    do ##class(AdventDesk.Core.Baskets).Buildable(.thirds, .supply, .built)
    do $$$AssertEquals(built("X")_" "_built("Y"), "541 346", "the Santas of the contest: 3,202 for 541 trays and 346 baskets, to the last one")
}

Method TestSupplier()
{
    do ..Small(.board, .lines, .price)
    set late("T1") = ""
    // Without the 8 P of T1 there are 24: 12 each, 6 of A and 3 of B
    do ##class(AdventDesk.Core.Impact).Supplier(.board, .lines, "S1", .price, .worth, .late)
    do $$$AssertEquals(..Sum(.worth), "3 50", "S1: 2 of A and 1 of B, 2 x 10 + 1 x 30")
    do $$$AssertEquals(..Row(.worth, "A")_" "_..Row(.worth, "B"), "8-6 4-3", "built with its truck and without")
    do $$$AssertEquals(worth("order", 1)_" "_worth("order", 2), "B A", "the basket with the most revenue first")
    do $$$AssertEquals($listtostring(worth("part", "P")), "8,3", "the part behind it: 8 units, 3 baskets")
    do $$$AssertEquals(worth("trucks")_" "_$data(worth("truck", 1))_" "_$data(worth("truck", 2)), "1 1 0", "one truck of its own, and only that one is listed")
    do $$$AssertEquals(worth("late", "baskets")_" "_worth("late", "revenue")_" "_worth("late", "trucks"), "3 50 1", "all of it waits for the truck that is late")
    // Without the 4 P of T2 there are 28: 14 each, 7 of A and 3 of B
    do ##class(AdventDesk.Core.Impact).Supplier(.board, .lines, "s2", .price, .worth, .late)
    do $$$AssertEquals(..Sum(.worth), "2 40", "S2, whatever the case of its id: 1 of A and 1 of B")
    do $$$AssertEquals(worth("late", "baskets")_" "_worth("late", "trucks"), "0 0", "none of it for a late truck")
    do ##class(AdventDesk.Core.Impact).Supplier(.board, .lines, "S9", .price, .worth, .late)
    do $$$AssertEquals(..Sum(.worth)_" "_worth("trucks")_" "_$data(worth("part")), "0 0 0 0", "a supplier with nothing on the road is worth no basket")

    // A truck with a part that is covered without it changes nothing
    set lines(3) = $listbuild("T3", "S3", ..T() + 1, "Q", 5), board("part", "Q", "onRoad") = 5
    do ##class(AdventDesk.Core.Impact).Supplier(.board, .lines, "S3", .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_worth("trucks")_" "_$data(worth("truck")), "0 0 1 0", "5 Q on the road, 10 on the shelf, 10 needed: no basket waits for them")

    // A basket no store has ordered has no price
    do ..Small(.board, .lines, .price)
    kill price("B")
    do ##class(AdventDesk.Core.Impact).Supplier(.board, .lines, "S1", .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_worth("unpriced"), "3 20 1", "it is counted, and adds no revenue")
    do $$$AssertEquals($list(worth("basket", "B"), 3), "", "and has no price in its row")
}

Method TestOrder()
{
    do ..Small(.board, .lines, .price)
    // 40 needed, 32 on the shelf and the road: 8 more build everything
    do ##class(AdventDesk.Core.Impact).Order(.board, "P", 8, .price, .worth)
    do $$$AssertEquals(..Sum(.worth), "3 50", "ordering the 8 P that are missing: 2 of A and 1 of B")
    do $$$AssertEquals(..Row(.worth, "A")_" "_..Row(.worth, "B"), "10-8 5-4", "everything asked for, against what there is today")
    do $$$AssertEquals($listtostring(worth("part", "P")), "8,3", "the part behind it")
    do ##class(AdventDesk.Core.Impact).Order(.board, "P", 4, .price, .worth)
    do $$$AssertEquals(..Sum(.worth), "1 10", "half of them: 36 P, 18 each, 9 of A and still 4 of B")
    do ##class(AdventDesk.Core.Impact).Order(.board, "Q", 50, .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_$data(worth("part")), "0 0 0", "more of a part that is not short adds no basket")
}

Method TestLot()
{
    do ..Small(.board, .lines, .price)
    set t = ..T()
    // Without 6 P there are 26: 13 each, 6 of A and 3 of B
    do ##class(AdventDesk.Core.Impact).Lot(.board, "P", 6, t + 2, .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_worth("stays"), "3 50 0", "a lot of 6 P that stops shipping before the horizon: 2 of A and 1 of B")
    do ##class(AdventDesk.Core.Impact).Lot(.board, "Q", 3, t + 3, .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_..Row(.worth, "A"), "1 10 8-7", "3 Q: 7 are left, one basket A less")
    do ##class(AdventDesk.Core.Impact).Lot(.board, "P", 6, t + 4, .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_worth("stays"), "0 0 1", "a lot that can ship through the horizon is at no risk before it")
    do ##class(AdventDesk.Core.Impact).Lot(.board, "P", 6, "", .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_worth("stays"), "0 0 1", "nor is a lot without an expiration date")
    do ##class(AdventDesk.Core.Impact).Lot(.board, "Z", 100, t + 1, .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_worth("stays"), "0 0 0", "a part no basket needs is worth no basket")
    // Plenty on the shelf: the lot can go and nothing changes
    set board("part", "P", "onShelf") = 200
    do ##class(AdventDesk.Core.Impact).Lot(.board, "P", 6, t + 1, .price, .worth)
    do $$$AssertEquals(..Sum(.worth)_" "_$data(worth("part")), "0 0 0", "a lot the plan does not need: no basket depends on it")
}

Method TestDelay()
{
    do ..Small(.board, .lines, .price)
    set t = ..T()
    // T2 is promised in two days, the horizon is in four
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, "T2", 1, .price, .worth)
    do $$$AssertEquals(worth("arrival")_" "_worth("inTime")_" "_..Sum(.worth), (t + 3)_" 1 0 0", "a day late it is still in time: nothing changes")
    do $$$AssertEquals(worth("slack")_" "_worth("found"), "2 1", "it can be two days late")
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, "T2", 2, .price, .worth)
    do $$$AssertEquals(worth("arrival")_" "_worth("inTime")_" "_..Sum(.worth), (t + 4)_" 1 0 0", "on the last day it still counts")
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, "T2", 3, .price, .worth)
    do $$$AssertEquals(worth("arrival")_" "_worth("inTime")_" "_..Sum(.worth), (t + 5)_" 0 2 40", "three days late it is past the horizon: 1 of A and 1 of B, as without it")
    do $$$AssertEquals($data(worth("truck", 2))_" "_$listtostring(worth("part", "P")), "1 4,2", "its line and its part are behind the figure")
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, "T2", "", .price, .worth)
    do $$$AssertEquals(worth("arrival")_" "_worth("inTime")_" "_..Sum(.worth), " 0 2 40", "not here by the horizon: the same")

    // T1 was promised for yesterday: its days are counted from today
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, "T1", 1, .price, .worth)
    do $$$AssertEquals(worth("arrival")_" "_worth("inTime")_" "_worth("slack")_" "_..Sum(.worth), (t + 1)_" 1 4 0 0", "one more day: tomorrow, four days in hand")
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, "T1", "", .price, .worth)
    do $$$AssertEquals(..Sum(.worth), "3 50", "not here by the horizon: what its supplier is worth, it has no other truck")

    // The same count as for the supplier of the truck, and as for the trucks together
    do ##class(AdventDesk.Core.Impact).Supplier(.board, .lines, "S2", .price, .supplier)
    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, "T2", "", .price, .worth)
    do $$$AssertEquals(..Sum(.worth), ..Sum(.supplier), "one engine: the only truck of a supplier costs what the supplier is worth")

    do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, "T9", 1, .price, .worth)
    do $$$AssertEquals(worth("found")_" "_..Sum(.worth), "0 0 0", "a truck that is not on the road")
}

Method TestSort()
{
    set todos = [
        {"title": "pack", "status": "watching", "impact": {"kind": "revenue", "baskets": 0, "revenue": 0}},
        {"title": "order", "status": "warning", "impact": {"kind": "revenue", "baskets": 3, "revenue": 50}},
        {"title": "unknown", "status": "warning", "impact": {"kind": "none"}},
        {"title": "dock", "status": "watching", "impact": {"kind": "safety"}},
        {"title": "call", "status": "watching", "impact": {"kind": "revenue", "baskets": 9, "revenue": 400.5}},
        {"title": "expired", "status": "warning", "impact": {"kind": "safety"}},
        {"title": "call again", "status": "warning", "impact": {"kind": "revenue", "baskets": 12, "revenue": 400.5}},
        {"title": "unpriced", "status": "warning", "impact": {"kind": "revenue", "baskets": 2, "revenue": 0}},
        {"title": "old", "status": "warning"}
    ]
    set sorted = ##class(AdventDesk.API.Impact).Sort(todos)
    set titles = "", ranks = ""
    set iterator = sorted.%GetIterator()
    while iterator.%GetNext(.index, .todo) {
        set titles = titles_$listbuild(todo.title), ranks = ranks_todo.rank
    }
    do $$$AssertEquals($listtostring(titles), "expired,dock,call again,call,order,unpriced,pack,unknown,old", "safety first, the warning before the one to watch; then the most revenue, then the most baskets; no figure last")
    do $$$AssertEquals(ranks, "123456789", "numbered in that order")
    do $$$AssertEquals(##class(AdventDesk.API.Impact).Sort([]).%Size(), 0, "an empty list stays empty")
}

/// The words and the shapes of the contract, on the small board
Method TestWords()
{
    do ..Small(.board, .lines, .price)
    merge ctx("price") = price, ctx("line") = lines
    set ctx("by") = "Dec 24", ctx("supplier", "S1") = "First Supplier"
    set ctx("truck", "T1") = $listbuild(1, ""), ctx("truck", "T2") = $listbuild(0, 20), ctx("late", "T1") = ""

    set impact = ##class(AdventDesk.API.Impact).Supplier(.board, .ctx, "S1", "First Supplier")
    do $$$AssertEquals(impact.kind_" "_impact.baskets_" "_impact.revenue_" "_impact.currency, "revenue 3 50 USD", "the figure of a call")
    do $$$AssertEquals(impact.display, "3 baskets, $50", "its short form")
    do $$$AssertEquals(impact.summary, "3 baskets of the plan to Dec 24 can be built only if the trucks of First Supplier that are on the road arrive.", "and in a sentence")
    do $$$AssertEquals(impact.explain.steps.%Get(0), "Part P: the plan needs 40, the shelf holds 20 and the trucks on the road bring 12, of which 8 are on 1 truck of First Supplier.", "the part behind it")
    do $$$AssertEquals(impact.explain.steps.%Get(1), "3 of the 3 wait for the truck that is past the committed date or likely late by the model.", "and the late truck")
    do $$$AssertEquals(impact.late.baskets_" "_impact.late.revenue, "3 50", "also as numbers")
    set row = impact.explain.baskets.%Get(0)
    do $$$AssertEquals(row.id_" "_row.name_" "_row.with_" "_row.without_" "_row.baskets_" "_row.price_" "_row.revenue, "B Basket B 4 3 1 30 30", "a basket: built with, without, the difference, the price, the revenue")
    do $$$AssertEquals(impact.explain.baskets.%Size()_" "_impact.explain.parts.%Size()_" "_impact.explain.trucks.%Size(), "2 1 1", "two baskets, one part, one truck")
    set row = impact.explain.trucks.%Get(0)
    do $$$AssertEquals(row.shipmentId_" "_row.supplierId_" "_row.supplierName_" "_row.item_" "_row.quantity_" "_row.pastDue_" "_row.%GetTypeOf("lateChancePct"), "T1 S1 First Supplier P 8 1 null", "the truck with what it brings; past due, so no chance")
    set row = impact.explain.parts.%Get(0)
    do $$$AssertEquals(row.item_" "_row.needed_" "_row.onShelf_" "_row.onRoad_" "_row.units_" "_row.baskets, "P 40 20 12 8 3", "the part with its numbers of the board")
    do $$$AssertTrue(impact.how [ "less the baskets they build without the trucks of First Supplier", "how it was counted: "_impact.how)

    // The rows add up to the figure
    set (baskets, revenue) = 0
    set iterator = impact.explain.baskets.%GetIterator()
    while iterator.%GetNext(.index, .row) {
        set baskets = baskets + row.baskets, revenue = revenue + row.revenue
    }
    do $$$AssertEquals(baskets_" "_revenue, impact.baskets_" "_impact.revenue, "the baskets of the explanation add up to the figure")

    set impact = ##class(AdventDesk.API.Impact).Order(.board, .ctx, "P", 8)
    do $$$AssertEquals(impact.display_": "_impact.summary, "3 baskets, $50: Ordering 8 more Part P lets the warehouse build 3 more baskets of the plan to Dec 24, if they arrive by then.", "an order")
    do $$$AssertEquals(impact.explain.steps.%Get(0), "Part P: the plan needs 40, the shelf holds 20 and the trucks on the road bring 12, so 8 are missing even if every truck arrives.", "and why")

    set lot = {"lotCode": "LOT-P-001", "quantity": 6, "expirationDate": ($zdate(..T() + 2 + ##class(AdventDesk.Config).ShipWindowDays(), 3))}
    set impact = ##class(AdventDesk.API.Impact).Lot(.board, .ctx, "P", "Part P (12 ct)", lot)
    do $$$AssertEquals(impact.display_": "_impact.summary, "3 baskets, $50: 3 baskets of the plan to Dec 24 can be built only if LOT-P-001 is packed by Dec 22, the last day it can still ship.", "a lot the plan needs")
    do $$$AssertEquals(impact.%GetTypeOf("protects"), "unassigned", "has a figure, and needs no other reason")
    set board("part", "P", "onShelf") = 200
    set impact = ##class(AdventDesk.API.Impact).Lot(.board, .ctx, "P", "Part P (12 ct)", lot)
    do $$$AssertEquals(impact.kind_" "_impact.baskets_" "_impact.revenue_" "_impact.display, "revenue 0 0 No baskets at stake", "a lot the plan does not need: an honest zero")
    do $$$AssertEquals(impact.summary, "No basket depends on this lot: without it the shelf and the trucks on the road still give 206 Part P, and the plan to Dec 24 needs 40.", "said plainly")
    do $$$AssertTrue(impact.protects [ "keeps its 6 units from being lost", "with what packing it does protect: "_impact.protects)
    set board("part", "P", "onShelf") = 20

    set impact = ##class(AdventDesk.API.Impact).Expired({"lotCount": 2, "totalQuantity": 1500})
    do $$$AssertEquals(impact.kind_" "_impact.%GetTypeOf("baskets")_" "_impact.%GetTypeOf("revenue")_" "_impact.display, "safety null null Safety first", "expired stock: no figure, a safety line")
    do $$$AssertEquals(impact.protects, "It keeps 1,500 expired units in 2 lots out of the boxes that go to the stores.", "and what it protects")
    set impact = ##class(AdventDesk.API.Impact).Dock({"daysAbove": 1, "softGoods": [{"quantity": 700}, {"quantity": 300}]})
    do $$$AssertEquals(impact.kind_" "_impact.%GetTypeOf("baskets"), "safety null", "the dock: no figure either")
    do $$$AssertEquals(impact.summary, "No honest basket figure: the desk knows the 1,000 units of soft goods in the warehouse, not which of them stand on the dock.", "and the reason")

    set option = ##class(AdventDesk.API.Impact).Delay(.board, .ctx, "T2", 1)
    do $$$AssertEquals(option.days_" "_option.arrival_" "_option.arrivesInTime_" "_option.label, "1 2026-12-23 1 1 day late", "a truck a day late")
    do $$$AssertEquals(option.impact.baskets_" "_option.impact.display, "0 No baskets lost", "costs nothing while it is in time")
    set option = ##class(AdventDesk.API.Impact).Delay(.board, .ctx, "T2", "")
    do $$$AssertEquals(option.%GetTypeOf("days")_" "_option.%GetTypeOf("arrival")_" "_option.arrivesInTime_" "_option.label, "null null 0 Not here by Dec 24", "a truck that does not arrive")
    do $$$AssertEquals(option.impact.display_": "_option.impact.summary, "2 baskets, $40: 2 baskets of the plan to Dec 24 cannot be built if this truck does not arrive by then.", "costs what waits for it")
    set option = ##class(AdventDesk.API.Impact).Delay(.board, .ctx, "T1", 2)
    do $$$AssertEquals(option.label_": "_option.impact.summary, "2 more days: After 2 more days it arrives on Dec 22, still by Dec 24: no basket of the plan changes.", "a truck past its date is asked about from today")
    do $$$AssertEquals(##class(AdventDesk.API.Impact).Delay(.board, .ctx, "T9", 1), "", "no answer about a truck that is not on the road")

    // One truck, for a task to call about it
    set impact = ##class(AdventDesk.API.Impact).Truck(.board, .ctx, "T2", "Second Supplier")
    do $$$AssertEquals(impact.display_": "_impact.summary, "2 baskets, $40: 2 baskets of the plan to Dec 24 can be built only if this truck of Second Supplier arrives by then.", "a call about one truck is worth what waits for that truck")
    do $$$AssertEquals(impact.explain.steps.%Get(0), "Part P: the plan needs 40, the shelf holds 20 and the trucks on the road bring 12, of which 4 are on this truck.", "with the part behind it")
    set board("part", "P", "onShelf") = 200
    set impact = ##class(AdventDesk.API.Impact).Truck(.board, .ctx, "T2", "Second Supplier")
    do $$$AssertEquals(impact.display_": "_impact.summary, "No baskets at stake: No basket waits for this truck of Second Supplier: the shelf and the other trucks cover every part it brings.", "a truck nothing waits for: an honest zero")
    set board("part", "P", "onShelf") = 20
    set impact = ##class(AdventDesk.API.Impact).Truck(.board, .ctx, "T9", "Second Supplier")
    do $$$AssertEquals(impact.baskets_" "_impact.summary, "0 No basket waits for shipment T9 of Second Supplier: it is no longer on the road.", "and a truck that has arrived")

    kill empty
    set empty("today") = ..T(), empty("horizon") = ..T() + 4
    set impact = ##class(AdventDesk.API.Impact).Supplier(.empty, .ctx, "S1", "First Supplier")
    do $$$AssertEquals(impact.kind_" "_impact.%GetTypeOf("baskets")_" "_impact.display, "none null No basket figure", "without baskets in the data there is no figure to give")

    do $$$AssertEquals(##class(AdventDesk.API.Impact).Money(8368.53), "$8,369", "money without cents")
    do $$$AssertEquals(##class(AdventDesk.API.Impact).Money(8368.53, "EUR", 2), "8,368.53 EUR", "and in another currency")
}

/// What must hold for the to-do list of GET /today on any day
Method TestToday()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    set today = ##class(AdventDesk.API.Today).Body()
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do $$$AssertEquals(today.todoOrder, ##class(AdventDesk.API.Impact).#ORDER, "the answer says how the list is ordered")

    set (wrong, previousGroup, previousRevenue) = "", wrong = 0, n = 0
    set iterator = today.todos.%GetIterator()
    while iterator.%GetNext(.index, .todo) {
        set n = n + 1, impact = todo.impact
        if '$isobject(impact) set wrong = wrong + 1, why(todo.title) = "no impact" continue
        if todo.rank '= n set wrong = wrong + 1, why(todo.title) = "rank "_todo.rank_" at place "_n
        if (impact.summary = "") || (impact.how = "") || (impact.display = "") set wrong = wrong + 1, why(todo.title) = "a figure without its words"
        set group = $case(impact.kind, "safety": 1, "revenue": 2, : 3)
        if (previousGroup '= "") && (group < previousGroup) set wrong = wrong + 1, why(todo.title) = "out of order: "_impact.kind
        if (group = 2) && (previousGroup = 2) && (impact.revenue > previousRevenue) set wrong = wrong + 1, why(todo.title) = "more revenue than the line above"
        set previousGroup = group, previousRevenue = $select(group = 2: impact.revenue, 1: "")
        if impact.kind = "revenue" {
            // The rows of the explanation add up to the figure, and every basket is one of the board
            set (baskets, revenue) = 0
            set rows = impact.explain.baskets.%GetIterator()
            while rows.%GetNext(.i, .row) {
                set baskets = baskets + row.baskets, revenue = revenue + row.revenue
                if '$data(board("basket", row.id)) || (row.baskets '= (row.with - row.without)) || (row.with > board("basket", row.id, "demand")) set wrong = wrong + 1, why(todo.title) = "basket "_row.id
            }
            if (baskets '= impact.baskets) || (+$fnumber(revenue, "", 2) '= impact.revenue) set wrong = wrong + 1, why(todo.title) = "the baskets of the explanation give "_baskets_" and "_revenue_", the figure says "_impact.baskets_" and "_impact.revenue
            if (impact.baskets > 0) && (impact.explain.parts.%Size() = 0) set wrong = wrong + 1, why(todo.title) = "a figure without the part behind it"
            if (impact.baskets = 0) && (todo.target = "lots") && (impact.protects = "") set wrong = wrong + 1, why(todo.title) = "no basket, and no word on what it protects"
        } else {
            if (impact.%GetTypeOf("baskets") '= "null") || (impact.%GetTypeOf("revenue") '= "null") set wrong = wrong + 1, why(todo.title) = "a number where there is none to give"
            if (impact.kind = "safety") && (impact.protects = "") set wrong = wrong + 1, why(todo.title) = "a safety line that does not say what it protects"
        }
        if (todo.target = "writeoff") || (todo.target = "humidity") {
            if impact.kind '= "safety" set wrong = wrong + 1, why(todo.title) = "not a safety line"
        }
    }
    set title = ""
    for {
        set title = $order(why(title), 1, text)
        quit:title=""
        do $$$LogMessage(title_": "_text)
    }
    do $$$AssertEquals(wrong, 0, "every line of the to-do list has its value, its words and its place")

    // The call: counted here again from the board, without the trucks of that supplier
    set call = "", order = ""
    set iterator = today.todos.%GetIterator()
    while iterator.%GetNext(.index, .todo) {
        if todo.target = "suppliers" set call = todo
        if todo.target = "baskets" set order = todo
    }
    do $$$AssertEquals(today.calls.open, ##class(AdventDesk.API.Scenario).TasksBody("open").tasks.%Size(), "the answer says how many calls are open: the open tasks of GET /tasks")
    if $isobject(call) && (call.params.task '= "") {
        // The line of an open task to call: counted for its truck, see TestCalls
        do $$$AssertTrue(today.calls.open > 0, "the call is an open task: "_call.why)
        set call = ""
    }
    if $isobject(call) {
        do ##class(AdventDesk.Core.Baskets).RoadLines(.lines)
        set item = ""
        for {
            set item = $order(board("part", item))
            quit:item=""
            set without(item) = board("part", item, "onShelf") + board("part", item, "onRoad")
        }
        set n = ""
        for {
            set n = $order(lines(n), 1, line)
            quit:n=""
            if ($list(line, 2) = call.params.supplier) && $data(without($list(line, 4))) set without($list(line, 4)) = without($list(line, 4)) - $list(line, 5)
        }
        do ##class(AdventDesk.Core.Baskets).Buildable(.board, .without, .built)
        set (expected, id) = ""
        for {
            set id = $order(board("basket", id))
            quit:id=""
            set expected = expected + board("basket", id, "withTrucks") - built(id)
        }
        do $$$AssertEquals(call.impact.baskets, +expected, "the call is worth the baskets of the board that its trucks build: "_call.impact.display)
    }
    if $isobject(order) {
        // Ordering what is missing of the worst part builds no more than the baskets that are short
        set short = 0, id = ""
        for {
            set id = $order(board("basket", id))
            quit:id=""
            set short = short + board("basket", id, "short")
        }
        do $$$AssertTrue((order.impact.baskets >= 0) && (order.impact.baskets <= short), "the order is worth no more than the baskets that are short: "_order.impact.display_" of "_short)
    }

    // The board itself is counted by the same Buildable
    set item = ""
    for {
        set item = $order(board("part", item))
        quit:item=""
        set shelf(item) = board("part", item, "onShelf")
    }
    do ##class(AdventDesk.Core.Baskets).Buildable(.board, .shelf, .built)
    set same = 1, id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        if built(id) '= board("basket", id, "canBuild") set same = 0
    }
    do $$$AssertTrue(same, "what the shelf builds on the board is what Buildable says")

    if (##class(AdventDesk.Config).Today() '= ##class(AdventDesk.Config).#SNAPSHOTDATE) quit
    // With a task to call open the list is another: TestCalls
    if today.calls.open > 0 quit
    // The contest dataset as it came. Two lines are left out: the dock follows the
    // weather forecast of the day, and the expired lots are fewer once Sam has
    // written some off. Both are safety lines and stand first when they are there.
    set titles = "", figures = "", safetyFirst = 1
    set iterator = today.todos.%GetIterator()
    while iterator.%GetNext(.index, .todo) {
        if (todo.target = "humidity") || (todo.target = "writeoff") {
            if (todo.impact.kind '= "safety") || (titles '= "") set safetyFirst = 0
            continue
        }
        set titles = titles_$listbuild(todo.title), figures = figures_$listbuild(todo.impact.display)
    }
    do $$$AssertTrue(safetyFirst, "December 11: the expired lots and the dock stand first, as safety lines")
    do $$$AssertEquals($listtostring(titles, "; "), ..#SNAPSHOTTITLES, "then the order of the list")
    do $$$AssertEquals($listtostring(figures, "; "), ..#SNAPSHOTFIGURES, "and what every line is worth")
    // 313 trays at 54.99 and 240 baskets at 59.99; 54 and 42 of them wait for North Pole Confections
    do $$$AssertEquals(order.impact.baskets_" "_order.impact.revenue, "553 31609.47", "ordering the Santas: 313 x 54.99 + 240 x 59.99")
    do $$$AssertEquals(call.impact.baskets_" "_call.impact.revenue, "96 5489.04", "the call: 54 x 54.99 + 42 x 59.99")
    set row = call.impact.explain.parts.%Get(0)
    do $$$AssertEquals(row.item_" "_row.needed_" "_row.onShelf_" "_row.onRoad_" "_row.units, "PART008 4247 380 1898 340", "340 of the 1,898 Santas on the road are on its trucks")
}

/// A task to call about a truck, as the scenario analysis of SCO or a question of
/// the desk leaves it; not saved by a look of the production: the test makes it
/// in a transaction it rolls back. requestReason makes it the task of a question
/// that settled nothing.
ClassMethod Task(shipment As %String, supplier As %String, taskId As %Integer, requestReason As %String = "") As AdventDesk.Data.Scenario
{
    set run = ##class(AdventDesk.Data.Scenario).%New()
    set run.shipmentId = shipment, run.supplierId = supplier, run.status = "complete"
    set run.askedOn = ##class(AdventDesk.Config).Today(), run.horizon = ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Core.Baskets).Horizon(##class(AdventDesk.Config).TodayH()))
    set run.followUp = "task", run.taskStatus = "open", run.taskId = taskId, run.taskSubject = "Call about "_shipment
    set run.analysisId = "test-"_taskId
    if requestReason '= "" {
        set request = ##class(AdventDesk.Data.Request).%New()
        set request.shipmentId = shipment, request.supplierId = supplier, request.token = ##class(AdventDesk.Supplier.Desk).NewToken()
        set request.status = "escalated", request.reason = requestReason, request.note = $select(requestReason = "dont-know": "The driver does not pick up.", 1: "")
        do request.%Save()
        set run.kind = "supplier-request", run.analysisId = ##class(AdventDesk.Supplier.Desk).#COMMAND_request.%Id()
    }
    do run.%Save()
    quit run
}

/// The "Call" line of GET /today comes from the open tasks to call, and the
/// answer says how many there are
Method TestCalls()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.API.Impact).Context(.board, .ctx)
    merge lines = ctx("line"), price = ctx("price")
    // The trucks on the road by what waits for them: one with baskets at stake, and
    // of those nothing waits for, one past its date and two that are not
    set (costly, pastDue, early, other) = "", n = ""
    for {
        set n = $order(lines(n), 1, line)
        quit:n=""
        set shipment = $list(line, 1)
        continue:$data(seen(shipment))
        set seen(shipment) = $list(line, 2)
        do ##class(AdventDesk.Core.Impact).Delay(.board, .lines, shipment, "", .price, .worth)
        set late = ($list(line, 3) '= "") && ($list(line, 3) < board("today"))
        if worth("baskets") > 0 {
            if (costly = "") || (worth("revenue") > most) set costly = shipment, most = worth("revenue"), mostBaskets = worth("baskets")
        } elseif late {
            if pastDue = "" set pastDue = shipment
        } elseif $list(line, 3) '= "" {
            if early = "" { set early = shipment } elseif other = "" { set other = shipment }
        }
    }
    if (early = "") || (other = "") {
        do $$$AssertSkipped("fewer than two trucks on the road that nothing waits for")
        quit
    }

    tstart
    try {
        // Whatever is open on this server is answered for the length of the test
        do ##class(AdventDesk.Data.Scenario).WithTask(.ids)
        for n = 1:1:+$get(ids) {
            set run = ##class(AdventDesk.Data.Scenario).%OpenId(ids(n))
            if $isobject(run) && (run.taskStatus = "open") set run.taskStatus = "done" do run.%Save()
        }
        set today = ##class(AdventDesk.API.Today).Body()
        set call = ..Line(today, "suppliers")
        do $$$AssertEquals(today.calls.open, 0, "no task to call is open")
        do $$$AssertTrue('$isobject(call) || (call.params.task = ""), "and the call of the list, when it has one, is the supplier with the worst week")

        // Two trucks nothing waits for: the older task first
        set first = ..Task(early, seen(early), 990001)
        set second = ..Task(other, seen(other), 990002, "silent")
        set today = ##class(AdventDesk.API.Today).Body(), call = ..Line(today, "suppliers")
        do $$$AssertEquals(today.calls.open, 2, "two tasks to call are open")
        do $$$AssertEquals(call.title_"|"_call.params.supplier_"|"_call.params.shipment_"|"_call.params.task_"|"_call.params.%GetTypeOf("task"), "Call "_##class(AdventDesk.Core.Promises).SupplierName(seen(early))_"|"_seen(early)_"|"_early_"|990001|number", "the line is the call of the task: the supplier, the truck and the task")
        do $$$AssertEquals(call.impact.kind_" "_call.impact.baskets_" "_call.impact.display_" "_call.status, "revenue 0 No baskets at stake watching", "worth what waits for that truck: nothing, said plainly")
        do $$$AssertTrue((call.why [ "The truck is due ") && (call.why [ "The scenario analysis of SCO found baskets at stake if it is late and asked for the call.") && ($piece(call.why, ". ", *) = "1 more call is open."), "the why names the truck, when it is due, why the call is asked for and that another one waits: "_call.why)
        set n = 0, iterator = today.todos.%GetIterator()
        while iterator.%GetNext(.index, .todo) {
            if todo.target = "suppliers" set n = n + 1
        }
        do $$$AssertEquals(n, 1, "the list has one call, not one more for the worst week")

        // A truck past its date goes before one that is not
        if pastDue '= "" {
            set third = ..Task(pastDue, seen(pastDue), 990003, "dont-know")
            set today = ##class(AdventDesk.API.Today).Body(), call = ..Line(today, "suppliers")
            do $$$AssertEquals(today.calls.open_" "_call.params.task, "3 990003", "of calls nothing waits for, the truck past its committed date is first")
            do $$$AssertTrue((call.why ? 1"The truck due "1.e1" is "1.n1" day".e) && (call.why [ " past its committed date. ") && (call.why [ (##class(AdventDesk.Core.Promises).SupplierName(seen(pastDue))_" told the desk it does not know when the truck arrives. The supplier added: The driver does not pick up.")) && ($piece(call.why, ". ", *) = "2 more calls are open."), "with what the supplier said: "_call.why)
        }
        // And the truck with the most revenue waiting for it before them all
        if costly '= "" {
            set fourth = ..Task(costly, seen(costly), 990004, "silent")
            set today = ##class(AdventDesk.API.Today).Body(), call = ..Line(today, "suppliers")
            do $$$AssertEquals(call.params.task_" "_call.impact.baskets_" "_call.impact.revenue_" "_call.status, "990004 "_mostBaskets_" "_most_" warning", "the call with the most revenue at stake is the line: "_call.impact.display)
            do $$$AssertTrue(call.why [ (##class(AdventDesk.Core.Promises).SupplierName(seen(costly))_" did not answer the question of the desk."), "a silent supplier: "_call.why)
            do $$$AssertTrue(call.impact.explain.trucks.%Size() > 0, "with the lines of the truck behind the figure")
            set fourth.taskStatus = "done"
            do fourth.%Save()
        }
        // An answered task is no call to make
        set first.taskStatus = "done"
        do first.%Save()
        if pastDue '= "" set third.taskStatus = "done" do third.%Save()
        set today = ##class(AdventDesk.API.Today).Body(), call = ..Line(today, "suppliers")
        do $$$AssertEquals(today.calls.open_" "_call.params.task, "1 990002", "an answered task leaves the list to the next one")
        do $$$AssertTrue(call.why '[ "more call", "the last one says nothing of others: "_call.why)
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "the calls of the to-do list")
    }
    trollback
}

/// The line of a to-do list that leads to a screen, "" when there is none
ClassMethod Line(today As %DynamicObject, target As %String) As %DynamicObject
{
    set found = "", iterator = today.todos.%GetIterator()
    while iterator.%GetNext(.index, .todo) {
        if todo.target = target set found = todo
    }
    quit found
}

/// The to-do list of the contest dataset on its own day, in order, after its safety lines
Parameter SNAPSHOTTITLES = "Order 1,969 more Dark Chocolate Santas today; Call North Pole Confections; Pack Butter Sugar Cookies from LOT-003-006";

Parameter SNAPSHOTFIGURES = "553 baskets, $31,609; 96 baskets, $5,489; No baskets at stake";

/// GET /shipments/{id}/delay on the data: every truck on the road gets its four
/// answers, and they agree with the count for its supplier
Method TestDelayOnTheRoad()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    do $$$AssertEquals(##class(AdventDesk.API.Shipments).DelayBody("no-such-shipment"), "", "no answer about a shipment that does not exist")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 uid FROM SC_Data.SupplyShipment WHERE status = 'Delivered'")
    if rs.%Next() do $$$AssertEquals(##class(AdventDesk.API.Shipments).DelayBody(rs.%Get("uid")), "", "nor about one that has arrived")

    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.Core.Baskets).RoadLines(.lines)
    do ##class(AdventDesk.Core.Impact).Prices(.price)
    set n = ""
    for {
        set n = $order(lines(n), 1, line)
        quit:n=""
        set trucks($list(line, 1)) = $list(line, 2)
    }
    set (count, wrong, costly, asked) = 0, shipment = ""
    for {
        set shipment = $order(trucks(shipment), 1, supplier)
        quit:shipment=""
        set count = count + 1
        set body = ##class(AdventDesk.API.Shipments).DelayBody(shipment)
        if '$isobject(body) set wrong = wrong + 1, why(shipment) = "no answer" continue
        if body.options.%Size() '= $select(body.shipment.%GetTypeOf("committedDeliveryDate") = "null": 1, 1: 4) set wrong = wrong + 1, why(shipment) = body.options.%Size()_" answers"
        set last = body.options.%Get(body.options.%Size() - 1)
        if (last.%GetTypeOf("days") '= "null") || last.arrivesInTime set wrong = wrong + 1, why(shipment) = "the last answer is not 'not here by the horizon'"
        set previous = 0
        set iterator = body.options.%GetIterator()
        while iterator.%GetNext(.index, .option) {
            // In time costs nothing, and a longer delay never costs less
            if option.arrivesInTime && (option.impact.baskets '= 0) set wrong = wrong + 1, why(shipment) = "in time and still "_option.impact.display
            if option.impact.baskets < previous set wrong = wrong + 1, why(shipment) = "a longer delay costs less"
            set previous = option.impact.baskets
            if (option.impact.summary = "") || (option.impact.how = "") set wrong = wrong + 1, why(shipment) = "a figure without its words"
        }
        // Never more than all the trucks of its supplier together
        do ##class(AdventDesk.Core.Impact).Supplier(.board, .lines, supplier, .price, .worth)
        if last.impact.baskets > worth("baskets") set wrong = wrong + 1, why(shipment) = "worth more than every truck of its supplier"
        if last.impact.baskets > 0 {
            set costly = costly + 1
            // Any number of days can be asked for: up to the days in hand nothing is
            // lost, one day more costs what "not here by the horizon" costs
            set slack = body.slackDays
            if (body.%GetTypeOf("slackDays") = "number") && (slack + 1 <= ##class(AdventDesk.API.Shipments).#MAXDELAYDAYS) {
                set past = ##class(AdventDesk.API.Shipments).DelayBody(shipment, slack + 1)
                set first = past.options.%Get(0)
                if (past.options.%Size() '= 2) || (first.days '= (slack + 1)) || first.arrivesInTime set wrong = wrong + 1, why(shipment) = "a day past its slack is not answered as asked"
                if (first.impact.baskets '= last.impact.baskets) || (first.impact.revenue '= last.impact.revenue) set wrong = wrong + 1, why(shipment) = "a day past its slack costs "_first.impact.display_", not here at all "_last.impact.display
                if slack > 0 {
                    set within = ##class(AdventDesk.API.Shipments).DelayBody(shipment, slack).options.%Get(0)
                    if 'within.arrivesInTime || (within.impact.baskets '= 0) set wrong = wrong + 1, why(shipment) = "the last day in hand already costs "_within.impact.display
                }
                set asked = asked + 1
            }
        }
    }
    set shipment = ""
    for {
        set shipment = $order(why(shipment), 1, text)
        quit:shipment=""
        do $$$LogMessage(shipment_": "_text)
    }
    do $$$AssertTrue(count > 0, count_" trucks on the road, "_costly_" of them cost baskets when they do not arrive")
    do $$$AssertEquals(wrong, 0, "every truck has its answers, and they hold together")
    do $$$AssertTrue((costly = 0) || (asked > 0), asked_" of them asked for a day past their slack: it costs what not arriving costs")
}

}
