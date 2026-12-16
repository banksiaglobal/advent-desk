/// Tests of "how it was computed" on the coupons of the Today screen
/// (AdventDesk.API.Today). They read the stack and write nothing.
Class AdventDesk.Test.How Extends %UnitTest.TestCase
{

/// Checks one coupon: it has a "how", and the numbers in it give the figure of
/// the coupon. The arithmetic is done here again, not by the class under test.
Method Check(coupon As %DynamicObject, today As %String)
{
    set code = coupon.code
    if coupon.%GetTypeOf("how") '= "object" {
        do $$$AssertTrue(0, code_" has no how")
        quit
    }
    set how = coupon.how
    do $$$AssertTrue((how.formula '= "") && (how.source '= ""), code_": "_how.formula_" Source: "_how.source)
    do $$$AssertEquals(how.asOf, today, code_": as of today")
    if coupon.source = "sco-kpi" {
        do $$$AssertTrue(how.source [ ("SCO Business KPI "_coupon.kpi), code_": the source names the KPI of the coupon")
    } else {
        do $$$AssertTrue(how.source '[ "SCO Business KPI", code_": the source names no KPI when the coupon is not from one")
    }
    if how.%GetTypeOf("period") = "object" do $$$AssertTrue('(how.period.from ]] how.period.to), code_": the period runs forward, "_how.period.from_" to "_how.period.to)

    set sum = 0, highest = ""
    set iterator = how.terms.%GetIterator()
    while iterator.%GetNext(.index, .term) {
        set sum = sum + term.value
        if (highest = "") || (term.value > highest) set highest = term.value
        if term.label = "" do $$$AssertTrue(0, code_": a term without a label")
    }
    if how.kind = "share" {
        set numerator = how.numerator.value, denominator = how.denominator.value
        do $$$AssertTrue(denominator > 0, code_": "_numerator_" of "_denominator)
        if denominator > 0 do $$$AssertEquals(how.pct, +$fnumber(numerator / denominator * 100, "", 1), code_": the share is the numerator over the denominator, "_how.pct_"%")
        if coupon.unit = "percent" {
            do $$$AssertEquals(how.pct, coupon.value, code_": the share is the figure of the coupon")
        } else {
            do $$$AssertEquals(numerator, coupon.value, code_": the numerator is the figure of the coupon")
            do $$$AssertEquals(denominator, coupon.total, code_": the denominator is its total")
        }
        if how.terms.%Size() > 0 do $$$AssertEquals(sum, numerator, code_": the terms add up to the numerator")
    } elseif how.kind = "sum" {
        do $$$AssertEquals(sum, coupon.value, code_": the terms add up to the figure of the coupon")
        do $$$AssertEquals(how.%GetTypeOf("numerator")_" "_how.%GetTypeOf("denominator")_" "_how.%GetTypeOf("pct"), "null null null", code_": no share in a sum")
    } elseif how.kind = "highest" {
        do $$$AssertEquals(highest, coupon.value, code_": the largest term is the figure of the coupon")
    } else {
        do $$$AssertTrue(0, code_": unknown kind "_how.kind)
    }
}

/// Every coupon of the day says how it was computed, and the numbers agree
Method TestEveryCoupon()
{
    set body = ##class(AdventDesk.API.Today).Body()
    set codes = ""
    set iterator = body.coupons.%GetIterator()
    while iterator.%GetNext(.index, .coupon) {
        set codes = codes_" "_coupon.code
        do ..Check(coupon, body.today)
        // What was there before is still there
        for key = "code", "label", "value", "unit", "display", "note", "status", "target", "source" {
            if 'coupon.%IsDefined(key) do $$$AssertTrue(0, coupon.code_" lost "_key)
        }
    }
    do $$$AssertTrue(body.coupons.%Size() >= 6, "the coupons:"_codes)
}

/// The same a week ahead, where the coupons of lots and humidity are computed by
/// SQL because the cubes are of today
Method TestAhead()
{
    set todayH = ##class(AdventDesk.Config).TodayH()
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Config).StartPreview($zdate(todayH + 7, 3)), "a week ahead")
        set body = ##class(AdventDesk.API.Today).Body()
        set bySql = 0
        set iterator = body.coupons.%GetIterator()
        while iterator.%GetNext(.index, .coupon) {
            do ..Check(coupon, body.today)
            if $listfind($listbuild("LOT", "EXP", "HUM"), coupon.code) && (coupon.source = "sql") set bySql = bySql + 1
        }
        do $$$AssertTrue(bySql >= 2, "the coupons of lots are from SQL there, and say so")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error")
    }
    do ##class(AdventDesk.Config).EndPreview()
}

