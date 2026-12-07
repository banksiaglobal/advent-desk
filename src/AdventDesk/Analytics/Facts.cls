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

/// A lot against the application date and the ship window:
/// "Empty", "Expired", "Too close to ship" or "Shippable".
/// It depends on the date, so the lot cube is built again when the date changes.
ClassMethod LotStatus(quantity As %Numeric, expiration As %String) As %String
{
    set status = ##class(AdventDesk.Core.Lots).Status(quantity, ##class(AdventDesk.Core.Dates).ToH(expiration), ##class(AdventDesk.Config).TodayH(), ##class(AdventDesk.Config).ShipWindowDays())
    quit $case(status, "empty": "Empty", "expired": "Expired", "too-close": "Too close to ship", : "Shippable")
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

/// How a supplier stands in the reported week, by the share of its deliveries of
/// that week that arrived on time: "Naughty list", "Warning", "Watching",
/// "On time", or "No deliveries". The same counting as GET /suppliers. It depends
/// on the date and on the deliveries, so the supplier cube is built again every night.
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
