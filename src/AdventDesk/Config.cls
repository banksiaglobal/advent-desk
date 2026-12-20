/// Application settings of Advent Desk, kept in the global ^AdventDesk.Config.
/// The most important one is the application date ("today"): every calculation
/// is made against it. It follows the server clock, but never goes back before the
/// last day the data covers: the contest dataset ends on the snapshot date, and the
/// daily feed (AdventDesk.Feed.Daily) adds one day at a time after it.
/// The date can be frozen, for tests and for recording a demo.
///
/// One request can look ahead (GET ...?today=YYYY-MM-DD): for that request the
/// application date is a later day, and nothing is stored. See StartPreview().
Class AdventDesk.Config
{

/// Version of the application, reported by GET /meta
Parameter VERSION = "0.1.2";

/// Last day of the contest dataset: the latest date anything happened in it
Parameter SNAPSHOTDATE = "2026-12-11";

/// Lots expiring within this many days are too close to ship
Parameter DEFAULTSHIPWINDOWDAYS = 21;

/// The CrunchCo warehouse in SC_Data.Location
Parameter DEFAULTWAREHOUSE = "LOC-WARE-001";

/// Average relative humidity of a day (percent) above which the day counts as damp
Parameter DEFAULTHUMIDITYTHRESHOLD = 80;

/// How many days ahead of the application date a request may look
Parameter PREVIEWDAYS = 30;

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
    quit $zdate(..TodayH(), 3)
}

/// Application date in $HOROLOG day format: the frozen date when there is one,
/// the server date otherwise, and in both cases not earlier than the data goes and
/// not later than Christmas Eve of the season (see Resolve()).
/// For a request that looks ahead, the day it looks at.
ClassMethod TodayH() As %Integer
{
    if $get(%AdventDeskPreview) '= "" quit %AdventDeskPreview
    quit ..ActualTodayH()
}

/// The application date itself, whatever day a request looks at
ClassMethod ActualTodayH() As %Integer
{
    quit ..Resolve(..Get("today"), +$horolog, ..DataEndH())
}

