/// Tests of the live calendar: the rule for the application date and the daily feed
/// that writes the days after the contest dataset ends.
Class AdventDesk.Test.Feed Extends %UnitTest.TestCase
{

/// The application date follows the clock, but never goes back before the data ends
/// and never past Christmas Eve of the season
Method TestApplicationDate()
{
    set snapshot = $zdateh("2026-12-11", 3)
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("", snapshot - 6, snapshot), snapshot, "before the snapshot date the desk stays on it")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("", snapshot, snapshot), snapshot, "on the snapshot date")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("", snapshot + 4, snapshot), snapshot + 4, "after it the desk follows the clock")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("", snapshot + 4, snapshot + 5), snapshot + 5, "a clock set back does not hide days that were written")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("2026-12-18", snapshot + 30, snapshot), snapshot + 7, "a frozen date wins over the clock")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("2026-12-11", snapshot + 30, snapshot + 3), snapshot + 3, "a frozen date cannot go back before the data ends either")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("someday", snapshot + 2, snapshot), snapshot + 2, "an invalid frozen date is ignored")

    // The season ends on Christmas Eve, and the desk stays on that day afterwards
    set eve = $zdateh("2026-12-24", 3)
    do $$$AssertEquals(##class(AdventDesk.Config).SeasonEndH(), eve, "the season of the dataset ends on its Christmas Eve")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("", eve, snapshot), eve, "on Christmas Eve the desk is on it")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("", eve + 2, snapshot), eve, "after Christmas Eve the desk stays on it")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("", eve + 300, eve), eve, "for as long as it runs")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("2026-12-26", eve + 2, snapshot), eve, "a frozen date after the season is the last day of the season")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("2026-12-20", eve + 2, snapshot), eve - 4, "a frozen date inside the season is kept")
    do $$$AssertEquals(##class(AdventDesk.Config).Resolve("", eve + 2, eve + 1), eve + 1, "days that were written after it are not hidden")
    do $$$AssertEquals(##class(AdventDesk.Config).ChristmasEve($zdate(##class(AdventDesk.Config).Resolve("", eve + 2, snapshot), 3)), "2026-12-24", "so the desk never counts down to next year's")
}

Method TestChristmasEve()
{
    do $$$AssertEquals(##class(AdventDesk.Config).ChristmasEve("2026-12-11"), "2026-12-24")
    do $$$AssertEquals(##class(AdventDesk.Config).ChristmasEve("2026-12-24"), "2026-12-24", "on the day itself")
    do $$$AssertEquals(##class(AdventDesk.Config).ChristmasEve("2026-12-25"), "2027-12-24", "the next one once it has passed")
    do $$$AssertEquals(##class(AdventDesk.Config).ChristmasEve("2027-01-02"), "2027-12-24")
}

/// The generator gives the same numbers for the same seed on every machine.
/// The expected values were recorded once and must never change: they are what
/// makes two installations write the same days.
Method TestRandomIsRepeatable()
{
    do $$$AssertEquals(##class(AdventDesk.Feed.Random).Hash("advent-desk"), 1864507454, "hash of a string")
    do $$$AssertEquals(..Draw("store-orders-20261212", 5), "34,27,85,79,49", "a known sequence")
    do $$$AssertEquals(..Draw("store-orders-20261212", 5), "34,27,85,79,49", "the same seed again")
    do $$$AssertNotEquals(..Draw("store-orders-20261213", 5), "34,27,85,79,49", "another seed")

    set random = ##class(AdventDesk.Feed.Random).%New("")
    do $$$AssertEquals(random.Next(), 1914720637, "an empty seed still works")

    set random = ##class(AdventDesk.Feed.Random).%New("range"), low = 1000, high = -1000
    for i = 1:1:2000 {
        set value = random.Between(-3, 4)
        if value < low set low = value
        if value > high set high = value
        do $increment(seen(value))
    }
    do $$$AssertEquals(low_" to "_high, "-3 to 4", "Between() covers the whole range and nothing else")
    do $$$AssertTrue($get(seen(0)) > 150, "and no value is rare")
    do $$$AssertEquals(random.Int(1), 0, "Int(1) is always 0")
}

/// Parts leave the shelves oldest lot first, and an order is packed whole or not at all
Method TestTake()
{
    set early = $zdateh("2027-01-15", 3), late = $zdateh("2027-02-01", 3)
    set shelves("lots", "PART001", late, " lot-b") = 10
    set shelves("lots", "PART001", early, " lot-a") = 5
    set shelves("lots", "PART002", early, " lot-c") = 3

    // More than there is of one part: nothing is taken of any
    set needs("PART001") = 2, needs("PART002") = 4
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).Take(.shelves, .needs, .taken), 0, "a missing part stops the order")
    do $$$AssertEquals(taken, 0, "nothing taken")
    do $$$AssertEquals($data(shelves("changed")), 0, "no lot touched")
    do $$$AssertEquals(shelves("lots", "PART001", early, " lot-a"), 5, "shelves as they were")

    // Across two lots: the older one is emptied first
    kill needs
    set needs("PART001") = 8, needs("PART002") = 1
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).Take(.shelves, .needs, .taken), 1, "everything is there")
    do $$$AssertEquals(taken, 9, "units taken")
    do $$$AssertEquals($get(shelves("changed", "lot-a")), 0, "the older lot is empty")
    do $$$AssertEquals($get(shelves("changed", "lot-b")), 7, "the rest comes from the next lot")
    do $$$AssertEquals($get(shelves("changed", "lot-c")), 2, "the other part")
    do $$$AssertEquals($data(shelves("lots", "PART001", early, " lot-a")), 0, "an empty lot is off the shelves")

    // What was taken is gone for the next order
    kill needs
    set needs("PART001") = 8
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).Take(.shelves, .needs, .taken), 0, "7 left, 8 needed")
    set needs("PART001") = 7
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).Take(.shelves, .needs, .taken), 1, "exactly what is left")
    do $$$AssertEquals($get(shelves("changed", "lot-b")), 0)

    // A part that is not on the shelves at all
    kill needs
    set needs("PART009") = 1
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).Take(.shelves, .needs, .taken), 0, "an unknown part")
}

