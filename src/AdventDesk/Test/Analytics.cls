/// Tests of the Advent Desk cubes and of the SCO Business KPIs on top of them:
/// the rules the cubes use, that SCO has the KPIs, and that a KPI gives the same
/// number as the SQL behind the lists of the API.
Class AdventDesk.Test.Analytics Extends %UnitTest.TestCase
{

Method TestFacts()
{
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).Punctuality("Delivered", "2026-12-05 09:00:00", "2026-12-05 17:30:00"), "On time", "on the committed day, whatever the hour")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).Punctuality("Delivered", "2026-12-05 09:00:00", "2026-12-03 09:00:00"), "On time", "early is on time")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).Punctuality("delivered", "2026-12-05 09:00:00", "2026-12-06 09:00:00"), "Late", "a day late")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).Punctuality("Shipped", "2026-12-05 09:00:00", ""), "On the road", "not delivered yet")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).DaysLate("2026-12-05 09:00:00", "2026-12-08 09:00:00"), 3, "days late")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).DaysLate("2026-12-05 09:00:00", "2026-12-04 09:00:00"), 0, "early is not negative")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).DeliveryWeek("Delivered", "2026-12-11 09:00:00"), "2026-12-07", "Friday belongs to the week of Monday Dec 7")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).DeliveryWeek("Delivered", "2026-12-13 09:00:00"), "2026-12-07", "Sunday closes the week")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).DeliveryWeek("Shipped", ""), "", "no week on the road")

    // A purchase order by the supply shipments that carried it
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).OrderVerdict(2, 0, 0), "On time", "every shipment of the order on time")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).OrderVerdict(2, 1, 0), "Late", "one late shipment makes the order late")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).OrderVerdict(2, 0, 1), "Not delivered", "a shipment still on the road")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).OrderVerdict(2, 1, 1), "Not delivered", "late already, but not all of it is here")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).OrderVerdict(0, 0, 0), "Not delivered", "nothing shipped")
    set (shipments, late, waiting) = 0, last = ""
    do ##class(AdventDesk.Analytics.Facts).CountShipment("Delivered", "2026-12-05 09:00:00", "2026-12-04 09:00:00", .shipments, .late, .waiting, .last)
    do ##class(AdventDesk.Analytics.Facts).CountShipment("Delivered", "2026-12-05 09:00:00", "2026-12-08 09:00:00", .shipments, .late, .waiting, .last)
    do ##class(AdventDesk.Analytics.Facts).CountShipment("Delivered", "2026-12-05 09:00:00", "2026-12-05 17:00:00", .shipments, .late, .waiting, .last)
    do $$$AssertEquals(shipments_" "_late_" "_waiting_" "_$zdate(last, 3), "3 1 0 2026-12-08", "three shipments, one late, the last arrival")
    do ##class(AdventDesk.Analytics.Facts).CountShipment("Shipped", "2026-12-05 09:00:00", "", .shipments, .late, .waiting, .last)
    do $$$AssertEquals(shipments_" "_late_" "_waiting_" "_$zdate(last, 3), "4 1 1 2026-12-08", "and one on the road")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).OrderPunctuality(""), "Not delivered", "no order")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).OrderWeek("no-such-order"), "", "and no week for an order without shipments")

    set today = ##class(AdventDesk.Config).TodayH(), window = ##class(AdventDesk.Config).ShipWindowDays()
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).LotStatus(10, $zdate(today - 1, 3)_" 12:00:00"), "Expired", "expired yesterday")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).LotStatus(10, $zdate(today + window - 1, 3)), "Too close to ship", "last day inside the ship window")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).LotStatus(10, $zdate(today + window, 3)), "Shippable", "first day outside it")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).LotStatus(0, $zdate(today - 1, 3)), "Empty", "nothing left: written off or sold")
}

