/// Date helpers shared by every calculation. Dates travel through the code as
/// $HOROLOG day numbers and leave the API as YYYY-MM-DD.
Class AdventDesk.Core.Dates
{

Parameter MONTHS = "Jan,Feb,Mar,Apr,May,Jun,Jul,Aug,Sep,Oct,Nov,Dec";

/// Day number of a date or a timestamp. Accepts YYYY-MM-DD, "YYYY-MM-DD hh:mm:ss",
/// ISO 8601 with T, or a day number. Returns "" for an empty or invalid value.
ClassMethod ToH(value As %String) As %Integer
{
    if value = "" quit ""
    if value?1.6N quit +value
    quit $zdateh($extract(value, 1, 10), 3, , , , , , , "")
}

/// YYYY-MM-DD of a day number, "" for ""
ClassMethod ToISO(h As %Integer) As %String
{
    quit $select(h = "": "", 1: $zdate(h, 3))
}

/// Whole days from one date to another, negative when "to" is earlier
ClassMethod DaysBetween(from As %String, to As %String) As %Integer
{
    quit ..ToH(to) - ..ToH(from)
}

/// Monday of the week the day belongs to
ClassMethod WeekStart(h As %Integer) As %Integer
{
    // $zdate(h, 10) is the day of the week, 0 for Sunday
    quit h - (($zdate(h, 10) + 6) # 7)
}

/// The week the desk reports on: from Monday to the application date. On a Monday
/// only one day of the new week exists, too little to judge a supplier by, so the
/// desk reports on the week that has just ended. Returns "this week" or "last week".
ClassMethod ReportWeek(todayH As %Integer, Output from As %Integer, Output to As %Integer) As %String
{
    set from = ..WeekStart(todayH), to = todayH
    if from < todayH quit "this week"
    set from = from - 7, to = todayH - 1
    quit "last week"
}

/// "Dec 7"
ClassMethod ShortLabel(h As %Integer) As %String
{
    set iso = $zdate(h, 3)
    quit $piece(..#MONTHS, ",", +$piece(iso, "-", 2))_" "_(+$piece(iso, "-", 3))
}

/// "Jan 9, 2027"
ClassMethod LongLabel(h As %Integer) As %String
{
    quit ..ShortLabel(h)_", "_$piece($zdate(h, 3), "-", 1)
}

/// "Dec 7–11" inside one month, "Nov 30–Dec 4" across two
ClassMethod RangeLabel(from As %Integer, to As %Integer) As %String
{
    set dash = $char(8211)
    if from = to quit ..ShortLabel(from)
    if $extract($zdate(from, 3), 1, 7) = $extract($zdate(to, 3), 1, 7) {
        quit ..ShortLabel(from)_dash_(+$piece($zdate(to, 3), "-", 3))
    }
    quit ..ShortLabel(from)_dash_..ShortLabel(to)
}

/// Share of part in total as a percentage with one decimal, 0 when total is 0
ClassMethod Pct(part As %Numeric, total As %Numeric) As %Numeric
{
    if +total = 0 quit 0
    quit +$fnumber(part / total * 100, "", 1)
}

}
