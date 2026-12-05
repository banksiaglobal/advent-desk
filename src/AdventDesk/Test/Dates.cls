/// Tests of the date helpers. Pure functions, no data needed.
Class AdventDesk.Test.Dates Extends %UnitTest.TestCase
{

Method TestToH()
{
    set h = $zdateh("2026-12-11", 3)
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToH("2026-12-11"), h, "date")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToH("2026-12-11 09:00:00"), h, "timestamp")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToH("2026-12-11T23:59:59Z"), h, "ISO 8601")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToH(h), h, "day number")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToH(""), "", "empty")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToH("11.12.2026"), "", "wrong format")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToH("2026-02-30"), "", "impossible date")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToISO(h), "2026-12-11", "back to ISO")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ToISO(""), "", "empty back to ISO")
}

Method TestDaysBetween()
{
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).DaysBetween("2026-12-11", "2026-12-24"), 13, "to Christmas Eve")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).DaysBetween("2026-12-11", "2027-01-01"), 21, "across the year")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).DaysBetween("2026-12-11", "2026-11-21 12:01:00"), -20, "backwards, with a time")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).DaysBetween("2028-02-28", "2028-03-01"), 2, "leap year")
}

/// Monday reports on the week that has just ended, any other day on the week so far
Method TestReportWeek()
{
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ReportWeek($zdateh("2026-12-11", 3), .from, .to), "this week", "Friday")
    do $$$AssertEquals($zdate(from, 3)_" "_$zdate(to, 3), "2026-12-07 2026-12-11", "Friday: Monday to Friday")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ReportWeek($zdateh("2026-12-14", 3), .from, .to), "last week", "Monday")
    do $$$AssertEquals($zdate(from, 3)_" "_$zdate(to, 3), "2026-12-07 2026-12-13", "Monday: the whole previous week")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ReportWeek($zdateh("2026-12-15", 3), .from, .to), "this week", "Tuesday")
    do $$$AssertEquals($zdate(from, 3)_" "_$zdate(to, 3), "2026-12-14 2026-12-15", "Tuesday: two days")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ReportWeek($zdateh("2026-12-20", 3), .from, .to), "this week", "Sunday")
    do $$$AssertEquals($zdate(from, 3)_" "_$zdate(to, 3), "2026-12-14 2026-12-20", "Sunday: the whole week")
}

Method TestWeekStart()
{
    set monday = $zdateh("2026-12-07", 3)
    for date = "2026-12-07", "2026-12-09", "2026-12-11", "2026-12-13" {
        do $$$AssertEquals(##class(AdventDesk.Core.Dates).WeekStart($zdateh(date, 3)), monday, date_" belongs to the week of Dec 7")
    }
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).WeekStart($zdateh("2026-12-06", 3)), $zdateh("2026-11-30", 3), "Sunday closes the previous week")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).WeekStart($zdateh("2027-01-01", 3)), $zdateh("2026-12-28", 3), "week across the year")
}

Method TestLabels()
{
    set dash = $char(8211)
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).ShortLabel($zdateh("2026-12-07", 3)), "Dec 7", "short")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).LongLabel($zdateh("2027-01-09", 3)), "Jan 9, 2027", "long")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).RangeLabel($zdateh("2026-12-07", 3), $zdateh("2026-12-11", 3)), "Dec 7"_dash_"11", "range inside a month")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).RangeLabel($zdateh("2026-11-30", 3), $zdateh("2026-12-04", 3)), "Nov 30"_dash_"Dec 4", "range across months")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).RangeLabel($zdateh("2026-12-07", 3), $zdateh("2026-12-07", 3)), "Dec 7", "one day")
}

Method TestPct()
{
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).Pct(994, 1667), 59.6, "994 of 1667")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).Pct(28, 138), 20.3, "28 of 138")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).Pct(1, 20), 5, "whole number")
    do $$$AssertEquals(##class(AdventDesk.Core.Dates).Pct(0, 0), 0, "nothing of nothing")
}

}
