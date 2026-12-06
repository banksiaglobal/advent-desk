/// Tests of the own dataset: the humidity history in the SCO data model and the
/// lots with expiration dates around the edges of the next-lot rule.
/// The lots are loaded inside a transaction that is rolled back, so the shelves
/// are left as they were.
Class AdventDesk.Test.OwnDataset Extends %UnitTest.TestCase
{

Method TestReadingUid()
{
    do $$$AssertEquals(##class(AdventDesk.Setup.OwnDataset).ReadingUid("history", "LOC-WARE-001", "2026-10-01 00:00:00"), "hum-history-LOC-WARE-001-20261001T0000Z", "kind, location and hour")
    do $$$AssertEquals(##class(AdventDesk.Setup.OwnDataset).ReadingUid("forecast", "LOC-WARE-001", "2026-12-16 15:00:00"), "hum-forecast-LOC-WARE-001-20261216T1500Z", "another kind is another record")
}

Method TestHumidityIsInSco()
{
    set dir = ##class(AdventDesk.Setup.OwnDataset).KnownDir()
    if dir = "" {
        do $$$AssertSkipped("this instance was installed without the own-dataset folder")
        quit
    }
    do $$$AssertTrue(##class(AdventDesk.Setup.OwnDataset).HasObject(), "HumidityReading is an object of the SCO data model")
    do $$$AssertTrue(##class(%Dictionary.CompiledClass).%OpenId("SC.Data.HumidityReading").PrimarySuper [ "~SC.Core.Data.CustomObjectBase~", "made by SCO as a custom object")

    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n, MIN(readingTime) AS firstTime, MAX(readingTime) AS lastTime, MIN(relativeHumidity) AS lowest, MAX(relativeHumidity) AS highest FROM SC_Data.HumidityReading WHERE kind = 'history' AND locationId = 'LOC-WARE-001'")
    do rs.%Next()
    do $$$AssertEquals(rs.%Get("n"), 1584, "66 days of hourly readings")
    do $$$AssertEquals($extract(rs.%Get("firstTime"), 1, 16), "2026-10-01 00:00", "from October 1")
    do $$$AssertEquals($extract(rs.%Get("lastTime"), 1, 16), "2026-12-05 23:00", "to December 5")
    do $$$AssertTrue((rs.%Get("lowest") > 0) && (rs.%Get("highest") <= 100), "humidity is a percentage")

    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT relativeHumidity, temperature, dewPoint, source FROM SC_Data.HumidityReading WHERE uid = 'hum-history-LOC-WARE-001-20261001T0000Z'")
    do $$$AssertTrue(rs.%Next(), "the first reading of the file is there")
    do $$$AssertEquals(+rs.%Get("relativeHumidity"), 81, "its humidity")
    do $$$AssertEquals(+rs.%Get("temperature"), 19.4, "its temperature, with the decimal")
    do $$$AssertEquals(rs.%Get("source"), "open-meteo-archive", "and where it comes from")

    // Loading the file again adds nothing
    set before = ##class(AdventDesk.Setup.OwnDataset).Count()
    do $$$AssertStatusOK(##class(AdventDesk.Setup.OwnDataset).LoadHumidity(dir_"humidity-history.csv", .loaded), "the file loaded a second time")
    do $$$AssertEquals(loaded, 0, "adds no reading")
    do $$$AssertEquals(##class(AdventDesk.Setup.OwnDataset).Count(), before, "the table is as it was")
}

Method TestOwnLots()
{
    set dir = ##class(AdventDesk.Setup.OwnDataset).KnownDir()
    if dir = "" {
        do $$$AssertSkipped("this instance was installed without the own-dataset folder")
        quit
    }
    set warehouse = ##class(AdventDesk.Config).WarehouseId()
    set window = ##class(AdventDesk.Config).ShipWindowDays()
    set rowsBefore = ..OwnRows()

    tstart
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Setup.OwnDataset).LoadLots(dir_"lots.csv", .loaded), "lots.csv")
        do $$$AssertEquals(rowsBefore + loaded, 48, "three lots for each of the 16 parts")
        do $$$AssertEquals(..OwnRows(), 48, "in SC_Data.ProductInventory")
        do $$$AssertStatusOK(##class(AdventDesk.Setup.OwnDataset).LoadLots(dir_"lots.csv", .again), "loaded a second time")
        do $$$AssertEquals(again, 0, "adds nothing")

        // The edges of the next-lot rule on the day the lots were laid out for.
        // PART002: 12 days ago, in 20 days, in 90 days.
        do ..Statuses("PART002", warehouse, window, .status)
        do $$$AssertEquals(status("own-lot-PART002-01"), "expired", "a lot that expired 12 days ago")
        do $$$AssertEquals(status("own-lot-PART002-02"), "too-close", "20 days left is one day short of the ship window")
        do $$$AssertTrue("later,pack-next" [ status("own-lot-PART002-03"), "90 days left can ship")
        // PART003: yesterday, in exactly 21 days, in 180 days
        do ..Statuses("PART003", warehouse, window, .status)
        do $$$AssertEquals(status("own-lot-PART003-01"), "expired", "a lot that expired yesterday")
        do $$$AssertTrue("later,pack-next" [ status("own-lot-PART003-02"), "exactly 21 days left can ship")
        // PART004: expires on the day itself
        do ..Statuses("PART004", warehouse, window, .status)
        do $$$AssertEquals(status("own-lot-PART004-01"), "too-close", "a lot that expires today is not expired yet, and cannot ship")
        // PART005: tomorrow
        do ..Statuses("PART005", warehouse, window, .status)
        do $$$AssertEquals(status("own-lot-PART005-01"), "too-close", "a lot that expires tomorrow cannot ship")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    trollback 1

    do $$$AssertEquals(..OwnRows(), rowsBefore, "the test left the shelves as they were")
}

/// status(lotId) for the lots of an item on 2026-12-11
Method Statuses(item As %String, warehouse As %String, window As %Integer, Output status) [ Private ]
{
    kill status
    set classified = ##class(AdventDesk.Core.Lots).Classify(##class(AdventDesk.Core.Lots).Rows(item, warehouse), item, "2026-12-11", window)
    set iterator = classified.lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        set status(lot.lotId) = lot.status
    }
}

/// Number of own lots on the shelves
Method OwnRows() As %Integer [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.ProductInventory WHERE uid %STARTSWITH 'own-lot-'")
    do rs.%Next()
    quit +rs.%Get("n")
}

}