/// Has this process look at a later day until EndPreview(): TodayH() and everything
/// computed from it answer for that day, with the data as it is now. Nothing is
/// stored: the date lives in a variable of the process, and the REST dispatcher
/// ends the preview with the request (AdventDesk.API.Dispatch).
/// date is YYYY-MM-DD, from the application date to PREVIEWDAYS days after it; the
/// application date itself is no preview. The desk does not look back: what was
/// written off, delivered and shipped since an earlier day cannot be taken away.
ClassMethod StartPreview(date As %String) As %Status
{
    do ..EndPreview()
    set h = $select(date ? 4N1"-"2N1"-"2N: $zdateh(date, 3, , , , , , , ""), 1: "")
    if h = "" quit $$$ERROR($$$GeneralError, "'"_date_"' is not a date, expected YYYY-MM-DD")
    set todayH = ..ActualTodayH()
    if (h < todayH) || (h > (todayH + ..#PREVIEWDAYS)) quit $$$ERROR($$$GeneralError, "The desk can look ahead from "_$zdate(todayH, 3)_" to "_$zdate(todayH + ..#PREVIEWDAYS, 3)_", not at "_date)
    if h > todayH set %AdventDeskPreview = h
    quit $$$OK
}

ClassMethod EndPreview()
{
    kill %AdventDeskPreview
}

/// True while this process looks at a later day
ClassMethod Preview() As %Boolean
{
    quit $get(%AdventDeskPreview) '= ""
}

/// The rule behind TodayH(), separated so that it can be tested with any clock.
/// The season of the desk ends on Christmas Eve: after it the desk stays on that
/// day, with the clock and with a frozen date alike, so that it does not count down
/// to the Christmas Eve of next year. Days that were written are never hidden.
ClassMethod Resolve(frozen As %String, clockH As %Integer, dataEndH As %Integer) As %Integer
{
    set day = $select(frozen = "": clockH, 1: $zdateh(frozen, 3, , , , , , , clockH))
    set seasonEndH = ..SeasonEndH()
    if day > seasonEndH set day = seasonEndH
    quit $select(day < dataEndH: dataEndH, 1: day)
}

/// Last day of the season the dataset is about: Christmas Eve of its year
ClassMethod SeasonEndH() As %Integer
{
    quit $zdateh($extract(..#SNAPSHOTDATE, 1, 4)_"-12-24", 3)
}

/// "frozen" when the application date is fixed, "live" when it follows the server
/// clock, "preview" for a request that looks at a later day
ClassMethod Clock() As %String
{
    quit $select(..Preview(): "preview", ..Get("today") = "": "live", 1: "frozen")
}

/// Last day the data covers: the snapshot date, or the last day the daily feed generated
ClassMethod DataEndH() As %Integer
{
    set snapshot = $zdateh(..#SNAPSHOTDATE, 3)
    set last = +$get(^AdventDesk.Feed("lastDay"))
    quit $select(last > snapshot: last, 1: snapshot)
}

/// Freezes the application date at YYYY-MM-DD. An empty date lets it follow the clock again.
ClassMethod SetToday(date As %String) As %Status
{
    if date = "" {
        kill ^AdventDesk.Config("today")
        quit $$$OK
    }
    if $zdateh(date, 3, , , , , , , "") = "" {
        quit $$$ERROR($$$GeneralError, "Invalid date '"_date_"', expected YYYY-MM-DD")
    }
    quit ..Set("today", date)
}

/// The Christmas Eve the desk counts down to: this year's, or next year's once it has passed
ClassMethod ChristmasEve(today As %String = "") As %String
{
    if today = "" set today = ..Today()
    set eve = $extract(today, 1, 4)_"-12-24"
    quit $select(today ] eve: ($extract(today, 1, 4) + 1)_"-12-24", 1: eve)
}

ClassMethod ShipWindowDays() As %Integer
{
    quit +..Get("shipWindowDays", ..#DEFAULTSHIPWINDOWDAYS)
}

ClassMethod WarehouseId() As %String
{
    quit ..Get("warehouse", ..#DEFAULTWAREHOUSE)
}

/// Average humidity of a day (percent) above which the day is damp: the warning
/// threshold of the SCO Business KPI WarehouseHumidityHigh, 80 until SCO has it.
/// PUT /humidity/threshold changes it there.
ClassMethod HumidityThreshold() As %Integer
{
    quit ##class(AdventDesk.Analytics.Kpi).Threshold(##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI, "warning", +..Get("humidityThreshold", ..#DEFAULTHUMIDITYTHRESHOLD)) \ 1
}

/// Above this the humidity is worth watching: the watching threshold of the same KPI
ClassMethod HumidityWatching() As %Integer
{
    quit ##class(AdventDesk.Analytics.Kpi).Threshold(##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI, "watching", ..HumidityThreshold() - ##class(AdventDesk.Analytics.Kpi).#HUMIDITYWATCHGAP) \ 1
}

/// On-time share (percent) below which a supplier is "watching": the watching
/// threshold of the SCO Business KPI SupplierOnTimeDelivery, 75 until SCO has it
ClassMethod SupplierWatchingPct() As %Numeric
{
    quit ##class(AdventDesk.Analytics.Kpi).Threshold("SupplierOnTimeDelivery", "watching", +..Get("supplierWatchingPct", 75))
}

/// On-time share (percent) below which a supplier is "warning": the warning
/// threshold of the same KPI, 50 until SCO has it
ClassMethod SupplierWarningPct() As %Numeric
{
    quit ##class(AdventDesk.Analytics.Kpi).Threshold("SupplierOnTimeDelivery", "warning", +..Get("supplierWarningPct", 50))
}

/// On-time share (percent) of the reported week below which a supplier is on the
/// naughty list: SCO raises an issue about it (KPI SuppliersOnNaughtyList).
/// The setting supplierNaughtyPct, 10 unless it is set.
ClassMethod SupplierNaughtyPct() As %Numeric
{
    quit +..Get("supplierNaughtyPct", 10)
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
