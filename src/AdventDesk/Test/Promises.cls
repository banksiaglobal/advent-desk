/// Tests of following a call through: when a promise of a supplier counts as kept
/// or broken, how it is written into SCO Issue Management, what the daily check
/// does with it, and what the call sheet shows. The tests touch no shipment: the
/// promises they write are about trucks that arrived on days the data has, and
/// what they write (promises, issues, events) they take out again.
Class AdventDesk.Test.Promises Extends %UnitTest.TestCase
{

/// Kept, broken or open: the rule
Method TestEvaluate()
{
    set day = $zdateh("2026-12-15", 3)
    for case = $listbuild(day - 2, day - 2, "kept", "arrived two days early, asked the same day"), $listbuild(day, day, "kept", "arrived on the promised day"), $listbuild(day, day + 5, "kept", "arrived on the promised day, asked later"), $listbuild(day + 1, day + 1, "broken", "arrived a day late"), $listbuild(day + 1, day + 9, "broken", "arrived a day late, asked later"), $listbuild("", day - 3, "open", "on the road, three days to go"), $listbuild("", day, "open", "on the road on the promised day: the day is not over"), $listbuild("", day + 1, "broken", "not here the day after"), $listbuild("", day + 30, "broken", "not here a month after") {
        do $$$AssertEquals(##class(AdventDesk.Core.Promises).Evaluate(day, $list(case, 1), $list(case, 2)), $list(case, 3), $list(case, 4)_": "_$list(case, 3))
    }
}

/// The sentences of a promise
Method TestTexts()
{
    set day = $zdateh("2026-12-15", 3)
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).Verdict("open", day, "", day - 1), "Promised for Dec 15. The desk checks it on Dec 16.", "an open promise")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).Verdict("open", day, "", day), "Promised for today. The desk checks it on Dec 16.", "an open promise for today")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).Verdict("kept", day, day, day + 1), "Kept: arrived on Dec 15, the promised day.", "kept on the day")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).Verdict("kept", day, day - 1, day), "Kept: arrived on Dec 14, 1 day before the promised Dec 15.", "kept a day early")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).Verdict("kept", day, day - 3, day), "Kept: arrived on Dec 12, 3 days before the promised Dec 15.", "kept three days early")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).Verdict("broken", day, day + 1, day + 1), "Broken: arrived on Dec 16, 1 day after the promised Dec 15.", "broken by a day")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).Verdict("broken", day, day + 3, day + 4), "Broken: arrived on Dec 18, 3 days after the promised Dec 15.", "broken by three days")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).Verdict("broken", day, "", day + 2), "Broken: promised for Dec 15 and not here on Dec 17.", "broken and not here")

    do $$$AssertEquals(##class(AdventDesk.Core.Promises).EventTitle("kept", "North Pole Confections", day, day - 1), "North Pole Confections kept its promise: the truck arrived on Dec 14, promised for Dec 15", "the event of a kept promise")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).EventTitle("broken", "North Pole Confections", day, ""), "North Pole Confections broke its promise: the truck promised for Dec 15 is not here", "the event of a broken promise")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).EventTitle("broken", "North Pole Confections", day, day + 2), "North Pole Confections broke its promise: the truck arrived on Dec 17, promised for Dec 15", "the event of a promise broken by a late truck")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).IssueTitle("North Pole Confections", day - 3, day), "North Pole Confections promised its truck due Dec 12 for Dec 15", "the issue of a promise")
    do $$$AssertEquals(##class(AdventDesk.Core.Promises).IssueTitle("North Pole Confections", "", day), "North Pole Confections promised a truck for Dec 15", "the issue of a promise about a truck without a date")

    for case = $listbuild(0, 0, 0, "No promises written down yet."), $listbuild(1, 0, 0, "1 promise is open, none checked yet."), $listbuild(3, 0, 0, "3 promises are open, none checked yet."), $listbuild(0, 1, 0, "Kept 1 of 1 promise so far."), $listbuild(0, 0, 2, "Kept 0 of 2 promises so far."), $listbuild(1, 2, 1, "Kept 2 of 3 promises so far, 1 more is open."), $listbuild(2, 1, 1, "Kept 1 of 2 promises so far, 2 more are open.") {
        kill standing
        set standing("open") = $list(case, 1), standing("kept") = $list(case, 2), standing("broken") = $list(case, 3)
        do $$$AssertEquals(##class(AdventDesk.Core.Promises).Record(.standing), $list(case, 4), $list(case, 1)_" open, "_$list(case, 2)_" kept, "_$list(case, 3)_" broken")
    }
}

/// A promise from the call to the check: written down and into a new issue, a
/// second one into the same issue, open until its day has passed, then broken;
/// an open promise whose issue was closed gets an issue again
Method TestPromiseAndIssue()
{
    set (first, second, issue) = ""
    set todayH = ##class(AdventDesk.Config).TodayH(), today = ##class(AdventDesk.Config).Today()
    try {
        // A supplier with two trucks on the road, one of them due by today, and no open issue about it:
        // a promise for tomorrow is for a later day than the committed one then, and opens an issue
        set supplier = ""
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId FROM SC_Data.SupplyShipment WHERE status = 'Shipped' GROUP BY supplierId HAVING COUNT(*) >= 2 ORDER BY supplierId")
        while rs.%Next() {
            continue:##class(AdventDesk.Issues.Sco).OpenAbout("Supplier", rs.%Get("supplierId"), "supplier")'=""
            set due = ##class(AdventDesk.Core.Dates).ToH(..Text("SELECT TOP 1 committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND supplierId = ? AND committedTimeOfArrival IS NOT NULL ORDER BY committedTimeOfArrival, uid", rs.%Get("supplierId")))
            continue:(due="")||(due>todayH)
            set supplier = rs.%Get("supplierId")
            quit
        }
        if '$$$AssertNotEquals(supplier, "", "a supplier with two trucks on the road and no open issue: "_supplier) quit
        set name = ##class(AdventDesk.Core.Promises).SupplierName(supplier)
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 2 uid, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND supplierId = ? AND committedTimeOfArrival IS NOT NULL ORDER BY committedTimeOfArrival, uid", supplier)
        do rs.%Next() set truck = rs.%Get("uid"), committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        do rs.%Next() set other = rs.%Get("uid")
        set issuesBefore = ..Number("SELECT COUNT(*) FROM SC_Data.Issue")
        do ##class(AdventDesk.Core.Promises).Standing(supplier, todayH, .before)
        do ##class(AdventDesk.Core.Promises).Standing(supplier, todayH + 2, .beforeLater)
        set fresh = (before("open") + before("waiting")) = 0

        do $$$AssertTrue(##class(AdventDesk.Core.Promises).Shipment(truck, .info) && info("onTheRoad") && (info("arrivedH") = "") && (info("supplier") = supplier), "the truck is on the road and of this supplier")
        do $$$AssertTrue('##class(AdventDesk.Core.Promises).Shipment("no-such-shipment", .info), "SCO has no shipment 'no-such-shipment'")
        do $$$AssertStatusNotOK(##class(AdventDesk.Core.Promises).Make(supplier, "no-such-shipment", todayH + 1, "", "unit test", .none, .noIssue), "and no promise is written about it")
        do $$$AssertEquals(none_"|"_noIssue, "0|", "neither a promise nor an issue")

        // The first promise opens an issue about the supplier
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Make(supplier, truck, todayH + 1, "Unit test: the driver left this morning.", "unit test", .first, .issue, 0), "a promise for tomorrow")
        do $$$AssertTrue((first > 0) && (issue ? 1"ISS-"1.N), "is written down as "_first_" and into the new issue "_issue)
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.Issue"), issuesBefore + 1, "one issue more")
        set body = ##class(AdventDesk.API.Issues).IssueBody(issue)
        do $$$AssertEquals(body.sourceLabel, "Supplier promise", "the issue says that a promise opened it, not a KPI")
        do $$$AssertEquals(body.title_"|"_body.source_"|"_body.severity_"|"_body.status_"|"_body.impactedObjectType_"|"_body.impactedObjectId, ##class(AdventDesk.Core.Promises).IssueTitle(name, committedH, todayH + 1)_"|supplier|medium|open|Supplier|"_supplier, "the issue says who promised what, and is about the supplier")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).OpenAbout("Supplier", supplier, "supplier"), issue, "it is the open issue about the supplier now")
        do ##class(AdventDesk.Data.Promise).Row(first, .row)
        do $$$AssertEquals($listtostring($list(row, 2, 7), "|"), supplier_"|"_truck_"|"_##class(AdventDesk.Core.Dates).ToISO(todayH + 1)_"|"_##class(AdventDesk.Core.Dates).ToISO(committedH)_"|Unit test: the driver left this morning.|"_today, "the promise as it is kept: whose, which truck, for when, due when, what was said, on which day")
        do $$$AssertEquals($listtostring($list(row, 9, 14), "|"), "unit test|open||"_issue_"|1|0", "by whom, open, not checked, its issue, which it opened, no truck awaited")
        do $$$AssertEquals(##class(AdventDesk.Data.Promise).OpenFor(truck), first, "the open promise of the truck")
        do $$$AssertEquals(##class(AdventDesk.Data.Promise).OpenFor(other), 0, "the other truck has none")

        // The second goes into the same issue
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Make(supplier, other, todayH + 3, "", "unit test", .second, .same, 0), "a promise about the other truck")
        do $$$AssertEquals(same, issue, "is written into the issue that is open already")
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.Issue"), issuesBefore + 1, "no further issue")
        do ##class(AdventDesk.Data.Promise).Row(second, .row)
        do $$$AssertEquals($list(row, 12)_"|"_$list(row, 13), issue_"|0", "which it did not open")

        // What the issue advises: the promises come first
        do ##class(AdventDesk.Issues.Advice).For("supplier", supplier, .advice)
        set expected = name_" promised 2 trucks, the first for "_##class(AdventDesk.Core.Dates).ShortLabel(todayH + 1)_". Check on "_##class(AdventDesk.Core.Dates).ShortLabel(todayH + 2)_"."
        if fresh {
            do $$$AssertEquals($extract(advice("recommendation"), 1, $length(expected)), expected, "the advice of the issue names the promises: "_advice("recommendation"))
        } else {
            do $$$AssertTrue(advice("recommendation") [ name, "the advice of the issue names the promises, these and the earlier ones: "_advice("recommendation"))
        }
        do $$$AssertTrue(advice("impact") [ "Promises on the phone: ", "and its impact their record: "_advice("impact"))

        // Open today and tomorrow, broken the day after: a look ahead that stores nothing
        do ##class(AdventDesk.Data.Promise).Row(first, .row)
        for case = $listbuild(0, "open", ""), $listbuild(1, "open", ""), $listbuild(2, "broken", 1), $listbuild(5, "broken", 4) {
            do ##class(AdventDesk.Core.Promises).State(row, todayH + $list(case, 1), .state)
            do $$$AssertEquals(state("status")_"|"_state("days"), $list(case, 2)_"|"_$list(case, 3), $list(case, 1)_" days from now the promise is "_$list(case, 2))
        }
        do ##class(AdventDesk.Core.Promises).Standing(supplier, todayH + 2, .standing)
        do $$$AssertEquals((standing("open") - beforeLater("open"))_" "_(standing("broken") - beforeLater("broken"))_" "_(standing("waiting") - beforeLater("waiting")), "1 1 1", "the day after tomorrow: one open, one broken and its truck not here")

        // The check of today leaves both open, and tells nobody
        set eventsBefore = ##class(AdventDesk.Data.Event).LastId()
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Check(.report, 0), "the check of today")
        do $$$AssertTrue((report.checked >= 2) && (report.kept = 0) && (report.broken = 0) && (report.issuesClosed = 0), "looks at both and decides neither: "_report.%ToJSON())
        do $$$AssertTrue('##class(AdventDesk.Data.Event).Has("promise|"_first) && '##class(AdventDesk.Data.Event).Has("promise|"_second), "no event about them")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(issue), "open", "and the issue stays open")

        // The API: the list and the call sheet
        set list = ##class(AdventDesk.API.Promises).ListBody(supplier)
        do $$$AssertEquals(list.today_"|"_list.supplier.id_"|"_list.supplier.name, today_"|"_supplier_"|"_name, "GET /suppliers/{id}/promises: the day and the supplier")
        do $$$AssertEquals(list.counts.open_"|"_list.counts.kept_"|"_list.counts.broken, (before("open") + 2)_"|"_before("kept")_"|"_before("broken"), "two open promises more")
        set promise = list.promises.%Get(0)
        do $$$AssertEquals(promise.id_"|"_promise.shipmentId_"|"_promise.status_"|"_promise.issueId_"|"_promise.%GetTypeOf("note"), second_"|"_other_"|open|"_issue_"|null", "the newest first, without a note")
        set promise = list.promises.%Get(1)
        do $$$AssertEquals(promise.id_"|"_promise.supplierName_"|"_promise.promisedDate_"|"_promise.note_"|"_promise.madeOn, first_"|"_name_"|"_##class(AdventDesk.Core.Dates).ToISO(todayH + 1)_"|Unit test: the driver left this morning.|"_today, "then the first, as it was said")
        do $$$AssertEquals(promise.%GetTypeOf("id")_" "_promise.%GetTypeOf("arrivalDate")_" "_promise.%GetTypeOf("daysLate")_" "_promise.%GetTypeOf("checkedOn"), "number null null null", "an open promise has no arrival, no days late and no check")
        do $$$AssertTrue((promise.madeAt ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z") && (promise.lines.%Size() > 0) && (promise.verdict '= ""), "with the time of the call, what the truck carries and a sentence: "_promise.verdict)
        do $$$AssertEquals(##class(AdventDesk.API.Promises).ListBody(supplier, "kept").promises.%Size(), before("kept"), "asked for the kept ones only, these two are not among them")
        do $$$AssertEquals(##class(AdventDesk.API.Promises).ListBody("SUP-NO-SUCH"), "", "no list for a supplier SCO does not have")
        do $$$AssertEquals(##class(AdventDesk.API.Promises).CallSheetBody("SUP-NO-SUCH"), "", "and no call sheet")

        set sheet = ##class(AdventDesk.API.Promises).CallSheetBody(supplier)
        do $$$AssertEquals(sheet.today_"|"_sheet.supplier.id_"|"_sheet.trucks.%Size(), today_"|"_supplier_"|"_..Number("SELECT COUNT(*) FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND supplierId = ?", supplier), "GET /suppliers/{id}/call-sheet: every truck of the supplier that is on the road")
        do $$$AssertEquals(sheet.supplier.inbound, sheet.trucks.%Size(), "as many as the supplier list counts")
        do $$$AssertEquals(sheet.openPromises.%Size()_"|"_sheet.history.kept_"|"_sheet.history.broken_"|"_sheet.history.record, (before("open") + 2)_"|"_before("kept")_"|"_before("broken")_"|"_list.record, "its open promises and its record")
        do $$$AssertTrue($listfind($listbuild("revenue", "none"), sheet.impact.kind) && (sheet.impact.summary '= "") && (sheet.headline [ " on the road"), "the figure of the supplier and a headline: "_sheet.headline)
        set (found, last) = 0, sorted = 1
        set iterator = sheet.trucks.%GetIterator()
        while iterator.%GetNext(.index, .each) {
            set revenue = +each.notHere.impact.revenue
            if index && (revenue > last) set sorted = 0
            set last = revenue
            if each.id = truck {
                set found = 1
                do $$$AssertEquals(each.promise.id_"|"_each.promise.status, first_"|open", "the promised truck carries its promise")
                do $$$AssertEquals(each.notHere.%ToJSON(), ##class(AdventDesk.API.Shipments).DelayBody(truck).options.%Pop().%ToJSON(), "and costs what GET /shipments/{id}/delay says when it is not here")
                do $$$AssertEquals(each.daysOverdue, $select((committedH '= "") && (committedH < todayH): todayH - committedH, 1: 0), "days past its committed date: "_each.daysOverdue)
                do $$$AssertTrue((each.%GetTypeOf("purchaseOrders") = "array") && (each.lines.%Size() > 0) && (each.slack '= ""), "with its orders, its lines and its room")
            }
        }
        do $$$AssertTrue(found && sorted, "the trucks stand by what they cost, the dearest first")

        // SCO closes an issue by itself when its KPI recovers: an open promise gets an issue again
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Close(issue, "Unit test: closed while its promises are open."), "the issue is closed while its promises are open")
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Check(.report, 0), "the next check")
        do $$$AssertEquals(report.kept_"|"_report.broken_"|"_report.issuesOpened_"|"_report.issuesClosed, "0|0|1|0", "decides nothing and opens one issue for the two: "_report.%ToJSON())
        do ##class(AdventDesk.Data.Promise).Row(first, .row)
        set again = $list(row, 12)
        do $$$AssertTrue((again '= "") && (again '= issue) && $list(row, 13), "the first promise opened the new issue "_again)
        do ##class(AdventDesk.Data.Promise).Row(second, .row)
        do $$$AssertEquals($list(row, 12)_"|"_$list(row, 13), again_"|0", "the second is written into it")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(again)_" "_##class(AdventDesk.Issues.Sco).Status(issue), "open closed", "the new one is open, the old one stays closed")
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Check(.report, 0), "and the check after it")
        do $$$AssertEquals(report.issuesOpened_"|"_report.issuesClosed, "0|0", "opens and closes nothing")
        set issue = issue_","_again
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for each = first, second {
        if each do ##class(AdventDesk.Alerts.Rules).Forget("promise|"_each)
        if each do $$$AssertStatusOK(##class(AdventDesk.Data.Promise).Forget(each), "the test promise "_each_" is taken out")
    }
    for n = 1:1:$length(issue, ",") {
        set each = $piece(issue, ",", n)
        if each '= "" {
            do ##class(AdventDesk.Data.Event).Forget("issue|"_each)
            do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(each), "the test issue "_each_" is deleted")
        }
    }
}

/// A promise for the committed day of its truck is written down and checked like
/// any other and opens no issue: a truck that is promised on time is nothing to
/// act on. The same truck promised for a later day opens one.
Method TestOnTimePromise()
{
    set (promise, later, issue, truck) = ""
    set todayH = ##class(AdventDesk.Config).TodayH()
    set promises = "AdventDesk.Core.Promises"
    do $$$AssertEquals($classmethod(promises, "OnTime", "2026-12-16", "2026-12-16")_$classmethod(promises, "OnTime", "2026-12-15", "2026-12-16")_$classmethod(promises, "OnTime", "2026-12-17", "2026-12-16")_$classmethod(promises, "OnTime", "2026-12-17", ""), "1100", "on time: the committed day or an earlier one; a truck without a committed day has none")
    try {
        // A truck that is not due yet, with no open issue about it or its supplier and no open promise
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND committedTimeOfArrival IS NOT NULL ORDER BY committedTimeOfArrival DESC, uid")
        while rs.%Next() {
            set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
            quit:committedH<=todayH
            continue:##class(AdventDesk.Issues.Sco).OpenAbout("Supplier", rs.%Get("supplierId"), "supplier")'=""
            continue:##class(AdventDesk.Issues.Sco).OpenAbout("SupplyShipment", rs.%Get("uid"))'=""
            continue:##class(AdventDesk.Data.Promise).OpenFor(rs.%Get("uid"))
            set truck = rs.%Get("uid"), supplier = rs.%Get("supplierId")
            quit
        }
        if truck = "" {
            do $$$AssertTrue(1, "no truck that is not due yet and has nothing open about it")
            quit
        }
        set issuesBefore = ..Number("SELECT COUNT(*) FROM SC_Data.Issue")
        do $$$AssertStatusOK($classmethod(promises, "Make", supplier, truck, committedH, "Unit test: on time", "unit test", .promise, .issue, 0), "a promise for the committed day")
        do $$$AssertTrue((promise > 0) && (issue = ""), "is written down as "_promise_" and into no issue")
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.Issue"), issuesBefore, "SCO has no issue more")
        do ##class(AdventDesk.Data.Promise).Row(promise, .row)
        do $$$AssertEquals($list(row, 10)_"|"_$list(row, 12)_"|"_$list(row, 13), "open||0", "it is open, with no issue")
        do $$$AssertEquals(##class(AdventDesk.Data.Promise).OpenFor(truck), promise, "it is the open promise of the truck")
        set listed = ##class(AdventDesk.API.Promises).ListBody(supplier).promises.%Get(0)
        do $$$AssertEquals(listed.id_"|"_listed.status_"|"_listed.%GetTypeOf("issueId"), promise_"|open|null", "GET /suppliers/{id}/promises has it, without an issue")

        // The daily check looks at it and still opens nothing; the day after the promised one it is broken
        do $$$AssertStatusOK($classmethod(promises, "Check", .report, 0), "the daily check")
        do $$$AssertTrue((report.checked >= 1) && (report.issuesOpened = 0), "looks at it and opens no issue: "_report.%ToJSON())
        do $$$AssertEquals(..Number("SELECT COUNT(*) FROM SC_Data.Issue"), issuesBefore, "still none")
        do $classmethod(promises, "State", row, committedH + 1, .state)
        do $$$AssertEquals(state("status"), "broken", "the day after, with the truck not here, it is broken like any other")

        // The same truck promised for a later day is something to act on
        do $$$AssertStatusOK(##class(AdventDesk.Data.Promise).Forget(promise), "the promise is taken out")
        set promise = ""
        do $$$AssertStatusOK($classmethod(promises, "Make", supplier, truck, committedH + 1, "Unit test: a day late", "unit test", .later, .issue, 0), "a promise for the day after the committed one")
        do $$$AssertTrue((later > 0) && (issue ? 1"ISS-"1.N), "opens the issue "_issue)
        set body = ##class(AdventDesk.API.Issues).IssueBody(issue)
        do $$$AssertEquals(body.source_"|"_body.sourceLabel_"|"_body.%GetTypeOf("kpi"), "supplier|Supplier promise|null", "which says that a promise opened it")
        do $$$AssertEquals(##class(AdventDesk.API.Issues).SourceLabel("supplier")_"|"_##class(AdventDesk.API.Issues).SourceLabel("supplier", "SuppliersOnNaughtyList", issue), "Supplier KPI|Supplier KPI", "an issue a KPI raised keeps its label")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for each = promise, later {
        if each do ##class(AdventDesk.Alerts.Rules).Forget("promise|"_each)
        if each do $$$AssertStatusOK(##class(AdventDesk.Data.Promise).Forget(each), "the test promise "_each_" is taken out")
    }
    if issue '= "" {
        do ##class(AdventDesk.Data.Event).Forget("issue|"_issue)
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(issue), "the test issue "_issue_" is deleted")
    }
}

/// The daily check on trucks that have arrived: a promise for the day of arrival
/// is kept, one for the day before is broken; each is told once, and the issue
/// that was opened for them is closed when every promised truck is here
Method TestKeptAndBroken()
{
    set (kept, broken, awaited, issue, onRoad) = "", abouts = ""
    set todayH = ##class(AdventDesk.Config).TodayH(), today = ##class(AdventDesk.Config).Today()
    try {
        // A supplier with no open issue about it, two of its trucks that have arrived and one on the road
        set supplier = ""
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId FROM SC_Data.SupplyShipment WHERE status = 'Delivered' AND actualTimeOfArrival IS NOT NULL GROUP BY supplierId HAVING COUNT(*) >= 3 ORDER BY supplierId DESC")
        while rs.%Next() {
            continue:##class(AdventDesk.Issues.Sco).OpenAbout("Supplier", rs.%Get("supplierId"), "supplier")'=""
            continue:..Number("SELECT COUNT(*) FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND supplierId = ?", rs.%Get("supplierId"))=0
            set supplier = rs.%Get("supplierId")
            quit
        }
        if '$$$AssertNotEquals(supplier, "", "a supplier with deliveries, a truck on the road and no open issue: "_supplier) quit
        set name = ##class(AdventDesk.Core.Promises).SupplierName(supplier)
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 3 uid, actualTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Delivered' AND actualTimeOfArrival IS NOT NULL AND supplierId = ? ORDER BY actualTimeOfArrival DESC, uid", supplier)
        for n = 1:1:3 { do rs.%Next() set truck(n) = rs.%Get("uid"), arrived(n) = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival")) }
        set onRoad = ..Text("SELECT TOP 1 uid FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND supplierId = ? ORDER BY uid", supplier)
        do ##class(AdventDesk.Core.Promises).Standing(supplier, todayH, .before)
        set eventsBefore = ##class(AdventDesk.Data.Event).LastId()

        // Promises as they would have been made: for the day the truck came, and for the day before another came
        set issue = ""
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Make(supplier, truck(1), arrived(1), "Unit test: kept", "unit test", .kept, .issue, 0), "a promise for the day its truck arrived")
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Make(supplier, truck(2), arrived(2) - 1, "Unit test: broken", "unit test", .broken, .same, 0), "a promise for the day before its truck arrived")
        // A promise for the committed day or earlier opens no issue by itself, so on data
        // where the first truck came on time the issue is the one the broken promise opens
        do $$$AssertTrue((same '= "") && ((issue = same) || (issue = "")), "both stand under one issue, "_same_": the first opens it unless it promised the truck on time, then the broken one does")
        set alone = (issue = ""), issue = same
        set abouts = $listbuild("promise|"_kept, "promise|"_broken)

        // Before the check they are open in the store; the answer says how they stand
        set list = ##class(AdventDesk.API.Promises).ListBody(supplier)
        do $$$AssertEquals(list.promises.%Get(0).status_" "_list.promises.%Get(1).status_" "_list.promises.%Get(0).%GetTypeOf("checkedOn"), "broken kept null", "read before the check they show how they stand, not yet checked")

        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Check(.report, 0), "the daily check")
        do $$$AssertTrue((report.kept = 1) && (report.broken = 1), "decides one kept and one broken: "_report.%ToJSON())
        do ##class(AdventDesk.Data.Promise).Row(kept, .row)
        do $$$AssertEquals($list(row, 10)_"|"_$list(row, 11)_"|"_$list(row, 14), "kept|"_today_"|0", "the first is kept, checked today")
        do ##class(AdventDesk.Data.Promise).Row(broken, .row)
        do $$$AssertEquals($list(row, 10)_"|"_$list(row, 11)_"|"_$list(row, 14), "broken|"_today_"|0", "the second is broken, checked today, and its truck is here")

        // The events
        set events = ##class(AdventDesk.Events.Log).Body(eventsBefore).events
        set told = ""
        set iterator = events.%GetIterator()
        while iterator.%GetNext(.index, .event) {
            continue:$extract(event.type, 1, 8)'="promise."
            set told = told_$listbuild(event.type_"|"_event.title_"|"_event.target_"|"_event.params.supplier)
        }
        do $$$AssertEquals($listlength(told), 2, "two events about promises")
        do $$$AssertTrue($listfind(told, "promise.kept|"_##class(AdventDesk.Core.Promises).EventTitle("kept", name, arrived(1), arrived(1))_"|suppliers|"_supplier) > 0, "promise.kept, leading to the supplier")
        do $$$AssertTrue($listfind(told, "promise.broken|"_##class(AdventDesk.Core.Promises).EventTitle("broken", name, arrived(2) - 1, arrived(2))_"|suppliers|"_supplier) > 0, "promise.broken, leading to the supplier")

        // The issue: every promised truck is here, nothing is left to do
        // Under the issue stand both promises, or the broken one alone when the first opened none
        set verdict = ##class(AdventDesk.Core.Promises).Verdict("broken", arrived(2) - 1, arrived(2), todayH)
        do $$$AssertEquals(report.issuesClosed, 1, "the issue the promises opened is closed")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(issue), "closed", "in SCO too")
        do $$$AssertEquals(..Text("SELECT resolutionNote || '|' || resolutionUser FROM SC_Data.Issue WHERE uid = ?", issue), $select(alone: "Promise "_$zconvert($extract(verdict), "L")_$extract(verdict, 2, *), 1: "Every promised truck is here: 1 of 2 promises kept.")_"|"_##class(AdventDesk.Issues.Sco).#DESK, "with how it ended, closed by the desk itself")

        // The answers after the check
        set list = ##class(AdventDesk.API.Promises).ListBody(supplier)
        do $$$AssertEquals(list.counts.kept_"|"_list.counts.broken_"|"_list.counts.open, (before("kept") + 1)_"|"_(before("broken") + 1)_"|"_before("open"), "one kept and one broken more in the record")
        set promise = list.promises.%Get(0)
        do $$$AssertEquals(promise.id_"|"_promise.status_"|"_promise.arrivalDate_"|"_promise.daysLate_"|"_promise.checkedOn_"|"_promise.verdict, broken_"|broken|"_##class(AdventDesk.Core.Dates).ToISO(arrived(2))_"|1|"_today_"|Broken: arrived on "_##class(AdventDesk.Core.Dates).ShortLabel(arrived(2))_", 1 day after the promised "_##class(AdventDesk.Core.Dates).ShortLabel(arrived(2) - 1)_".", "the broken promise: when its truck came and how late")
        set promise = list.promises.%Get(1)
        do $$$AssertEquals(promise.id_"|"_promise.status_"|"_promise.arrivalDate_"|"_promise.%GetTypeOf("daysLate")_"|"_promise.checkedOn_"|"_promise.verdict, kept_"|kept|"_##class(AdventDesk.Core.Dates).ToISO(arrived(1))_"|null|"_today_"|Kept: arrived on "_##class(AdventDesk.Core.Dates).ShortLabel(arrived(1))_", the promised day.", "the kept promise")
        do $$$AssertEquals(##class(AdventDesk.API.Promises).ListBody(supplier, "broken").promises.%Get(0).id, broken, "asked for the broken ones, it comes first")
        set sheet = ##class(AdventDesk.API.Promises).CallSheetBody(supplier)
        do $$$AssertEquals(sheet.history.kept_"|"_sheet.history.broken_"|"_sheet.history.recent.%Get(0).id_"|"_sheet.history.recent.%Get(1).id, (before("kept") + 1)_"|"_(before("broken") + 1)_"|"_broken_"|"_kept, "the call sheet has them in the history of the supplier")

        // A second check changes nothing and tells nothing
        set eventsAfter = ##class(AdventDesk.Data.Event).LastId()
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Check(.report, 0), "the check again")
        do $$$AssertEquals(report.kept_"|"_report.broken_"|"_report.issuesClosed, "0|0|0", "decides nothing")
        do $$$AssertEquals(##class(AdventDesk.Data.Event).LastId(), eventsAfter, "and tells nothing")

        // A truck that is still on the road, promised for yesterday: broken, and the desk waits for it
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Make(supplier, onRoad, todayH - 1, "Unit test: not here", "unit test", .awaited, .third, 0), "a promise for yesterday about a truck on the road")
        set abouts = abouts_$listbuild("promise|"_awaited)
        do $$$AssertTrue((third '= "") && (third '= issue), "opens a new issue, "_third_": the first one is closed")
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Check(.report, 0), "the check")
        do $$$AssertEquals(report.kept_"|"_report.broken_"|"_report.issuesClosed, "0|1|0", "finds it broken and leaves its issue open")
        do ##class(AdventDesk.Data.Promise).Row(awaited, .row)
        do $$$AssertEquals($list(row, 10)_"|"_$list(row, 14), "broken|1", "broken, its truck awaited")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(third), "open", "the issue is open")
        do ##class(AdventDesk.Issues.Advice).For("supplier", supplier, .advice)
        if before("waiting") = 0 {
            set expected = "Call "_name_" again: the truck promised for "_##class(AdventDesk.Core.Dates).ShortLabel(todayH - 1)_" is not here."
            do $$$AssertEquals($extract(advice("recommendation"), 1, $length(expected)), expected, "and advises to call again: "_advice("recommendation"))
        } else {
            do $$$AssertTrue(advice("recommendation") [ ("Call "_name_" again: "), "and advises to call again: "_advice("recommendation"))
        }
        set promise = ##class(AdventDesk.API.Promises).ListBody(supplier).promises.%Get(0)
        do $$$AssertEquals(promise.status_"|"_promise.%GetTypeOf("arrivalDate")_"|"_promise.daysLate_"|"_promise.verdict, "broken|null|1|Broken: promised for "_##class(AdventDesk.Core.Dates).ShortLabel(todayH - 1)_" and not here on "_##class(AdventDesk.Core.Dates).ShortLabel(todayH)_".", "the answer: broken, no arrival, a day late so far")
        // A broken promise is an alert too
        do ##class(AdventDesk.Data.Alert).Row(##class(AdventDesk.Data.Alert).IdOf("promise|"_awaited), .alertRow)
        set alert = ##class(AdventDesk.API.Alerts).AlertObject(alertRow)
        do $$$AssertEquals(alert.kind_"|"_alert.severity_"|"_alert.target_"|"_alert.params.supplier_"|"_alert.params.shipment, "promise.broken|high|suppliers|"_supplier_"|"_onRoad, "the broken promise is an alert of high severity for the Suppliers screen")
        do $$$AssertEquals(alert.title, name_" broke its promise: the truck promised for "_##class(AdventDesk.Core.Dates).ShortLabel(todayH - 1)_" is not here", "with the title of its event")
        do $$$AssertTrue((alert.text [ ("Promised on the phone on "_##class(AdventDesk.Core.Dates).ShortLabel(todayH)_" for "_##class(AdventDesk.Core.Dates).ShortLabel(todayH - 1))) && ($piece(alert.text, ". ", *) = ("Call "_name_" again.")), "its text says when it was promised and to call again: "_alert.text)
        set delay = ##class(AdventDesk.API.Shipments).DelayBody(onRoad)
        do $$$AssertEquals($select($isobject(alert.impact): alert.impact.%ToJSON(), 1: ""), delay.options.%Get(delay.options.%Size() - 1).impact.%ToJSON(), "its price is that of the truck not being here by the horizon")
        do ##class(AdventDesk.Data.Alert).Row(##class(AdventDesk.Data.Alert).IdOf("promise|"_broken), .alertRow)
        do $$$AssertEquals($list(alertRow, 5)_"|"_$list(alertRow, 10)_"|"_($list(alertRow, 7) [ "The truck arrived on "), "medium||1", "the promise broken by a truck that arrived a day late is an alert of medium severity, without a price")
        do $$$AssertEquals(##class(AdventDesk.Data.Alert).IdOf("promise|"_kept), 0, "a kept promise is no alert")
        do $$$AssertStatusOK(##class(AdventDesk.Core.Promises).Check(.report, 0), "one more check")
        do $$$AssertEquals(##class(AdventDesk.Data.Event).Has("alert|"_alert.id)_"|"_report.broken, "1|0", "raises nothing again")
        do $$$AssertEquals(##class(AdventDesk.Data.Promise).OpenFor(onRoad), 0, "the truck has no open promise, a new one can be written")
        set sheet = ##class(AdventDesk.API.Promises).CallSheetBody(supplier)
        set iterator = sheet.trucks.%GetIterator()
        while iterator.%GetNext(.index, .each) {
            if each.id = onRoad do $$$AssertEquals(each.promise.id_"|"_each.promise.status, awaited_"|broken", "on the call sheet the truck carries its broken promise")
        }
        set issue = issue_","_third
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for each = kept, broken, awaited {
        if each do ##class(AdventDesk.Alerts.Rules).Forget("promise|"_each)
        if each do $$$AssertStatusOK(##class(AdventDesk.Data.Promise).Forget(each), "the test promise "_each_" is taken out")
    }
    for n = 1:1:$listlength(abouts) { do ##class(AdventDesk.Data.Event).Forget($list(abouts, n)) }
    for n = 1:1:$length(issue, ",") {
        set each = $piece(issue, ",", n)
        if each '= "" {
            do ##class(AdventDesk.Data.Event).Forget("issue|"_each)
            do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(each), "the test issue "_each_" is deleted")
        }
    }
}

Method Number(sql As %String, args...) As %Numeric
{
    quit +..Text(sql, args...)
}

Method Text(sql As %String, args...) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    quit $select(rs.%Next(): rs.%GetData(1), 1: "")
}

}