/// A shipment on the road arrives as early or as late as one from the diary did
Method TestArrivalDay()
{
    set snapshot = $zdateh("2026-12-11", 3)
    set history("snapshot") = snapshot
    // Supplier A, planned transit of 3 days: always 2 days late. Any other transit: a day early.
    set history("supplyDelta", "SUP-A", 3) = 2, history("supplyDelta", "SUP-A", 3, 1) = 2, history("supplyDelta", "SUP-A", 3, 2) = 2
    set history("supplyDelta", "SUP-A", "*") = 1, history("supplyDelta", "SUP-A", "*", 1) = -1

    set ship = snapshot + 5
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).ArrivalDay(.history, "supply", "s1", "sup-a", ship, ship + 3), ship + 5, "same supplier and transit: 2 days late")
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).ArrivalDay(.history, "supply", "s1", "SUP-A", ship, ship + 6), ship + 5, "a transit the diary does not have: any delivery of the supplier")
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).ArrivalDay(.history, "supply", "s1", "SUP-B", ship, ship + 4), ship + 4, "a supplier the diary does not have: on time")
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).ArrivalDay(.history, "supply", "s1", "SUP-A", ship, ship + 1), ship + 1, "never before the day after it shipped")
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).ArrivalDay(.history, "supply", "s1", "SUP-A", snapshot - 6, snapshot - 3), snapshot + 1, "overdue on the snapshot date: the first day after it")
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).ArrivalDay(.history, "supply", "s1", "SUP-A", ship, ""), ship + 1, "no committed date: the day after it shipped")
    do $$$AssertEquals(##class(AdventDesk.Feed.Daily).ArrivalDay(.history, "supply", "s2", "SUP-A", ship, ship + 3), ##class(AdventDesk.Feed.Daily).ArrivalDay(.history, "supply", "s2", "SUP-A", ship, ship + 3), "asked twice, the same answer")
}

/// Against the days the feed has written on this instance. A day depends only on
/// its date and on the days before it, so the first days are the same on every
/// installation, whenever it was started. Skipped while the desk is still on the
/// snapshot date.
Method TestFirstDaysAreTheSameEverywhere()
{
    if ##class(AdventDesk.Feed.Daily).DaysGenerated() < 1 {
        do $$$AssertSkipped("the feed has not written a day yet")
        quit
    }
    set expected("2026-12-12") = "64,112,29071,35,9,185,80,0,713,85"
    set expected("2026-12-13") = "28,36,9462,8,7,45,37,0,437,75"
    set date = ""
    for {
        set date = $order(expected(date), 1, numbers)
        quit:date=""
        set summary = ##class(AdventDesk.Feed.Daily).Summary($zdateh(date, 3))
        continue:'$isobject(summary)
        set actual = summary.supplyArrived_","_summary.lotsCreated_","_summary.unitsReceived_","_summary.supplyShipped_","_summary.purchaseOrders_","_summary.storeDelivered_","_summary.storeShipped_","_summary.storeOrdersShort_","_summary.unitsPacked_","_summary.storeOrders
        do $$$AssertEquals(actual, numbers, date_": arrived, lots, units received, supply shipped, purchase orders, store deliveries, store shipments, short, units packed, store orders")
    }

    // The feed adds and updates, it never deletes: the snapshot records are all still there
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS lots FROM SC_Data.ProductInventory WHERE storageDate IS NULL")
    do $$$AssertTrue(rs.%Next() && (rs.%Get("lots") = 120), "the 120 lots of the snapshot are still in the table")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS orders FROM SC_Data.SalesOrder WHERE NOT (uid %STARTSWITH 'feed-')")
    do $$$AssertTrue(rs.%Next() && (rs.%Get("orders") = 3620), "the 3620 store orders of the diary are still in the table")
}

/// The first count values a generator seeded with the string draws from 1 to 100
Method Draw(seed As %String, count As %Integer) As %String
{
    set random = ##class(AdventDesk.Feed.Random).%New(seed), values = ""
    for i = 1:1:count {
        set values = values_$select(i > 1: ",", 1: "")_random.Between(1, 100)
    }
    quit values
}

}
