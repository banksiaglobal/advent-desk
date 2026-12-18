/// Tests of the night shift: the policy and what it can never allow, a run that
/// only lists, the journal with its signatures and what can be taken back, the
/// letter to a store, the issues the desk tidies up and the lines of the morning.
/// The rows they make live in a transaction that is rolled back, and so do the two
/// issues and the two arrivals of the tidying test; nothing is sent, SCO keeps no
/// issue and no lot leaves a shelf.
Class AdventDesk.Test.Night Extends %UnitTest.TestCase
{

/// Stands in for the mail server: AdventDesk.Alerts.Channels.Send() calls it
ClassMethod Send(channel As %String, subject As %String, text As %String, Output error As %String) As %Boolean
{
    set %AdventDeskTestSent($increment(%AdventDeskTestSent)) = $listbuild(channel, subject, text)
    set error = ""
    quit 1
}

Method OnBeforeOneTest(testname As %String) As %Status
{
    kill %AdventDeskAlertSetting, %AdventDeskNightPolicy, %AdventDeskTestSent, %AdventDeskAlertSender
    for name = "alertSmtpHost", "alertTo", "alertTelegramToken", "alertTelegramChat", "supplierSimulator", "supplierRequests", "nightLetters" {
        set %AdventDeskAlertSetting(name) = ""
    }
    for i = 1:1:$length(##class(AdventDesk.Night.Policy).#KINDS, ",") {
        set %AdventDeskNightPolicy($piece(##class(AdventDesk.Night.Policy).#KINDS, ",", i)) = ""
    }
    quit $$$OK
}

Method OnAfterOneTest(testname As %String) As %Status
{
    kill %AdventDeskAlertSetting, %AdventDeskNightPolicy, %AdventDeskTestSent, %AdventDeskAlertSender
    quit $$$OK
}

ClassMethod Rows() As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM AdventDesk_Data.NightAction")
    quit $select(rs.%Next(): +rs.%Get("n"), 1: 0)
}

/// The n of a query that counts
ClassMethod Count(sql As %String, args...) As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    quit $select(rs.%Next(): +rs.%Get("n"), 1: 0)
}

/// A letter that waits for a signature, saved
ClassMethod Letter(night As %String, cause As %String) As AdventDesk.Data.NightAction
{
    set action = ##class(AdventDesk.Night.Shift).New("store.letter", cause, "sign", night, "test")
    set action.what = "Write to Unit Test Market: 4 baskets it has on order may be short"
    set action.why = "A test", action.baskets = 4, action.revenue = 200, action.display = "4 baskets, $200", action.storeId = "CUST-TEST"
    set action.draft = {"toName": "Unit Test Market", "subject": "Your order: 4 baskets may be short", "text": "Dear Unit Test Market, ..."}.%ToJSON()
    do action.%Save()
    quit action
}

Method TestPolicy()
{
    set policy = "AdventDesk.Night.Policy"
    do $$$AssertEquals($classmethod(policy, "Level", "truck.issue")_"|"_$classmethod(policy, "Level", "truck.ask")_"|"_$classmethod(policy, "Level", "lot.writeoff")_"|"_$classmethod(policy, "Level", "store.letter"), "auto|sign|sign|sign", "by itself the desk only logs issues in SCO; everything else waits for a signature")
    set %AdventDeskAlertSetting("supplierRequests") = "yes"
    do $$$AssertEquals($classmethod(policy, "Level", "truck.ask"), "auto", "told to ask its suppliers, the desk asks by itself")
    set %AdventDeskAlertSetting("supplierRequests") = "", %AdventDeskAlertSetting("supplierSimulator") = "1"
    do $$$AssertEquals($classmethod(policy, "Level", "truck.ask"), "auto", "and when a simulator answers")
    set %AdventDeskNightPolicy("truck.ask") = "sign"
    do $$$AssertEquals($classmethod(policy, "Level", "truck.ask")_##class(AdventDesk.Supplier.Desk).AutoAsk(), "sign0", "unless the policy says a person signs: then the rounds of the production ask nobody")
    set %AdventDeskNightPolicy("truck.ask") = "off"
    do $$$AssertEquals($classmethod(policy, "Level", "truck.ask"), "off", "or that the desk leaves it alone")

    // What can never be done without a person
    set %AdventDeskNightPolicy("lot.writeoff") = "auto", %AdventDeskNightPolicy("store.letter") = "auto"
    do $$$AssertEquals($classmethod(policy, "Level", "lot.writeoff")_"|"_$classmethod(policy, "Level", "store.letter"), "sign|sign", "a level the kind does not allow counts for nothing: expired lots and letters stay with a person")
    do $$$AssertTrue($classmethod(policy, "Set", "lot.writeoff", "auto") [ "never written off without a person", "and nobody can set it: "_$classmethod(policy, "Set", "lot.writeoff", "auto"))
    do $$$AssertTrue($classmethod(policy, "Set", "store.letter", "auto") [ "never leaves without a person", "nor for the letters")
    do $$$AssertTrue($classmethod(policy, "Set", "truck.wash", "auto") [ "is no kind of action", "a kind the desk does not know is refused")
    do $$$AssertTrue($classmethod(policy, "Set", "truck.issue", "always") [ "one of: auto, sign, off", "and so is a level it does not know")

    kill %AdventDeskNightPolicy
    tstart
    try {
        do $$$AssertEquals($classmethod(policy, "Set", "truck.issue", "sign"), "", "a level is set")
        do $$$AssertEquals($classmethod(policy, "Level", "truck.issue"), "sign", "and holds")
        do $$$AssertEquals($classmethod(policy, "Set", "truck.issue", ""), "", "nothing puts the kind back")
        do $$$AssertEquals($classmethod(policy, "Level", "truck.issue"), "auto", "to its default")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "setting a level")
    }
    trollback

    do $$$AssertEquals($classmethod(policy, "LettersLeave"), 0, "no letter leaves a server that was told nothing")
    set %AdventDeskAlertSetting("nightLetters") = "1"
    do $$$AssertEquals($classmethod(policy, "LettersLeave"), 0, "nor one that has no mail server")
    set %AdventDeskAlertSetting("alertSmtpHost") = "smtp.test", %AdventDeskAlertSetting("alertTo") = "sam@crunchco.example"
    do $$$AssertEquals($classmethod(policy, "LettersLeave"), ##class(AdventDesk.Alerts.Channels).SwitchedOn("email"), "told to, and with the e-mail channel on, they leave")

    set body = $classmethod(policy, "Body")
    do $$$AssertEquals(body.kinds.%Size(), 4, "the policy lists its four kinds")
    do $$$AssertEquals(body.kinds.%Get(2).allowed.%ToJSON(), "[""sign"",""off""]", "lot.writeoff cannot be auto")
    do $$$AssertTrue(body.kinds.%Get(2).never '= "", "and says why")
    do $$$AssertEquals(body.kinds.%Get(0).%GetTypeOf("never"), "null", "truck.issue has no such rule")
}

Method TestDryRun()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() do $$$AssertSkipped("The contest dataset is not loaded") quit
    set before = ..Rows(), ran = $get(^AdventDesk.Night("ran", ##class(AdventDesk.Config).Today()))
    do $$$AssertStatusOK(##class(AdventDesk.Night.Shift).Run("test", .report, 1, .planned), "a run that only lists")
    do $$$AssertEquals(..Rows(), before, "stores nothing")
    do $$$AssertEquals($get(^AdventDesk.Night("ran", ##class(AdventDesk.Config).Today())), ran, "and does not count as the run of the night")
    do $$$AssertEquals(report.made, planned.%Size(), "it counts what it lists: "_planned.%Size()_" action(s)")
    set iterator = planned.%GetIterator(), wrong = "", (issues, asks, lots) = 0
    while iterator.%GetNext(.index, .action) {
        if (action.status '= "planned") || (action.what = "") || (action.why = "") || (action.%GetTypeOf("id") '= "null") set wrong = wrong_" "_index
        if (action.kind = "lot.writeoff") || (action.kind = "store.letter"), action.level '= "sign" set wrong = wrong_" level"_index
        if action.kind = "truck.issue" set issues = issues + 1 if action.impact.baskets '> 0 set wrong = wrong_" figure"_index
        if action.kind = "truck.ask" set asks = asks + 1
        // The journal names a truck by its supplier, its day and what it carries, never by its id, and has no clock time in its words
        if (action.kind = "truck.issue") || (action.kind = "truck.ask") {
            set carries = ##class(AdventDesk.Scenario.Desk).Carries(action.shipmentId)
            if (action.what [ action.shipmentId) || (action.why [ action.shipmentId) || ((carries '= "") && (action.what '[ (" with "_carries))) set wrong = wrong_" truck"_index
        }
        if (action.what [ " UTC") || (action.why [ " UTC") || (action.result [ " UTC") set wrong = wrong_" clock"_index
        if action.kind = "lot.writeoff" set lots = lots + 1
    }
    do $$$AssertEquals(wrong, "", "every action is planned, says what and why, and has no id; a truck has baskets behind it; lots and letters wait for a person")
    do $$$AssertTrue(lots <= 1, "the expired lots are one proposal")
    do $$$AssertEquals(lots, (##class(AdventDesk.Core.Lots).Expired().%Size() > 0), "made when there are expired lots on the shelves")

    for i = 1:1:$length(##class(AdventDesk.Night.Policy).#KINDS, ",") {
        set %AdventDeskNightPolicy($piece(##class(AdventDesk.Night.Policy).#KINDS, ",", i)) = "off"
    }
    do $$$AssertStatusOK(##class(AdventDesk.Night.Shift).Run("test", .report, 1, .planned), "with every kind off")
    do $$$AssertEquals(planned.%Size(), 0, "the desk leaves everything alone")
}

Method TestJournal()
{
    set shift = "AdventDesk.Night.Shift", night = "2000-01-01"
    tstart
    try {
        do $$$AssertEquals($classmethod(shift, "Line", night), "", "a night without a journal has no line")
        do $$$AssertEquals($classmethod(shift, "Headline", night, ""), "The night shift has not run for this day yet.", "and says that it has not run")
        do $$$AssertEquals($classmethod(shift, "Headline", night, "2000-01-01T00:05:00Z"), "The night shift found nothing to do.", "or that it found nothing")

        set first = ..Letter(night, "store.letter|CUST-TEST|unit-test-1"), second = ..Letter(night, "store.letter|CUST-TEST|unit-test-2")
        do $$$AssertEquals(##class(AdventDesk.Data.NightAction).ByCause("store.letter|CUST-TEST|unit-test-1"), first.%Id(), "a cause has one row")
        do $$$AssertStatusNotOK(..Letter(night, "store.letter|CUST-TEST|unit-test-1").%Save(), "and never a second")
        do $$$AssertEquals($classmethod(shift, "Line", night), "Night shift: the desk did nothing itself, 2 things wait for a signature.", "two letters wait")

        set body = $classmethod(shift, "ActionObject", first)
        do $$$AssertEquals(body.status_"|"_body.level_"|"_body.can.approve_body.can.reject_body.can.cancel, "awaiting|sign|110", "a prepared action can be approved or rejected, not taken back")
        do $$$AssertEquals(body.letter.toName_"|"_body.letter.sent, "Unit Test Market|0", "it carries its letter, not sent")
        do $$$AssertEquals(body.impact.display, "4 baskets, $200", "and its figure")

        do $$$AssertTrue($classmethod(shift, "Cancel", first.%Id(), "sam", .action, .code) [ "reject it instead", "nothing done, nothing to take back")
        do $$$AssertEquals(code, "conflict", "that is a conflict")

        do $$$AssertEquals($classmethod(shift, "Sign", first.%Id(), 1, "sam", .action, .code), "", "Sam approves the first")
        do $$$AssertEquals(action.status_"|"_action.decidedBy_"|"_action.sent, "approved|sam|0", "approved, and not sent: this server sends no letters")
        do $$$AssertTrue(action.result [ "stays a draft", action.result)
        do $$$AssertTrue($classmethod(shift, "Sign", first.%Id(), 0, "olga", .action, .code) [ "does not wait for a signature", "it cannot be signed twice")
        do $$$AssertEquals($classmethod(shift, "ActionObject", action).can.cancel, 1, "a letter that never left can be taken back")
        do $$$AssertEquals($classmethod(shift, "Cancel", first.%Id(), "olga", .action, .code), "", "Olga takes it back")
        do $$$AssertEquals(action.status_"|"_action.cancelledBy, "cancelled|olga", "cancelled, by her")
        do $$$AssertTrue($classmethod(shift, "Cancel", first.%Id(), "olga", .action, .code) [ "nothing to take back", "once")

        do $$$AssertEquals($classmethod(shift, "Sign", second.%Id(), 0, "sam", .action, .code), "", "Sam rejects the second")
        do $$$AssertEquals(action.status, "rejected", "rejected")
        do $$$AssertEquals($classmethod(shift, "Headline", night, "x"), "While the desk was closed it did nothing itself and prepared 2 for a signature, all signed. 1 thing was taken back.", "the headline of the night")
        do $$$AssertEquals($classmethod(shift, "Line", night), "Night shift: the desk did nothing itself, everything it prepared is signed.", "and its line")

        // A server that sends letters: the approved letter leaves, and cannot be taken back
        set %AdventDeskAlertSender = ..%ClassName(1), %AdventDeskAlertSetting("nightLetters") = "1"
        set %AdventDeskAlertSetting("alertSmtpHost") = "smtp.test", %AdventDeskAlertSetting("alertTo") = "sam@crunchco.example"
        if ##class(AdventDesk.Night.Policy).LettersLeave() {
            set third = ..Letter(night, "store.letter|CUST-TEST|unit-test-3")
            do $$$AssertEquals($classmethod(shift, "Sign", third.%Id(), 1, "sam", .action, .code), "", "approved where letters leave")
            do $$$AssertEquals(action.status_"|"_action.sent_"|"_$get(%AdventDeskTestSent), "approved|1|1", "the letter left, once")
            do $$$AssertEquals($list(%AdventDeskTestSent(1), 1, 2), $listbuild("email", "Your order: 4 baskets may be short"), "by e-mail, with its subject")
            do $$$AssertTrue($classmethod(shift, "Cancel", third.%Id(), "sam", .action, .code) [ "cannot be taken back", "what was sent cannot be taken back")
        }

        do $$$AssertTrue($classmethod(shift, "Sign", 999999999, 1, "sam", .action, .code) [ "has no action", "an action the journal does not have")
        do $$$AssertEquals(code, "not_found", "is not found")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "the journal")
    }
    trollback
}

/// Expired lots: a proposal names lots; what is not expired any more is left alone
Method TestLots()
{
    set shift = "AdventDesk.Night.Shift"
    tstart
    try {
        set action = $classmethod(shift, "New", "lot.writeoff", "lot.writeoff|unit-test", "sign", "2099-01-01", "test")
        set action.lots = "[""LOT-NO-SUCH-UNIT-TEST""]"
        do $$$AssertEquals(action.status, "awaiting", "a write-off waits for a signature")
        do $$$AssertEquals($classmethod(shift, "Execute", action, "sam"), 1, "approving one whose lots are gone")
        do $$$AssertTrue(action.result [ "Nothing written off", "writes nothing off: "_action.result)
        do $$$AssertTrue($classmethod(shift, "CanUndo", action) [ "Cannot be taken back", "and a write-off is never taken back")
        set ask = $classmethod(shift, "New", "truck.ask", "truck.ask|unit-test", "auto", "2099-01-01", "desk")
        do $$$AssertEquals(ask.status, "done", "what the desk does itself is done")
        do $$$AssertTrue($classmethod(shift, "CanUndo", ask) [ "the question has left", "a question cannot be taken back either")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "the lots")
    }
    trollback
}

/// The desk tidies up what it opened and nothing else. An action that was signed
/// when somebody had logged an issue about the truck already names that issue,
/// and logged none: when the truck arrives the issue stays open for whoever
/// logged it. The issue the desk logged itself is closed.
Method TestTidy()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() do $$$AssertSkipped("The contest dataset is not loaded") quit
    set shift = "AdventDesk.Night.Shift", sco = "AdventDesk.Issues.Sco", night = "2000-01-01"
    // Two trucks on the road that no open issue is about
    set (theirTruck, ownTruck) = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY uid")
    while rs.%Next() && (ownTruck = "") {
        continue:'##class(AdventDesk.Core.Promises).Shipment(rs.%Get("uid"), .info)||'info("onTheRoad")
        continue:$classmethod(sco, "OpenAbout", "SupplyShipment", info("id"))'=""
        if theirTruck = "" { set theirTruck = info("id") } else { set ownTruck = info("id") }
    }
    if ownTruck = "" {
        do $$$AssertTrue(1, "no two trucks on the road that no open issue is about")
        quit
    }
    set issues = ..Count("SELECT COUNT(*) AS n FROM SC_Data.Issue"), number = $get(^AdventDesk.Config("issueNumber"))
    set arrival = ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Config).TodayH())_" 06:00:00"
    tstart
    try {
        // The desk prepares an issue about a truck; before anybody signs, a person logs one
        set prepared = $classmethod(shift, "New", "truck.issue", "truck.issue|unit-test-theirs", "sign", night, "test")
        set prepared.what = "Log an issue in SCO: a truck of the unit test is likely late", prepared.why = "A test"
        set prepared.baskets = 4, prepared.revenue = 200, prepared.display = "4 baskets, $200", prepared.shipmentId = theirTruck
        do $$$AssertStatusOK(prepared.%Save(), "the desk prepares an issue about a truck")
        do $$$AssertStatusOK($classmethod(sco, "Create", "Unit test: a person logged this about the truck", "supplier", 3, "SupplyShipment", theirTruck, .theirs), "and a person logs one about the same truck")
        do $$$AssertEquals($classmethod(shift, "Sign", prepared.%Id(), 1, "sam", .signed, .code), "", "the proposal is approved all the same")
        do $$$AssertEquals(signed.status_"|"_signed.issueId, "approved|"_theirs, "it names the issue that was there")
        do $$$AssertTrue($extract(signed.result, 1, 15) = "Nothing logged:", "and says that it logged nothing: "_signed.result)
        do $$$AssertEquals(..Count("SELECT COUNT(*) AS n FROM SC_Data.Issue"), issues + 1, "SCO has the one issue, not two")
        do $$$AssertEquals($classmethod(shift, "Logged", signed), 0, "that issue is not one the desk logged")
        do $$$AssertTrue($classmethod(shift, "CanUndo", signed) [ "is not the desk's to close", "so it cannot be taken back through the journal")
        do $$$AssertEquals($classmethod(shift, "ActionObject", signed).can.cancel, 0, "and the screen offers no way to")

        // An issue the desk did log, as Execute() writes it down
        do $$$AssertStatusOK($classmethod(sco, "Create", "Unit test: the desk logged this about a truck", "supplier", 3, "SupplyShipment", ownTruck, .own), "the desk logs an issue about another truck")
        set done = $classmethod(shift, "New", "truck.issue", "truck.issue|unit-test-own", "auto", night, "desk")
        set done.what = "Log an issue in SCO: another truck of the unit test is likely late", done.why = "A test"
        set done.shipmentId = ownTruck, done.issueId = own, done.result = "Issue "_own_" is in SCO Issue Management."
        do $$$AssertStatusOK(done.%Save(), "and writes it into the journal")
        do $$$AssertEquals($classmethod(shift, "Logged", done)_"|"_$classmethod(shift, "CanUndo", done), "1|", "that one is the desk's, and can be taken back")

        // While the trucks are on the road nothing is closed
        set report = {"closed": 0}
        do $classmethod(shift, "Tidy", report)
        do $$$AssertEquals($classmethod(sco, "Status", theirs)_"|"_$classmethod(sco, "Status", own), "open|open", "with both trucks on the road both issues stay open")

        // Both trucks arrive
        for truck = theirTruck, ownTruck {
            set arrived = ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.SupplyShipment SET status = 'Delivered', actualTimeOfArrival = ? WHERE uid = ?", arrival, truck)
            do $$$AssertEquals(arrived.%SQLCODE_"|"_arrived.%ROWCOUNT, "0|1", "a truck arrives")
        }
        set report = {"closed": 0}
        do $classmethod(shift, "Tidy", report)
        do $$$AssertEquals($classmethod(sco, "Status", theirs), "open", "the issue of the person stays open when its truck arrives: it is not the desk's to close")
        do $$$AssertEquals($classmethod(sco, "Status", own), "closed", "the issue the desk logged is closed")
        do $$$AssertTrue(report.closed >= 1, "and counted: "_report.closed)
        do signed.%Reload(), done.%Reload()
        do $$$AssertTrue(signed.result '[ "The truck arrived", "the journal says nothing more about the first: "_signed.result)
        do $$$AssertTrue(done.result [ ": the desk closed the issue.", "and says that the desk closed the second: "_done.result)
        do $classmethod(shift, "Tidy", report)
        do $$$AssertEquals($classmethod(sco, "Status", theirs), "open", "another night leaves it alone as well")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "tidying up")
    }
    trollback
    // The numbers of the two issues are free again
    if number = "" { kill ^AdventDesk.Config("issueNumber") } else { set ^AdventDesk.Config("issueNumber") = number }
    do $$$AssertEquals(..Count("SELECT COUNT(*) AS n FROM SC_Data.Issue")_"|"_..Count("SELECT COUNT(*) AS n FROM SC_Data.SupplyShipment WHERE status = 'Shipped' AND uid IN (?, ?)", theirTruck, ownTruck), issues_"|2", "the test left the issues of SCO as they were and both trucks on the road")
}

/// What SCO answers when it is asked to close an issue it still analyses: the desk
/// tells "wait" from a refusal by the text, so the night shift answers 409 and not 502
Method TestAnalysing()
{
    set waiting = $$$ERROR($$$GeneralError, "Issue Analysis for [ISS-1004] is in progress. Wait for the analysis to be completed. The current status is [created]")
    set running = $$$ERROR($$$GeneralError, "Error getting status of Custom Business Process run")
    set down = $$$ERROR($$$GeneralError, "ErrProductionNotRunning: Production not running")
    do $$$AssertTrue(##class(AdventDesk.Issues.Sco).Analysing(waiting), "an analysis that waits for its turn: wait")
    do $$$AssertTrue(##class(AdventDesk.Issues.Sco).Analysing(running), "an analysis whose status SCO cannot read at that moment: wait")
    do $$$AssertTrue('##class(AdventDesk.Issues.Sco).Analysing(down), "a production that is not running is a refusal, not a wait")
    do $$$AssertTrue('##class(AdventDesk.Issues.Sco).Analysing($$$ERROR($$$GeneralError, "SCO did not close the issue")), "so is an issue that SCO left open with no word")
    do $$$AssertTrue('##class(AdventDesk.Issues.Sco).Analysing($$$OK), "an issue that was closed is no wait")
}

Method TestLetter()
{
    set board("basket", "PROD-A", "name") = "Winter Test Basket", board("basket", "PROD-A", "demand") = 1200
    set board("basket", "PROD-A", "withTrucks") = 860, board("basket", "PROD-A", "limiting") = "PART-X"
    set board("part", "PART-X", "name") = "Test Truffles (12 ct)"
    set board("basket", "PROD-B", "name") = "Small Test Tray", board("basket", "PROD-B", "demand") = 90
    set board("basket", "PROD-B", "withTrucks") = 80, board("basket", "PROD-B", "limiting") = ""
    set lines("PROD-A") = 12, lines("PROD-B") = 1
    set draft = ##class(AdventDesk.Night.Letter).Draft(.board, .lines, "Unit Test Market", "Dec 24")
    do $$$AssertEquals(draft.subject, "Your order for Dec 24: 13 baskets may be short", "the subject counts the baskets of the store")
    do $$$AssertEquals(draft.toName_"|"_draft.%GetTypeOf("to"), "Unit Test Market|null", "the letter names the store; the dataset has no address for it")
    do $$$AssertTrue(draft.text [ "- 12 x Winter Test Basket: the plan to Dec 24 needs 1,200, the shelf and every truck on the road build 860, held back by Test Truffles", "a basket with its figures and what holds it back")
    do $$$AssertTrue(draft.text [ "- 1 x Small Test Tray: the plan to Dec 24 needs 90, the shelf and every truck on the road build 80.", "one with nothing named")
    do $$$AssertTrue($extract(draft.text, 1, 22) = "Dear Unit Test Market,", "it greets the store")
    set why = ##class(AdventDesk.Night.Letter).Why(.board, .lines, "Unit Test Market", "Dec 24")
    do $$$AssertTrue((why [ "12 x Winter Test Basket") && (why [ "Which orders go short is not decided"), "the reason has the same figures and says what is not known")
}

Method TestRuns()
{
    set shift = "AdventDesk.Night.Shift", day = +$ztimestamp
    tstart
    try {
        kill ^AdventDesk.Night("runs")
        set ^AdventDesk.Night("runs", day - 3) = 20
        do $$$AssertEquals($classmethod(shift, "MayRun"), 1, "the night shift may be run by hand")
        do $$$AssertEquals($data(^AdventDesk.Night("runs", day - 3)), 0, "the count of an old day is dropped")
        set ^AdventDesk.Night("runs", day) = $parameter(shift, "DAILYRUNS")
        do $$$AssertEquals($classmethod(shift, "MayRun"), 0, "but not more often than its limit in a day")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "the limit")
    }
    trollback
}

}
