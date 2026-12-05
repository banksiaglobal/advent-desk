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
