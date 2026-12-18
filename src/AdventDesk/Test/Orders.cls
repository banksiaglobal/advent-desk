/// Tests of "order now": what the desk proposes to order for a basket at risk,
/// the purchase order it writes into SCO with the SCO Data API, the journal, the
/// baskets afterwards, taking an order back, and the feed shipping it.
///
/// The counting is tested on boards made by hand. The SCO calls and the feed
/// work on this instance inside a transaction that is rolled back. The press of
/// the button goes through the production, another process, so that test writes
/// for real and takes away what it wrote: the purchase order, the row of the
/// journal and the events, and the issue of the basket is open again as it was.
Class AdventDesk.Test.Orders Extends %UnitTest.TestCase
{

/// A board of two baskets that share a part: B1 takes 2 of P1 and 1 of P2, B2
/// takes 1 of P1, 10 of each are asked for. P1: 30 needed, 10 on the shelf and 5
/// on the road, so 15 are missing even if every truck arrives.
Method Board(Output board, horizonDays As %Integer = 10, needed As %Numeric = 30)
{
    kill board
    set board("today") = 67900, board("horizon") = 67900 + horizonDays
    set board("basket", "B1", "name") = "Basket One", board("basket", "B1", "demand") = 10
    set board("basket", "B1", "part", "P1") = 2, board("basket", "B1", "part", "P2") = 1
    set board("basket", "B2", "name") = "Basket Two", board("basket", "B2", "demand") = 10
    set board("basket", "B2", "part", "P1") = 1
    set board("part", "P1", "name") = "Chocolate Stars (6 ct)", board("part", "P1", "needed") = needed
    set board("part", "P1", "onShelf") = 10, board("part", "P1", "onRoad") = 5, board("part", "P1", "status") = "short"
    set board("part", "P1", "basket", "B1") = 20, board("part", "P1", "basket", "B2") = 10
    set board("part", "P2", "name") = "Ribbon", board("part", "P2", "needed") = 10
    set board("part", "P2", "onShelf") = 50, board("part", "P2", "onRoad") = 0, board("part", "P2", "status") = "covered"
    set board("part", "P2", "basket", "B1") = 10
    for id = "B1", "B2" {
        set board("basket", id, "status") = "short", board("basket", id, "limiting") = "P1", board("basket", id, "shared") = 1
    }
}

/// Three suppliers of P1: S1 with five of five trucks on time in the reported
/// days and 3 days on the road, S2 with too few deliveries to be judged by those
/// days and 2 days on the road, S3 with four of five and no truck to time it by
Method Facts(Output facts)
{
    kill facts
    set facts("cost", "P1") = 2.5, facts("currency") = "USD"
    set facts("price", "B1") = 20, facts("price", "B2") = 30
    set facts("stats", "weekName") = "in the last 7 days"
    set facts("stats", "S1", "deliveries") = 100, facts("stats", "S1", "onTime") = 90, facts("stats", "S1", "weekDeliveries") = 5, facts("stats", "S1", "weekOnTime") = 5
    set facts("stats", "S2", "deliveries") = 50, facts("stats", "S2", "onTime") = 49, facts("stats", "S2", "weekDeliveries") = 1, facts("stats", "S2", "weekOnTime") = 1
    set facts("stats", "S3", "deliveries") = 40, facts("stats", "S3", "onTime") = 20, facts("stats", "S3", "weekDeliveries") = 5, facts("stats", "S3", "weekOnTime") = 4
    set facts("transit", "S1") = $listbuild(3, 100), facts("transit", "S2") = $listbuild(2, 50)
    for supplier = "S1", "S2", "S3" {
        set facts("delivers", "P1", supplier) = "", facts("name", supplier) = "Supplier "_$extract(supplier, 2)
    }
    set facts("assume", "orderHandlingDays") = 1, facts("assume", "orderTransitDays") = 3
    set facts("limit") = 10, facts("placedToday") = 0
}

Method TestPlan()
{
    do ..Board(.board), ..Facts(.facts)
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("orderable"), 1, "a basket that is short can be ordered for")
    do $$$AssertEquals(plan("orders")_" order, "_plan("units")_" units, "_plan("value"), "1 order, 15 units, 37.5", "what the plan needs less the shelf and the trucks, at the price of the part")
    do $$$AssertEquals(plan("units"), ##class(AdventDesk.Orders.Desk).Gap(.board, "P1"), "the units are the gap of the board")
    do $$$AssertEquals(plan("order", 1, "supplier"), "S1", "from the supplier with the best record in the reported days")
    do $$$AssertEquals(plan("order", 1, "ship") - board("today"), 1, "it leaves the day after")
    do $$$AssertEquals(plan("order", 1, "delivery") - board("today"), 4, "and is on the road as long as the trucks of that supplier were")
    do $$$AssertEquals(plan("order", 1, "inTime")_plan("order", 1, "fromHistory"), "11", "in time, by the history of the supplier")
    do $$$AssertEquals(plan("order", 1, "line"), 1, "one line: the part that is covered is not ordered")
    do $$$AssertEquals($listtostring(plan("order", 1, "line", 1), "|"), "P1|Chocolate Stars (6 ct)|15|2.5|37.5", "the line")
    do $$$AssertEquals(plan("order", 1, "why"), "Supplier 1 has the best record of the 3 suppliers that deliver Chocolate Stars: 5 of 5 trucks on time in the last 7 days. Its trucks are 3 days on the road, the median of its 100 deliveries.", "the choice in words, with its figures")
    // With 15 units the shared part gives B1 5 of 10 and B2 5 of 10; with all 30, 10 and 10
    do $$$AssertEquals(plan("worth", "baskets")_" baskets, "_plan("worth", "revenue"), "10 baskets, 250", "what the units save, by the rule of the impact")
    do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Display(.plan), "10 baskets, $250", "shown that way")
    do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Goods(.plan, 1), "15 Chocolate Stars", "the goods of the order in words")

    // The other basket that needs the part gets the same order: the gap is over every basket
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B2", .open, .facts, .other)
    do $$$AssertEquals(other("units")_" from "_other("order", 1, "supplier"), "15 from S1", "the other basket of the part proposes the same order")

    // A gap is ordered in whole units
    do ..Board(.half, 10, 30.5)
    do ##class(AdventDesk.Orders.Desk).PlanOn(.half, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("units"), 16, "15.5 missing units are 16 to order")

    // The horizon is close: the best record cannot be here in time, another supplier can
    do ..Board(.close, 3)
    do ##class(AdventDesk.Orders.Desk).PlanOn(.close, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("order", 1, "supplier")_plan("order", 1, "inTime"), "S21", "a supplier that can be here by the horizon goes first")
    do $$$AssertTrue(plan("order", 1, "why") [ "has the best record of the suppliers that can have Chocolate Stars here by", plan("order", 1, "why"))
    do $$$AssertTrue(plan("order", 1, "why") [ "49 of 50 trucks on time over its whole history", "judged by its whole record when the reported days are too few")

    // Nobody can be here in time: the soonest, and the order saves nothing of this plan
    do ..Board(.late, 2)
    do ##class(AdventDesk.Orders.Desk).PlanOn(.late, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("order", 1, "supplier")_plan("order", 1, "inTime")_plan("inTime"), "S200", "the soonest when nobody is in time")
    do $$$AssertEquals(plan("worth", "baskets"), 0, "an order that comes after the horizon saves no basket of the plan")
    do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Display(.plan), "Arrives after the horizon", "and says so")
    do $$$AssertEquals(plan("orderable"), 1, "it can still be placed: the person decides")

    // A supplier without a truck of the past is timed by the assumption
    kill facts("delivers", "P1", "S1"), facts("delivers", "P1", "S2")
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("order", 1, "supplier")_"|"_plan("order", 1, "days")_"|"_plan("order", 1, "fromHistory"), "S3|3|0", "the assumed days on the road when the data holds no truck")
    do $$$AssertTrue(plan("order", 1, "why") [ "is the only supplier that has delivered", plan("order", 1, "why"))
    do $$$AssertTrue(plan("order", 1, "why") [ "is an assumption", "and the sentence says it is an assumption")
}

Method TestGuardrails()
{
    do ..Board(.board), ..Facts(.facts)

    // One open order for a part at a time
    set open("part", "P1") = "ADV-PO-TEST", open("part", "P1", "units") = 15, open("part", "P1", "order", "ADV-PO-TEST") = 15
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("orderable")_"|"_plan("code")_"|"_plan("orders"), "0|onOrder|0", "a part that is on order already is not ordered again")
    do $$$AssertTrue(plan("reason") [ "purchase order ADV-PO-TEST", "and the reason names the order: "_plan("reason"))
    do $$$AssertEquals(plan("onOrder", "P1"), "ADV-PO-TEST", "the plan knows which order has the part")
    kill open

    // The limit of the day
    set facts("placedToday") = 10
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("orderable")_"|"_plan("code"), "0|limit", "no order past the limit of the day")
    do $$$AssertEquals(plan("orders")_"|"_plan("units"), "1|15", "the proposal is still there to read")
    do $$$AssertTrue(plan("reason") [ "at most 10 purchase orders a day", plan("reason"))
    set facts("placedToday") = 9
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("orderable"), 1, "the last order of the day is still placed")
    set facts("limit") = 0, facts("placedToday") = 0
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("orderable")_"|"_plan("code"), "0|off", "a limit of 0 switches ordering off")
    set facts("limit") = 10

    // Nothing to order for a basket that is not short
    set board("basket", "B1", "status") = "trucks", board("part", "P1", "status") = "trucks"
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("orderable")_"|"_plan("code")_"|"_plan("orders"), "0|nothing|0", "a basket that waits for trucks has nothing to order")
    do $$$AssertTrue(plan("reason") [ "The trucks are what to watch", plan("reason"))
    do ..Board(.board)

    // Without a price or a supplier the desk proposes nothing
    kill facts("cost", "P1")
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("orderable")_"|"_plan("code")_"|"_plan("orders"), "0|noPrice|0", "a part no purchase order prices")
    set facts("cost", "P1") = 2.5
    kill facts("delivers")
    do ##class(AdventDesk.Orders.Desk).PlanOn(.board, "B1", .open, .facts, .plan)
    do $$$AssertEquals(plan("orderable")_"|"_plan("code")_"|"_plan("orders"), "0|noSupplier|0", "a part nobody has delivered")

    // The setting of the limit
    set %AdventDeskAlertSetting("ordersDailyLimit") = 3
    do $$$AssertEquals(##class(AdventDesk.Orders.Desk).DailyLimit(), 3, "the limit of the day is a setting")
    set %AdventDeskAlertSetting("ordersDailyLimit") = "many"
    do $$$AssertEquals(##class(AdventDesk.Orders.Desk).DailyLimit(), ##class(AdventDesk.Orders.Desk).#DAILYLIMIT, "and the usual one when the setting is no number")
    kill %AdventDeskAlertSetting("ordersDailyLimit")

    // Why an order can no longer be taken back
    set about("shipment") = "feed-20261215-ss-adv-po-1001", about("committed") = $zdateh("2026-12-18", 3)
    do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Refusal("ADV-PO-1001", "open", .about), "", "an open order can be taken back")
    do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Refusal("ADV-PO-1001", "shipped", .about), "Purchase order ADV-PO-1001 has shipped: truck feed-20261215-ss-adv-po-1001 is on the road, due Dec 18. It can no longer be taken back.", "a shipped one cannot, and the answer names the truck")
    do $$$AssertTrue(##class(AdventDesk.Orders.Desk).Refusal("ADV-PO-1001", "missing", .about) [ "no longer has", "nor one that SCO no longer has")
}

