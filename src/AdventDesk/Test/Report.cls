/// Tests of the morning report: the PDF file Embedded Python writes, and the model
/// it is written from. They read; nothing is changed.
Class AdventDesk.Test.Report Extends %UnitTest.TestCase
{

/// A small model of the test's own, laid out
Method TestRender()
{
    set model = {"meta": {"today": "2026-12-11", "dateLabel": "Friday, December 11, 2026", "daysToChristmasEve": 13, "warehouse": "Test (warehouse)", "generatedAt": "2026-12-11 07:00 UTC"}}
    set model.brief = {"sentences": ["One sentence.", "Another – with a dash."], "by": "Put together"}
    set model.coupons = [{"code": "EXP", "label": "Expired, still on shelves", "display": "8 lots", "note": "5,091 units to write off", "status": "warning", "sourceLabel": "SCO KPI"}]
    set model.todos = [{"rank": 1, "title": "Pull 8 expired lots off the shelves", "why": "5,091 units.", "status": "warning"}, {"rank": 2, "title": "Call North Pole Confections", "why": "15 of 56 deliveries on time in the last 7 days.", "status": "warning", "impact": {"kind": "revenue", "baskets": 96, "revenue": 5489.04, "display": "96 baskets, $5,489"}}]
    set model.suppliers = {"weekLabel": "Dec 5–11", "kpi": "SupplierOnTimeDelivery", "watchingThreshold": 75, "warningThreshold": 50, "rows": [{"name": "North Pole Confections", "weekOnTimePct": 26.8, "weekOnTime": 15, "weekDeliveries": 56, "weekJudged": true, "status": "warning"}, {"name": "One Truck Only", "weekOnTimePct": 0, "weekOnTime": 0, "weekDeliveries": 1, "weekJudged": false, "status": "watching"}, {"name": "Nobody Delivered", "weekOnTimePct": 0, "weekOnTime": 0, "weekDeliveries": 0, "status": "ok"}]}
    set model.baskets = {"horizonLabel": "Dec 24", "summary": {"short": 1, "dependOnTrucks": 0, "covered": 0}, "rows": [{"name": "Chocolate Deluxe Basket", "demand": 517, "canBuild": 46, "withTrucks": 277, "short": 240, "status": "short"}]}
    set model.humidity = {"threshold": 80, "scenario": "live", "attribution": "Weather data by Open-Meteo.com, CC BY 4.0", "days": [{"label": "Fri 11", "humidityPct": 85, "above": true}, {"label": "Sat 12", "humidityPct": 69, "above": false}]}
    set model.issues = {"openCount": 1, "rows": [{"title": "Погрузчик 2 (battery)", "sourceLabel": "Logged by Sam", "severity": "low", "recommendation": null}]}

    set pdf = ##class(AdventDesk.Report.Morning).Render(model.%ToJSON())
    do ..Sound(pdf, 2, "a small report")
    for text = "(Advent Desk)", "(8 lots)", "(Pull 8 expired lots off the shelves)", "(96 baskets, $5,489)", "(2 things, safety first, then by the revenue at stake)", "(North Pole Confections)", "(no deliveries)", "(240 of 517 short)", "(Weather data by Open-Meteo.com, CC BY 4.0)", "(Page 2 of 2)" {
        do $$$AssertTrue(pdf [ text, "it says "_text)
    }
    do $$$AssertTrue(pdf [ "(Test \(warehouse\))", "brackets in a text are escaped")
    do $$$AssertTrue(pdf [ "(0%  \(0 of 1\), too few to judge)", "a supplier with fewer deliveries than it takes to judge it is marked so")
    do $$$AssertTrue(pdf [ "(26.8%  \(15 of 56\))", "and one with enough is not")
    do $$$AssertTrue(pdf [ "with a dash", "a dash is written in the encoding of the standard fonts")
    do $$$AssertTrue(pdf [ "\226", "as its code")
    do $$$AssertTrue(pdf [ "(????????? 2 \(battery\))", "letters the fonts do not have become question marks")

    // A line that was marked done today says so, and the heading counts it
    set model.todos.%Get(0).done = {"at": "2026-12-11T09:15:00Z", "by": "sam"}
    set pdf = ##class(AdventDesk.Report.Morning).Render(model.%ToJSON())
    do $$$AssertTrue((pdf [ "(Pull 8 expired lots off the shelves \(done today\))") && (pdf [ "(2 things, safety first, then by the revenue at stake, 1 done today)"), "the report says which line of the to-do list is done")
    do model.todos.%Get(0).%Remove("done")

    set pdf = ##class(AdventDesk.Report.Morning).Render("{}")
    do ..Sound(pdf, 2, "a report of nothing")

    // More issues than three pages hold
    set model.issues = {"openCount": 90, "rows": []}
    for n = 1:1:90 {
        do model.issues.rows.%Push({"title": ("Issue number "_n), "sourceLabel": "Logged by Sam", "severity": ($select(n > 85: "high", 1: "low")), "recommendation": "Look at it. Then look at it again, and write down what was done about it."})
    }
    set pdf = ##class(AdventDesk.Report.Morning).Render(model.%ToJSON())
    do ..Sound(pdf, 3, "a report with 90 issues")
    do $$$AssertTrue($find(pdf, "(Issue number 86)") < $find(pdf, "(Issue number 1)"), "the worst issues come first")
    do $$$AssertTrue(pdf ? .E1"(and "1.N1" more in Supply Chain Orchestrator)".E, "and says how many it left out")
}

/// The report of the application date
Method TestMorning()
{
    set model = ##class(AdventDesk.Report.Morning).Model()
    set today = ##class(AdventDesk.API.Today).Body()
    do $$$AssertEquals(model.meta.today, ##class(AdventDesk.Config).Today(), "the report is of the application date")
    do $$$AssertTrue(model.meta.dateLabel ? 1.A1", "1.A1" "1.2N1", "4N, "with the day written out: "_model.meta.dateLabel)
    do $$$AssertEquals(model.coupons.%Size()_" "_model.todos.%Size(), today.coupons.%Size()_" "_today.todos.%Size(), "the coupons and to-dos of the Today screen")
    do $$$AssertTrue(model.brief.sentences.%Size() >= 1, "the morning brief")
    do $$$AssertEquals(model.issues.openCount, ##class(AdventDesk.API.Issues).ListBody("open").openCount, "the open issues of SCO")
    do $$$AssertEquals(model.baskets.rows.%Size(), ##class(AdventDesk.API.Baskets).ListBody().baskets.%Size(), "every basket")
    do $$$AssertTrue(model.suppliers.rows.%Size() > 0, "the suppliers of the week")
    do $$$AssertEquals(##class(AdventDesk.Report.Morning).FileName(), "advent-desk-"_##class(AdventDesk.Config).Today()_".pdf", "the name of the file")

    set pdf = ##class(AdventDesk.Report.Morning).Pdf()
    do ..Sound(pdf, 2, "the report")
    set iterator = today.coupons.%GetIterator()
    while iterator.%GetNext(.index, .coupon) {
        // Brackets and letters outside ASCII are written another way
        continue:$locate(coupon.display, "[^\x20-\x7E]|[()\\]")
        do $$$AssertTrue(pdf [ ("("_coupon.display_")"), "the coupon "_coupon.code_" says "_coupon.display)
    }
}

/// A file a PDF reader opens: header, end, only ASCII, the pages it says it has,
/// and a table of objects that points at the objects
Method Sound(pdf As %String, pages As %Integer, what As %String)
{
    do $$$AssertTrue(($extract(pdf, 1, 9) = ("%PDF-1.4"_$char(10))) && ($extract(pdf, *-5, *) = ("%%EOF"_$char(10))), what_": a PDF file from its first line to its last")
    do $$$AssertEquals($locate(pdf, "[^\x00-\x7F]"), 0, "all of it ASCII")
    set count = $length(pdf, "/Type /Page /Parent") - 1
    do $$$AssertTrue((count >= pages) && (count <= 3) && (pdf [ ("/Type /Pages /Count "_count_" ")), count_" page(s), three at most")
    set xref = +$piece(pdf, "startxref"_$char(10), 2)
    do $$$AssertEquals($extract(pdf, xref + 1, xref + 4), "xref", "the end points at the table of objects")
    set table = $extract(pdf, xref + 1, *), objects = $piece($piece(table, $char(10), 2), " ", 2) - 1, good = 1
    for n = 1:1:objects {
        set offset = +$piece(table, $char(10), n + 3)
        if $extract(pdf, offset + 1, offset + $length(n_" 0 obj")) '= (n_" 0 obj") set good = 0
    }
    do $$$AssertTrue((objects = (5 + (2 * count))) && good, "and the table at each of its "_objects_" objects")
    // The first page: what is between "stream" and "endstream", without the line ends around it
    set length = +$piece($piece(pdf, "<< /Length ", 2), " ", 1), from = $find(pdf, "stream"_$char(10)), to = $find(pdf, $char(10)_"endstream")
    do $$$AssertEquals(to - $length($char(10)_"endstream") - from, length, "a page is as long as it says")
}

}
