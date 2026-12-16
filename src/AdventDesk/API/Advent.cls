/// GET /advent: the advent calendar, one window per day of December 1 to 24 of
/// the year of the application date. A window says what the day means for the
/// warehouse: stock that expires, supply shipments that are due, store orders that
/// ship, and the humidity when it is known.
Class AdventDesk.API.Advent Extends AdventDesk.API.Base
{

ClassMethod Get() As %Status
{
    quit ..Send(..Body())
}

ClassMethod Body() As %DynamicObject
{
    set today = ##class(AdventDesk.Config).Today()
    set todayH = ##class(AdventDesk.Config).TodayH()
    set firstH = $zdateh($extract(today, 1, 4)_"-12-01", 3), lastH = firstH + 23

    do ..Expiring(firstH, lastH, .expiring)
    do ..Supply(firstH, lastH, todayH, .supply)
    do ..StoreOrders(firstH, lastH, .orders)
    do ..Humidity(.humidity)

    set body = {"today": (today)}
    set body.windows = []
    for h = firstH:1:lastH {
        set state = $select(h < todayH: "past", h = todayH: "today", 1: "future")
        set window = {"date": (##class(AdventDesk.Core.Dates).ToISO(h))}
        do window.%Set("day", h - firstH + 1, "number")
        set window.weekday = $zdate(h, 11)
        set window.state = state

        set window.expiring = ..ExpiringObject(.expiring, h)
        set window.supply = ..SupplyObject(.supply, h, state)
        set window.storeOrders = {}
        do window.storeOrders.%Set("shipping", +$get(orders(h, "count")), "number")
        do window.storeOrders.%Set("value", +$fnumber(+$get(orders(h, "value")), "", 2), "number")
        set window.storeOrders.currency = $get(orders(h, "currency"), "USD")
        if $data(humidity(h)) { do window.%Set("humidityPct", humidity(h), "number") } else { do window.%Set("humidityPct", "", "null") }

        // Stock that expires comes first: it cannot wait. A past day keeps its
        // dot for as long as the expired stock is on the shelf.
        set trouble = $select(state = "past": +$get(supply(h, "missing")), 1: +$get(supply(h, "likelyLate")))
        set window.flag = $select(+$get(expiring(h, "lots")) > 0: "expiring", trouble > 0: "supply", 1: "none")
        do body.windows.%Push(window)
    }
    quit body
}

/// Lots with stock at the warehouse by expiration day:
/// expiring(h, "lots" | "quantity"), expiring(h, "items", item) = quantity
ClassMethod Expiring(firstH As %Integer, lastH As %Integer, Output expiring)
{
    kill expiring
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, quantity, expirationDate FROM SC_Data.ProductInventory WHERE siteLocationId = ? AND quantity > 0", ##class(AdventDesk.Config).WarehouseId())
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set h = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("expirationDate"))
        continue:(h="")||(h<firstH)||(h>lastH)
        do $increment(expiring(h, "lots"))
        do $increment(expiring(h, "quantity"), +rs.%Get("quantity"))
        do $increment(expiring(h, "items", rs.%Get("productId")), +rs.%Get("quantity"))
    }
}

ClassMethod ExpiringObject(ByRef expiring, h As %Integer) As %DynamicObject
{
    set object = {}
    do object.%Set("lots", +$get(expiring(h, "lots")), "number")
    do object.%Set("quantity", +$get(expiring(h, "quantity")), "number")
    set object.items = []
    // Largest quantity first
    set item = ""
    for {
        set item = $order(expiring(h, "items", item), 1, quantity)
        quit:item=""
        set sorted(-quantity, item) = quantity
    }
    quit:'$data(sorted) object
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .names)
    set key = ""
    for {
        set key = $order(sorted(key))
        quit:key=""
        set item = ""
        for {
            set item = $order(sorted(key, item), 1, quantity)
            quit:item=""
            set entry = {"item": (item), "itemName": ($get(names($zconvert(item, "U")), item))}
            do entry.%Set("quantity", quantity, "number")
            do object.items.%Push(entry)
        }
    }
    quit object
}

