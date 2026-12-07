/// Tests of GET /humidity/history: the hourly readings of the own dataset
/// gathered into days.
Class AdventDesk.Test.Humidity Extends %UnitTest.TestCase
{

Method TestValidThreshold()
{
    do $$$AssertTrue(##class(AdventDesk.API.Humidity).ValidThreshold("80"), "80")
    do $$$AssertTrue(##class(AdventDesk.API.Humidity).ValidThreshold("40"), "40, the lowest")
    do $$$AssertTrue(##class(AdventDesk.API.Humidity).ValidThreshold("100"), "100, the highest")
    do $$$AssertTrue('##class(AdventDesk.API.Humidity).ValidThreshold("39"), "39 is too low")
    do $$$AssertTrue('##class(AdventDesk.API.Humidity).ValidThreshold("101"), "101 is too high")
    do $$$AssertTrue('##class(AdventDesk.API.Humidity).ValidThreshold("80.5"), "not a whole number")
    do $$$AssertTrue('##class(AdventDesk.API.Humidity).ValidThreshold("damp"), "not a number")
    do $$$AssertEquals(##class(AdventDesk.Config).HumidityThreshold(), 80, "80 unless set otherwise")
}

/// The expected numbers were worked out from own-dataset/humidity-history.csv
/// outside IRIS, with a script that reads the file hour by hour
Method TestHistory()
{
    if ##class(AdventDesk.Setup.OwnDataset).KnownDir() = "" {
        do $$$AssertSkipped("this instance was installed without the own-dataset folder")
        quit
    }
    set body = ##class(AdventDesk.API.Humidity).HistoryBody(80)
    do $$$AssertEquals(body.location.id, "LOC-WARE-001", "the warehouse")
    do $$$AssertEquals(body.location.name, "CrunchCo Distribution Center", "by its name in SCO")
    do $$$AssertEquals(body.source, "open-meteo-archive", "where the readings come from")
    do $$$AssertEquals(body.readings, 1584, "every hourly reading")
    do $$$AssertEquals(body.days.%Size(), 66, "gathered into 66 days")
    do $$$AssertEquals(body.from_" "_body.to, "2026-10-01 2026-12-05", "October 1 to December 5")
    do $$$AssertEquals(body.rangeLabel, "Oct 1"_$char(8211)_"Dec 5", "with a label")
    do $$$AssertEquals(body.averagePct, 72.7, "average of all readings")
    do $$$AssertEquals(body.threshold, 80, "the threshold asked for")
    do $$$AssertEquals(body.daysAbove, 17, "days with an average above 80%")

    set first = body.days.%Get(0)
    do $$$AssertEquals(first.date_" "_first.label, "2026-10-01 Oct 1", "the first day")
    do $$$AssertEquals(first.humidityPct_" "_first.peakPct_" "_first.lowPct, "81 94 59", "its average, peak and low")
    do $$$AssertEquals(first.temperatureC_" "_first.precipitationMm, "20.3 0", "average temperature and rain")
    do $$$AssertEquals(first.%GetTypeOf("above")_" "_first.above, "boolean 1", "a damp day")
    set last = body.days.%Get(65)
    do $$$AssertEquals(last.date_" "_last.humidityPct_" "_last.peakPct_" "_last.lowPct_" "_last.precipitationMm_" "_last.above, "2026-12-05 93 100 78 20 1", "the last day is the dampest")

    do $$$AssertEquals(body.dampest.date_" "_body.dampest.humidityPct, "2026-12-05 93", "dampest day")
    do $$$AssertEquals(body.longestSpell.from_" "_body.longestSpell.to_" "_body.longestSpell.days, "2026-12-02 2026-12-05 4", "longest damp spell")
    do $$$AssertEquals(body.longestSpell.label, "Dec 2"_$char(8211)_"5", "with a label")

    set list = ""
    set iterator = body.thresholds.%GetIterator()
    while iterator.%GetNext(, .entry) { set list = list_entry.threshold_":"_entry.daysAbove_" " }
    do $$$AssertEquals(list, "70:36 75:28 80:17 85:3 90:1 ", "damp days at other thresholds")

    // Counted again by hand: every day marked above, and no other
    set count = 0
    set iterator = body.days.%GetIterator()
    while iterator.%GetNext(, .entry) { if entry.humidityPct > 80 set count = count + 1 }
    do $$$AssertEquals(count, body.daysAbove, "daysAbove is the number of days marked above")
}

Method TestThresholdMovesTheCount()
{
    if ##class(AdventDesk.Setup.OwnDataset).KnownDir() = "" {
        do $$$AssertSkipped("this instance was installed without the own-dataset folder")
        quit
    }
    set body = ##class(AdventDesk.API.Humidity).HistoryBody(90)
    do $$$AssertEquals(body.daysAbove, 1, "one day above 90%")
    do $$$AssertEquals(body.longestSpell.days_" "_body.longestSpell.label, "1 Dec 5", "a spell of one day")
    set body = ##class(AdventDesk.API.Humidity).HistoryBody(100)
    do $$$AssertEquals(body.daysAbove, 0, "no day above 100%")
    do $$$AssertEquals(body.%GetTypeOf("longestSpell"), "null", "and no damp spell")
    do $$$AssertEquals(body.dampest.date, "2026-12-05", "the dampest day does not depend on the threshold")
}

/// A location with no readings gets an empty history, not an error
Method TestNoReadings()
{
    do ##class(AdventDesk.API.Humidity).Days("LOC-NOWHERE", .day, .total)
    do $$$AssertEquals($data(day), 0, "no days")
    do $$$AssertEquals(+$get(total("readings")), 0, "no readings")
}

}
