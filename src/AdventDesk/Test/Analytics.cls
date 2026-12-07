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

    set today = ##class(AdventDesk.Config).TodayH(), window = ##class(AdventDesk.Config).ShipWindowDays()
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).LotStatus(10, $zdate(today - 1, 3)_" 12:00:00"), "Expired", "expired yesterday")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).LotStatus(10, $zdate(today + window - 1, 3)), "Too close to ship", "last day inside the ship window")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).LotStatus(10, $zdate(today + window, 3)), "Shippable", "first day outside it")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).LotStatus(0, $zdate(today - 1, 3)), "Empty", "nothing left: written off or sold")
}

/// SCO has the seven KPIs, on the cubes they are meant for
Method TestKpisAreInSco()
{
    set expected("SupplierOnTimeDelivery") = "AdventDeskDeliveries"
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
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Definitions().%Size(), 8, "and these are all we define")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Threshold("SupplierOnTimeDelivery", "watching", 1), ##class(AdventDesk.Analytics.Kpi).Definition("SupplierOnTimeDelivery").watchingThreshold, "thresholds are read from SCO")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Threshold("NoSuchKpi", "warning", 42), 42, "the default for a KPI SCO does not have")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Value("NoSuchKpi", .value), 0, "no value for it either")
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

/// The Today screen shows the KPI numbers and says where they come from
Method TestTodayReadsTheKpis()
{
    set expected("SUP") = "SupplierOnTimeDelivery", expected("LOT") = "InventoryExpiringSoon"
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
