/// Tests of the next-lot rule (contest task 2): the first in-stock lot that is
/// not expired and does not expire within the ship window. The rule is tested on
/// lots made up here, so the tests never touch SC_Data.
Class AdventDesk.Test.Lots Extends %UnitTest.TestCase
{

Parameter TODAY = "2026-12-11";

Parameter WINDOW = 21;

Method TestStatus()
{
    set today = $zdateh(..#TODAY, 3)
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(10, today - 1, today, 21), "expired", "expired yesterday")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(10, today, today, 21), "too-close", "expires today: still good, but cannot ship")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(10, today + 20, today, 21), "too-close", "last day inside the window")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(10, today + 21, today, 21), "later", "first day outside the window")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(0, today + 100, today, 21), "empty", "nothing left")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(0, today - 5, today, 21), "empty", "empty wins over expired: nothing to pull off the shelf")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(10, "", today, 21), "later", "no expiration date never expires")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(10, today + 3, today, 0), "later", "no ship window")
}

Method TestLotCode()
{
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).LotCode("PART003", 6), "LOT-003-006")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).LotCode("WRAP", 12), "LOT-WRAP-012")
}

/// The usual case: skip what cannot ship, take the oldest of the rest
Method TestPicksOldestShippable()
{
    set rows = [
        {"lotId": "d", "quantity": 400, "uom": "Each", "expirationDate": "2027-02-01"},
        {"lotId": "a", "quantity": 100, "uom": "Each", "expirationDate": "2026-12-01"},
        {"lotId": "c", "quantity": 300, "uom": "Each", "expirationDate": "2027-01-11"},
        {"lotId": "b", "quantity": 200, "uom": "Each", "expirationDate": "2026-12-20"},
        {"lotId": "e", "quantity": 0, "uom": "Each", "expirationDate": "2027-01-05"}
    ]
    set result = ##class(AdventDesk.Core.Lots).Classify(rows, "PART003", ..#TODAY, ..#WINDOW)

    do $$$AssertEquals(result.nextLotId, "c", "the oldest lot outside the window")
    do $$$AssertEquals(result.usableQuantity, 700, "units that can still ship")
    do $$$AssertEquals(result.skipped.expired, 1, "expired skipped")
    do $$$AssertEquals(result.skipped.tooCloseToShip, 1, "too close skipped")
    do $$$AssertEquals(result.skipped.empty, 1, "empty skipped")

    do $$$AssertEquals(..Column(result, "lotId"), "a,b,e,c,d", "sorted by expiration date")
    do $$$AssertEquals(..Column(result, "status"), "expired,too-close,empty,pack-next,later", "statuses")
    do $$$AssertEquals(..Column(result, "lotCode"), "LOT-003-001,LOT-003-002,LOT-003-003,LOT-003-004,LOT-003-005", "lot codes follow the order")
    do $$$AssertEquals(..Column(result, "daysLeft"), "-10,9,25,31,52", "days left")
}

Method TestNothingShippable()
{
    set rows = [
        {"lotId": "a", "quantity": 100, "expirationDate": "2026-12-10"},
        {"lotId": "b", "quantity": 200, "expirationDate": "2026-12-31"}
    ]
    set result = ##class(AdventDesk.Core.Lots).Classify(rows, "PART012", ..#TODAY, ..#WINDOW)
    do $$$AssertEquals(result.nextLotId, "", "no lot to pack")
    do $$$AssertEquals(result.%GetTypeOf("nextLotId"), "null", "nextLotId is JSON null")
    do $$$AssertEquals(result.usableQuantity, 0, "nothing usable")
    do $$$AssertEquals(result.skipped.expired, 1)
    do $$$AssertEquals(result.skipped.tooCloseToShip, 1)
}

Method TestNoLots()
{
    set result = ##class(AdventDesk.Core.Lots).Classify([], "PART001", ..#TODAY, ..#WINDOW)
    do $$$AssertEquals(result.lots.%Size(), 0, "no lots")
    do $$$AssertEquals(result.nextLotId, "", "no lot to pack")
    do $$$AssertEquals(result.usableQuantity, 0)
}

/// Two lots with the same date: the choice must not change between calls
Method TestSameDateIsStable()
{
    set rows = [
        {"lotId": "z", "quantity": 50, "expirationDate": "2027-03-01"},
        {"lotId": "m", "quantity": 60, "expirationDate": "2027-03-01"}
    ]
    set result = ##class(AdventDesk.Core.Lots).Classify(rows, "PART002", ..#TODAY, ..#WINDOW)
    do $$$AssertEquals(result.nextLotId, "m", "lot id breaks the tie")
    do $$$AssertEquals(..Column(result, "status"), "pack-next,later")
}

/// Moving the application date changes the answer: a week earlier the lot that
/// was too close on Dec 11 is still shippable
Method TestFollowsApplicationDate()
{
    set rows = [
        {"lotId": "a", "quantity": 100, "expirationDate": "2026-12-27"},
        {"lotId": "b", "quantity": 200, "expirationDate": "2027-01-11"}
    ]
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Classify(rows, "PART003", "2026-12-11", 21).nextLotId, "b", "Dec 11: Dec 27 is 16 days away")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Classify(rows, "PART003", "2026-12-06", 21).nextLotId, "a", "Dec 6: Dec 27 is exactly 21 days away")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Classify(rows, "PART003", "2026-12-11", 14).nextLotId, "a", "a shorter ship window")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Classify(rows, "PART003", "2027-01-12", 21).nextLotId, "", "after everything has expired")
}

/// Against the contest dataset as loaded into SC_Data. Skipped when it is not loaded
/// or when the application date has moved on from the snapshot date (the daily feed
/// has added lots and packed some since).
Method TestContestDataset()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() || (##class(AdventDesk.Config).Today() '= ##class(AdventDesk.Config).#SNAPSHOTDATE) || (##class(AdventDesk.Config).ShipWindowDays() '= 21) {
        do $$$AssertSkipped("the contest dataset is not loaded, or the application date has moved on from the snapshot date")
        quit
    }
    set result = ##class(AdventDesk.Core.Lots).ForItem("PART003")
    do $$$AssertEquals(result.lots.%Size(), 8, "Butter Sugar Cookies have 8 lots")
    do $$$AssertEquals(result.skipped.tooCloseToShip, 5, "5 of them are too close to ship")
    set next = ##class(AdventDesk.Core.Lots).Next("PART003")
    do $$$AssertEquals(next.expirationDate, "2027-01-11", "the next lot is good until Jan 11")
    do $$$AssertEquals(next.lotCode, "LOT-003-006", "it is the sixth lot by date")
    do $$$AssertEquals(next.lotId, result.nextLotId, "Next() and ForItem() agree")
}

/// Values of one property over the classified lots, comma separated
ClassMethod Column(result As %DynamicObject, property As %String) As %String
{
    set list = ""
    set iterator = result.lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        set list = list_$select(index = 0: "", 1: ",")_lot.%Get(property)
    }
    quit list
}

}
