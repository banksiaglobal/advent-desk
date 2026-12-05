/// Application settings of Advent Desk, kept in the global ^AdventDesk.Config.
/// The most important one is the application date ("today"): every calculation
/// is made against it, and it defaults to the date of the contest data snapshot.
Class AdventDesk.Config
{

/// Version of the application, reported by GET /meta
Parameter VERSION = "0.1.0";

/// Date of the contest data snapshot
Parameter DEFAULTTODAY = "2026-12-11";

/// Lots expiring within this many days are too close to ship
Parameter DEFAULTSHIPWINDOWDAYS = 21;

/// The CrunchCo warehouse in SC_Data.Location
Parameter DEFAULTWAREHOUSE = "LOC-WARE-001";

ClassMethod Get(name As %String, default As %String = "") As %String
{
    quit $get(^AdventDesk.Config(name), default)
}

ClassMethod Set(name As %String, value As %String) As %Status
{
    set ^AdventDesk.Config(name) = value
    quit $$$OK
}

/// Application date as YYYY-MM-DD
ClassMethod Today() As %String
{
    quit ..Get("today", ..#DEFAULTTODAY)
}

/// Application date in $HOROLOG day format
ClassMethod TodayH() As %Integer
{
    quit $zdateh(..Today(), 3)
}

/// Sets the application date. Accepts YYYY-MM-DD only.
ClassMethod SetToday(date As %String) As %Status
{
    if $zdateh(date, 3, , , , , , , "") = "" {
        quit $$$ERROR($$$GeneralError, "Invalid date '"_date_"', expected YYYY-MM-DD")
    }
    quit ..Set("today", date)
}

ClassMethod ShipWindowDays() As %Integer
{
    quit +..Get("shipWindowDays", ..#DEFAULTSHIPWINDOWDAYS)
}

ClassMethod WarehouseId() As %String
{
    quit ..Get("warehouse", ..#DEFAULTWAREHOUSE)
}

/// On-time share (percent) below which a supplier is "watching"
ClassMethod SupplierWatchingPct() As %Numeric
{
    quit +..Get("supplierWatchingPct", 75)
}

/// On-time share (percent) below which a supplier is "warning"
ClassMethod SupplierWarningPct() As %Numeric
{
    quit +..Get("supplierWarningPct", 50)
}

/// Traffic light for a share where higher is better (on-time deliveries)
ClassMethod RateHigh(pct As %Numeric, watching As %Numeric, warning As %Numeric) As %String
{
    quit $select(pct >= watching: "ok", pct >= warning: "watching", 1: "warning")
}

/// Traffic light for a share where lower is better (late deliveries, lots at risk)
ClassMethod RateLow(pct As %Numeric, watching As %Numeric, warning As %Numeric) As %String
{
    quit $select(pct >= warning: "warning", pct >= watching: "watching", 1: "ok")
}

}