/// SCO has the eleven KPIs, on the cubes they are meant for
Method TestKpisAreInSco()
{
    set expected("SupplierOnTimeDelivery") = "AdventDeskDeliveries"
    set expected("SupplierOnTimeLast7Days") = "AdventDeskDeliveries"
    set expected("PurchaseOrdersOnTime") = "AdventDeskPurchaseOrders"
    set expected("RevenueByBasket") = "SalesOrderLineCube"
    set expected("InventoryExpiringSoon") = "AdventDeskLots"
    set expected("InventoryExpired") = "AdventDeskLots"
    set expected("SalesOrdersLate") = "SalesShipmentCube"
    set expected("WarehouseHumidityHigh") = "AdventDeskHumidity"
    set expected("HumidityDampDays") = "AdventDeskHumidity"
    set expected("SuppliersOnNaughtyList") = "AdventDeskSuppliers"
    set expected("BasketsShort") = "AdventDeskBaskets"
    set name = ""
    for {
        set name = $order(expected(name), 1, cube)
        quit:name=""
        set definition = ##class(AdventDesk.Analytics.Kpi).Definition(name)
        if '$$$AssertTrue($isobject(definition), name_" is defined in SCO") continue
        do $$$AssertEquals(definition.deepseeKpiSpec.cube, cube, name_" stands on "_cube)
        do $$$AssertTrue(##class(%DeepSee.Utils).%CubeExists(cube), "the cube "_cube_" exists")
    }
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Definitions().%Size(), 11, "and these are all we define")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Threshold("SupplierOnTimeDelivery", "watching", 1), ##class(AdventDesk.Analytics.Kpi).Definition("SupplierOnTimeDelivery").watchingThreshold, "thresholds are read from SCO")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Threshold("NoSuchKpi", "warning", 42), 42, "the default for a KPI SCO does not have")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Value("NoSuchKpi", .value), 0, "no value for it either")
}