/// The SCO Data API as the desk uses it: an order with its lines in one call,
/// all or none, cancelled by status, deleted with its lines
Method TestScoDataApi()
{
    set supplier = ..Text("SELECT TOP 1 uid FROM SC_Data.Supplier ORDER BY uid"), part = ..Text("SELECT TOP 1 itemId FROM SC_Data.BOM ORDER BY itemId")
    if (supplier = "") || (part = "") {
        do $$$AssertSkipped("no supplier or no part in SC_Data")
        quit
    }
    set orders = ..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder"), lines = ..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrderLine")
    set first = "ADV-PO-UNITTEST-1", second = "ADV-PO-UNITTEST-2"

    tstart
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Orders.Sco).Create([(..Body(first, supplier, part))], .created), "SCO creates a purchase order with its lines in one call")
        do $$$AssertEquals(created.%Size(), 1, "and gives it back")
        if created.%Size() = 1 {
            do $$$AssertEquals(created.%Get(0).uid_"|"_created.%Get(0).orderStatus_"|"_created.%Get(0).dataSource, first_"|Open|"_##class(AdventDesk.Orders.Desk).#SOURCE, "as an open order of the desk")
            do $$$AssertEquals(created.%Get(0).lineItems.%Size(), 2, "with its two lines")
        }
        do $$$AssertEquals(..Text("SELECT orderStatus || '|' || supplierId || '|' || orderValue FROM SC_Data.PurchaseOrder WHERE uid = ?", first), "Open|"_supplier_"|37.5", "SC_Data.PurchaseOrder has it")
        do $$$AssertEquals(..Text("SELECT requestedShipDate FROM SC_Data.PurchaseOrder WHERE uid = ?", first), "2026-12-15 00:00:00", "with the day it is to ship")
        do $$$AssertEquals(..Number("SELECT SUM(quantity) FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ?", first), 25, "and SC_Data.PurchaseOrderLine its lines")
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).State(first), "open", "the desk reads it as open")

        // What SCO does not check, the desk does
        do $$$AssertStatusNotOK(##class(AdventDesk.Orders.Sco).Create([(..Body(first, supplier, part))], .created), "the same id again is refused")
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder WHERE uid = ?", first), 1, "and the first order stays")
        do $$$AssertStatusNotOK(##class(AdventDesk.Orders.Sco).Create([(..Body(second, "NO-SUCH-SUPPLIER", part))], .created), "a supplier SCO does not have is refused")
        do $$$AssertStatusNotOK(##class(AdventDesk.Orders.Sco).Create([(..Body(second, supplier, "NO-SUCH-PART"))], .created), "and a product SCO does not have")
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder WHERE uid = ?", second), 0, "nothing is created")

        // All or none
        do $$$AssertStatusNotOK(##class(AdventDesk.Orders.Sco).Create([(..Body(second, supplier, part)), (..Body("ADV-PO-UNITTEST-3", supplier, "NO-SUCH-PART"))], .created), "two orders of which the second is wrong")
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder WHERE uid = ?", second)_"|"_..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ?", second), "0|0", "the first one is taken away again, with its lines")
        do $$$AssertEquals(created.%Size(), 0, "and nothing is given back")

        // Taking it back
        do $$$AssertStatusOK(##class(AdventDesk.Orders.Sco).Cancel(first, .order), "an open order is cancelled")
        do $$$AssertEquals(..Text("SELECT orderStatus FROM SC_Data.PurchaseOrder WHERE uid = ?", first), "Cancelled", "by its status in SCO")
        do $$$AssertEquals(..Text("SELECT supplierId || '|' || orderValue FROM SC_Data.PurchaseOrder WHERE uid = ?", first), supplier_"|37.5", "everything else is kept")
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ? AND status = 'Cancelled'", first), 2, "its lines are cancelled too")
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).State(first), "cancelled", "the desk reads it as cancelled")
        do $$$AssertStatusNotOK(##class(AdventDesk.Orders.Sco).Cancel(first, .order), "an order that is not open is not cancelled again")
        do $$$AssertStatusNotOK(##class(AdventDesk.Orders.Sco).Cancel(second, .order), "nor one SCO does not have")

        do $$$AssertStatusOK(##class(AdventDesk.Orders.Sco).Delete(first), "the order is deleted")
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).State(first), "missing", "the desk reads it as gone")
        do $$$AssertStatusOK(##class(AdventDesk.Orders.Sco).Delete(first), "deleting what is not there is no error")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    trollback

    do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder")_"|"_..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrderLine"), orders_"|"_lines, "the test left the purchase orders as they were")
}

