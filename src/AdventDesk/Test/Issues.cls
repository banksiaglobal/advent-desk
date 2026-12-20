/// Tests of the issues: what the desk says about a lot, a supplier and a damp day,
/// the issue KPIs in SCO and the records behind them, the issues SCO raises from
/// them, logging and closing an issue through the SCO APIs, the context of the
/// analysis process, an issue that is opened again, and an issue SCO raised twice.
/// An issue a test logs is deleted again; an issue a test changes is put back.
/// None of them waits for the production: that is what scripts/smoke-test.sh does.
Class AdventDesk.Test.Issues Extends %UnitTest.TestCase
{

/// The number the next ISS coupon is counted from, as it was before the tests
Property IssueNumber As %Integer;

Method OnBeforeAllTests() As %Status
{
    set ..IssueNumber = $get(^AdventDesk.Config("issueNumber"))
    quit $$$OK
}

/// The issues the tests logged are deleted, so their numbers are free again
Method OnAfterAllTests() As %Status
{
    if ..IssueNumber = "" { kill ^AdventDesk.Config("issueNumber") } else { set ^AdventDesk.Config("issueNumber") = ..IssueNumber }
    quit $$$OK
}

Method TestKinds()
{
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Kind("supplier", "", ""), "supplier", "the category the API stored")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Kind("Expiry", "SuppliersOnNaughtyList", "Supplier"), "expiry", "comes before everything else")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Kind("", "InventoryExpired", "ProductInventory"), "expiry", "then the KPI that raised the issue")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Kind("", "HumidityDampDays", "HumidityDay"), "humidity", "damp days")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Kind("", "suppliersonnaughtylist", ""), "supplier", "whatever the case of its name")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Kind("", "SomeOtherKpi", "Supplier"), "supplier", "then the object the issue is about")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Kind("", "BasketsShort", "Product"), "basket", "baskets that are short")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Kind("something", "", "SalesOrder"), "manual", "and anything else was logged by hand")
    do $$$AssertEquals($listtostring(##class(AdventDesk.Analytics.Kpi).IssueKpis()), "InventoryExpired,HumidityDampDays,SuppliersOnNaughtyList,BasketsShort", "the KPIs that raise issues")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).IssueKind("WarehouseHumidityHigh"), "", "the peak of the humidity raises none")
}

Method TestShapes()
{
    do $$$AssertEquals(##class(AdventDesk.API.Issues).Severity(1)_" "_##class(AdventDesk.API.Issues).Severity(2), "high high", "SCO severity 1 and 2")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).Severity(3)_" "_##class(AdventDesk.API.Issues).Severity(""), "medium medium", "3, and an issue without a severity")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).Severity(4)_" "_##class(AdventDesk.API.Issues).Severity(5), "low low", "4 and 5")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).SeverityNumber("high")_" "_##class(AdventDesk.API.Issues).SeverityNumber("medium")_" "_##class(AdventDesk.API.Issues).SeverityNumber("low"), "1 3 5", "and back")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).SeverityNumber("urgent"), "", "nothing else is a severity")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).Moment("2026-12-11 07:00:00.123"), "2026-12-11T07:00:00Z", "a time of SCO in ISO 8601")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).Moment(""), "", "no time, no text")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).SourceLabel("expiry")_", "_##class(AdventDesk.API.Issues).SourceLabel("manual"), "Expiry rule, Logged by Sam", "the labels of the sources")

    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Fit("Pull it.", "Pack the next."), "Pull it. Pack the next.", "two sentences when they fit")
    set long = "Call "_$translate($justify("", 110), " ", "x")_"."
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Fit(long, "Order elsewhere."), long, "the first one alone when they do not")
    do $$$AssertEquals($length(##class(AdventDesk.Issues.Advice).Fit(long_long)), 128, "and never more than SCO keeps")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).Plain("Butter Sugar Cookies (12 ct)"), "Butter Sugar Cookies", "a part without its pack size")
}

/// The oldest expired lot on the shelves, and all of them together
Method TestAdviceForALot()
{
    set lots = ##class(AdventDesk.Core.Lots).Expired()
    if lots.%Size() = 0 {
        do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("expiry", "", .advice), 0, "no expired lot, nothing to say about the shelf")
        quit
    }
    set lot = lots.%Get(0)
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("expiry", lot.lotId, .advice), 1, "an expired lot")
    set expired = ##class(AdventDesk.Core.Dates).ShortLabel($zdateh(lot.expirationDate, 3))
    do $$$AssertEquals(advice("title"), lot.itemName_": lot expired "_expired_", "_$fnumber(lot.quantity, ",")_" unit"_$select(lot.quantity = 1: "", 1: "s")_" still on the shelf", "its title")
    do $$$AssertEquals($extract(advice("recommendation"), 1, $length(lot.lotCode) + 37), "Pull "_lot.lotCode_" off the shelf and write it off.", "what to do with it")
    set next = ##class(AdventDesk.Core.Lots).ForItem(lot.item).nextLotId
    do $$$AssertTrue($select(next = "": advice("recommendation") [ "reorder", 1: advice("recommendation") [ "Pack LOT-"), "and what to pack instead")
    do $$$AssertTrue($length(advice("recommendation")) <= 128, "in the 128 characters SCO keeps")
    do $$$AssertTrue(advice("cause") [ ("The lot expired on "_##class(AdventDesk.Core.Dates).LongLabel($zdateh(lot.expirationDate, 3))), "why: the day it expired")
    do $$$AssertTrue(advice("impact") [ (lot.itemName_" cannot go into a basket"), "and what it costs")

    set units = 0
    set iterator = lots.%GetIterator()
    while iterator.%GetNext(.index, .each) { set units = units + each.quantity }
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("expiry", "", .advice), 1, "an issue about no lot in particular")
    do $$$AssertEquals(advice("title"), "Write off "_lots.%Size()_" expired lot"_$select(lots.%Size() = 1: "", 1: "s")_" ("_$fnumber(units, ",")_" units)", "is about all of them")
    do $$$AssertTrue(advice("recommendation") [ ("The oldest is "_lot.lotCode), "and names the oldest")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("expiry", "no-such-lot", .advice), 0, "nothing about a lot SCO does not have")
    do $$$AssertEquals($data(advice), 0, "and nothing left over")
}

/// Every supplier: the title is the days GET /suppliers reports on
Method TestAdviceForASupplier()
{
    set body = ##class(AdventDesk.API.Suppliers).ListBody()
    set iterator = body.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .supplier) {
        if '$$$AssertEquals(##class(AdventDesk.Issues.Advice).For("supplier", supplier.id, .advice), 1, supplier.id) continue
        if supplier.weekJudged {
            do $$$AssertEquals(advice("title"), supplier.name_": "_supplier.weekOnTime_" of "_supplier.weekDeliveries_" deliveries on time, "_body.week.label, "the title of "_supplier.id)
        } else {
            do $$$AssertTrue(advice("title") [ " deliveries on time so far", "too few deliveries in the last 7 days to judge by: the title of "_supplier.id)
        }
        // A supplier that promised a truck on the phone is asked about the promise first
        do ##class(AdventDesk.Core.Promises).Standing(supplier.id, ##class(AdventDesk.Config).TodayH(), .standing)
        if standing("waiting") > 0 {
            do $$$AssertEquals($extract(advice("recommendation"), 1, $length(supplier.name) + 12), "Call "_supplier.name_" again:", "who to call again about a broken promise")
        } elseif standing("open") > 0 {
            do $$$AssertEquals($extract(advice("recommendation"), 1, $length(supplier.name) + 10), supplier.name_" promised ", "whose promise to check")
        } else {
            do $$$AssertEquals($extract(advice("recommendation"), 1, $length(supplier.name) + 5), "Call "_supplier.name, "who to call")
            if supplier.inbound > 0 do $$$AssertTrue(advice("recommendation") [ (" its "_supplier.inbound_" shipment"), "about what is on the road")
        }
        do $$$AssertTrue($length(advice("recommendation")) <= 128, "in the 128 characters SCO keeps")
        do $$$AssertTrue(advice("impact") [ (supplier.openOrders_" purchase orders are open"), "and what hangs on it")
        // The cube and the list judge the week of a supplier alike
        set naughty = ##class(AdventDesk.API.Suppliers).Naughty(supplier.weekDeliveries, supplier.weekOnTimePct)
        do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).SupplierWeek(supplier.id) = "Naughty list", naughty, "on the naughty list or not, as the list of suppliers says")
    }
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("supplier", "SUP-NO-SUCH", .advice), 0, "nothing about a supplier SCO does not have")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("supplier", "", .advice), 0, "or about no supplier at all")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("manual", "LOC-WARE-001", .advice), 0, "and nothing about an issue logged by hand")
}

/// The advice to order urgently is given only when a part is short, and names
/// that part and a supplier that delivers it
Method TestUrgentOrder()
{
    set advice = "AdventDesk.Issues.Advice"
    do ##class(AdventDesk.API.Suppliers).Collect(.stats)
    set about = ##class(AdventDesk.API.Suppliers).ListBody().suppliers.%Get(0)
    // The short parts of the board, and the one that misses the most
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    set part = "", worst = "", most = 0, short = ""
    for {
        set part = $order(board("part", part))
        quit:part=""
        continue:$get(board("part", part, "status"))'="short"
        set short = short_$listbuild(part)
        set missing = board("part", part, "needed") - board("part", part, "onShelf") - board("part", part, "onRoad")
        if missing > most set most = missing, worst = part
    }
    set sentence = $classmethod(advice, "UrgentOrder", about.id, .stats)
    do $classmethod(advice, "For", "supplier", about.id, .given)
    do $$$AssertTrue(given("recommendation") '[ "Order urgent parts", "the advice never says to order urgent parts without naming one: "_given("recommendation"))
    if worst = "" {
        do $$$AssertEquals(sentence, "", "no part is short: nothing is to be ordered urgently")
        quit
    }
    set opening = "Order "_##class(AdventDesk.API.Today).PlainName(board("part", worst, "name"))_" urgently from "
    do $$$AssertEquals($extract(sentence, 1, $length(opening)), opening, "the part that misses the most units is the one to order: "_sentence)
    set named = $extract(sentence, $length(opening) + 1, * - 1), supplier = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Supplier WHERE name = ?", named)
    if rs.%Next() set supplier = rs.%Get("uid")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE l.productId = ? AND UPPER(s.supplierId) = UPPER(?)", worst, supplier)
    if 'rs.%Next() || (rs.%Get("n") = 0) set supplier = ""
    do $$$AssertTrue((supplier '= "") && (supplier '= about.id), "from a supplier that has shipped that part, and not the one the advice is about: "_named)
    if (given("recommendation") [ "urgently") do $$$AssertTrue(given("recommendation") [ sentence, "the advice about "_about.name_" carries the sentence when it fits")

    // With the shelves full no part is short, and the sentence is left out
    tstart
    try {
        for n = 1:1:$listlength(short) {
            set lot = ""
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 uid FROM SC_Data.ProductInventory WHERE productId = ? AND siteLocationId = ? AND quantity > 0 ORDER BY expirationDate DESC", $list(short, n), ##class(AdventDesk.Config).WarehouseId())
            if rs.%Next() set lot = rs.%Get("uid")
            if lot '= "" do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET quantity = quantity + 10000000 WHERE uid = ?", lot)
        }
        do ##class(AdventDesk.Core.Baskets).Board(.full)
        if $get(full("count", "short")) = 0 {
            do $$$AssertEquals($classmethod(advice, "UrgentOrder", about.id, .stats), "", "with every part covered nothing is to be ordered urgently")
            do $classmethod(advice, "For", "supplier", about.id, .given)
            do $$$AssertTrue(given("recommendation") '[ "urgent", "and the advice does not say so: "_given("recommendation"))
        } else {
            do $$$AssertTrue(1, "the shelves could not be filled for the test")
        }
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "filling the shelves")
    }
    trollback
}

/// The days of the storm scenario: they are a file, so the numbers are known
Method TestAdviceForADampDay()
{
    if ##class(AdventDesk.Weather.Forecast).StormFile() = "" {
        do $$$AssertSkipped("this instance was installed without the own-dataset folder")
        quit
    }
    do $$$AssertStatusOK(##class(AdventDesk.Weather.Forecast).StoreStorm(.stored), "the week of the file is in SCO")
    set todayH = ##class(AdventDesk.Config).TodayH(), location = ##class(AdventDesk.Config).WarehouseId()
    set last = todayH + 6
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("humidity", ##class(AdventDesk.Weather.Forecast).DayUid("storm", location, last), .advice), 1, "the last day of the storm")
    do $$$AssertEquals(advice("title"), "Loading dock: 93% humidity in the storm scenario for "_$zdate(last, 12)_", "_##class(AdventDesk.Core.Dates).ShortLabel(last), "its title")
    do $$$AssertEquals($extract(advice("recommendation"), 1, $length($zdate(last - 1, 12)) + 34), "Clear the loading dock by "_$zdate(last - 1, 12)_" evening", "the dock is cleared the evening before")
    do $$$AssertTrue($length(advice("recommendation")) <= 128, "in the 128 characters SCO keeps")
    do $$$AssertTrue(advice("cause") [ "The storm scenario has a daily average of 93% relative humidity", "why")
    do $$$AssertTrue(advice("cause") [ ("above "_##class(AdventDesk.Config).HumidityThreshold()_"%"), "against the threshold of the desk")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("humidity", ##class(AdventDesk.Weather.Forecast).DayUid("storm", location, todayH), .advice), 1, "the first day")
    do $$$AssertEquals(advice("title"), "Loading dock: 64% humidity today", "is today")
    do $$$AssertEquals($extract(advice("recommendation"), 1, 28), "Clear the loading dock today", "and so is the clearing")
    do $$$AssertEquals(##class(AdventDesk.Issues.Advice).For("humidity", "hum-day-no-such", .advice), 0, "nothing about a day SCO does not have")
}

/// SCO has the three issue KPIs, each raises issues and names our analysis
/// process, and the records behind each are the ones the API lists
Method TestIssueKpisAreInSco()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data, no KPIs")
        quit
    }
    set kpis = ##class(AdventDesk.Analytics.Kpi).IssueKpis()
    for i = 1:1:$listlength(kpis) {
        set name = $list(kpis, i)
        set definition = ##class(AdventDesk.Analytics.Kpi).Definition(name)
        if '$$$AssertTrue($isobject(definition), name_" is defined in SCO") continue
        do $$$AssertEquals(+definition.issueKpi, 1, "it raises issues")
        do $$$AssertEquals(definition.analysisService, ##class(AdventDesk.Issues.Sco).#PROCESS, "and has them analysed by our process")
        do $$$AssertTrue($length(definition.description) <= 128, "its description fits into an issue")
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Records(definition, .record), "the records that meet its conditions")
        merge records(name) = record
    }
    set name = ##class(AdventDesk.Setup.Production).Name()
    do $$$AssertTrue($isobject(##class(Ens.Config.Production).%OpenId(name).FindItemByConfigName(##class(AdventDesk.Issues.Sco).#PROCESS)), "the process is an item of the SCO production")
    do $$$AssertEquals(##class(AdventDesk.Setup.Production).#ANALYSIS, ##class(AdventDesk.Issues.Sco).#PROCESS, "under the name the KPIs know")

    // Expired lots: the ones of GET /writeoff
    do $$$AssertStatusOK(##class(AdventDesk.Analytics.Kpi).Synchronize(), "cubes are up to date")
    kill record
    do ##class(AdventDesk.Issues.Sco).Records(##class(AdventDesk.Analytics.Kpi).Definition("InventoryExpired"), .record)
    set lots = ##class(AdventDesk.Core.Lots).Expired(), same = 1, count = 0
    set iterator = lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) { set count = count + 1 if '$data(record(lot.lotId)) set same = 0 }
    do $$$AssertEquals(..Count(.record), count, "as many expired lots on the cube as on the write-off list")
    do $$$AssertTrue(same, "and the same ones")

    // Suppliers on the naughty list: the ones GET /suppliers gives that verdict
    kill record
    do ##class(AdventDesk.Issues.Sco).Records(##class(AdventDesk.Analytics.Kpi).Definition("SuppliersOnNaughtyList"), .record)
    set same = 1, count = 0
    set iterator = ##class(AdventDesk.API.Suppliers).ListBody().suppliers.%GetIterator()
    while iterator.%GetNext(.index, .supplier) {
        continue:'##class(AdventDesk.API.Suppliers).Naughty(supplier.weekDeliveries, supplier.weekOnTimePct)
        set count = count + 1
        if '$data(record(supplier.id)) set same = 0
        do $$$AssertEquals($extract(supplier.verdict, 1, 12), "Naughty list", supplier.id_" has the verdict")
    }
    do $$$AssertEquals(..Count(.record), count, "as many suppliers on the naughty list on the cube as in the list")
    do $$$AssertTrue(same, "and the same ones")
    if $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("SuppliersOnNaughtyList", .value), "the KPI has a value") do $$$AssertEquals(value, count, "that number")

    // Damp days: the ones GET /humidity marks
    if '##class(AdventDesk.Analytics.Kpi).HumidityIsCurrent() quit
    kill record
    do ##class(AdventDesk.Issues.Sco).Records(##class(AdventDesk.Analytics.Kpi).Definition("HumidityDampDays"), .record)
    set body = ##class(AdventDesk.API.Humidity).ForecastBody(), same = 1
    set iterator = body.forecast.%GetIterator()
    while iterator.%GetNext(.index, .day) {
        continue:'day.above
        if '$data(record(##class(AdventDesk.Weather.Forecast).DayUid(body.scenario, body.location.id, $zdateh(day.date, 3)))) set same = 0
    }
    do $$$AssertEquals(..Count(.record), body.daysAbove, "as many damp days on the cube as in the forecast")
    do $$$AssertTrue(same, "and the same ones")
}

/// After SCO has looked at the issue KPIs every record behind them has its issue,
/// and GET /issues shows them
Method TestIssuesFollowTheKpis()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data, no KPIs")
        quit
    }
    do $$$AssertStatusOK(##class(AdventDesk.Analytics.Kpi).Synchronize(), "cubes are up to date")
    do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Raise(.report), "SCO looks at the issue KPIs")
    set kpis = ##class(AdventDesk.Analytics.Kpi).IssueKpis()
    for i = 1:1:$listlength(kpis) {
        set name = $list(kpis, i)
        set entry = report.%Get(name)
        if '$$$AssertTrue($isobject(entry), name_" was looked at") continue
        kill record
        do ##class(AdventDesk.Issues.Sco).Records(##class(AdventDesk.Analytics.Kpi).Definition(name), .record)
        set id = "", missing = 0
        for {
            set id = $order(record(id))
            quit:id=""
            if ..Number("SELECT COUNT(*) FROM SC_Data.Issue WHERE triggerType = 'KPI' AND triggerObjectId = ? AND impactedObjectId = ?", name, id) '= 1 set missing = missing + 1
        }
        do $$$AssertEquals(missing, 0, "every record behind "_name_" has one issue")
        do $$$AssertEquals(entry.new + entry.existing, ..Count(.record), "and SCO counted them all")
    }

    set body = ##class(AdventDesk.API.Issues).ListBody()
    do $$$AssertEquals(body.openCount, ..Number("SELECT COUNT(*) FROM SC_Data.Issue WHERE status IS NULL OR status <> 'closed'"), "the open issues of SCO")
    do $$$AssertEquals(body.issues.%Size(), ..Number("SELECT COUNT(*) FROM SC_Data.Issue"), "and all of them")
    do $$$AssertEquals(##class(AdventDesk.API.Today).IssueCoupon().value, body.openCount, "the coupon of Today counts the open ones")
    // The coupon is a warning when an open issue has high severity, worth watching with open issues without one, ok with none
    set high = 0, iterator = body.issues.%GetIterator()
    while iterator.%GetNext(.index, .issue) {
        if (issue.status '= "closed") && (issue.severity = "high") set high = high + 1
    }
    set coupon = ##class(AdventDesk.API.Today).IssueCoupon()
    do $$$AssertEquals(coupon.status, $select(body.openCount = 0: "ok", high > 0: "warning", 1: "watching"), "its status is by the severity of the open issues: "_high_" of "_body.openCount_" are high")
    do $$$AssertEquals(coupon.note, $select(high > 0: high_" of high severity", 1: "in Supply Chain Orchestrator"), "and its note says how many are")
    do $$$AssertTrue($isobject(coupon.how) && ##class(AdventDesk.API.Today).Agrees(coupon, coupon.how), "how it was counted agrees with the figure")
    set good = 1, ordered = 1, previous = "", open = 0, titled = 1
    set iterator = body.issues.%GetIterator()
    while iterator.%GetNext(.index, .issue) {
        if (issue.id = "") || (issue.title = "") || (issue.sourceLabel = "") set good = 0
        if '$listfind($listfromstring(##class(AdventDesk.Issues.Advice).#KINDS), issue.source) set good = 0
        if '$listfind($listbuild("high", "medium", "low"), issue.severity) set good = 0
        if issue.createdAt '? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z" set good = 0
        if issue.status = "open" { set open = open + 1 } elseif (issue.status '= "closed") || (issue.closedAt = "") { set good = 0 }
        if (previous '= "") && (issue.createdAt ] previous) set ordered = 0
        set previous = issue.createdAt
        // An issue of a KPI of ours has a title of its own, analysed or not
        if (issue.kpi '= "") && (##class(AdventDesk.Analytics.Kpi).IssueKind(issue.kpi) '= "") && (issue.title = ##class(AdventDesk.Analytics.Kpi).Definition(issue.kpi).description) set titled = 0
    }
    do $$$AssertTrue(good, "every issue has its id, title, source, severity, status and times")
    do $$$AssertTrue(ordered, "newest first")
    do $$$AssertTrue(titled, "an issue a KPI raised is not left with the description of the KPI")
    do $$$AssertEquals(open, body.openCount, "the count of open issues is the count of open issues")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).ListBody("open").issues.%Size(), open, "the open ones on their own")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).ListBody("closed").issues.%Size(), body.issues.%Size() - open, "and the closed ones")
    do $$$AssertEquals(##class(AdventDesk.API.Issues).ListBody("closed").openCount, open, "with the count of open ones all the same")
}

/// An issue logged from a screen, closed, and gone again
Method TestLogAndClose()
{
    set (uid, long) = ""
    try {
        set before = ..Number("SELECT COUNT(*) FROM SC_Data.Issue")
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: the dock door sticks", "manual", 5, "", "", .uid), "an issue about nothing in particular")
        do $$$AssertTrue(uid ? 1"ISS-"1.N, "gets a number: "_uid)
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(uid), "open", "it is open")
        set issue = ##class(AdventDesk.API.Issues).IssueBody(uid)
        do $$$AssertEquals(issue.id_"|"_issue.title_"|"_issue.source_"|"_issue.sourceLabel_"|"_issue.severity_"|"_issue.status, uid_"|Unit test: the dock door sticks|manual|Logged by Sam|low|open", "as the API shows it")
        do $$$AssertEquals(issue.%GetTypeOf("closedAt")_" "_issue.%GetTypeOf("kpi")_" "_issue.%GetTypeOf("recommendation"), "null null null", "not closed, from no KPI, without advice")
        do $$$AssertEquals(issue.%GetTypeOf("impactedObjectType")_" "_issue.%GetTypeOf("impactedObjectId"), "null null", "and about no record")
        do $$$AssertEquals(..Text("SELECT impactedObjectType || ' ' || impactedObjectId || ' ' || triggerType || ' ' || source FROM SC_Data.Issue WHERE uid = ?", uid), "Location "_##class(AdventDesk.Config).WarehouseId()_" API "_##class(AdventDesk.Issues.Sco).#SOURCE, "in SCO it is about the warehouse and comes from the desk")
        do $$$AssertEquals(##class(AdventDesk.API.Issues).ListBody().issues.%Get(0).id, uid, "the newest issue of the list")

        // A title longer than the description of SCO
        set title = "Unit test: "_$translate($justify("", 150), " ", "x")_" the end"
        set supplier = ..Text("SELECT TOP 1 uid FROM SC_Data.Supplier ORDER BY uid")
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create(title, "supplier", 1, "Supplier", supplier, .long), "an issue about a supplier, with a long title")
        set issue = ##class(AdventDesk.API.Issues).IssueBody(long)
        do $$$AssertEquals(issue.title, title, "keeps the whole title")
        do $$$AssertEquals(issue.source_" "_issue.severity_" "_issue.impactedObjectType_" "_issue.impactedObjectId, "supplier high Supplier "_supplier, "its source, severity and supplier")
        do $$$AssertEquals($length(..Text("SELECT description FROM SC_Data.Issue WHERE uid = ?", long)), 128, "SCO has the first 128 characters as the description")

        do $$$AssertStatusNotOK(##class(AdventDesk.Issues.Sco).Create("Unit test: nobody", "supplier", 3, "Supplier", "SUP-NO-SUCH", .none), "SCO refuses an issue about a supplier it does not have")
        do $$$AssertEquals(none, "", "and there is no such issue")
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.Issue"), before + 2, "two issues more")

        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Close(uid, "Oiled the hinges."), "closed with what was done")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(uid), "closed", "it is closed")
        set issue = ##class(AdventDesk.API.Issues).IssueBody(uid)
        do $$$AssertTrue(issue.closedAt ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z", "with the time it was closed")
        do $$$AssertEquals(..Text("SELECT resolutionType || '|' || resolutionNote || '|' || resolutionUser FROM SC_Data.Issue WHERE uid = ?", uid), "manual|Oiled the hinges.|"_$username, "SCO has how, what was done and by whom")
        set found = 0
        set iterator = ##class(AdventDesk.API.Issues).ListBody("closed").issues.%GetIterator()
        while iterator.%GetNext(.index, .each) { if each.id = uid set found = 1 }
        do $$$AssertTrue(found, "it is among the closed issues")
        // What the desk closes itself carries its name, not the user it runs as
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Close(long, "Unit test: nothing is left to do.", 1), "the desk closes the other issue itself")
        do $$$AssertEquals(..Text("SELECT resolutionType || '|' || resolutionNote || '|' || resolutionUser FROM SC_Data.Issue WHERE uid = ?", long), "manual|Unit test: nothing is left to do.|"_##class(AdventDesk.Issues.Sco).#DESK, "SCO has the desk as the one who closed it")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status("ISS-NO-SUCH"), "", "an issue SCO does not have has no status")
        do $$$AssertEquals(##class(AdventDesk.API.Issues).IssueBody("ISS-NO-SUCH"), "", "and no body")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for each = uid, long {
        if each '= "" do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(each), "the test issue "_each_" is deleted")
    }
}

/// The steps of the analysis process, without the production: the issue is loaded,
/// the supplier is looked at, and the recommendation is in the SCO issue analysis
Method TestAnalysisContext()
{
    set (uid, analysisId) = ""
    try {
        set supplier = ..Text("SELECT TOP 1 uid FROM SC_Data.Supplier ORDER BY uid")
        if supplier = "" {
            do $$$AssertSkipped("no suppliers")
            quit
        }
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: a supplier for the analysis", "supplier", 1, "Supplier", supplier, .uid), "an issue about a supplier")
        // The record SCO makes for a run, already taken so the production leaves it alone
        set analysis = ##class(SC.Core.Data.Internal.IssueAnalysis).%New()
        set analysis.issueId = ..Number("SELECT %ID FROM SC_Data.Issue WHERE uid = ?", uid), analysis.runSequence = 1
        set analysis.status = analysis.#STATUSINPROGRESS
        do $$$AssertStatusOK(analysis.%Save(), "and an analysis record for it")
        set analysisId = analysis.%Id()
        kill analysis

        set request = ##class(SC.Core.BP.Message.IssueAnalysisRequest).%New()
        set request.issueAnalysisId = analysisId, request.issueId = uid, request.targetProcess = ##class(AdventDesk.Issues.Sco).#PROCESS
        set context = ##class(AdventDesk.Issues.Analysis.Context).%New("")
        do context.Load(request)
        do $$$AssertEquals(context.kind, "supplier", "the process sees what the issue is about")
        do context.AdviseSupplier()
        do ##class(AdventDesk.Issues.Advice).For("supplier", supplier, .advice)
        do $$$AssertEquals(context.recommendation, advice("recommendation"), "it takes the advice")
        do context.Save()
        kill context

        set analysis = ##class(SC.Core.Data.Internal.IssueAnalysis).%OpenId(analysisId)
        do $$$AssertEquals(analysis.status, analysis.#STATUSCOMPLETED, "the analysis is completed")
        do $$$AssertEquals(analysis.recommendation, advice("recommendation"), "with the recommendation")
        do $$$AssertEquals(analysis.rootCauseAnalysis_"|"_analysis.impactAnalysis, advice("cause")_"|"_advice("impact"), "the cause and the impact")
        do $$$AssertEquals(analysis.processName, ##class(AdventDesk.Issues.Sco).#PROCESS, "and the name of the process")
        kill analysis
        set issue = ##class(AdventDesk.API.Issues).IssueBody(uid)
        do $$$AssertEquals(issue.recommendation, advice("recommendation"), "GET /issues shows it")
        do $$$AssertEquals(issue.title, "Unit test: a supplier for the analysis", "under the title the issue was logged with")

        // An issue logged by hand gets no advice, and that is not a failure
        set analysis = ##class(SC.Core.Data.Internal.IssueAnalysis).%OpenId(analysisId)
        set analysis.status = analysis.#STATUSINPROGRESS, analysis.recommendation = ""
        do analysis.%Save()
        kill analysis
        set context = ##class(AdventDesk.Issues.Analysis.Context).%New("")
        do context.Load(request)
        set context.kind = "manual"
        do context.Save()
        kill context
        do $$$AssertEquals(..Text("SELECT status || '|' || NVL(recommendation, '') FROM SC_Core_Data_Internal.IssueAnalysis WHERE %ID = ?", analysisId), "completed|", "completed without a recommendation")
        do $$$AssertEquals(##class(AdventDesk.API.Issues).IssueBody(uid).%GetTypeOf("recommendation"), "null", "and the API has none to show")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    if analysisId '= "" do $$$AssertStatusOK(##class(SC.Core.Data.Internal.IssueAnalysis).%DeleteId(analysisId), "the analysis record is deleted")
    if uid '= "" do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(uid), "and the test issue")
}

/// SCO closes the issue of a record that stops meeting the conditions and does not
/// raise it again when the record meets them later: the desk opens it again.
/// An issue a person closed stays closed.
Method TestReopen()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data, no KPIs")
        quit
    }
    do ##class(AdventDesk.Analytics.Kpi).Synchronize()
    do ##class(AdventDesk.Issues.Sco).Raise()
    set definition = ##class(AdventDesk.Analytics.Kpi).Definition("InventoryExpired")
    do ##class(AdventDesk.Issues.Sco).Records(definition, .record)
    set uid = "", rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, impactedObjectId FROM SC_Data.Issue WHERE triggerType = 'KPI' AND triggerObjectId = 'InventoryExpired' AND status = 'open'")
    while rs.%Next() {
        if $data(record(rs.%Get("impactedObjectId"))) set uid = rs.%Get("uid") quit
    }
    if uid = "" {
        do $$$AssertSkipped("no open issue about an expired lot on the shelves")
        quit
    }
    set analyses = ..Number("SELECT MAX(%ID) FROM SC_Core_Data_Internal.IssueAnalysis")
    try {
        do ..Shut(uid, "noLongerValid")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(uid), "closed", "an issue SCO closed by itself")
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Reopen(definition, .reopened), "the desk looks at the closed issues of the KPI")
        do $$$AssertTrue(reopened >= 1, "the lot is still expired on the shelf")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(uid), "open", "so its issue is open again")
        do $$$AssertEquals(..Text("SELECT NVL(resolutionType, '') || '|' || NVL(resolutionUser, '') FROM SC_Data.Issue WHERE uid = ?", uid), "|", "with nothing left of the closing")

        do ..Shut(uid, "manual")
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Reopen(definition, .reopened), "the desk looks again")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(uid), "closed", "an issue a person closed stays closed")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    // Back to what it was: open, and without the analysis the reopening asked for
    set issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", uid)
    set issue.status = issue.#STATUSOPEN, issue.resolutionType = "", issue.resolutionUser = ""
    do $$$AssertStatusOK(issue.%Save(), "the issue is put back")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %ID AS id FROM SC_Core_Data_Internal.IssueAnalysis WHERE %ID > ? AND issueId = ? AND status = 'created'", analyses, issue.%Id())
    while rs.%Next() { do ##class(SC.Core.Data.Internal.IssueAnalysis).%DeleteId(rs.%Get("id")) }
}

/// SCO keeps two issues of one KPI for one record when two callers had it look at
/// the same moment. The desk leaves one: the one something hangs on, or else the
/// older. An issue logged by hand about the same record is not the desk's to remove.
Method TestDuplicates()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data, no KPIs")
        quit
    }
    set sco = "AdventDesk.Issues.Sco", kpi = "InventoryExpired"
    set (twin, manual, older, newer, newest) = "", (action, second) = 0
    try {
        do ##class(AdventDesk.Analytics.Kpi).Synchronize()
        do ##class(AdventDesk.Issues.Sco).Raise()
        // An expired lot on the shelves with the one issue SCO raised for it
        do ##class(AdventDesk.Issues.Sco).Records(##class(AdventDesk.Analytics.Kpi).Definition(kpi), .record)
        set (first, lot, type) = ""
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, impactedObjectType, impactedObjectId FROM SC_Data.Issue WHERE triggerType = 'KPI' AND triggerObjectId = ? AND status = 'open' ORDER BY %ID", kpi)
        while rs.%Next() {
            continue:'$data(record(rs.%Get("impactedObjectId")))
            continue:..OpenOf(kpi, rs.%Get("impactedObjectId"))'=1
            set first = rs.%Get("uid"), lot = rs.%Get("impactedObjectId"), type = rs.%Get("impactedObjectType")
            quit
        }
        if first = "" {
            do $$$AssertSkipped("no expired lot on the shelves with one open issue")
            quit
        }

        // SCO raises a second one, and somebody logs an issue about the same lot by hand
        do $$$AssertStatusOK(..Twin(kpi, type, lot, .twin), "a second issue of the KPI for a lot that has one")
        do $$$AssertStatusOK($classmethod(sco, "Create", "Unit test: the label of the lot is torn", "manual", 5, type, lot, .manual), "and an issue logged by hand about the same lot")
        do $$$AssertEquals(..OpenOf(kpi, lot), 2, "the lot has two open issues of the KPI")
        do $$$AssertStatusOK($classmethod(sco, "Raise", .report), "SCO looks at the issue KPIs")
        do $$$AssertEquals(..OpenOf(kpi, lot), 1, "and the lot is left with one")
        do $$$AssertEquals($classmethod(sco, "Status", first)_" "_$classmethod(sco, "Exists", twin), "open 0", "the older one, which the lot had before: the second is gone")
        do $$$AssertTrue(report.%Get(kpi).duplicates >= 1, "the report counts what was removed")
        do $$$AssertEquals($classmethod(sco, "Status", manual), "open", "the issue logged by hand is left alone")
        do $$$AssertStatusOK($classmethod(sco, "RemoveDuplicates", kpi, .removed), "a second look")
        do $$$AssertEquals(removed, 0, "removes nothing")

        // Something hangs on the newer of two: it is the one to stay. Issues of a KPI
        // that raises none in SCO, so that SCO leaves them alone meanwhile.
        set none = "InventoryExpiringSoon"
        do $$$AssertEquals($listfind(##class(AdventDesk.Analytics.Kpi).IssueKpis(), none)_" "_..Number("SELECT COUNT(*) FROM SC_Data.Issue WHERE triggerObjectId = ?", none), "0 0", none_" raises no issues, and has none")
        do $$$AssertStatusOK(..Twin(none, type, lot, .older), "an issue of that KPI")
        do $$$AssertStatusOK(..Twin(none, type, lot, .newer), "and a later one for the same record")
        do $$$AssertStatusOK(..Points(newer, .action), "which an action of the night shift points to")
        do $$$AssertStatusOK($classmethod(sco, "RemoveDuplicates", none, .removed), "the desk looks at the issues of that KPI")
        do $$$AssertEquals(removed_" "_$classmethod(sco, "Exists", older)_" "_$classmethod(sco, "Status", newer), "1 0 open", "the older one goes: nothing hangs on it")
        // An issue the desk points to is never removed, also when that leaves two
        do $$$AssertStatusOK(..Twin(none, type, lot, .newest), "a third issue for the record")
        do $$$AssertStatusOK(..Points(newest, .second), "which another action points to")
        do $$$AssertStatusOK($classmethod(sco, "RemoveDuplicates", none, .removed), "the desk looks again")
        do $$$AssertEquals(removed_" "_$classmethod(sco, "Status", newer)_" "_$classmethod(sco, "Status", newest), "0 open open", "both stay: each has a row of the desk that points to it")
        do $$$AssertEquals($classmethod(sco, "Status", first)_" "_$classmethod(sco, "Status", manual), "open open", "and neither the issue of the real KPI nor the one logged by hand was touched")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for id = action, second {
        if id do $$$AssertStatusOK(##class(AdventDesk.Data.NightAction).Forget(id), "the action of the test is deleted")
    }
    for each = twin, manual, older, newer, newest {
        if (each '= "") && $classmethod(sco, "Exists", each) do $$$AssertStatusOK($classmethod(sco, "Delete", each), "the test issue "_each_" is deleted")
    }
}

/// An issue as SCO raises one from a KPI for a record, made by hand: a second one
/// when the record has one already. SCO notes the time it was made by itself.
Method Twin(kpi As %String, type As %String, record As %String, Output uid As %String) As %Status
{
    set uid = ""
    set issue = ##class(SC.Data.Issue).%New()
    set issue.uid = $system.Util.CreateGUID(), issue.description = "Unit test: an issue SCO raised twice"
    set issue.triggerType = "KPI", issue.triggerObjectId = kpi, issue.impactedObjectType = type, issue.impactedObjectId = record
    set issue.status = issue.#STATUSOPEN, issue.severity = 5
    set sc = issue.%Save()
    if $$$ISOK(sc) set uid = issue.uid
    quit sc
}

/// A row of the desk that points to an issue: an action of the night shift, of a
/// night long ago and of no kind the night shift knows, so nothing lists it
Method Points(uid As %String, Output id As %Integer) As %Status
{
    set id = 0
    set action = ##class(AdventDesk.Data.NightAction).%New()
    set action.kind = "unit.test", action.cause = "unit test|duplicates|"_uid, action.level = "auto", action.status = "done"
    set action.nightOf = "2000-01-01", action.issueId = uid
    set sc = action.%Save()
    if $$$ISOK(sc) set id = action.%Id()
    quit sc
}

/// The issues of a KPI about a record that are not closed
Method OpenOf(kpi As %String, record As %String) As %Integer
{
    quit ..Number("SELECT COUNT(*) FROM SC_Data.Issue WHERE triggerType = 'KPI' AND triggerObjectId = ? AND impactedObjectId = ? AND (status IS NULL OR status <> 'closed')", kpi, record)
}

/// Closes an issue the way SCO or a person would have
Method Shut(uid As %String, how As %String)
{
    set issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", uid)
    set issue.status = issue.#STATUSCLOSED, issue.resolutionType = how, issue.resolutionUser = $select(how = "manual": "sam", 1: "SYSTEM")
    $$$ThrowOnError(issue.%Save())
}

Method Count(ByRef array) As %Integer
{
    set count = 0, key = ""
    for {
        set key = $order(array(key))
        quit:key=""
        set count = count + 1
    }
    quit count
}

Method Number(sql As %String, args...) As %Integer
{
    quit +..Text(sql, args...)
}

Method Text(sql As %String, args...) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    quit rs.%GetData(1)
}

}
