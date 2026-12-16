/// Tests of the contest checklist (AdventDesk.API.Contest). They read the stack
/// and write nothing.
Class AdventDesk.Test.Contest Extends %UnitTest.TestCase
{

/// Four tasks in the order of the statement, each in the shape of the contract
Method TestShape()
{
    set body = ##class(AdventDesk.API.Contest).Body()
    do $$$AssertEquals(body.today, ##class(AdventDesk.Config).Today(), "of today")
    do $$$AssertTrue(body.contest.url ? 1"https://community.intersystems.com/post/"1.E, "the statement: "_body.contest.url)
    do $$$AssertEquals(body.tasks.%Size(), 4, "four tasks")
    do $$$AssertEquals(body.total, 4, "total")
    set ids = "", titles = "", done = 0
    set iterator = body.tasks.%GetIterator()
    while iterator.%GetNext(.index, .task) {
        set ids = ids_" "_task.id, titles = titles_task.title_"|", done = done + task.ok
        do $$$AssertEquals(task.number, index + 1, task.id_" is task "_(index + 1))
        do $$$AssertEquals(task.%GetTypeOf("ok"), "boolean", task.id_": ok is a boolean")
        do $$$AssertTrue((task.value '= "") && (task.evidence '= "") && (task.asks '= ""), task.id_": "_task.value)
        do $$$AssertTrue($listfind($listbuild("today", "suppliers", "lots", "writeoff", "humidity", "stores", "issues", "baskets", "advent"), task.target) > 0, task.id_" leads to a screen: "_task.target)
        do $$$AssertEquals(task.%GetTypeOf("params"), "object", task.id_": params is an object")
        do $$$AssertTrue(task.readme ? 1"#"1.(1L,1N,1"-"), task.id_": an anchor of the README: "_task.readme)
    }
    do $$$AssertEquals(ids, " supplier-kpi next-lot humidity-alerts dashboard", "the tasks of the statement")
    do $$$AssertEquals(titles, "Supplier Performance KPI|Next-Expiring Lot API|Humidity Alerts|Warehouse Dashboard|", "under their titles")
    do $$$AssertEquals(body.done, done, "done counts the tasks that are ok: "_done)
}

/// A figure of the checklist is the figure of the screen it leads to
Method TestFiguresAreTheScreens()
{
    set today = ##class(AdventDesk.API.Today).Body()
    set iterator = today.coupons.%GetIterator()
    while iterator.%GetNext(.index, .coupon) { set coupons(coupon.code) = coupon }
    set body = ##class(AdventDesk.API.Contest).Body()
    set suppliers = body.tasks.%Get(0), lot = body.tasks.%Get(1), humidity = body.tasks.%Get(2), dashboard = body.tasks.%Get(3)

    // Task 1: the share over all deliveries, the KPI SupplierOnTimeDelivery. The coupon
    // "Suppliers on time" has the last 7 days as its headline and this share in its note
    set list = ##class(AdventDesk.API.Suppliers).ListBody()
    set answered = ##class(AdventDesk.Analytics.Kpi).Value("SupplierOnTimeDelivery", .allPct)
    if 'answered set allPct = list.totals.onTimePct
    do $$$AssertEquals($piece(suppliers.value, " "), $fnumber(allPct, "", 1)_"%", "the supplier figure is the share over all deliveries: "_suppliers.value)
    if list.totals.weekDeliveries > 0 {
        do $$$AssertTrue(coupons("SUP").note [ ("; "_$piece(suppliers.value, " ")_" of all deliveries since "), "which the note of the coupon has: "_coupons("SUP").note)
    } else {
        do $$$AssertEquals(coupons("SUP").display, $piece(suppliers.value, " "), "and the coupon itself while nothing was delivered in the last 7 days")
    }
    if suppliers.ok do $$$AssertTrue(suppliers.evidence [ "SCO Business KPI SupplierOnTimeDelivery", suppliers.evidence)
    // The statement speaks of purchase orders and supply shipments: a KPI for each,
    // and the figure of the orders is the one of the Suppliers screen
    if suppliers.ok do $$$AssertTrue(suppliers.evidence [ ("SCO Business KPI PurchaseOrdersOnTime on the cube AdventDeskPurchaseOrders: "_$fnumber(list.totals.ordersOnTime, ",")_" of "_$fnumber(list.totals.orders, ",")_" closed purchase orders"), "the purchase orders are a KPI too: "_suppliers.evidence)
    do $$$AssertEquals(suppliers.ok, answered && (list.orderKpi.source = "sco-kpi"), "ok needs SCO to answer for both")
    if list.totals.orders > 0 do $$$AssertTrue(suppliers.value [ (", "_$fnumber(list.totals.ordersOnTimePct, "", 1)_"% of "_$fnumber(list.totals.orders, ",")_" purchase orders;"), "the orders of the Suppliers screen: "_suppliers.value)

    // Task 2: what GET /lots/next answers for the item the task leads to
    if lot.ok {
        set next = ##class(AdventDesk.Core.Lots).Next(lot.params.item)
        do $$$AssertTrue($isobject(next) && (lot.value [ ("pack "_next.lotCode_",")), "the lot is the one of /lots/next for "_lot.params.item_": "_lot.value)
    } else {
        do $$$AssertEquals(lot.params.%Size(), 0, "no lot, no item to lead to")
    }

    // Task 3: the forecast of the Humidity screen
    set forecast = ##class(AdventDesk.API.Humidity).ForecastBody()
    if forecast.forecast.%Size() > 0 {
        do $$$AssertEquals($piece(humidity.value, " "), forecast.peak.humidityPct_"%", "the peak of the forecast: "_humidity.value)
        do $$$AssertTrue(humidity.value [ ("; "_forecast.daysAbove_" damp day"), "and its damp days")
    } else {
        do $$$AssertEquals(humidity.ok, 0, "no forecast, not ok")
    }

    // Task 4: the coupons of lots and stores, and the revenue of the Today screen
    set revenue = 0
    set iterator = today.revenueByBasket.%GetIterator()
    while iterator.%GetNext(.index, .row) { set revenue = revenue + row.revenue }
    do $$$AssertTrue(dashboard.value [ ($fnumber(coupons("LOT").value, ",")_" of "_$fnumber(coupons("LOT").total, ",")_" lots expiring"), "the lots of the coupon: "_dashboard.value)
    do $$$AssertTrue(dashboard.value [ (", "_coupons("STR").display_" late store deliveries"), "the late deliveries of the coupon")
    do $$$AssertTrue(dashboard.value [ ("$"_$fnumber(revenue, ",")_" revenue over "_today.revenueByBasket.%Size()_" basket"), "the revenue of the screen")
    do $$$AssertEquals(today.revenueSource.source, "sco-kpi", "revenue by basket is read from SCO")
    do $$$AssertTrue(dashboard.evidence [ "the SCO Business KPI RevenueByBasket on the SCO cube SalesOrderLineCube", "and the task names the KPI: "_dashboard.evidence)
}

/// ok is computed, not written: when SCO has no answer for the humidity KPI the
/// task is not ok and says why. A later day is such a case, the cube is of today.
Method TestOkIsComputed()
{
    set todayH = ##class(AdventDesk.Config).TodayH()
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Config).StartPreview($zdate(todayH + 1, 3)), "tomorrow")
        do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Value(##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI, .value), 0, "SCO has no humidity KPI for tomorrow")
        set task = ##class(AdventDesk.API.Contest).Humidity()
        do $$$AssertEquals(task.ok, 0, "so the humidity task is not ok")
        do $$$AssertTrue(task.evidence [ "has no answer right now", "and says why: "_task.evidence)
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error")
    }
    do ##class(AdventDesk.Config).EndPreview()
}

}
