/// Values the Advent Desk cubes compute for a record. They are the same rules the
/// REST API uses, so a number on a cube and a number in the API never disagree.
Class AdventDesk.Analytics.Facts
{

/// A supply shipment against its committed delivery date, by day:
/// "On time", "Late", or "On the road" while it has not been delivered.
ClassMethod Punctuality(status As %String, committed As %String, arrived As %String) As %String
{
    if $zconvert(status, "U") '= "DELIVERED" quit "On the road"
    set arrivedH = ##class(AdventDesk.Core.Dates).ToH(arrived), committedH = ##class(AdventDesk.Core.Dates).ToH(committed)
    if (arrivedH = "") || (committedH = "") quit "On the road"
    quit $select(arrivedH <= committedH: "On time", 1: "Late")
}

/// Days a delivery arrived after its committed day, 0 when it was on time
ClassMethod DaysLate(committed As %String, arrived As %String) As %Integer
{
    set arrivedH = ##class(AdventDesk.Core.Dates).ToH(arrived), committedH = ##class(AdventDesk.Core.Dates).ToH(committed)
    if (arrivedH = "") || (committedH = "") || (arrivedH <= committedH) quit 0
    quit arrivedH - committedH
}

/// The Monday of the week a shipment was delivered in, YYYY-MM-DD. "" until it is delivered.
ClassMethod DeliveryWeek(status As %String, arrived As %String) As %String
{
    if $zconvert(status, "U") '= "DELIVERED" quit ""
    set arrivedH = ##class(AdventDesk.Core.Dates).ToH(arrived)
    if arrivedH = "" quit ""
    quit ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Core.Dates).WeekStart(arrivedH))
}

/// Whether a delivery is inside the days the supplier numbers are reported on
/// (AdventDesk.Core.Dates.ReportWeek(), the last 7 days up to the application
/// date): "Last 7 days" or "Earlier". It depends on the application date, so the
/// delivery cube is built again when the date moves, as the lot cube is.
ClassMethod DeliveryWindow(status As %String, arrived As %String) As %String
{
    if $zconvert(status, "U") '= "DELIVERED" quit ""
    set arrivedH = ##class(AdventDesk.Core.Dates).ToH(arrived)
    if arrivedH = "" quit ""
    do ##class(AdventDesk.Core.Dates).ReportWeek(##class(AdventDesk.Config).TodayH(), .from, .to)
    quit $select((arrivedH >= from) && (arrivedH <= to): "Last 7 days", 1: "Earlier")
}

/// How a purchase order was delivered, by the supply shipments that carried it:
/// "On time" when every one of them arrived on or before its committed day, "Late"
/// when at least one arrived after it, "Not delivered" while a shipment of the order
/// is on the road or the order has none. The purchase orders of SC_Data carry no
/// committed date of their own (only requested ones), so the promise is the one of
/// each shipment: the rule of Punctuality(), order by order.
ClassMethod OrderPunctuality(orderId As %String) As %String
{
    quit $list(..OrderDelivery(orderId), 1)
}

/// The Monday of the week the last shipment of a purchase order arrived in, the
/// week the order was complete. "" until it is.
ClassMethod OrderWeek(orderId As %String) As %String
{
    set last = $list(..OrderDelivery(orderId), 2)
    quit $select(last = "": "", 1: ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Core.Dates).WeekStart(last)))
}

/// "Delivered" or "Not delivered": the base of the percentage KPI over the orders
ClassMethod OrderStatus(orderId As %String) As %String
{
    quit $select($list(..OrderDelivery(orderId), 1) = "Not delivered": "Not delivered", 1: "Delivered")
}

/// $listbuild(punctuality, day of the last arrival, supply shipments, late ones)
/// of a purchase order. The cube asks three times for the same order, so the
/// last answer is kept for the process.
ClassMethod OrderDelivery(orderId As %String) As %List
{
    if orderId = "" quit $listbuild("Not delivered", "", 0, 0)
    if $get(%AdventDeskOrder("id")) = orderId quit %AdventDeskOrder("delivery")
    set (shipments, late, waiting) = 0, last = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status, actualTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid IN (SELECT supplyShipmentId FROM SC_Data.SupplyShipmentLine WHERE purchaseOrderId = ?)", orderId)
    if rs.%SQLCODE < 0 quit $listbuild("Not delivered", "", 0, 0)
    while rs.%Next() {
        do ..CountShipment(rs.%Get("status"), rs.%Get("committedTimeOfArrival"), rs.%Get("actualTimeOfArrival"), .shipments, .late, .waiting, .last)
    }
    set delivery = $listbuild(..OrderVerdict(shipments, late, waiting), last, shipments, late)
    set %AdventDeskOrder("id") = orderId, %AdventDeskOrder("delivery") = delivery
    quit delivery
}

/// Adds one supply shipment to the counters of its purchase order
ClassMethod CountShipment(status As %String, committed As %String, arrived As %String, ByRef shipments As %Integer, ByRef late As %Integer, ByRef waiting As %Integer, ByRef last As %Integer)
{
    set shipments = shipments + 1
    set punctuality = ..Punctuality(status, committed, arrived)
    if punctuality = "On the road" set waiting = waiting + 1 quit
    if punctuality = "Late" set late = late + 1
    set arrivedH = ##class(AdventDesk.Core.Dates).ToH(arrived)
    if (last = "") || (arrivedH > last) set last = arrivedH
}

