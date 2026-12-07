/// Tests of GET /advent: 24 windows whose numbers add up to what SC_Data holds.
Class AdventDesk.Test.Advent Extends %UnitTest.TestCase
{

Method TestWindows()
{
    set today = ##class(AdventDesk.Config).Today(), todayH = ##class(AdventDesk.Config).TodayH()
    set body = ##class(AdventDesk.API.Advent).Body()
    do $$$AssertEquals(body.today, today, "the application date")
    do $$$AssertEquals(body.windows.%Size(), 24, "24 windows")

    set year = $extract(today, 1, 4), ok = 1, states = ""
    set iterator = body.windows.%GetIterator()
    while iterator.%GetNext(.index, .window) {
        set date = year_"-12-"_$translate($justify(index + 1, 2), " ", "0")
        set h = $zdateh(date, 3)
        set state = $select(h < todayH: "past", h = todayH: "today", 1: "future")
        if (window.date '= date) || (window.day '= (index + 1)) || (window.weekday '= $zdate(h, 11)) || (window.state '= state) set ok = 0
        set supply = window.supply
        if state = "future" {
            // Nothing has arrived or failed to arrive on a day that has not come
            if (supply.%GetTypeOf("onTime") '= "null") || (supply.%GetTypeOf("late") '= "null") || (supply.%GetTypeOf("missing") '= "null") set ok = 0
        } else {
            // Every shipment due on the day arrived in time, arrived late or is missing
            if (supply.onTime + supply.late + supply.missing) '= supply.due set ok = 0
        }
        if (state = "past") && (supply.%GetTypeOf("likelyLate") '= "null") set ok = 0
        if (supply.due = 0) && (supply.%GetTypeOf("topSupplier") '= "null") set ok = 0
        if (supply.due > 0) && (supply.topSupplier = "") set ok = 0
        // The dot follows the numbers of the window
        set trouble = $select(state = "past": supply.missing, 1: +supply.likelyLate)
        set flag = $select(window.expiring.lots > 0: "expiring", trouble > 0: "supply", 1: "none")
        if window.flag '= flag set ok = 0
        // The items of a window add up to its quantity
        set quantity = 0, items = window.expiring.items.%GetIterator()
        while items.%GetNext(, .item) { set quantity = quantity + item.quantity }
        if quantity '= window.expiring.quantity set ok = 0
        if 'ok {
            do $$$AssertTrue(0, "window "_(index + 1)_" is consistent: "_window.%ToJSON())
            quit
        }
        do $increment(totals("due"), supply.due)
        do $increment(totals("orders"), window.storeOrders.shipping)
        do $increment(totals("lots"), window.expiring.lots)
    }
    do $$$AssertTrue(ok, "every window has its date, state, numbers that add up and the dot they call for")

    // The same totals, counted straight from SC_Data
    set from = year_"-12-01 00:00:00", to = year_"-12-25 00:00:00"
    do $$$AssertEquals(totals("due"), ..Count("SELECT COUNT(*) FROM SC_Data.SupplyShipment WHERE committedTimeOfArrival >= ? AND committedTimeOfArrival < ? AND status IN ('Delivered', 'Shipped')", from, to), "supply shipments due in the 24 days")
    do $$$AssertEquals(totals("orders"), ..Count("SELECT COUNT(*) FROM SC_Data.SalesOrder WHERE committedShipDate >= ? AND committedShipDate < ?", from, to), "store orders shipping in the 24 days")
    do $$$AssertEquals(totals("lots"), ..Count("SELECT COUNT(*) FROM SC_Data.ProductInventory WHERE siteLocationId = '"_##class(AdventDesk.Config).WarehouseId()_"' AND quantity > 0 AND expirationDate >= ? AND expirationDate < ?", from, to), "lots with stock expiring in the 24 days")
}

/// Days of the contest dataset that the daily feed never touches
Method TestDatasetDays()
{
    if $extract(##class(AdventDesk.Config).Today(), 1, 4) '= 2026 {
        do $$$AssertSkipped("the contest dataset is about December 2026")
        quit
    }
    set body = ##class(AdventDesk.API.Advent).Body()
    set window = body.windows.%Get(0)
    do $$$AssertEquals(window.date_" "_window.weekday_" "_window.state, "2026-12-01 Tue past", "December 1")
    do $$$AssertEquals(window.supply.due_" "_window.supply.onTime_" "_window.supply.late, "109 65 44", "its supply shipments")
    do $$$AssertEquals(window.supply.topSupplier, "Prairie Crunch Snacks", "and who sent most of them")
    do $$$AssertEquals(window.storeOrders.shipping_" "_window.storeOrders.value_" "_window.storeOrders.currency, "236 24455.3 USD", "its store orders")
    set window = body.windows.%Get(1)
    // One shipment of December 2 was still on the road on the 11th, the day of the snapshot;
    // the feed of the days after it brings it in late
    do $$$AssertEquals(window.supply.due_" "_window.supply.onTime, "153 84", "December 2")
    do $$$AssertEquals(window.supply.late + window.supply.missing, 69, "the rest came late or has not come")
}

/// The humidity of a window is the daily average of the readings, where there are any
Method TestHumidity()
{
    if (##class(AdventDesk.Setup.OwnDataset).KnownDir() = "") || ($extract(##class(AdventDesk.Config).Today(), 1, 4) '= 2026) {
        do $$$AssertSkipped("needs the own dataset, which is about 2026")
        quit
    }
    set body = ##class(AdventDesk.API.Advent).Body()
    do $$$AssertEquals(body.windows.%Get(4).humidityPct, 93, "December 5, the dampest day of the history")
    do $$$AssertEquals(body.windows.%Get(1).humidityPct, 82, "December 2")
}

Method Count(sql As %String, args...) As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit -1
    quit +rs.%GetData(1)
}

}