/// The rule of the reported days: the last 7, and a supplier is judged by them
/// only with at least three deliveries in them
Method TestReportedDays()
{
    set naughtyPct = ##class(AdventDesk.Config).SupplierNaughtyPct(), warningPct = ##class(AdventDesk.Config).SupplierWarningPct()
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Judged(0)_##class(AdventDesk.API.Suppliers).Judged(1)_##class(AdventDesk.API.Suppliers).Judged(2)_##class(AdventDesk.API.Suppliers).Judged(3)_##class(AdventDesk.API.Suppliers).Judged(40), "00011", "judged from three deliveries")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Naughty(1, 0)_##class(AdventDesk.API.Suppliers).Naughty(2, 0)_##class(AdventDesk.API.Suppliers).Naughty(3, 0), "001", "one late truck out of one is no naughty list, three out of three are")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Naughty(20, naughtyPct), 0, "at the threshold it is not")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Status(100, 100, 1, 0), "ok", "with too few deliveries in the days the status is the one of all deliveries")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Status(100, 100, 3, 0), "warning", "with enough of them the worse of the two")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Status(100, warningPct - 1, 0, 0), "warning", "a bad record of all deliveries is a warning without any delivery in the days")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Verdict("warning", 100, 3, 0, "in the last 7 days"), "Naughty list in the last 7 days.", "the verdict names the days")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Verdict("warning", 100, 5, naughtyPct + 20, "in the last 7 days"), "Coal in the stocking in the last 7 days.", "also for a warning that is not the naughty list")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Verdict("warning", 100, 2, 0, "in the last 7 days"), "Coal in the stocking.", "a warning from all deliveries names no days")
    do $$$AssertEquals(##class(AdventDesk.API.Suppliers).Verdict("ok", 100, 1, 0)_" "_##class(AdventDesk.API.Suppliers).Verdict("watching", 100, 1, 0)_" "_##class(AdventDesk.API.Suppliers).Verdict("ok", 0, 0, 0), "Nice list. On thin ice. No deliveries yet.", "the other verdicts are what they were")

    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    // On the data: a new supplier with one late truck today, then with three
    set todayH = ##class(AdventDesk.Config).TodayH(), id = "SUP-TEST-7D", name = "Seven Days Test Co."
    tstart
    try {
        do ..Run("INSERT INTO SC_Data.Supplier (uid, name) VALUES (?, ?)", id, name)
        do ..Run("INSERT INTO SC_Data.SupplyShipment (uid, supplierId, status, committedTimeOfArrival, actualTimeOfArrival) VALUES (?, ?, 'Delivered', ?, ?)", "TEST-7D-1", id, $zdate(todayH - 2, 3)_" 12:00:00", $zdate(todayH, 3)_" 09:00:00")
        set list = ##class(AdventDesk.API.Suppliers).ListBody()
        do $$$AssertEquals(list.week.from_" "_list.week.to_" "_list.week.name_" "_list.week.days_" "_list.week.minDeliveries, $zdate(todayH - 6, 3)_" "_$zdate(todayH, 3)_" in the last 7 days 7 3", "the list reports on the last 7 days and says its rule")
        do $$$AssertEquals(list.week.label, ##class(AdventDesk.Core.Dates).RangeLabel(todayH - 6, todayH), "its label is the range of dates: "_list.week.label)
        set supplier = ..SupplierOf(list, id)
        do $$$AssertEquals(supplier.weekDeliveries_" "_supplier.weekOnTime_" "_supplier.weekOnTimePct_" "_supplier.weekJudged, "1 0 0 0", "one late delivery in the days: counted, and not judged by")
        do $$$AssertEquals(supplier.status_" | "_supplier.verdict, "warning | Coal in the stocking.", "its status comes from all its deliveries (the one), and it is not on the naughty list")
        do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).SupplierWeek(id), "Too few deliveries", "the fact of the cube says the same, so the KPI raises no issue")
        do ##class(AdventDesk.Issues.Advice).For("supplier", id, .advice)
        do $$$AssertTrue((advice("title") [ "1 deliveries on time so far") && (advice("cause") [ "too few deliveries to judge by"), "and so does the advice: "_advice("title")_" / "_advice("cause"))

        // An old good record does not change that: 10 on time a month ago
        for n = 1:1:10 {
            do ..Run("INSERT INTO SC_Data.SupplyShipment (uid, supplierId, status, committedTimeOfArrival, actualTimeOfArrival) VALUES (?, ?, 'Delivered', ?, ?)", "TEST-7D-OLD-"_n, id, $zdate(todayH - 30, 3)_" 12:00:00", $zdate(todayH - 30, 3)_" 09:00:00")
        }
        set supplier = ..SupplierOf(##class(AdventDesk.API.Suppliers).ListBody(), id)
        do $$$AssertEquals(supplier.onTimePct_" "_supplier.weekJudged_" "_supplier.status_" "_supplier.verdict, "90.9 0 ok Nice list.", "one late truck out of one in the days leaves a good supplier on the nice list")
        set today = ##class(AdventDesk.API.Today).Body()
        set line = ##class(AdventDesk.Test.Impact).Line(today, "suppliers")
        if today.calls.open = 0 do $$$AssertTrue('$isobject(line) || (line.title '= ("Call "_name)), "and Today does not send Sam to call it")

        // Three late trucks in the days are enough to judge by
        for n = 2, 3 {
            do ..Run("INSERT INTO SC_Data.SupplyShipment (uid, supplierId, status, committedTimeOfArrival, actualTimeOfArrival) VALUES (?, ?, 'Delivered', ?, ?)", "TEST-7D-"_n, id, $zdate(todayH - 6, 3)_" 12:00:00", $zdate(todayH - 5, 3)_" 09:00:00")
        }
        set supplier = ..SupplierOf(##class(AdventDesk.API.Suppliers).ListBody(), id)
        do $$$AssertEquals(supplier.weekDeliveries_" "_supplier.weekJudged_" "_supplier.status_" "_supplier.verdict, "3 1 warning Naughty list in the last 7 days.", "three late of three, the oldest on the first of the 7 days: the naughty list")
        do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).SupplierWeek(id), "Naughty list", "on the cube too")
        set today = ##class(AdventDesk.API.Today).Body()
        if today.calls.open = 0 {
            set line = ##class(AdventDesk.Test.Impact).Line(today, "suppliers")
            if $$$AssertTrue($isobject(line), "Today has a call") do $$$AssertEquals(line.title_" | "_$piece(line.why, ". ", 1), "Call "_name_" | 0 of 3 deliveries on time in the last 7 days", "and now it is the call of Today, in words that read")
        }
        // A delivery of the eighth day back is outside
        do ..Run("INSERT INTO SC_Data.SupplyShipment (uid, supplierId, status, committedTimeOfArrival, actualTimeOfArrival) VALUES (?, ?, 'Delivered', ?, ?)", "TEST-7D-OUT", id, $zdate(todayH - 8, 3)_" 12:00:00", $zdate(todayH - 7, 3)_" 09:00:00")
        do $$$AssertEquals(..SupplierOf(##class(AdventDesk.API.Suppliers).ListBody(), id).weekDeliveries, 3, "a delivery seven days before today is not in the 7 days")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    trollback
}

ClassMethod Run(sql As %String, args...)
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
}

ClassMethod SupplierOf(list As %DynamicObject, id As %String) As %DynamicObject
{
    set found = {}
    set iterator = list.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .supplier) {
        if supplier.id = id set found = supplier
    }
    quit found
}

/// A KPI of SCO and the SQL of the API count the same thing
Method TestKpisAgreeWithTheApi()
{
    do $$$AssertStatusOK(##class(AdventDesk.Analytics.Kpi).Synchronize(), "cubes are up to date")

    set suppliers = ##class(AdventDesk.API.Suppliers).ListBody()
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("SupplierOnTimeDelivery", .value, .raw, .base), "SupplierOnTimeDelivery has a value") {
        do $$$AssertEquals(raw_" of "_base, suppliers.totals.onTime_" of "_suppliers.totals.deliveries, "deliveries on time")
        do $$$AssertEquals(value, suppliers.totals.onTimePct, "the same share, with one decimal")
    }
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Breakdown("SupplierOnTimeDelivery", "supplier", .bySupplier), "and a value for every supplier") {
        set iterator = suppliers.suppliers.%GetIterator()
        while iterator.%GetNext(.index, .supplier) {
            do $$$AssertEquals($listtostring($get(bySupplier(supplier.id)), " "), supplier.onTimePct_" "_supplier.onTime_" "_supplier.deliveries, supplier.id_": share, on time, deliveries")
        }
    }
    // By week: this is the breakdown that made SCO divide by zero while shipments on the road were in the cube
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Breakdown("SupplierOnTimeDelivery", "week", .byWeek), "and for every week") {
        do $$$AssertEquals($listtostring($get(byWeek("2026-11-23")), " "), "69.1 448 648", "the week of Nov 23, which is the same on every installation")
        do $$$AssertEquals($listtostring($get(byWeek("2026-11-30")), " "), "57 482 845", "the week of Nov 30")
    }

    // The purchase orders: the KPI of SCO and the SQL count, supplier by supplier
    do ##class(AdventDesk.API.Suppliers).CountOrders(.counted)
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("PurchaseOrdersOnTime", .value, .raw, .base), "PurchaseOrdersOnTime has a value") {
        do $$$AssertEquals(raw_" of "_base, +$get(counted("total", "ordersOnTime"))_" of "_+$get(counted("total", "orders")), "purchase orders delivered on time")
        do $$$AssertEquals(raw_" of "_base, suppliers.totals.ordersOnTime_" of "_suppliers.totals.orders, "the totals of the Suppliers screen")
        do $$$AssertEquals(value, suppliers.totals.ordersOnTimePct, "the same share, with one decimal")
        do $$$AssertEquals(suppliers.orderKpi.source, "sco-kpi", "and the screen says it read them from SCO")
        do $$$AssertTrue(base > 0, "there are closed purchase orders")
    }
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Breakdown("PurchaseOrdersOnTime", "supplier", .ordersBySupplier), "and a value for every supplier") {
        set iterator = suppliers.suppliers.%GetIterator()
        while iterator.%GetNext(.index, .supplier) {
            do $$$AssertEquals($listtostring($get(ordersBySupplier(supplier.id)), " "), ##class(AdventDesk.Core.Dates).Pct(+$get(counted(supplier.id, "ordersOnTime")), +$get(counted(supplier.id, "orders")))_" "_+$get(counted(supplier.id, "ordersOnTime"))_" "_+$get(counted(supplier.id, "orders")), supplier.id_": share, orders on time, closed orders")
            do $$$AssertEquals(supplier.ordersOnTime_" of "_supplier.orders, +$get(counted(supplier.id, "ordersOnTime"))_" of "_+$get(counted(supplier.id, "orders")), supplier.id_" on the Suppliers screen")
        }
    }
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Breakdown("PurchaseOrdersOnTime", "week", .ordersByWeek), "and for every week") {
        do $$$AssertEquals($listtostring($get(ordersByWeek("2026-11-23")), " "), "63.2 294 465", "the orders completed in the week of Nov 23, the same on every installation")
        do $$$AssertEquals($listtostring($get(ordersByWeek("2026-11-30")), " "), "52.9 342 647", "the week of Nov 30")
    }

    do ##class(AdventDesk.API.Today).Inventory(.inventory)
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("InventoryExpiringSoon", .value, .raw, .base), "InventoryExpiringSoon has a value") {
        do $$$AssertEquals(raw_" of "_base, inventory("tooClose")_" of "_inventory("lots"), "lots too close to ship")
    }
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("InventoryExpired", .value), "InventoryExpired has a value") {
        do $$$AssertEquals(value, ##class(AdventDesk.Core.Lots).Expired().%Size(), "expired lots on the shelves")
    }

    set stores = ##class(AdventDesk.API.Stores).ListBody()
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("SalesOrdersLate", .value, .raw, .base), "SalesOrdersLate has a value") {
        do $$$AssertEquals(raw_" of "_base, stores.totals.late_" of "_stores.totals.delivered, "late store deliveries")
    }
}

