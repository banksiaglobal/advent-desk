/// Tests of the events of the desk: the log GET /events reads, what the desk
/// notices by looking at SCO, and the places for open sockets. What a test writes
/// into the log it takes out again.
Class AdventDesk.Test.Events Extends %UnitTest.TestCase
{

/// What the events of a test are about
Parameter ABOUT = "unit test";

/// What happened to an issue between two looks, and how it is told
Method TestTitles()
{
    for case = $listbuild("", "open", "opened"), $listbuild("closed", "open", "reopened"), $listbuild("open", "closed", "closed"), $listbuild("", "closed", ""), $listbuild("open", "open", ""), $listbuild("closed", "closed", "") {
        do $$$AssertEquals(##class(AdventDesk.Events.Watch).IssueChange($list(case, 1), $list(case, 2)), $list(case, 3), "an issue that was '"_$list(case, 1)_"' and is "_$list(case, 2)_": '"_$list(case, 3)_"'")
    }
    do $$$AssertEquals(##class(AdventDesk.Events.Watch).IssueTitle("opened", "Dock door 3 sticks"), "New issue: Dock door 3 sticks", "a new issue")
    do $$$AssertEquals(##class(AdventDesk.Events.Watch).IssueTitle("reopened", "Dock door 3 sticks"), "Open again: Dock door 3 sticks", "an issue that is back")
    do $$$AssertEquals(##class(AdventDesk.Events.Watch).IssueTitle("closed", "Dock door 3 sticks"), "Closed: Dock door 3 sticks", "a closed issue")

    set day = $zdateh("2026-12-12", 3)
    do $$$AssertEquals(##class(AdventDesk.Events.Watch).LateTitle("North Pole Confections", 3, 4, day), "North Pole Confections: 3 deliveries arrived late on Dec 12, up to 4 days late", "late deliveries of a supplier")
    do $$$AssertEquals(##class(AdventDesk.Events.Watch).LateTitle("Golden Oven Bakery", 1, 1, day), "Golden Oven Bakery: a delivery arrived 1 day late on Dec 12", "one late delivery")

    set done = [{"itemName": "Chocolate Covered Pretzels (8 oz)", "quantity": 230}]
    do $$$AssertEquals(##class(AdventDesk.Events.Log).WrittenOffTitle(done), "1 expired lot written off: 230 units of Chocolate Covered Pretzels (8 oz)", "one lot written off")
    do done.%Push({"itemName": "Chocolate Covered Pretzels (8 oz)", "quantity": 1270.5})
    do $$$AssertEquals(##class(AdventDesk.Events.Log).WrittenOffTitle(done), "2 expired lots written off: 1,500.5 units of Chocolate Covered Pretzels (8 oz)", "two lots of one item")
    do done.%Push({"itemName": "Shortbread Rounds", "quantity": 3590.5})
    do $$$AssertEquals(##class(AdventDesk.Events.Log).WrittenOffTitle(done), "3 expired lots written off: 5,091 units", "lots of several items")
    do $$$AssertEquals(##class(AdventDesk.Events.Log).WrittenOff([]), 0, "nothing written off, nothing told")
}

/// The log: ids that grow, the events after an id, the shape of the contract
Method TestLog()
{
    set before = ##class(AdventDesk.Data.Event).LastId()
    try {
        set first = ##class(AdventDesk.Events.Log).Publish("issue.opened", "New issue: unit test – with a dash", "issues", {"issue": "ISS-UNIT"}, ..#ABOUT)
        set second = ##class(AdventDesk.Events.Log).Publish("lots.writtenOff", "1 expired lot written off: 1 unit", "writeoff", , ..#ABOUT)
        do $$$AssertTrue((first > before) && (second > first), "ids grow: "_before_", "_first_", "_second)
        do $$$AssertEquals(##class(AdventDesk.Data.Event).LastId(), second, "the newest id")
        do $$$AssertTrue(##class(AdventDesk.Data.Event).Has(..#ABOUT), "the log knows what its events are about")

        set body = ##class(AdventDesk.Events.Log).Body()
        do $$$AssertEquals(body.lastId_" "_body.events.%Size(), second_" 0", "asked without an id: where to start from, and no events")
        set body = ##class(AdventDesk.Events.Log).Body(second)
        do $$$AssertEquals(body.events.%Size(), 0, "nothing after the newest")
        set body = ##class(AdventDesk.Events.Log).Body(first - 1)
        do $$$AssertEquals(body.events.%Size(), 2, "two events after the one before them")
        set event = body.events.%Get(0)
        do $$$AssertEquals(event.id_"|"_event.type_"|"_event.title_"|"_event.target_"|"_event.params.issue, first_"|issue.opened|New issue: unit test – with a dash|issues|ISS-UNIT", "the oldest first, as it was told")
        do $$$AssertTrue((event.%GetTypeOf("id") = "number") && (event.at ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z"), "with a number for an id and the time in UTC: "_event.at)
        set event = body.events.%Get(1)
        do $$$AssertEquals(event.id_"|"_event.type_"|"_event.params.%ToJSON(), second_"|lots.writtenOff|{}", "then the next, with nothing to preselect")
        set body = ##class(AdventDesk.Events.Log).Body(first - 1, 1)
        do $$$AssertEquals(body.events.%Size()_" "_body.events.%Get(0).id_" "_body.lastId, "1 "_first_" "_second, "no more events than asked for, and still the newest id")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do $$$AssertEquals(##class(AdventDesk.Data.Event).Forget(..#ABOUT), 2, "the events of the test are taken out")
    do $$$AssertEquals(##class(AdventDesk.Data.Event).LastId(), before, "and the log is as it was")
}

/// The desk notices an issue that is logged, closed, and gone
Method TestIssues()
{
    // The first look of an instance only remembers
    do $$$AssertStatusOK(##class(AdventDesk.Events.Watch).Collect(1), "a look")
    set uid = ""
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: the desk notices this", "manual", 5, "", "", .uid), "an issue is logged")
        do $$$AssertStatusOK(##class(AdventDesk.Events.Watch).Collect(1, .published), "the desk looks")
        do $$$AssertTrue(published >= 1, "and has news")
        do $$$AssertEquals(..About("issue|"_uid), "issue.opened|New issue: Unit test: the desk notices this|issues|"_uid, "the new issue")
        do $$$AssertStatusOK(##class(AdventDesk.Events.Watch).Collect(1, .published), "it looks again")
        do $$$AssertEquals(..Count("issue|"_uid), 1, "and tells nothing twice")

        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Close(uid, "Noticed."), "the issue is closed")
        do ##class(AdventDesk.Events.Watch).Collect(1)
        do $$$AssertEquals(..About("issue|"_uid), "issue.closed|Closed: Unit test: the desk notices this|issues|"_uid, "the desk tells that too")

        set issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", uid)
        set issue.status = issue.#STATUSOPEN, issue.resolutionType = "", issue.closeTime = ""
        do $$$AssertStatusOK(issue.%Save(), "open again, as SCO opens an issue whose record is back")
        do ##class(AdventDesk.Events.Watch).Collect(1)
        do $$$AssertEquals(..About("issue|"_uid), "issue.opened|Open again: Unit test: the desk notices this|issues|"_uid, "and that")
        do $$$AssertEquals(..Count("issue|"_uid), 3, "three events about the issue")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    if uid '= "" {
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(uid), "the test issue is deleted")
        do ##class(AdventDesk.Events.Watch).Collect(1)
        do $$$AssertEquals(..Count("issue|"_uid)_" "_$data(^AdventDesk.Events("issue", uid)), "0 0", "and the desk forgets an issue SCO no longer has")
    }
}

/// Late deliveries as the Suppliers screen counts them
Method TestLate()
{
    set end = ##class(AdventDesk.Config).DataEndH()
    do ##class(AdventDesk.Events.Watch).Late(0, end, .late)
    set (supplier, mismatch) = "", total = 0
    set suppliers = ##class(AdventDesk.API.Suppliers).ListBody().suppliers
    set iterator = suppliers.%GetIterator()
    while iterator.%GetNext(.index, .row) {
        set count = 0, day = ""
        for {
            set day = $order(late(row.id, day), 1, entry)
            quit:day=""
            set count = count + $list(entry, 1)
            if ($list(entry, 2) < 1) || (day > end) set mismatch = mismatch_" "_row.id_" on "_day
        }
        if count '= (row.deliveries - row.onTime) set mismatch = mismatch_" "_row.id_": "_count_" against "_(row.deliveries - row.onTime)
        set total = total + count
    }
    do $$$AssertEquals(mismatch, "", "for every supplier the deliveries that were not on time, each at least a day late")
    if suppliers.%Size() > 0 do $$$AssertTrue(total > 0, total_" late deliveries in the data")
    do ##class(AdventDesk.Events.Watch).Late(end, end, .late)
    do $$$AssertEquals($data(late), 0, "none after the last day of the data")
    do $$$AssertEquals($get(^AdventDesk.Events("lateDay")), end, "which is the last day the desk has looked at")
}

/// No more sign-ins waiting and sockets open than there are places
Method TestPlaces()
{
    set places = ##class(AdventDesk.Events.Socket).#SOCKETS
    set open = ##class(AdventDesk.Events.Socket).Open()
    do $$$AssertTrue((open >= 0) && (open <= places), open_" of "_places_" sockets open")
    set waiting = 0, id = ""
    for {
        set id = $order(^AdventDesk.Events("signin", id))
        quit:id=""
        set waiting = waiting + 1
    }
    set taken = 0
    for n = 1:1:places + 2 {
        if ##class(AdventDesk.Events.Session).Take("unit-test-"_n) set taken = taken + 1, mine(n) = 1
    }
    do $$$AssertTrue((taken <= (places - open)) && (taken >= (places - open - waiting)), taken_" sign-ins got a place, with "_open_" socket(s) open and "_waiting_" sign-in(s) waiting")
    do $$$AssertEquals(##class(AdventDesk.Events.Session).Take("unit-test-"_(places + 3)), 0, "the next one gets none")
    if $data(mine(1)) do $$$AssertEquals(##class(AdventDesk.Events.Session).Take("unit-test-1"), 1, "a session that signs in again keeps its place")
    for n = 1:1:places + 3 {
        do ##class(AdventDesk.Events.Session).Arrived("unit-test-"_n)
    }
    if taken > 0 {
        do $$$AssertEquals(##class(AdventDesk.Events.Session).Take("unit-test-0"), 1, "a place is free again once a socket has arrived")
        do ##class(AdventDesk.Events.Session).Arrived("unit-test-0")
    }
    set slot = ##class(AdventDesk.Events.Socket).Enter()
    if open < places {
        do $$$AssertTrue(slot > 0, "a socket takes place "_slot)
        // A lock of this process is no socket of another: Open() counts the others
        do ##class(AdventDesk.Events.Socket).Leave(slot)
    } else {
        do $$$AssertEquals(slot, 0, "every place is taken")
    }
}

/// A sign-in that cannot have the count of the places gets none and writes nothing
Method TestSignInWaitsForItsCount()
{
    set seconds = ##class(AdventDesk.Events.Session).#SECONDS, now = ##class(AdventDesk.Events.Watch).Seconds()
    set holder = ##class(AdventDesk.Test.Holder).Hold($name(^AdventDesk.Events("signin")))
    do $$$AssertTrue(holder > 0, "another process holds the count of the sign-ins")
    // A sign-in whose session is long over: the next count takes it off the list
    set ^AdventDesk.Events("signin", "unit-test-over") = now - (10 * seconds)
    do $$$AssertEquals(##class(AdventDesk.Events.Session).Take("unit-test-held", 0), 0, "a sign-in that cannot have the count gets no place")
    do $$$AssertEquals($data(^AdventDesk.Events("signin", "unit-test-held"))_"|"_$data(^AdventDesk.Events("signin", "unit-test-over")), "0|1", "and nothing of the list is written or tidied")
    do $$$AssertEquals(##class(AdventDesk.Events.Session).Take("unit-test-held", 0), 0, "nor the next time, while the count is held")
    do ##class(AdventDesk.Test.Holder).Release(holder)

    set waiting = 0, id = ""
    for {
        set id = $order(^AdventDesk.Events("signin", id), 1, since)
        quit:id=""
        if $zabs(now - since) <= seconds set waiting = waiting + 1
    }
    set free = (waiting + ##class(AdventDesk.Events.Socket).Open()) < ##class(AdventDesk.Events.Socket).#SOCKETS
    do $$$AssertEquals(##class(AdventDesk.Events.Session).Take("unit-test-held", 0), free, "once the count is free it is counted as any other: "_$select(free: "a place", 1: "every place is taken"))
    do $$$AssertEquals($data(^AdventDesk.Events("signin", "unit-test-held"))_"|"_$data(^AdventDesk.Events("signin", "unit-test-over")), free_"|0", "and the list is kept again")
    do ##class(AdventDesk.Events.Session).Arrived("unit-test-held")
}

/// The newest event about something: type|title|target|issue
Method About(about As %String) As %String
{
    do ##class(AdventDesk.Data.Event).After(0, 100000, .found)
    set answer = ""
    for n = 1:1:+$order(found(""), -1) {
        set event = ##class(AdventDesk.Events.Log).Event(found(n))
        continue:event.params.issue'=$piece(about, "|", 2)
        set answer = event.type_"|"_event.title_"|"_event.target_"|"_event.params.issue
    }
    quit answer
}

Method Count(about As %String) As %Integer
{
    do ##class(AdventDesk.Data.Event).After(0, 100000, .found)
    set count = 0
    for n = 1:1:+$order(found(""), -1) {
        if ##class(AdventDesk.Events.Log).Event(found(n)).params.issue = $piece(about, "|", 2) set count = count + 1
    }
    quit count
}

}