/// A block that does not give the figure is not attached
Method TestOnlyWhenItAgrees()
{
    // A share in percent
    set coupon = ##class(AdventDesk.API.Today).Coupon("SUP", "Suppliers on time", 59.6, "percent", "59.6%", "", "ok", "suppliers")
    set how = ##class(AdventDesk.API.Today).How("share", "f", "s")
    do ##class(AdventDesk.API.Today).Share(how, 994, "on time", 1667, "delivered")
    do $$$AssertEquals(how.pct, 59.6, "994 of 1,667 is 59.6%")
    do $$$AssertEquals(##class(AdventDesk.API.Today).Explain(coupon, how).%GetTypeOf("how"), "object", "a share that gives the figure is attached")
    set coupon = ##class(AdventDesk.API.Today).Coupon("SUP", "Suppliers on time", 59.7, "percent", "59.7%", "", "ok", "suppliers")
    do $$$AssertEquals(##class(AdventDesk.API.Today).Explain(coupon, how).%GetTypeOf("how"), "unassigned", "a share that does not is left out")

    // A count with a total
    set coupon = ##class(AdventDesk.API.Today).Coupon("LOT", "Lots", 51, "count", "51 / 119", "", "ok", "lots")
    do coupon.%Set("total", 120, "number")
    set how = ##class(AdventDesk.API.Today).How("share", "f", "s")
    do ##class(AdventDesk.API.Today).Share(how, 51, "too close", 120, "lots")
    do $$$AssertEquals(##class(AdventDesk.API.Today).Explain(coupon, how).%GetTypeOf("how"), "object", "numerator and denominator are the figure and its total")
    do ##class(AdventDesk.API.Today).Term(how, "one part", 50)
    do $$$AssertEquals(##class(AdventDesk.API.Today).Agrees(coupon, how), 0, "terms that do not add up to the numerator")
    set how = ##class(AdventDesk.API.Today).How("share", "f", "s")
    do ##class(AdventDesk.API.Today).Share(how, 51, "too close", 0, "lots")
    do $$$AssertEquals(##class(AdventDesk.API.Today).Agrees(coupon, how), 0, "a share of nothing")

    // A sum and a highest value
    set coupon = ##class(AdventDesk.API.Today).Coupon("EXP", "Expired", 8, "count", "8 lots", "", "warning", "writeoff")
    set how = ##class(AdventDesk.API.Today).How("sum", "f", "s")
    do ##class(AdventDesk.API.Today).Term(how, "pretzels", 5)
    do ##class(AdventDesk.API.Today).Term(how, "cookies", 3)
    do $$$AssertEquals(##class(AdventDesk.API.Today).Agrees(coupon, how), 1, "5 and 3 are 8")
    do ##class(AdventDesk.API.Today).Term(how, "truffles", 1)
    do $$$AssertEquals(##class(AdventDesk.API.Today).Agrees(coupon, how), 0, "5, 3 and 1 are not")
    set coupon = ##class(AdventDesk.API.Today).Coupon("HUM", "Humidity", 91, "percent", "91%", "", "warning", "humidity")
    set how = ##class(AdventDesk.API.Today).How("highest", "f", "s", 67915, 67921)
    do ##class(AdventDesk.API.Today).Term(how, "Tue", 86)
    do ##class(AdventDesk.API.Today).Term(how, "Wed", 91)
    do $$$AssertEquals(##class(AdventDesk.API.Today).Agrees(coupon, how), 1, "the highest of 86 and 91 is 91")
    do $$$AssertEquals(how.period.from_" "_how.period.to, "2026-12-11 2026-12-17", "the period in dates")
    do ##class(AdventDesk.API.Today).Term(how, "Thu", 93)
    do $$$AssertEquals(##class(AdventDesk.API.Today).Agrees(coupon, how), 0, "not when a day is higher")
}

/// The tool of "Ask the desk" leaves the blocks out: they are for the screen
Method TestNotForTheQuestionTool()
{
    new %AdventDeskAsk
    set body = ##class(AdventDesk.Ask.Tools).Today()
    set with = 0
    set iterator = body.coupons.%GetIterator()
    while iterator.%GetNext(.index, .coupon) {
        if coupon.%IsDefined("how") set with = with + 1
    }
    do $$$AssertEquals(with, 0, "no coupon of the tool carries a how")
    do $$$AssertTrue(body.coupons.%Size() >= 6, "and the coupons are all there")
}

}