/// Revenue by basket: the KPI of SCO gives the figures the SQL over the sales
/// order lines gave before it, basket by basket and in the same order
Method TestRevenueIsTheKpi()
{
    do $$$AssertStatusOK(##class(AdventDesk.Analytics.Kpi).Synchronize(), "cubes are up to date")
    set sql = ##class(AdventDesk.API.Today).RevenueSql()
    set kpi = ##class(AdventDesk.API.Today).RevenueKpi()
    if '$$$AssertTrue($isobject(kpi), "SCO answers for RevenueByBasket, expanded by basket") quit
    do $$$AssertTrue(sql.%Size() > 0, "there is revenue: "_sql.%Size()_" baskets")
    do $$$AssertEquals(kpi.%ToJSON(), sql.%ToJSON(), "the KPI and the SQL give the same rows in the same order")

    // The sum over the baskets is the value of the KPI itself, to the cent
    set total = 0
    &sql(SELECT SUM("value") INTO :total FROM SC_Data.SalesOrderLine)
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("RevenueByBasket", .value), "RevenueByBasket has a value") {
        do $$$AssertEquals(+value, +total, "the revenue of all the store orders")
    }

    // The screen reads the KPI and says so
    set body = ##class(AdventDesk.API.Today).Body()
    do $$$AssertEquals(body.revenueSource.source_" "_body.revenueSource.kpi, "sco-kpi RevenueByBasket", "GET /today names the KPI")
    do $$$AssertEquals(body.revenueByBasket.%ToJSON(), sql.%ToJSON(), "and shows its rows")

    // The two days the tests run on: the contest dataset as it came, and three days of the feed later
    set shown = 0
    set iterator = body.revenueByBasket.%GetIterator()
    while iterator.%GetNext(.index, .row) { set shown = shown + row.revenue }
    set expected = $case(##class(AdventDesk.Feed.Daily).LastDay(), $zdateh("2026-12-11", 3): 361967, $zdateh("2026-12-14", 3): 386805, : "")
    if expected '= "" do $$$AssertEquals(shown, expected, "the revenue of the screen on "_$zdate(##class(AdventDesk.Feed.Daily).LastDay(), 3))
}

/// Without an answer of SCO the revenue is the SQL figure, and the screen says so
Method TestRevenueFallsBackToSql()
{
    set name = ##class(AdventDesk.Analytics.Kpi).#REVENUEKPI
    set definition = ##class(AdventDesk.Analytics.Kpi).Definition(name)
    if '$$$AssertTrue($isobject(definition), name_" is defined in SCO") quit
    // A dimension SCO does not have for the KPI: the breakdown has no answer
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Breakdown(name, "noSuchDimension", .values), 0, "no answer for a dimension the KPI does not have")
    set %AdventDeskNoRevenueKpi = 1
    try {
        set list = ##class(AdventDesk.API.Today).Revenue(.source)
        do $$$AssertEquals(source, "sql", "the figure is counted by SQL")
        do $$$AssertEquals(list.%ToJSON(), ##class(AdventDesk.API.Today).RevenueSql().%ToJSON(), "with the same rows")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    kill %AdventDeskNoRevenueKpi
    do ##class(AdventDesk.API.Today).Revenue(.source)
    do $$$AssertEquals(source, "sco-kpi", "back to the KPI")
}

/// While an order was closed after the cube of the purchase orders was built, its
/// KPI gives no value and the Suppliers screen counts the orders by SQL
Method TestStaleOrderCubeIsNotUsed()
{
    set built = ##class(AdventDesk.Config).Get("orderCubeKey")
    do ##class(AdventDesk.Config).Set("orderCubeKey", "0|0")
    try {
        do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).OrdersAreCurrent(), 0, "the cube is out of date")
        do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Value("PurchaseOrdersOnTime", .value), 0, "no value from a cube that misses orders")
        set suppliers = ##class(AdventDesk.API.Suppliers).ListBody()
        do $$$AssertEquals(suppliers.orderKpi.source, "sql", "the screen counts by SQL and says so")
        do ##class(AdventDesk.API.Suppliers).CountOrders(.counted)
        do $$$AssertEquals(suppliers.totals.ordersOnTime_" of "_suppliers.totals.orders, +$get(counted("total", "ordersOnTime"))_" of "_+$get(counted("total", "orders")), "with the right numbers")
        set task = ##class(AdventDesk.API.Contest).Suppliers()
        do $$$AssertEquals(task.ok, 0, "and the task of the checklist is not ok")
        do $$$AssertTrue(task.evidence [ "SCO has no answer for the Business KPI PurchaseOrdersOnTime", task.evidence)
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ##class(AdventDesk.Config).Set("orderCubeKey", built)
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).OrdersAreCurrent(), 1, "back as it was")
}