/// The verdict on a purchase order from the counters of its supply shipments
ClassMethod OrderVerdict(shipments As %Integer, late As %Integer, waiting As %Integer) As %String
{
    if (shipments = 0) || (waiting > 0) quit "Not delivered"
    quit $select(late > 0: "Late", 1: "On time")
}

/// A lot against the application date and the ship window:
/// "Empty", "Expired", "Too close to ship" or "Shippable".
/// It depends on the date, so the lot cube is built again when the date changes.
ClassMethod LotStatus(quantity As %Numeric, expiration As %String) As %String
{
    set status = ##class(AdventDesk.Core.Lots).Status(quantity, ##class(AdventDesk.Core.Dates).ToH(expiration), ##class(AdventDesk.Config).TodayH(), ##class(AdventDesk.Config).ShipWindowDays())
    quit $case(status, "empty": "Empty", "expired": "Expired", "too-close": "Too close to ship", : "Shippable")
}

/// Whether a lot has stock: "In stock" or "Empty". The row of a lot that was
/// packed out or written off stays in SC_Data.ProductInventory with quantity 0;
/// it is no lot on the shelves, and a share of the lots is of those with stock.
ClassMethod LotStock(quantity As %Numeric) As %String
{
    quit $select(+quantity > 0: "In stock", 1: "Empty")
}

/// A day of the humidity forecast on the application date: "Damp" or "Normal" for
/// a day the desk looks ahead to, "Later", "Past", or "Not in use" for a day of the
/// scenario that is not shown. It depends on the date, the threshold and the
/// scenario, so the humidity cube is built again when one of them changes.
ClassMethod Outlook(date As %String, humidity As %Numeric, scenario As %String) As %String
{
    quit $case(..DayOutlook(date, humidity, scenario), "damp": "Damp", "normal": "Normal", "later": "Later", "past": "Past", : "Not in use")
}

/// The average humidity of a day the desk looks ahead to, as a whole percentage.
/// "" for any other day, so the highest value over the cube is the peak ahead.
ClassMethod HumidityAhead(date As %String, humidity As %Numeric, scenario As %String) As %Numeric
{
    set outlook = ..DayOutlook(date, humidity, scenario)
    quit $select((outlook = "damp") || (outlook = "normal"): ##class(AdventDesk.Weather.Forecast).Pct(humidity), 1: "")
}

ClassMethod DayOutlook(date As %String, humidity As %Numeric, scenario As %String) As %String [ Private ]
{
    quit ##class(AdventDesk.Weather.Forecast).Outlook(##class(AdventDesk.Core.Dates).ToH(date), humidity, scenario, ##class(AdventDesk.Config).TodayH(), ##class(AdventDesk.Config).HumidityThreshold(), ##class(AdventDesk.Weather.Forecast).Scenario())
}

/// How a supplier stands in the reported days (the last 7, AdventDesk.Core.Dates.
/// ReportWeek()), by the share of its deliveries of those days that arrived on
/// time: "Naughty list", "Warning", "Watching", "On time", "Too few deliveries"
/// for a supplier with fewer deliveries in them than it takes to judge it
/// (AdventDesk.API.Suppliers.Judged()), or "No deliveries". The same counting and
/// the same rule as GET /suppliers. It depends on the date and on the deliveries,
/// so the supplier cube is built again every night.
ClassMethod SupplierWeek(supplierId As %String) As %String
{
    do ##class(AdventDesk.Core.Dates).ReportWeek(##class(AdventDesk.Config).TodayH(), .weekStart, .weekEnd)
    set (deliveries, onTime) = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT actualTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE supplierId = ? AND status = 'Delivered'", supplierId)
    if rs.%SQLCODE < 0 quit "No deliveries"
    while rs.%Next() {
        set arrived = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival")), committed = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        continue:(arrived="")||(committed="")||(arrived<weekStart)||(arrived>weekEnd)
        set deliveries = deliveries + 1
        if arrived <= committed set onTime = onTime + 1
    }
    if deliveries = 0 quit "No deliveries"
    if '##class(AdventDesk.API.Suppliers).Judged(deliveries) quit "Too few deliveries"
    set pct = ##class(AdventDesk.Core.Dates).Pct(onTime, deliveries)
    if ##class(AdventDesk.API.Suppliers).Naughty(deliveries, pct) quit "Naughty list"
    quit $case(##class(AdventDesk.Config).RateHigh(pct, ##class(AdventDesk.Config).SupplierWatchingPct(), ##class(AdventDesk.Config).SupplierWarningPct()), "warning": "Warning", "watching": "Watching", : "On time")
}

/// Name of a supplier, the id when it has none
ClassMethod SupplierName(id As %String) As %String
{
    if id = "" quit ""
    set name = ""
    &sql(SELECT name INTO :name FROM SC_Data.Supplier WHERE uid = :id)
    quit $select((SQLCODE = 0) && (name '= ""): name, 1: id)
}

/// Name of a product, the id when it has none
ClassMethod ProductName(id As %String) As %String
{
    if id = "" quit ""
    set name = ""
    &sql(SELECT name INTO :name FROM SC_Data.Product WHERE uid = :id)
    quit $select((SQLCODE = 0) && (name '= ""): name, 1: id)
}

}