/// The feed ships an order of the desk on its day, on a truck of its own, and
/// the trucks of the other orders are the same with it and without it. Once it
/// has shipped it can no longer be taken back, and when the truck arrives the
/// order is delivered.
Method TestFeedShipsTheOrder()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("the contest dataset is not loaded")
        quit
    }
    set supplier = ..Text("SELECT TOP 1 uid FROM SC_Data.Supplier ORDER BY uid"), part = ..Text("SELECT TOP 1 itemId FROM SC_Data.BOM ORDER BY itemId")
    set day = ##class(AdventDesk.Feed.Daily).LastDay() + 1, order = "ADV-PO-UNITTEST-9"
    set truck = "feed-"_$zdate(day, 8)_"-ss-adv-po-unittest-9"
    do ##class(AdventDesk.Feed.Daily).LoadHistory(.history)

    tstart
    try {
        // The day without the order
        tstart
        set without = {}
        do ##class(AdventDesk.Feed.Daily).ShipPurchaseOrders(day, .history, without)
        set trucksWithout = ..Trucks(day)
        trollback 1

        // An order of the desk due that day, and one due the day after
        set body = ..Body(order, supplier, part), body.requestedShipDate = $zdate(day, 3)_"T00:00:00Z", body.requestedDeliveryDate = $zdate(day + 3, 3)_"T00:00:00Z"
        set later = ..Body("ADV-PO-UNITTEST-8", supplier, part), later.requestedShipDate = $zdate(day + 1, 3)_"T00:00:00Z"
        do $$$AssertStatusOK(##class(AdventDesk.Orders.Sco).Create([(body), (later)], .created), "two orders of the desk in SCO")
        set row = ##class(AdventDesk.Data.Order).%New()
        set row.orderId = order, row.basketId = "TEST", row.basketName = "Test basket", row.supplierId = supplier, row.supplierName = supplier, row.units = 25, row.placedBy = "test"
        do $$$AssertStatusOK(row.%Save(), "and one of them in the journal")

        set with = {}
        do ##class(AdventDesk.Feed.Daily).ShipPurchaseOrders(day, .history, with)
        do $$$AssertEquals(with.deskOrdersShipped, 1, "the feed ships the order of the desk that is due, not the one of tomorrow")
        do $$$AssertEquals(with.supplyShipped, without.supplyShipped, "next to the trucks of the day, not instead of one")
        do $$$AssertEquals(without.%IsDefined("deskOrdersShipped"), 0, "a day without one says nothing about desk orders")
        do $$$AssertEquals($replace(..Trucks(day), truck_",", ""), trucksWithout, "the other trucks are the same with the order and without it")
        do $$$AssertEquals(..Text("SELECT status || '|' || supplierId FROM SC_Data.SupplyShipment WHERE uid = ?", truck), "Shipped|"_supplier, "on a truck that carries the id of the order")
        do $$$AssertEquals(..Number("SELECT SUM(quantityShipped) FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ? AND purchaseOrderId = ?", truck, order), 25, "with every unit of it")
        do $$$AssertEquals(..Text("SELECT orderStatus FROM SC_Data.PurchaseOrder WHERE uid = ?", order), "FullShip", "SCO has the order as shipped")
        do $$$AssertEquals(..Text("SELECT orderStatus FROM SC_Data.PurchaseOrder WHERE uid = ?", "ADV-PO-UNITTEST-8"), "Open", "and the one of tomorrow as open")

        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).State(order, .about), "shipped", "the desk reads it as shipped")
        do $$$AssertEquals(about("shipment"), truck, "and knows the truck")
        do ##class(AdventDesk.Orders.Desk).OpenOrders(.open)
        do $$$AssertEquals($data(open("order", order)), 0, "it is no longer an open order: its units are on the road")
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Cancel(order, "test", .cancelled, .code, .why), 0, "a shipped order cannot be taken back")
        do $$$AssertEquals(code, "conflict", "a conflict")
        do $$$AssertTrue(why [ ("has shipped: truck "_truck), why)
        do $$$AssertEquals(##class(AdventDesk.API.Orders).Order(row.%Id()).cancellable, 0, "GET /orders says so")

        // A cancelled order is never shipped
        do $$$AssertStatusOK(##class(AdventDesk.Orders.Sco).Cancel("ADV-PO-UNITTEST-8", .gone), "the order of tomorrow is taken back")
        set next = {}
        do ##class(AdventDesk.Feed.Daily).ShipPurchaseOrders(day + 1, .history, next)
        do $$$AssertEquals(next.%IsDefined("deskOrdersShipped"), 0, "and the feed of tomorrow does not ship it")

        // The truck arrives within a month, and the order is delivered
        for arrival = day + 1:1:day + 30 {
            do ##class(AdventDesk.Feed.Daily).ReceiveSupply(arrival, .history, {})
            quit:##class(AdventDesk.Orders.Desk).State(order)="delivered"
        }
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).State(order, .about), "delivered", "when its truck arrives the order is delivered")
        do $$$AssertEquals(..Text("SELECT orderStatus FROM SC_Data.PurchaseOrder WHERE uid = ?", order), "Closed", "and closed in SCO")
        do $$$AssertEquals(..Number("SELECT SUM(quantity) FROM SC_Data.ProductInventory WHERE uid %STARTSWITH ?", "feed-lot-"_truck), 25, "its units are lots on the shelf")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    while $tlevel > 0 { trollback 1 }

    do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder WHERE uid %STARTSWITH 'ADV-PO-UNITTEST'")_"|"_..Number("SELECT COUNT(*) FROM SC_Data.SupplyShipment WHERE uid = ?", truck)_"|"_##class(AdventDesk.Data.Order).ByOrder(order), "0|0|0", "the test left SCO and the journal as they were")
}

