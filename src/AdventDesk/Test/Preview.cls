/// Tests of the look ahead: a request that asks for a later day (?today=). For the
/// process the application date is that day, and nothing is stored.
Class AdventDesk.Test.Preview Extends %UnitTest.TestCase
{

/// The days the desk can look at
Method TestDates()
{
    set todayH = ##class(AdventDesk.Config).TodayH(), frozen = ##class(AdventDesk.Config).Get("today"), clock = ##class(AdventDesk.Config).Clock()
    set last = todayH + ##class(AdventDesk.Config).#PREVIEWDAYS
    try {
        do $$$AssertEquals(##class(AdventDesk.Config).Preview(), 0, "no look ahead to begin with")
        for date = "someday", "2026-12-32", "18.12.2026", "67922", $zdate(todayH - 1, 3), $zdate(last + 1, 3) {
            do $$$AssertStatusNotOK(##class(AdventDesk.Config).StartPreview(date), "not a day to look at: "_date)
            do $$$AssertEquals(##class(AdventDesk.Config).Preview()_" "_##class(AdventDesk.Config).TodayH(), "0 "_todayH, "and the date stays")
        }
        do $$$AssertStatusOK(##class(AdventDesk.Config).StartPreview($zdate(todayH, 3)), "the application date itself")
        do $$$AssertEquals(##class(AdventDesk.Config).Preview()_" "_##class(AdventDesk.Config).Clock(), "0 "_clock, "is no look ahead")

        do $$$AssertStatusOK(##class(AdventDesk.Config).StartPreview($zdate(todayH + 7, 3)), "a week ahead")
        do $$$AssertEquals(##class(AdventDesk.Config).Preview()_" "_##class(AdventDesk.Config).Clock(), "1 preview", "is one")
        do $$$AssertEquals(##class(AdventDesk.Config).TodayH()_" "_##class(AdventDesk.Config).Today(), (todayH + 7)_" "_$zdate(todayH + 7, 3), "the date of every calculation is that day")
        do $$$AssertEquals(##class(AdventDesk.Config).ActualTodayH(), todayH, "the application date itself has not moved")
        do $$$AssertEquals(##class(AdventDesk.Config).Get("today"), frozen, "and nothing is stored")

        do $$$AssertStatusNotOK(##class(AdventDesk.Config).StartPreview("someday"), "a bad date after a good one")
        do $$$AssertEquals(##class(AdventDesk.Config).Preview(), 0, "ends the look ahead")
        do $$$AssertStatusOK(##class(AdventDesk.Config).StartPreview($zdate(last, 3)), "the last day the desk looks at")
        do $$$AssertEquals(##class(AdventDesk.Config).TodayH(), last, "is "_##class(AdventDesk.Config).#PREVIEWDAYS_" days ahead")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ##class(AdventDesk.Config).EndPreview()
    do $$$AssertEquals(##class(AdventDesk.Config).Preview()_" "_##class(AdventDesk.Config).TodayH()_" "_##class(AdventDesk.Config).Clock(), "0 "_todayH_" "_clock, "afterwards it is today again")
}

/// What the screens say a week ahead, with the data of today
Method TestAhead()
{
    set todayH = ##class(AdventDesk.Config).TodayH()
    set now = ##class(AdventDesk.API.Today).Body()
    set expired = ##class(AdventDesk.Core.Lots).Expired().%Size()
    set lotCubeDate = ##class(AdventDesk.Config).Get("lotCubeDate"), humidityKey = ##class(AdventDesk.Config).Get("humidityCubeKey")
    set kept = $data(^AdventDesk.Summary)
    do ##class(AdventDesk.Data.WriteOff).Totals(.lots, .units)
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Config).StartPreview($zdate(todayH + 7, 3)), "a week ahead")
        set ahead = ##class(AdventDesk.API.Today).Body()
        do $$$AssertEquals(ahead.today, $zdate(todayH + 7, 3), "the Today screen is of that day")
        set eve = $zdateh(##class(AdventDesk.Config).ChristmasEve($zdate(todayH + 7, 3)), 3)
        do $$$AssertEquals(ahead.daysToChristmasEve, eve - todayH - 7, "with its days to Christmas Eve")
        do $$$AssertTrue(##class(AdventDesk.Core.Lots).Expired().%Size() >= expired, "no lot is less expired a week later: "_##class(AdventDesk.Core.Lots).Expired().%Size()_" against "_expired)

        // The cubes are those of today: a number that depends on the date is not asked of them
        do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).LotsAreCurrent(), 0, "the lot cube is not of that day")
        do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Value("InventoryExpired", .value), 0, "so its KPI has no answer")
        set fromKpi = ""
        set iterator = ahead.coupons.%GetIterator()
        while iterator.%GetNext(.index, .coupon) {
            if $listfind($listbuild("LOT", "EXP", "HUM"), coupon.code) && (coupon.source '= "sql") set fromKpi = fromKpi_" "_coupon.code
        }
        do $$$AssertEquals(fromKpi, "", "and the coupons of lots and humidity come from SQL")

        set brief = ##class(AdventDesk.Summary.Brief).Body()
        do $$$AssertEquals(brief.today_"|"_brief.source_"|"_brief.reason, $zdate(todayH + 7, 3)_"|template|preview", "the brief is the template of that day")
        do $$$AssertEquals(##class(AdventDesk.Report.Morning).FileName(), "advent-desk-"_$zdate(todayH + 7, 3)_".pdf", "the report is named after that day")
        do $$$AssertTrue(##class(AdventDesk.Report.Morning).Model().meta.dateLabel [ ("looking ahead from "_##class(AdventDesk.Core.Dates).ShortLabel(todayH)), "and says it looks ahead")
        do $$$AssertEquals(##class(AdventDesk.API.Advent).Body().today, $zdate(todayH + 7, 3), "the calendar too")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ##class(AdventDesk.Config).EndPreview()

    do $$$AssertEquals(##class(AdventDesk.Config).Get("lotCubeDate")_"|"_##class(AdventDesk.Config).Get("humidityCubeKey"), lotCubeDate_"|"_humidityKey, "the cubes were left alone")
    do $$$AssertEquals($data(^AdventDesk.Summary), kept, "no brief was kept")
    do ##class(AdventDesk.Data.WriteOff).Totals(.lotsAfter, .unitsAfter)
    do $$$AssertEquals(lotsAfter_" "_unitsAfter, lots_" "_units, "nothing was written off")
    set after = ##class(AdventDesk.API.Today).Body()
    do $$$AssertEquals(after.today_" "_after.coupons.%ToJSON(), now.today_" "_now.coupons.%ToJSON(), "and today is as it was")
}

}