/// Supply shipments by the day they were committed to arrive:
/// supply(h, "due" | "onTime" | "late" | "missing" | "likelyLate"),
/// supply(h, "suppliers", supplierId) = shipments.
/// missing is a shipment that has not arrived; likelyLate is one of those that
/// the model gives the chance of the likely-late line or more of arriving late.
/// supply("scored") says whether the late-delivery model is there.
ClassMethod Supply(firstH As %Integer, lastH As %Integer, todayH As %Integer, Output supply)
{
    kill supply
    set supply("scored") = $isobject(##class(AdventDesk.ML.LateDelivery).Model())
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, status, actualTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set h = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        continue:(h="")||(h<firstH)||(h>lastH)
        set status = $zconvert(rs.%Get("status"), "U")
        continue:(status'="DELIVERED")&&(status'="SHIPPED")
        do $increment(supply(h, "due"))
        if rs.%Get("supplierId") '= "" do $increment(supply(h, "suppliers", rs.%Get("supplierId")))
        if status = "DELIVERED" {
            set arrived = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival"))
            if (arrived '= "") && (arrived > h) { do $increment(supply(h, "late")) } else { do $increment(supply(h, "onTime")) }
        } else {
            do $increment(supply(h, "missing"))
            if supply("scored") && (h >= todayH) && (##class(AdventDesk.ML.LateDelivery).ChancePct(rs.%Get("uid")) >= ##class(AdventDesk.ML.LateDelivery).LikelyLatePct()) do $increment(supply(h, "likelyLate"))
        }
    }
}

/// A past day says how its shipments arrived; today and the days ahead say how
/// many of the shipments still on the road are likely to be late.
ClassMethod SupplyObject(ByRef supply, h As %Integer, state As %String) As %DynamicObject
{
    set object = {}
    do object.%Set("due", +$get(supply(h, "due")), "number")
    if state = "future" {
        for key = "onTime", "late", "missing" { do object.%Set(key, "", "null") }
    } else {
        for key = "onTime", "late", "missing" { do object.%Set(key, +$get(supply(h, key)), "number") }
    }

    // The supplier with the most shipments due, the first by id on a tie
    set top = "", most = 0, supplier = ""
    for {
        set supplier = $order(supply(h, "suppliers", supplier), 1, count)
        quit:supplier=""
        if count > most set most = count, top = supplier
    }
    if top = "" {
        do object.%Set("topSupplier", "", "null")
    } else {
        do ##class(AdventDesk.API.Shipments).Names("SC_Data.Supplier", .names)
        set object.topSupplier = $get(names($zconvert(top, "U")), top)
    }

    if (state = "past") || '$get(supply("scored")) {
        do object.%Set("likelyLate", "", "null")
    } else {
        do object.%Set("likelyLate", +$get(supply(h, "likelyLate")), "number")
    }
    quit object
}

/// Store orders by the day they are committed to ship:
/// orders(h, "count" | "value" | "currency")
ClassMethod StoreOrders(firstH As %Integer, lastH As %Integer, Output orders)
{
    kill orders
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT committedShipDate, orderValue, orderCurrency FROM SC_Data.SalesOrder WHERE committedShipDate >= ? AND committedShipDate < ?", ##class(AdventDesk.Core.Dates).ToISO(firstH)_" 00:00:00", ##class(AdventDesk.Core.Dates).ToISO(lastH + 1)_" 00:00:00")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set h = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedShipDate"))
        continue:h=""
        do $increment(orders(h, "count"))
        do $increment(orders(h, "value"), +rs.%Get("orderValue"))
        if rs.%Get("orderCurrency") '= "" set orders(h, "currency") = rs.%Get("orderCurrency")
    }
}

/// Average humidity at the warehouse by day: what it was where the history has
/// readings, what the forecast says for the days it covers.
/// humidity(h) = whole percentage
ClassMethod Humidity(Output humidity)
{
    kill humidity
    set warehouse = ##class(AdventDesk.Config).WarehouseId()
    do ##class(AdventDesk.Weather.Forecast).Days(warehouse, ##class(AdventDesk.Weather.Forecast).Scenario(), 0, 99999999, .forecast)
    set h = ""
    for {
        set h = $order(forecast(h))
        quit:h=""
        set humidity(h) = ##class(AdventDesk.Weather.Forecast).Pct(forecast(h, "humidity"))
    }
    do ##class(AdventDesk.API.Humidity).Days(warehouse, .day)
    set h = ""
    for {
        set h = $order(day(h))
        quit:h=""
        set humidity(h) = ##class(AdventDesk.API.Humidity).DayPct(.day, h)
    }
}

}
