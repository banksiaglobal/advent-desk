/// Tests of the write-off button: Sam takes expired lots off the shelves.
/// They work on the lots of this instance inside a transaction that is rolled
/// back, so the shelves are left as they were.
Class AdventDesk.Test.WriteOff Extends %UnitTest.TestCase
{

Method TestWriteOff()
{
    set before = ##class(AdventDesk.Core.Lots).Expired()
    if before.%Size() < 2 {
        do $$$AssertSkipped("fewer than two expired lots on the shelves")
        quit
    }
    set first = before.%Get(0)
    set good = ..ShippableLot()
    do ##class(AdventDesk.Data.WriteOff).Totals(.lotsBefore, .unitsBefore)
    set rowsBefore = ..LotRows()

    tstart
    try {
        // Only an expired lot with stock can be written off, and it is all or nothing
        do $$$AssertStatusOK(##class(AdventDesk.Core.Lots).WriteOff([(first.lotId), (good)], "test", .done, .rejected), "an expired lot together with a good one")
        do $$$AssertEquals(rejected.%Size(), 1, "the good lot is refused")
        do $$$AssertEquals(rejected.%Get(0), good, "by its id")
        do $$$AssertEquals(done.%Size(), 0, "and nothing is written off")
        do $$$AssertEquals(##class(AdventDesk.Core.Lots).Expired().%Size(), before.%Size(), "the shelves are as they were")

        do $$$AssertStatusOK(##class(AdventDesk.Core.Lots).WriteOff(["no-such-lot"], "test", .done, .rejected), "a lot that does not exist")
        do $$$AssertEquals(rejected.%Size(), 1, "is refused")

        // One lot
        do $$$AssertStatusOK(##class(AdventDesk.Core.Lots).WriteOff([(first.lotId)], "test", .done, .rejected), "the oldest expired lot")
        do $$$AssertEquals(rejected.%Size(), 0, "nothing refused")
        do $$$AssertEquals(done.%Size(), 1, "one lot written off")
        do $$$AssertEquals(done.%Get(0).lotId, first.lotId, "the one that was asked for")
        do $$$AssertEquals(done.%Get(0).quantity, first.quantity, "with everything that was on the shelf")
        set after = ##class(AdventDesk.Core.Lots).Expired()
        do $$$AssertEquals(after.%Size(), before.%Size() - 1, "one expired lot fewer on the shelves")
        do $$$AssertNotEquals(after.%Get(0).lotId, first.lotId, "the oldest one is now another lot")
        do $$$AssertEquals(..Quantity(first.lotId), 0, "its quantity in SC_Data.ProductInventory is 0")
        do $$$AssertEquals(..LotRows(), rowsBefore, "no row was deleted")
        do ##class(AdventDesk.Data.WriteOff).Totals(.lots, .units)
        do $$$AssertEquals(lots, lotsBefore + 1, "the log has one more lot")
        do $$$AssertEquals(units, unitsBefore + first.quantity, "and its units")

        do $$$AssertStatusOK(##class(AdventDesk.Core.Lots).WriteOff([(first.lotId)], "test", .done, .rejected), "the same lot again")
        do $$$AssertEquals(rejected.%Size(), 1, "is refused: it is empty now")

        // Everything that is left
        do $$$AssertStatusOK(##class(AdventDesk.Core.Lots).WriteOff("", "test", .done, .rejected), "every expired lot")
        do $$$AssertEquals(done.%Size(), before.%Size() - 1, "all the others are written off")
        do $$$AssertEquals(##class(AdventDesk.Core.Lots).Expired().%Size(), 0, "no expired lot is left on the shelves")
        set body = ##class(AdventDesk.API.Lots).WriteoffBody()
        do $$$AssertEquals(body.lotCount, 0, "GET /writeoff has nothing to show")
        do $$$AssertEquals(body.writtenOff.lotCount, lotsBefore + before.%Size(), "and counts what was written off")
        if good '= "" do $$$AssertTrue(..Quantity(good) > 0, "the good lot was never touched")

        do $$$AssertStatusOK(##class(AdventDesk.Core.Lots).WriteOff("", "test", .done, .rejected), "nothing left to write off")
        do $$$AssertEquals(done.%Size(), 0, "is not an error")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    trollback

    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Expired().%Size(), before.%Size(), "the test left the shelves as they were")
    do ##class(AdventDesk.Data.WriteOff).Totals(.lots, .units)
    do $$$AssertEquals(lots, lotsBefore, "and the log")
}

/// Id of a lot that is to be packed next, "" when there is none
Method ShippableLot() As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
    while rs.%Next() {
        set lot = ##class(AdventDesk.Core.Lots).Next(rs.%Get("uid"))
        if $isobject(lot) return lot.lotId
    }
    quit ""
}

Method Quantity(lotId As %String) As %Numeric
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT SUM(quantity) AS quantity FROM SC_Data.ProductInventory WHERE uid = ?", lotId)
    do rs.%Next()
    quit +rs.%Get("quantity")
}

Method LotRows() As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.ProductInventory")
    do rs.%Next()
    quit +rs.%Get("n")
}

}