/// The share of the lots too close to ship is of the lots that have stock, by SQL
/// and by the KPI: the row of a lot that was packed out or written off is no lot
/// on the shelves. The coupon leads to the part with the most units in such lots.
Method TestLotsWithStock()
{
    set facts = "AdventDesk.Analytics.Facts"
    do $$$AssertEquals($classmethod(facts, "LotStock", 5)_"|"_$classmethod(facts, "LotStock", 0)_"|"_$classmethod(facts, "LotStock", ""), "In stock|Empty|Empty", "a lot has stock or is empty")

    do ##class(AdventDesk.API.Today).Inventory(.inventory)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.ProductInventory WHERE siteLocationId = ? AND quantity > 0 AND productId IN (SELECT uid FROM SC_Data.Product WHERE type = 'Part')", ##class(AdventDesk.Config).WarehouseId())
    do rs.%Next()
    do $$$AssertEquals(inventory("lots"), rs.%Get("n"), "the lots the coupon counts are the lots of the warehouse with stock")

    // The part of the coupon: the one with the most units in lots too close to ship
    set top = "", most = 0, part = ""
    for {
        set part = $order(inventory("stuck", part), 1, units)
        quit:part=""
        if units > most set most = units, top = part
    }
    do ##class(AdventDesk.Core.Impact).Costs(.cost, .currency)
    set coupon = ##class(AdventDesk.API.Today).ExpiringCoupon(.inventory, .cost, currency)
    do $$$AssertEquals(coupon.target_"|"_coupon.params.item, "lots|"_top, "the coupon opens the lots of the part with the most units that cannot ship")
    do $$$AssertEquals(coupon.display, coupon.value_" / "_coupon.total, "its figure is lots too close to ship out of lots with stock")
    do $$$AssertEquals(coupon.how.denominator.label_"|"_coupon.how.denominator.value, "lots of the warehouse with stock|"_coupon.total, "and its ""how"" says so")
    do $$$AssertTrue(coupon.how.formula [ "out of the lots of the warehouse with stock", "in the sentence as well: "_coupon.how.formula)
    if coupon.source = "sco-kpi" do $$$AssertEquals(coupon.total, inventory("lots"), "the KPI InventoryExpiringSoon has the same base as the SQL count")

    // A lot that is packed out stays as a row and leaves the count
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 uid FROM SC_Data.ProductInventory WHERE siteLocationId = ? AND quantity > 0 AND productId = ?", ##class(AdventDesk.Config).WarehouseId(), top)
    if rs.%Next() {
        set lot = rs.%Get("uid")
        tstart
        try {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET quantity = 0 WHERE uid = ?", lot)
            do ##class(AdventDesk.API.Today).Inventory(.after)
            do $$$AssertEquals(after("lots"), inventory("lots") - 1, "an emptied lot is not counted any more")
        } catch ex {
            do $$$AssertStatusOK(ex.AsStatus(), "emptying a lot")
        }
        trollback
    }
}

/// An SCO that has a KPI of ours with other conditions gets the ones of this
/// version; its thresholds stay
Method TestKpiConditionsAreRewritten()
{
    set kpi = "AdventDesk.Analytics.Kpi", name = "InventoryExpiringSoon"
    set theirs = $classmethod(kpi, "Definition", name)
    if '$isobject(theirs) {
        do $$$AssertTrue(1, "SCO has no KPI "_name)
        quit
    }
    do $$$AssertStatusOK($classmethod(kpi, "EnsureConditions", .changed), "the conditions are checked")
    set wanted = $classmethod(kpi, "Definition", name).deepseeKpiSpec.baseConditions.%ToJSON()
    do $$$AssertTrue(wanted [ "[Stock].[H1].[Stock].&[In stock]", "the base of "_name_" is the lots with stock: "_wanted)

    // As an older version left it: every row of a lot of the warehouse, and a threshold moved in Workbench
    set theirs = $classmethod(kpi, "Definition", name)
    set theirs.deepseeKpiSpec.baseConditions = ["[Location].[H1].[Location].&[LOC-WARE-001]"]
    set warning = theirs.warningThreshold
    do theirs.%Set("warningThreshold", 49, "number")
    new %request, %response
    set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
    do $classmethod(kpi, "Quietly", ##class(SC.Core.API.KPI.KpiApiImpl).%New(), "UpdateKpiDefinition", name, theirs)
    do $$$AssertEquals($classmethod(kpi, "Definition", name).deepseeKpiSpec.baseConditions.%Size(), 1, "an SCO with the old definition")

    do $$$AssertStatusOK($classmethod(kpi, "EnsureConditions", .changed), "the conditions are written")
    set theirs = $classmethod(kpi, "Definition", name)
    do $$$AssertEquals(changed_"|"_theirs.deepseeKpiSpec.baseConditions.%ToJSON(), "1|"_wanted, "one definition is rewritten, with the base of this version")
    do $$$AssertEquals(theirs.warningThreshold, 49, "the threshold SCO had is kept")
    do $$$AssertStatusOK($classmethod(kpi, "EnsureConditions", .changed), "checked again")
    do $$$AssertEquals(changed, 0, "nothing is written a second time")

    do $$$AssertStatusOK($classmethod(kpi, "SetThresholds", name, theirs.watchingThreshold, warning, .found), "the threshold goes back")
    do ##class(AdventDesk.API.Today).Inventory(.inventory)
    if $classmethod(kpi, "Value", name, .value, .raw, .base) do $$$AssertEquals(raw_" of "_base, inventory("tooClose")_" of "_inventory("lots"), "and the KPI counts as the desk does")
}

/// The Today screen shows the KPI numbers and says where they come from
Method TestTodayReadsTheKpis()
{
    // The headline of the suppliers is the KPI of the last 7 days, and the one over all deliveries while those days have none
    set expected("SUP") = $select(##class(AdventDesk.API.Suppliers).ListBody().totals.weekDeliveries > 0: "SupplierOnTimeLast7Days", 1: "SupplierOnTimeDelivery"), expected("LOT") = "InventoryExpiringSoon"
    set expected("EXP") = "InventoryExpired", expected("STR") = "SalesOrdersLate"
    set body = ##class(AdventDesk.API.Today).Body()
    set iterator = body.coupons.%GetIterator()
    while iterator.%GetNext(.index, .coupon) {
        continue:'$data(expected(coupon.code), kpi)
        do $$$AssertEquals(coupon.source_" "_coupon.kpi, "sco-kpi "_kpi, coupon.code_" comes from the SCO Business KPI "_kpi)
        kill expected(coupon.code)
    }
    do $$$AssertEquals($data(expected), 0, "all four coupons are on the screen")
}

/// The headline of the coupon SUP is the share on time in the last 7 days: the
/// KPI SupplierOnTimeLast7Days on the level Window of the delivery cube, by the
/// days GET /suppliers reports on. Its note has the share over all deliveries.
/// A cube built for another day is not asked, and SQL stands in.
Method TestSuppliersOfTheLast7Days()
{
    set kpi = "AdventDesk.Analytics.Kpi", facts = "AdventDesk.Analytics.Facts", name = $parameter(kpi, "WINDOWKPI")
    set todayH = ##class(AdventDesk.Config).TodayH()
    do $$$AssertEquals($classmethod(facts, "DeliveryWindow", "Delivered", $zdate(todayH, 3)_" 09:00:00")_"|"_$classmethod(facts, "DeliveryWindow", "Delivered", $zdate(todayH - 6, 3)_" 09:00:00")_"|"_$classmethod(facts, "DeliveryWindow", "Delivered", $zdate(todayH - 7, 3)_" 09:00:00"), "Last 7 days|Last 7 days|Earlier", "today and six days back are the last 7 days, the day before is not")
    do $$$AssertEquals($classmethod(facts, "DeliveryWindow", "Shipped", $zdate(todayH, 3))_"|"_$classmethod(facts, "DeliveryWindow", "Delivered", ""), "|", "a truck on the road is in neither")

    set suppliers = ##class(AdventDesk.API.Suppliers).ListBody()
    set totals = suppliers.totals
    do $$$AssertEquals($classmethod(kpi, "DeliveriesAreCurrent"), 1, "the delivery cube was built for the application date")
    if totals.weekDeliveries > 0 {
        if $$$AssertEquals($classmethod(kpi, "Value", name, .value, .raw, .base), 1, "SCO answers for "_name) {
            do $$$AssertEquals(raw_" of "_base_", "_value_"%", totals.weekOnTime_" of "_totals.weekDeliveries_", "_totals.weekOnTimePct_"%", "and counts the days GET /suppliers reports on")
        }
        set coupon = ##class(AdventDesk.API.Today).SupplierCoupon(suppliers)
        do $$$AssertEquals(coupon.value_"|"_coupon.source_"|"_coupon.kpi, totals.weekOnTimePct_"|sco-kpi|"_name, "the headline of the coupon is that share")
        do $classmethod(kpi, "Value", "SupplierOnTimeDelivery", .allPct)
        do $$$AssertEquals(coupon.note, "in "_suppliers.week.label_"; "_$fnumber(allPct, "", 1)_"% of all deliveries since "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.API.Today).FirstDelivery("SC_Data.SupplyShipment")), "the note has the share over all deliveries and the day they start from")
        do $$$AssertTrue($isobject(coupon.how) && ##class(AdventDesk.API.Today).Agrees(coupon, coupon.how), "how it was counted agrees with the figure")
        do $$$AssertEquals(coupon.how.period.from_" "_coupon.how.period.to_" "_coupon.how.denominator.value, suppliers.week.from_" "_suppliers.week.to_" "_totals.weekDeliveries, "and is about those days")
    }

    // A cube that was built for another day would count another 7 days
    set built = ##class(AdventDesk.Config).Get("deliveryCubeDate")
    do ##class(AdventDesk.Config).Set("deliveryCubeDate", "2000-01-01")
    try {
        do $$$AssertEquals($classmethod(kpi, "Value", name, .value), 0, "no value from a cube of another day")
        do $$$AssertEquals($classmethod(kpi, "Value", "SupplierOnTimeDelivery", .value), 1, "the share over all deliveries does not depend on the day and still answers")
        if totals.weekDeliveries > 0 {
            set coupon = ##class(AdventDesk.API.Today).SupplierCoupon(suppliers)
            do $$$AssertEquals(coupon.value_"|"_coupon.source_"|"_coupon.%GetTypeOf("kpi"), totals.weekOnTimePct_"|sql|unassigned", "the coupon counts the days by SQL then, and says so")
            do $$$AssertTrue($isobject(coupon.how) && (coupon.how.source [ "SQL over SC_Data.SupplyShipment"), "in how it was counted as well")
        }
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ##class(AdventDesk.Config).Set("deliveryCubeDate", built)

    // No delivery in the last 7 days: the headline is the share over all deliveries, as before
    set totals.weekDeliveries = 0, totals.weekOnTime = 0
    set coupon = ##class(AdventDesk.API.Today).SupplierCoupon(suppliers)
    set answered = $classmethod(kpi, "Value", "SupplierOnTimeDelivery", .allPct)
    do $$$AssertEquals(coupon.value_"|"_coupon.note_"|"_coupon.kpi, $select(answered: allPct, 1: totals.onTimePct)_"|no deliveries in "_suppliers.week.label_"|"_$select(answered: "SupplierOnTimeDelivery", 1: ""), "with no delivery in those days the coupon is the share over all of them")
    do $$$AssertTrue($isobject(coupon.how) && ##class(AdventDesk.API.Today).Agrees(coupon, coupon.how), "and its explanation agrees")
}

/// While the lot cube was built for another day, its KPIs give no value and the
/// screen falls back to SQL instead of showing yesterday's statuses
Method TestStaleLotCubeIsNotUsed()
{
    set built = ##class(AdventDesk.Config).Get("lotCubeDate")
    do ##class(AdventDesk.Config).Set("lotCubeDate", "2000-01-01")
    try {
        do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).LotsAreCurrent(), 0, "the cube is out of date")
        do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Value("InventoryExpired", .value), 0, "no value from a cube of another day")
        do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Value("SupplierOnTimeDelivery", .value), 1, "a KPI on another cube still answers")
        set coupon = ##class(AdventDesk.API.Today).ExpiredCoupon(##class(AdventDesk.API.Lots).WriteoffBody())
        do $$$AssertEquals(coupon.source, "sql", "the coupon is computed by SQL")
        do $$$AssertEquals(coupon.value, ##class(AdventDesk.Core.Lots).Expired().%Size(), "with the right number")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ##class(AdventDesk.Config).Set("lotCubeDate", built)
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).LotsAreCurrent(), 1, "back as it was")
}

}