/// The press of the button, for real: through the production into SCO and back
Method TestOrderNow()
{
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    set id = "", n = ""
    for {
        set n = $order(board("order", n), 1, basket)
        quit:n=""
        if board("basket", basket, "status") = "short" set id = basket quit
    }
    if id = "" {
        do $$$AssertSkipped("no basket is short on "_##class(AdventDesk.Config).Today()_": nothing to order")
        quit
    }
    if '##class(Ens.Director).IsProductionRunning() {
        do $$$AssertSkipped("the SCO production does not run")
        quit
    }
    do $$$AssertTrue(##class(AdventDesk.Orders.Desk).Plan(id, .plan, .board), "the desk has a plan for "_id)
    if 'plan("orderable") {
        do $$$AssertSkipped("nothing to order for "_id_" right now: "_plan("reason"))
        quit
    }

    // The proposal against the board
    set units = 0, item = ""
    for {
        set item = $order(board("basket", id, "part", item))
        quit:item=""
        if board("part", item, "status") = "short" set units = units + ##class(AdventDesk.Orders.Desk).Gap(.board, item)
    }
    set limiting = board("basket", id, "limiting"), gap = ##class(AdventDesk.Orders.Desk).Gap(.board, limiting)
    set proposal = ##class(AdventDesk.API.Orders).ProposalBody(id)
    do $$$AssertEquals(proposal.orderable_"|"_proposal.units, "1|"_units, "GET /baskets/{id}/order proposes the units the board says are missing")
    do $$$AssertEquals(proposal.basket.id_"|"_proposal.basket.status, id_"|short", "for the basket that is short")
    do $$$AssertTrue(##class(AdventDesk.API.Baskets).DetailBody(id).verdict [ (##class(AdventDesk.API.Baskets).Count(gap)_" units short"), "the same figure as the verdict of the basket")
    do $$$AssertEquals(proposal.saves.baskets, plan("worth", "baskets"), "with what they save")
    do $$$AssertEquals(proposal.orders.%Get(0).lines.%Get(0).units * proposal.orders.%Get(0).lines.%Get(0).unitPrice, proposal.orders.%Get(0).lines.%Get(0).value, "a line is its units at the price of the part")
    set before = ##class(AdventDesk.API.Baskets).DetailBody(id)
    do $$$AssertEquals(before.orders.%Size()_"|"_before.limitingItemOnOrder, "0|0", "no order stands next to the basket yet")
    do $$$AssertEquals($extract(before.verdict, * - 16, *), "Order more today.", "and its verdict is to order")

    // What the test must leave as it found it
    // SCO closes no issue while it analyses it. On a stack that was installed a
    // moment ago the analyses of the first issues still queue, so the test waits a
    // little and then takes either road: closed at once, or closed later.
    set issue = ##class(AdventDesk.Issues.Sco).OpenAbout("Product", id, "basket")
    if issue '= "" do ..WaitForAnalysis(issue, 30)
    set counter = $get(^AdventDesk.Config("orderNumber")), placedToday = ##class(AdventDesk.Orders.Desk).PlacedToday()
    set purchaseOrders = ..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder"), rows = ..Number("SELECT COUNT(*) FROM AdventDesk_Data.DeskOrder")
    set lastEvent = +..Number("SELECT MAX(ID) FROM AdventDesk_Data.DeskEvent")
    kill placed
    set orderIds = ""

    try {
        // The limit of the day stops the press before anything is written
        set %AdventDeskAlertSetting("ordersDailyLimit") = placedToday
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Place(id, "", "test", .placed, .code, .why), 0, "past the limit of the day nothing is ordered")
        do $$$AssertEquals(code, "rate_limited", "the answer is 429: "_why)
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder"), purchaseOrders, "and SCO has no new purchase order")
        kill %AdventDeskAlertSetting("ordersDailyLimit")

        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Place(id, "Unit test of the order button.", "test", .placed, .code, .why), 1, "the order is placed"_$select(why = "": "", 1: ": "_why))
        set n = ""
        for {
            set n = $order(placed(n), 1, rowId)
            quit:n=""
            continue:n'?1.N
            set row = ##class(AdventDesk.Data.Order).%OpenId(rowId)
            set orderIds = orderIds_$listbuild(row.orderId)
        }
        do $$$AssertEquals($listlength(orderIds), plan("orders"), "one purchase order per supplier of the plan")
        set orderId = $listget(orderIds, 1), row = ##class(AdventDesk.Data.Order).%OpenId(+$get(placed(1)))

        // In SCO
        do $$$AssertEquals(..Text("SELECT orderStatus || '|' || supplierId || '|' || dataSource FROM SC_Data.PurchaseOrder WHERE uid = ?", orderId), "Open|"_plan("order", 1, "supplier")_"|"_##class(AdventDesk.Orders.Desk).#SOURCE, "SC_Data.PurchaseOrder has it, open, from the supplier of the plan")
        do $$$AssertEquals(..Number("SELECT SUM(quantity) FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ?", orderId), plan("order", 1, "units"), "with the units of the plan on its lines")
        do $$$AssertEquals(..Number("SELECT orderValue FROM SC_Data.PurchaseOrder WHERE uid = ?", orderId), +$fnumber(plan("order", 1, "value"), "", 2), "and their value")
        do $$$AssertEquals(..Text("SELECT requestedShipDate FROM SC_Data.PurchaseOrder WHERE uid = ?", orderId), $zdate(plan("order", 1, "ship"), 3)_" 00:00:00", "to ship the day after")

        // In the journal and in GET /orders
        do $$$AssertEquals(row.status_"|"_row.basketId_"|"_row.placedBy_"|"_row.note, "placed|"_id_"|test|Unit test of the order button.", "the journal has who ordered, for which basket, and the note")
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).PlacedToday(), placedToday + plan("orders"), "and counts it against the limit of the day")
        set order = ##class(AdventDesk.API.Orders).Order(row.%Id())
        do $$$AssertEquals(order.state_"|"_order.cancellable_"|"_order.sco.orderStatus_"|"_order.sco.lines.%Size(), "open|1|Open|"_plan("order", 1, "line"), "GET /orders reads where it stands from SCO")
        do $$$AssertEquals(##class(AdventDesk.API.Orders).ListBody().orders.%Get(0).orderId, $listget(orderIds, *), "newest first")
        do $$$AssertTrue(##class(AdventDesk.Data.Event).Has("order|"_orderId), "the log of events has the order")

        // The issue about the basket
        set closed = 0
        if issue '= "" {
            do $$$AssertEquals(row.issueId, issue, "the order answers the issue about the basket")
            do $$$AssertTrue(row.issueNote [ ("purchase order "_orderId), "with what was ordered as its resolution: "_row.issueNote)
            if row.issueState = "pending" {
                // SCO was analysing the issue: the order stands and the issue waits
                do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(issue), "open", "SCO is analysing the issue and closes none meanwhile: the order stands, the issue waits")
                do $$$AssertEquals(##class(AdventDesk.API.Orders).Order(row.%Id()).issue.state, "pending", "GET /orders says that the issue is still to be closed")
                do ..WaitForAnalysis(issue, 60)
                do ##class(AdventDesk.Orders.Desk).Settle()
                do row.%Reload()
            }
            if row.issueState = "closed" {
                set closed = 1
                do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(issue), "closed", "the order closed the issue about the basket in SCO")
                do $$$AssertEquals(..Text("SELECT resolutionNote || '|' || resolutionUser FROM SC_Data.Issue WHERE uid = ?", issue), row.issueNote_"|test", "with what was ordered as its resolution, by the one who ordered")
            } else {
                do $$$AssertEquals(row.issueState_"|"_##class(AdventDesk.Issues.Sco).Status(issue), "pending|open", "SCO is still analysing the issue: it stays to be closed")
                do $$$LogMessage("SCO was analysing issue "_issue_" all the time: the closing of the issue by the order was not seen in this run")
            }
        }

        // The baskets afterwards: every figure as it was, and the order next to them
        set after = ##class(AdventDesk.API.Baskets).DetailBody(id)
        do $$$AssertEquals(after.status_"|"_after.short_"|"_after.withTrucks, before.status_"|"_before.short_"|"_before.withTrucks, "the board does not count an order that has not shipped")
        do $$$AssertEquals(after.limitingItemOnOrder, gap, "the units on order stand next to the limiting part")
        do $$$AssertTrue(after.orders.%Size() > 0, "with the order")
        if after.orders.%Size() > 0 do $$$AssertEquals(after.orders.%Get(0).placedFor_"|"_after.orders.%Get(0).supplierId, id_"|"_plan("order", 1, "supplier"), "and for whom and from whom it was placed")
        do $$$AssertTrue(after.verdict [ "on order from", "the verdict names the order instead of asking for one: "_after.verdict)
        do $$$AssertTrue(after.verdict '[ "Order more today", "and no longer says to order")
        set onOrder = 0, iterator = after.parts.%GetIterator()
        while iterator.%GetNext(.index, .part) {
            set onOrder = onOrder + part.onOrder
        }
        do $$$AssertEquals(onOrder, units, "the parts of the basket carry their units on order")
        do $$$AssertTrue(##class(AdventDesk.API.Baskets).ListBody().summary.onOrder > 0, "GET /baskets counts the short baskets whose part is on order")
        do ##class(AdventDesk.Issues.Advice).Basket(id, .advice)
        do $$$AssertTrue(advice("recommendation") [ "on order", "the advice of the issue is no longer to order: "_advice("recommendation"))
        set todos = ##class(AdventDesk.API.Today).Body().todos, told = 0, iterator = todos.%GetIterator()
        while iterator.%GetNext(.index, .todo) {
            if (todo.title [ ##class(AdventDesk.API.Today).PlainName(board("part", limiting, "name"))) && ($extract(todo.title, 1, 6) = "Order ") set told = 1
        }
        do $$$AssertEquals(told, 0, "Today no longer says to order the part")

        // The second press
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Place(id, "", "test", .second, .code, .why), 0, "a second press orders nothing")
        do $$$AssertEquals(code, "conflict", "it is a conflict")
        do $$$AssertTrue(why [ orderId, "that points at the first order: "_why)
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder"), purchaseOrders + plan("orders"), "SCO has no order more")
        set proposal = ##class(AdventDesk.API.Orders).ProposalBody(id)
        do $$$AssertEquals(proposal.orderable_"|"_proposal.reasonCode, "0|onOrder", "GET /baskets/{id}/order says the part is on order already")

        // Taking it back
        for i = 1:1:$listlength(orderIds) {
            do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Cancel($list(orderIds, i), "test", .cancelled, .code, .why), 1, "the order is taken back"_$select(why = "": "", 1: ": "_why))
        }
        do $$$AssertEquals(..Text("SELECT orderStatus FROM SC_Data.PurchaseOrder WHERE uid = ?", orderId), "Cancelled", "SCO has it as cancelled")
        do row.%Reload()
        do $$$AssertEquals(row.status_"|"_row.cancelledBy, "cancelled|test", "the journal has who took it back")
        do $$$AssertEquals(##class(AdventDesk.API.Orders).Order(row.%Id()).state, "cancelled", "GET /orders says cancelled")
        if issue '= "" {
            do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(issue), "open", "the issue about the basket is open"_$select(closed: " again", 1: " still"))
            do $$$AssertEquals(row.issueState, $select(closed: "reopened", 1: ""), "and the journal says so")
            do $$$AssertEquals(##class(AdventDesk.API.Orders).Order(row.%Id()).issue.state, $select(closed: "reopened", 1: "open"), "as GET /orders does")
        }
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Cancel(orderId, "test", .cancelled, .code, .why), 0, "taking it back twice")
        do $$$AssertEquals(code, "conflict", "is a conflict: "_why)
        do $$$AssertEquals(##class(AdventDesk.Orders.Desk).Cancel("ADV-PO-NO-SUCH", "test", .cancelled, .code, .why), 0, "an order the desk did not place")
        do $$$AssertEquals(code, "not_found", "is not found: "_why)
        set after = ##class(AdventDesk.API.Baskets).DetailBody(id)
        do $$$AssertEquals(after.orders.%Size()_"|"_after.limitingItemOnOrder_"|"_after.verdict, "0|0|"_before.verdict, "the basket is as it was before the order")
        kill again
        do ##class(AdventDesk.Orders.Desk).Plan(id, .again)
        do $$$AssertEquals($get(again("orderable")), 1, "and can be ordered for again")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    kill %AdventDeskAlertSetting("ordersDailyLimit")

    // Away with what the test wrote
    for i = 1:1:$listlength(orderIds) {
        set orderId = $list(orderIds, i)
        do $$$AssertStatusOK(##class(AdventDesk.Orders.Sco).Delete(orderId), "the test deletes its purchase order "_orderId)
        set rowId = ##class(AdventDesk.Data.Order).ByOrder(orderId)
        if rowId do ##class(AdventDesk.Data.Order).Forget(rowId)
        do ##class(AdventDesk.Data.Event).Forget("order|"_orderId)
    }
    if (issue '= "") && (##class(AdventDesk.Issues.Sco).Status(issue) = "closed") do ##class(AdventDesk.Issues.Sco).OpenAgain(issue)
    // The events of the issue that the order closed and opened again, and no older ones
    if issue '= "" do ##class(%SQL.Statement).%ExecDirect(, "DELETE FROM AdventDesk_Data.DeskEvent WHERE ID > ? AND about = ?", lastEvent, "issue|"_issue)
    if counter = "" { kill ^AdventDesk.Config("orderNumber") } else { set ^AdventDesk.Config("orderNumber") = counter }
    do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.PurchaseOrder")_"|"_..Number("SELECT COUNT(*) FROM AdventDesk_Data.DeskOrder")_"|"_..Number("SELECT COUNT(*) FROM AdventDesk_Data.DeskEvent WHERE ID > ? AND (about = ? OR about %STARTSWITH 'order|')", lastEvent, "issue|"_issue), purchaseOrders_"|"_rows_"|0", "the test left SCO, the journal and the log of events as they were")
}

/// The body of the SCO Data API for a test order: two lines of the part, 10 and
/// 15 units at 1.50
Method Body(uid As %String, supplier As %String, part As %String) As %DynamicObject
{
    set body = {"uid": (uid), "supplierId": (supplier), "orderStatus": "Open", "orderCurrency": "USD", "shipToLocationId": (##class(AdventDesk.Config).WarehouseId()), "dataSource": (##class(AdventDesk.Orders.Desk).#SOURCE)}
    set body.orderPlacedDate = "2026-12-14T00:00:00Z", body.requestedShipDate = "2026-12-15T00:00:00Z", body.requestedDeliveryDate = "2026-12-18T00:00:00Z"
    do body.%Set("orderValue", 37.5, "number")
    set body.lineItems = []
    for number = 10, 20 {
        set line = {"uid": (uid_"-"_number), "lineNumber": (""_number), "productId": (part), "unitOfMeasure": "Each", "valueCurrency": "USD", "status": "Active"}
        do line.%Set("quantity", $select(number = 10: 10, 1: 15), "number")
        do line.%Set("value", $select(number = 10: 15, 1: 22.5), "number")
        do body.lineItems.%Push(line)
    }
    quit body
}

/// The ids of the supply shipments the feed made for a day, in order, each with a comma
Method Trucks(day As %Integer) As %String
{
    set list = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.SupplyShipment WHERE uid %STARTSWITH ? ORDER BY uid", "feed-"_$zdate(day, 8)_"-ss-")
    while rs.%Next() { set list = list_rs.%Get("uid")_"," }
    quit list
}

/// SCO closes no issue while it analyses it: waits until no analysis of the
/// issue is under way, for the given seconds at most
Method WaitForAnalysis(issue As %String, seconds As %Integer = 90)
{
    set id = ..Number("SELECT %ID FROM SC_Data.Issue WHERE uid = ?", issue)
    for i = 1:1:(seconds \ 2) {
        quit:..Number("SELECT COUNT(*) FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = ? AND status <> 'completed'", id)=0
        hang 2
    }
}

Method Text(sql As %String, args...) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if rs.%SQLCODE < 0 quit "SQLCODE "_rs.%SQLCODE_" "_rs.%Message
    quit $select(rs.%Next(): rs.%GetData(1), 1: "")
}

Method Number(sql As %String, args...) As %Numeric
{
    quit +..Text(sql, args...)
}

}
