/// Tests of "the supplier answers himself": the settings, the question a supplier
/// reads, what he may answer, the simulator, the reader of the Telegram chat, who
/// keeps their word, and how an answer is taken in. The rows they make live in a
/// transaction that is rolled back; nothing is sent and the production is not used.
Class AdventDesk.Test.Supplier Extends %UnitTest.TestCase
{

Method OnBeforeOneTest(testname As %String) As %Status
{
    kill %AdventDeskAlertSetting
    for name = "alertSmtpHost", "alertTo", "alertTelegramToken", "alertTelegramChat", "alertsLocked", "supplierSimulator", "supplierRequests", "supplierWaitMinutes", "supplierReplyUrl", "supplierSimulatorSeed" {
        set %AdventDeskAlertSetting(name) = ""
    }
    set %AdventDeskAlertSetting("publicUrl") = "http://desk.test/advent-desk/"
    // Whatever the policy of the night shift on this server says: the default here
    set %AdventDeskNightPolicy("truck.ask") = ""
    quit $$$OK
}

Method OnAfterOneTest(testname As %String) As %Status
{
    kill %AdventDeskAlertSetting, %AdventDeskNightPolicy
    quit $$$OK
}

/// A truck on the road: the first by its day, past its date when pastDue is 1
ClassMethod Truck(pastDue As %Boolean, Output info) As %Boolean
{
    kill info
    set todayH = ##class(AdventDesk.Config).TodayH()
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NULL AND committedTimeOfArrival IS NOT NULL ORDER BY committedTimeOfArrival, uid")
    while (rs.%SQLCODE = 0) && rs.%Next() {
        set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        continue:(committedH<todayH)'=pastDue
        if ##class(AdventDesk.Core.Promises).Shipment(rs.%Get("uid"), .info) && info("onTheRoad") return 1
    }
    quit 0
}

/// A question about a truck, not saved
ClassMethod Question(ByRef info) As AdventDesk.Data.Request
{
    set request = ##class(AdventDesk.Data.Request).%New()
    set request.shipmentId = info("id"), request.supplierId = info("supplier")
    set request.token = ##class(AdventDesk.Supplier.Desk).NewToken(), request.code = "A1B2C3"
    set request.askedOn = ##class(AdventDesk.Config).Today(), request.askedAt = "2026-12-14 12:05:00", request.waitSeconds = 7200
    set request.expiresAt = "2099-01-01 00:00:00"
    set request.card = ##class(AdventDesk.Supplier.Desk).Card(.info, ##class(AdventDesk.Config).TodayH()).%ToJSON()
    quit request
}

/// Words of the plan of the warehouse that no key of a card for a supplier holds
Parameter PLANWORDS = "basket,revenue,price,slack,lateChance,stock";

/// The keys of a card whose values are copied from the data as they are: ids and
/// the names of suppliers, items and places. Such a value may hold any word
/// (PART016 is the "Gift Basket & Wrap Set") and any sign.
Parameter FROMDATA = "supplierId,supplierName,shipmentId,item,itemName,name,city";

/// What a card tells a supplier of the plan of the warehouse, "" when nothing:
/// the keys, through every object and list inside it, that hold one of PLANWORDS
/// (whatever the case), and the keys and the texts written by the desk that hold
/// a "$", marked " ($)". With commas between them, each with its path in the card.
/// The values that come straight from the data (FROMDATA) are not read.
ClassMethod Tells(node As %DynamicAbstractObject, path As %String = "") As %String
{
    set found = "", list = node.%IsA("%DynamicArray")
    set iterator = node.%GetIterator()
    while iterator.%GetNext(.key, .value) {
        set here = $select(list: path_"["_key_"]", path = "": key, 1: path_"."_key)
        set type = node.%GetTypeOf(key), named = 0
        if 'list {
            for i = 1:1:$length(..#PLANWORDS, ",") {
                if $zconvert(key, "L") [ $zconvert($piece(..#PLANWORDS, ",", i), "L") set named = 1
            }
            if named set found = found_$listbuild(here)
            if 'named && (key [ "$") set found = found_$listbuild(here_" ($)"), named = 1
        }
        if (type = "object") || (type = "array") {
            set inside = ..Tells(value, here)
            if inside '= "" set found = found_$listfromstring(inside)
        } elseif 'named && (type = "string") && (value [ "$") && (list || '$listfind($listfromstring(..#FROMDATA), key)) {
            set found = found_$listbuild(here_" ($)")
        }
    }
    quit $listtostring(found)
}

Method TestSettings()
{
    set desk = "AdventDesk.Supplier.Desk"
    do $$$AssertEquals($classmethod(desk, "Simulated")_$classmethod(desk, "AutoAsk"), "00", "the desk asks nobody by itself and no simulator answers until it is told to")
    do $$$AssertEquals($classmethod(desk, "Ways"), "", "and with no channel there is no way to reach a supplier")
    do $$$AssertEquals($classmethod(desk, "WaitSeconds"), 7200, "it waits two hours for an answer")

    set %AdventDeskAlertSetting("supplierWaitMinutes") = 3
    do $$$AssertEquals($classmethod(desk, "WaitSeconds"), 180, "or the minutes it is given")
    set %AdventDeskAlertSetting("supplierWaitMinutes") = 0.01
    do $$$AssertEquals($classmethod(desk, "WaitSeconds"), 5, "never less than 5 seconds")
    set %AdventDeskAlertSetting("supplierWaitMinutes") = 999999
    do $$$AssertEquals($classmethod(desk, "WaitSeconds"), 172800, "never more than two days")
    set %AdventDeskAlertSetting("supplierWaitMinutes") = "soon"
    do $$$AssertEquals($classmethod(desk, "WaitSeconds"), 7200, "and two hours again for what is no number")

    set %AdventDeskAlertSetting("supplierRequests") = "yes"
    do $$$AssertEquals($classmethod(desk, "Simulated")_$classmethod(desk, "AutoAsk"), "01", "told to ask, it asks; that makes no simulator")
    set %AdventDeskAlertSetting("supplierRequests") = "", %AdventDeskAlertSetting("supplierSimulator") = "1"
    do $$$AssertEquals($classmethod(desk, "Simulated")_$classmethod(desk, "AutoAsk"), "11", "with the simulator it asks too")
    do $$$AssertEquals($classmethod(desk, "Ways"), "simulator", "and the simulator is a way")
    set %AdventDeskAlertSetting("alertTelegramToken") = "123456:TEST-TOKEN", %AdventDeskAlertSetting("alertTelegramChat") = "-1001234567890"
    do $$$AssertEquals($classmethod(desk, "Ways"), "telegram,simulator", "the Telegram chat of the alerts is another")

    set token = $classmethod(desk, "NewToken")
    do $$$AssertTrue(token ? 40(1N,1"a",1"b",1"c",1"d",1"e",1"f"), "a token is 40 hex digits: "_token)
    do $$$AssertNotEquals(token, $classmethod(desk, "NewToken"), "and the next one is another")
    do $$$AssertEquals($classmethod(desk, "ReplyUrl", "abc"), "http://desk.test/api/advent-desk/supplier/v1/reply/abc", "the link is the API on the public address of the desk")
    set %AdventDeskAlertSetting("supplierReplyUrl") = "https://desk.test/advent-desk/reply.html?t={token}"
    do $$$AssertEquals($classmethod(desk, "ReplyUrl", "abc"), "https://desk.test/advent-desk/reply.html?t=abc", "or the page it is given")
}

Method TestQuestion()
{
    if '..Truck(1, .info) {
        do $$$AssertTrue(1, "no truck past its date on the road: nothing to ask")
    } else {
        set request = ..Question(.info), card = {}.%FromJSON(request.card)
        do $$$AssertEquals(card.pastDue_"|"_card.answers.%ToJSON(), "1|[""new-date"",""not-coming"",""dont-know""]", "a truck past its date cannot be said to be on time")
        do $$$AssertTrue(card.daysOverdue > 0, "it is "_card.daysOverdue_" day(s) late")
        do $$$AssertTrue(card.question [ "is not here yet", card.question)
        do $$$AssertEquals(##class(AdventDesk.Supplier.Desk).Check(request, "on-time", "", ""), "'answer' is one of: new-date, not-coming, dont-know.", "and such an answer is refused")
    }
    if '..Truck(0, .info) {
        do $$$AssertTrue(1, "no truck on the road that is not past its date")
        quit
    }
    set request = ..Question(.info), card = {}.%FromJSON(request.card)
    do $$$AssertEquals(card.answers.%ToJSON(), "[""on-time"",""new-date"",""not-coming"",""dont-know""]", "a truck that is not late yet has four answers")
    do $$$AssertTrue(card.cargo.%Size() > 0, "the card names the cargo: "_card.cargo.%ToJSON())
    do $$$AssertEquals(card.earliestDate, ##class(AdventDesk.Config).Today(), "the earliest day to name is today")
    // The supplier is shown his own truck and nothing of the plan of the warehouse
    do $$$AssertEquals(..Tells(card), "", "the card says nothing of "_$replace(..#PLANWORDS, ",", ", ")_" and names no sum of money")

    do ##class(AdventDesk.Supplier.Desk).Text(request, .subject, .text)
    do $$$AssertTrue(subject [ card.warehouse.name, "the subject names the warehouse: "_subject)
    do $$$AssertTrue(text [ ("http://desk.test/api/advent-desk/supplier/v1/reply/"_request.token), "the message has the link")
    do $$$AssertTrue(text [ "A1B2C3 on time", "and the code for an answer in the chat")
    do $$$AssertTrue(text [ "until 14:05 UTC on Dec 14", "and until when the desk waits")
    do $$$AssertTrue(text [ card.shipmentId, "and which shipment it is about")

    set today = ##class(AdventDesk.Config).ActualTodayH()
    set iso = ##class(AdventDesk.Core.Dates).ToISO(today + 2)
    for case = $listbuild("on-time", "", ""), $listbuild("dont-know", "", ""), $listbuild("not-coming", "", ""), $listbuild("new-date", iso, "") {
        set date = $list(case, 2)
        do $$$AssertEquals(##class(AdventDesk.Supplier.Desk).Check(request, $list(case, 1), .date, ""), "", $list(case, 1)_" "_date_" is an answer")
    }
    for case = $listbuild("maybe", ""), $listbuild("", ""), $listbuild("on-time", iso), $listbuild("new-date", ""), $listbuild("new-date", "tomorrow"), $listbuild("new-date", "2026-13-45"), $listbuild("new-date", ##class(AdventDesk.Core.Dates).ToISO(today - 1)), $listbuild("new-date", ##class(AdventDesk.Core.Dates).ToISO(today + 400)) {
        set date = $list(case, 2)
        do $$$AssertNotEquals(##class(AdventDesk.Supplier.Desk).Check(request, $list(case, 1), .date, ""), "", "'"_$list(case, 1)_"' '"_date_"' is refused")
    }
    do $$$AssertNotEquals(##class(AdventDesk.Supplier.Desk).Check(request, "dont-know", "", $justify("", 501)), "", "and so is a note of 501 characters")
}

/// The check of the card does not depend on what the trucks of the day carry:
/// a name from the data may hold any word, a key of the card may not
Method TestCardTellsNothingOfThePlan()
{
    set card = {"supplierId": "SUP-0004", "supplierName": "Stock & Basket Supplies ($) Inc.", "shipmentId": "price-7", "truck": "The truck due Dec 14", "cargo": [{"item": "PART016", "itemName": "Gift Basket & Wrap Set", "quantity": 40}], "warehouse": {"name": "Revenue Road Warehouse", "city": "Stockton"}, "question": "Is your truck due Dec 14 on time?", "answers": ["on-time", "new-date"]}
    do $$$AssertEquals(..Tells(card), "", "names from the data may hold such a word: "_card.cargo.%Get(0).itemName_", "_card.supplierName_", "_card.warehouse.city)

    set leaking = {}.%FromJSON(card.%ToJSON())
    set leaking.basketRisk = 12
    do $$$AssertEquals(..Tells(leaking), "basketRisk", "a key that names baskets is caught")
    set leaking = {}.%FromJSON(card.%ToJSON())
    do leaking.cargo.%Get(0).%Set("price", 4.5, "number")
    do $$$AssertEquals(..Tells(leaking), "cargo[0].price", "and so is one inside the list of the cargo")
    set leaking = {}.%FromJSON(card.%ToJSON())
    set leaking.warehouse.plan = {"lateChancePct": 71, "days": [{"stockOnHand": 3}]}
    do $$$AssertEquals(..Tells(leaking), "warehouse.plan.lateChancePct,warehouse.plan.days[0].stockOnHand", "at any depth, in small letters or capitals")
    set leaking = {}.%FromJSON(card.%ToJSON())
    set leaking.slack = "2 days", leaking.Revenue = 5489.04
    do $$$AssertEquals(..Tells(leaking), "slack,Revenue", "every such key is named")

    set leaking = {}.%FromJSON(card.%ToJSON())
    set leaking.question = "Is your truck on time? A day late costs us $5,489."
    do $$$AssertEquals(..Tells(leaking), "question ($)", "a sum of money in the words of the desk is caught")
    set leaking = {}.%FromJSON(card.%ToJSON())
    do leaking.answers.%Push("pay $100")
    set leaking."cost$" = 1
    do $$$AssertEquals(..Tells(leaking), "answers[2] ($),cost$ ($)", "in a list and in a key too")
}

Method TestSimulator()
{
    set simulator = "AdventDesk.Supplier.Simulator"
    set today = $zdateh("2026-12-14", 3), horizon = $zdateh("2026-12-24", 3)
    set all = $listbuild("on-time", "new-date", "not-coming", "dont-know"), late = $listbuild("new-date", "not-coming", "dont-know")
    set same = 1
    for i = 1:1:1000 {
        set id = "truck-"_i, committed = today + (i # 7)
        set seconds = $classmethod(simulator, "Says", "advent", id, "2026-12-14", all, committed, today, horizon, .answer, .date)
        if ($classmethod(simulator, "Says", "advent", id, "2026-12-14", all, committed, today, horizon, .again, .dateAgain) '= seconds) || (again '= answer) || (dateAgain '= date) set same = 0
        set count($select(answer = "": "silent", 1: answer)) = $get(count($select(answer = "": "silent", 1: answer))) + 1
        if (seconds < 5) || (seconds > 34) set bad("seconds") = seconds
        if (answer = "new-date") {
            set dateH = $zdateh(date, 3)
            if dateH <= committed set bad("not later") = id_" "_date
            set count($select(dateH > horizon: "past", 1: "within")) = $get(count($select(dateH > horizon: "past", 1: "within"))) + 1
        } elseif date '= "" {
            set bad("date") = id_" "_answer_" "_date
        }
        // The same truck asked on another day, or with another seed
        set other = $classmethod(simulator, "Says", "another", id, "2026-12-14", all, committed, today, horizon, .answer2, .date2)
        if (answer2 '= answer) || (date2 '= date) set differs = $get(differs) + 1
    }
    do $$$AssertTrue(same, "the same seed, truck and day give the same answer after the same seconds")
    do $$$AssertTrue('$data(bad), "an answer comes after 5 to 34 seconds, a new day is after the committed one, and only a new day has a date"_$select($data(bad): ": "_$order(bad("")), 1: ""))
    do $$$AssertTrue($get(differs) > 300, "another seed gives other answers: "_$get(differs)_" of 1000 differ")
    set shares = "on time "_$get(count("on-time"))_", new day "_$get(count("new-date"))_" ("_$get(count("past"))_" past the horizon), does not know "_$get(count("dont-know"))_", not coming "_$get(count("not-coming"))_", silent "_$get(count("silent"))
    do $$$AssertTrue(($zabs($get(count("on-time")) - 300) < 60) && ($zabs($get(count("within")) - 350) < 60) && ($zabs($get(count("past")) - 100) < 40) && ($zabs($get(count("silent")) - 150) < 50) && ($get(count("dont-know")) > 30) && ($get(count("not-coming")) > 5), "of 1000 trucks: "_shares)

    set never = 1
    for i = 1:1:300 {
        do $classmethod(simulator, "Says", "advent", "late-"_i, "2026-12-14", late, today - 2, today, horizon, .answer, .date)
        if (answer = "on-time") || ((answer = "new-date") && ($zdateh(date, 3) <= today)) set never = 0
    }
    do $$$AssertTrue(never, "a truck past its date is never said to be on time, and its new day is after today")
}

Method TestTelegram()
{
    set telegram = "AdventDesk.Supplier.Telegram"
    for case = $listbuild("A1B2C3 on time", "A1B2C3|on-time|"), $listbuild("a1b2c3  On Time.", "A1B2C3|on-time|"), $listbuild("0F0F0F ok", "0F0F0F|on-time|"), $listbuild("A1B2C3 2026-12-17", "A1B2C3|new-date|2026-12-17"), $listbuild("A1B2C3 not coming", "A1B2C3|not-coming|"), $listbuild("A1B2C3 don't know", "A1B2C3|dont-know|"), $listbuild(" A1B2C3"_$char(10)_"dont know ", "A1B2C3|dont-know|") {
        set is = $classmethod(telegram, "Parse", $list(case, 1), .code, .answer, .date)
        do $$$AssertEquals(is_"|"_code_"|"_answer_"|"_date, "1|"_$list(case, 2), "'"_$translate($list(case, 1), $char(10), " ")_"' is an answer")
    }
    for text = "", "A1B2C3", "on time", "A1B2C on time", "A1B2G3 on time", "A1B2C3 tomorrow", "A1B2C3 17.12.2026", "Advent Desk: the truck due Dec 12 is late" {
        do $$$AssertEquals($classmethod(telegram, "Parse", text, .code, .answer, .date)_"|"_answer, "0|", "'"_text_"' is no answer")
    }

    set updates = {"ok": true, "result": [
        {"update_id": 700, "message": {"chat": {"id": -1001234567890}, "text": "A1B2C3 2026-12-17"}},
        {"update_id": 701, "message": {"chat": {"id": -1001234567890}, "text": "good morning"}},
        {"update_id": 702, "message": {"chat": {"id": 42}, "text": "B2C3D4 on time"}},
        {"update_id": 703, "edited_message": {"chat": {"id": -1001234567890}, "text": "C3D4E5 on time"}},
        {"update_id": 704, "message": {"chat": {"id": -1001234567890}, "text": "D4E5F6 not coming"}}]}
    do $classmethod(telegram, "Replies", updates, "-1001234567890", .replies, .next)
    do $$$AssertEquals($get(replies)_"|"_next, "2|705", "two answers of the chat that counts, and the next update to ask for is 705")
    do $$$AssertEquals(replies(1).Code_" "_replies(1).Answer_" "_replies(1).Date_" "_replies(1).Via, "A1B2C3 new-date 2026-12-17 telegram", "the first names a day")
    do $$$AssertEquals(replies(2).Code_" "_replies(2).Answer, "D4E5F6 not-coming", "the second says it is not coming; another chat and an edited message do not count")
    do $classmethod(telegram, "Replies", {"ok": false}, "-1001234567890", .replies, .next)
    do $$$AssertEquals($get(replies)_"|"_next, "|", "an answer of the bot without updates gives nothing")
}

Method TestWord()
{
    set word = "AdventDesk.Supplier.Word"
    do $$$AssertEquals($classmethod(word, "Grade", 0, 0), "no-record", "no decided promise is no record")
    do $$$AssertEquals($classmethod(word, "Grade", 4, 1), "keeps-word", "4 of 5 kept keeps its word")
    do $$$AssertEquals($classmethod(word, "Grade", 3, 2), "mixed", "3 of 5 is mixed")
    do $$$AssertEquals($classmethod(word, "Grade", 1, 2), "breaks-word", "1 of 3 breaks its word")
    do $$$AssertEquals($classmethod(word, "Verdict", 0, 0, 0, 0, 0, ""), "No record yet: nothing promised, nothing asked.", "nothing promised, nothing asked")
    do $$$AssertEquals($classmethod(word, "Verdict", 3, 1, 0, 4, 1, 1.5), "Kept 3 of 4 promises. Names a day 1.5 days after the committed one on average. Answered 4 of 5 questions of the desk, silent once.", "the verdict in words")
    do $$$AssertEquals($classmethod(word, "Verdict", 0, 0, 1, 0, 2, ""), "1 promise is open, none checked yet. Answered 0 of 2 questions of the desk, silent 2 times.", "an open promise and two questions without an answer")

    set list = $classmethod(word, "ListBody")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS suppliers FROM SC_Data.Supplier")
    do rs.%Next()
    do $$$AssertEquals(list.suppliers.%Size(), rs.%Get("suppliers"), "every supplier has a line: "_list.suppliers.%Size())
    set ok = 1, noRecord = 0, iterator = list.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .each) {
        set decided = each.promises.kept + each.promises.broken
        if each.promises.made '= (decided + each.promises.open) set ok = 0
        if (decided = 0) '= (each.keptPct = "") set ok = 0
        if each.requests.asked < (each.requests.answered + each.requests.silent) set ok = 0
        // Those without a decided promise come after those with one
        if decided = 0 { set noRecord = 1 } elseif noRecord { set ok = 0 }
        if each.verdict = "" set ok = 0
    }
    do $$$AssertTrue(ok, "made is kept, broken and open; no share without a decided promise; those with a record come first")
}

Method TestRate()
{
    set api = "AdventDesk.Supplier.PublicApi", key = "unit-test-"_$job
    set allowed = ""
    for i = 1:1:5 {
        set allowed = allowed_$classmethod(api, "Allow", key, 3)
    }
    set minute = (+$ztimestamp * 1440) + ($piece($ztimestamp, ",", 2) \ 60)
    kill ^AdventDesk.Supplier("rate", minute, key), ^AdventDesk.Supplier("rate", minute - 1, key)
    // A minute may turn between two of the five: then the count starts again
    do $$$AssertTrue((allowed = "11100") || (allowed ? 1"1".1"1".1"1"1"111".e), "the first three of a minute pass, the others do not: "_allowed)
}

/// How an answer is taken in, without the production: the rows are in a
/// transaction that is rolled back
Method TestTake()
{
    if '..Truck(0, .info) {
        do $$$AssertTrue(1, "no truck on the road that is not past its date")
        quit
    }
    set desk = "AdventDesk.Supplier.Desk"
    set day = ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Config).ActualTodayH() + 1)
    tstart
    try {
        set request = ..Question(.info)
        set request.deferToken = "7|Advent Desk supplier request"
        do $$$AssertStatusOK(request.%Save(), "a question is saved")
        set id = request.%Id(), token = request.token
        do $$$AssertEquals(##class(AdventDesk.Data.Request).ByToken(token)_"|"_##class(AdventDesk.Data.Request).ByCode("a1b2c3"), id_"|"_id, "and found by its token and by its code")
        do $$$AssertEquals(##class(AdventDesk.Data.Request).ActiveFor(info("id")), id, "the truck has an open question")

        set reply = ##class(AdventDesk.Supplier.ReplyRequest).%New()
        set reply.Token = $translate(token, "0123456789abcdef", "123456789abcdef0"), reply.Answer = "on-time", reply.Via = "link"
        do $classmethod(desk, "Take", reply, .defer, .answer, .task, .result)
        do $$$AssertEquals(result.Code_"|"_defer, "unknown|", "another token opens nothing")

        set reply.Token = token, reply.Answer = "new-date", reply.Date = "soon"
        do $classmethod(desk, "Take", reply, .defer, .answer, .task, .result)
        do $$$AssertEquals(result.Code_"|"_defer, "invalid|", "a day that is no day is refused: "_result.Message)
        do $$$AssertEquals(##class(AdventDesk.Data.Request).%OpenId(id).answer, "", "and nothing is written down")

        set request.expiresAt = "2020-01-01 00:00:00"
        do request.%Save()
        set reply.Date = day
        do $classmethod(desk, "Take", reply, .defer, .answer, .task, .result)
        do $$$AssertEquals(result.Code_"|"_defer, "unknown|", "a link that has expired opens nothing")
        set reply.Via = "desk"
        do $classmethod(desk, "Take", reply, .defer, .answer, .task, .result)
        do $$$AssertEquals(result.Code, "ok", "but the warehouse manager needs no link")
        do $$$AssertEquals(defer_"|"_answer.RequestId_"|"_answer.Answer_"|"_answer.Date_"|"_answer.Via, "7|Advent Desk supplier request|"_id_"|new-date|"_day_"|desk", "the answer goes to the process that waits")
        do $$$AssertEquals(result.Message, "Thank you. We expect the truck on "_##class(AdventDesk.Supplier.Desk).Day(day)_".", "and the supplier is thanked")
        do request.%Reload()
        do $$$AssertEquals(request.answer_"|"_request.promisedDate_"|"_request.status, "new-date|"_day_"|waiting", "the answer is written down; the process decides the rest")

        set reply.Via = "link", reply.Answer = "on-time", reply.Date = ""
        set request.expiresAt = "2099-01-01 00:00:00"
        do request.%Save()
        do $classmethod(desk, "Take", reply, .defer, .answer, .task, .result)
        do $$$AssertEquals(result.Code_"|"_defer, "conflict|", "a second answer is refused: "_result.Message)

        // The desk has stopped waiting: a later answer is kept, and with no task open nothing else happens
        set request.answer = "", request.promisedDate = "", request.status = "escalated", request.reason = "silent"
        do request.%Save()
        set reply.Answer = "dont-know"
        do $classmethod(desk, "Take", reply, .defer, .answer, .task, .result)
        do request.%Reload()
        do $$$AssertEquals(result.Code_"|"_defer_"|"_$isobject(task)_"|"_request.late_"|"_request.status, "ok||0|1|escalated", "an answer after the wait is kept as a late one and the call stays with the warehouse manager")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "taking an answer in")
    }
    trollback
    do $$$AssertEquals(##class(AdventDesk.Data.Request).ByCode("A1B2C3"), 0, "the test leaves no question behind")
}

/// The desk has waited in vain. A truck baskets wait for becomes a task to call
/// and an alert. A truck no basket waits for becomes neither: its question is
/// closed, keeps its reason and says that no call is needed.
Method TestCallOnlyWithBaskets()
{
    // A truck of each kind by the count of the desk, with nothing open about it
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.API.Impact).Context(.board, .context)
    set with = "", without = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY committedTimeOfArrival, uid")
    while (rs.%SQLCODE = 0) && rs.%Next() && ((with = "") || (without = "")) {
        set id = rs.%Get("uid")
        continue:##class(AdventDesk.Data.Promise).OpenFor(id)||##class(AdventDesk.Data.Request).ActiveFor(id)||##class(AdventDesk.Data.Scenario).OpenTaskFor(id)
        continue:'##class(AdventDesk.Core.Promises).Shipment(id, .info)||'info("onTheRoad")
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .context, id, "")
        continue:'$isobject(option)||(option.impact.kind'="revenue")
        if option.impact.baskets > 0 { set:with="" with = id } else { set:without="" without = id }
    }
    if (with = "") || (without = "") {
        do $$$AssertTrue(1, "the trucks on the road are not of both kinds: baskets wait for all of them, or for none")
        quit
    }
    // No channel is configured: the alert of the test leaves the desk nowhere
    set %AdventDeskAlertSetting("alertTelegramToken") = "", %AdventDeskAlertSetting("alertSmtpHost") = ""
    tstart
    try {
        for id = without, with {
            do ##class(AdventDesk.Core.Promises).Shipment(id, .info)
            set request = ..Question(.info)
            set request.code = $select(id = with: "A1B2C3", 1: "D4E5F6"), request.held = 1
            do $$$AssertStatusOK(request.%Save(), "a question nobody answers")
            set requestId = request.%Id()
            set verdict = ##class(AdventDesk.Supplier.Desk).Decide(requestId, .subject, .message)
            do request.%Reload()
            set body = ##class(AdventDesk.API.Requests).RequestObject(request)
            set alert = ##class(AdventDesk.Data.Alert).IdOf("request|"_requestId)
            if id = without {
                do $$$AssertEquals(verdict_"|"_subject, "settled|", "no basket waits for the truck: the process is told that nothing is left to do")
                do $$$AssertEquals(request.status_"|"_request.reason_"|"_request.noCall_"|"_request.active_"|"_request.taskRunId_"|"_request.alertId, "closed|silent|1|0|0|0", "the question is closed without a task and without an alert, and keeps its reason")
                do $$$AssertEquals(alert_"|"_##class(AdventDesk.Data.Scenario).OpenTaskFor(id), "0|0", "no alert is raised and no task is open for the truck")
                do $$$AssertEquals(body.status_"|"_body.needsCall_"|"_body.noCall_"|"_body.reason_"|"_body.%GetTypeOf("taskId")_"|"_body.price.baskets, "closed|0|1|silent|null|0", "GET /supplier-requests says so")
                set card = {}.%FromJSON(request.card)
                set words = ##class(AdventDesk.Scenario.Desk).TruckWords(id, ##class(AdventDesk.Core.Dates).ToH(card.committedDeliveryDate))
                do $$$AssertEquals(body.summary, card.supplierName_" did not answer about "_words_". No call needed: no basket waits for the truck.", "in a sentence")
                do $$$AssertTrue((words [ card.truck) && (words [ " with ") && (body.summary '[ id), "which names the truck by its day and what it carries, not by its id: "_words)
                do $$$AssertEquals(##class(AdventDesk.Data.Request).ActiveFor(id), 0, "and the truck has no open question")
            } else {
                do $$$AssertEquals(verdict, "escalate", "baskets wait for the truck: the warehouse manager has to call")
                do $$$AssertTrue(($extract(subject, 1, 5) = "Call ") && (subject [ " at stake"), "the task says what is at stake: "_subject)
                do $$$AssertEquals(request.status_"|"_request.reason_"|"_request.noCall_"|"_(request.taskRunId > 0)_"|"_(request.alertId > 0), "escalated|silent|0|1|1", "the question is escalated, with a task and an alert")
                do $$$AssertEquals((alert > 0)_"|"_(##class(AdventDesk.Data.Scenario).OpenTaskFor(id) = request.taskRunId), "1|1", "the alert is raised and the task is open for the truck")
                do $$$AssertEquals(body.status_"|"_body.needsCall_"|"_body.noCall_"|"_(body.price.baskets > 0), "escalated|1|0|1", "GET /supplier-requests says who has to call")
                // The sentences for the warehouse manager name the truck by its supplier, its day and
                // what it carries, never by its id, and carry no clock time: a moment is a field
                set card = {}.%FromJSON(request.card)
                set words = ##class(AdventDesk.Scenario.Desk).TruckWords(id, ##class(AdventDesk.Core.Dates).ToH(card.committedDeliveryDate))
                do $$$AssertEquals($extract(message, 1, $length("The desk asked "_card.supplierName_" about "_words_" and waited ")), "The desk asked "_card.supplierName_" about "_words_" and waited ", "the task says what the desk asked about: "_message)
                set task = ##class(AdventDesk.API.Scenario).TaskObject(##class(AdventDesk.Data.Scenario).%OpenId(request.taskRunId))
                do ##class(AdventDesk.Data.Alert).Row(request.alertId, .alertRow)
                set text = ##class(AdventDesk.API.Alerts).AlertObject(alertRow).text
                do $$$AssertTrue(text [ ("The truck carries "_##class(AdventDesk.Scenario.Desk).Carries(id)_"."), "the alert says what the truck carries: "_text)
                set wrong = ""
                for sentence = subject, message, task.subject, task.message, body.summary, text {
                    if (sentence [ id) || (sentence [ " UTC") set wrong = wrong_" | "_sentence
                }
                do $$$AssertEquals(wrong, "", "no id of the truck and no clock time in the subject and text of the task, the line of the question and the alert")
                do $$$AssertEquals(task.askedAt_"|"_body.askedAt, body.askedAt_"|"_##class(AdventDesk.API.Scenario).Stamp(request.askedAt), "when the desk asked is a field of the task, as of the question")
                do $$$AssertTrue(body.waitUntil ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z", "and until when it waited is a field of the question: "_body.waitUntil)
            }
        }
        set list = ##class(AdventDesk.API.Requests).ListBody("closed")
        do $$$AssertTrue((list.counts.noCall >= 1) && (list.counts.needCall >= 1), "the list counts both: "_list.counts.%ToJSON())
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "deciding about a question nobody answered")
    }
    trollback
    do $$$AssertEquals(##class(AdventDesk.Data.Request).ByCode("A1B2C3")_"|"_##class(AdventDesk.Data.Request).ByCode("D4E5F6"), "0|0", "the test leaves no question behind")
}

/// The API that asked, the operation that sent and the process that waits write
/// to the row of a question within the same moment, each from its own process and
/// each with the row as it read it. Nothing one of them wrote is lost to another.
Method TestWriters()
{
    if '..Truck(0, .info) {
        do $$$AssertTrue(1, "no truck on the road that is not past its date")
        quit
    }
    set desk = "AdventDesk.Supplier.Desk"
    tstart
    try {
        // The operation has read the row and is sending
        set request = ..Question(.info)
        do $$$AssertStatusOK(request.%Save(), "a question is saved")
        set id = request.%Id()
        // Meanwhile the API writes the session of the production down, from another
        // process: SQL here, which this object knows nothing of
        &sql(UPDATE AdventDesk_Data.Request SET sessionId = '4711' WHERE %ID = :id)
        do $$$AssertEquals(SQLCODE_"|"_request.sessionId, "0|", "another process wrote the session; the object of this one still has none")
        set put("channels") = "{""email"":""off"",""telegram"":""off"",""link"":""held"",""simulator"":""off""}"
        do $$$AssertStatusOK($classmethod(desk, "Put", request, .put), "the operation writes how the question left")
        &sql(SELECT sessionId, channels INTO :session, :channels FROM AdventDesk_Data.Request WHERE %ID = :id)
        do $$$AssertEquals(session_"|"_(channels [ """link"":""held"""), "4711|1", "the row has both: the session is not lost to the channels")

        // And the process, which waits now, against the API
        &sql(UPDATE AdventDesk_Data.Request SET deferToken = '7|Advent Desk supplier request', sessionId = NULL WHERE %ID = :id)
        kill put
        set put("sessionId") = "4712"
        do $$$AssertStatusOK($classmethod(desk, "Put", request, .put), "the API writes the session")
        &sql(SELECT sessionId, deferToken, channels INTO :session, :defer, :channels FROM AdventDesk_Data.Request WHERE %ID = :id)
        do $$$AssertEquals(session_"|"_defer_"|"_(channels [ """link"":""held"""), "4712|7|Advent Desk supplier request|1", "the token of the waiting process and the channels stay")

        do $$$AssertStatusOK($classmethod(desk, "Deferred", id, "8|Advent Desk supplier request"), "the process writes its token")
        &sql(SELECT sessionId, deferToken INTO :session, :defer FROM AdventDesk_Data.Request WHERE %ID = :id)
        do $$$AssertEquals(session_"|"_defer, "4712|8|Advent Desk supplier request", "and the session stays")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "the writers of a question")
    }
    trollback
}

/// A question whose row another process holds is not decided: nothing of it is
/// read or changed without the lock of the row
Method TestDecideWaitsForTheRow()
{
    set holder = 0
    tstart
    try {
        set request = ##class(AdventDesk.Data.Request).%New()
        set request.shipmentId = "unit-test-truck", request.supplierId = "SUP-TEST", request.token = ##class(AdventDesk.Supplier.Desk).NewToken(), request.card = "{}"
        do $$$AssertStatusOK(request.%Save(), "a question that waits for its answer")
        set id = request.%Id()
        set holder = ##class(AdventDesk.Test.Holder).Hold($name(^AdventDesk.Supplier("row", id)))
        do $$$AssertTrue(holder > 0, "another process holds the row of the question")
        set subject = "?", message = "?"
        do $$$AssertEquals(##class(AdventDesk.Supplier.Desk).Decide(id, .subject, .message, 0)_"|"_subject_"|"_message, "||", "the question is not decided: no verdict, nothing for the warehouse manager")
        do request.%Reload()
        do $$$AssertEquals(request.status_"|"_request.active_"|"_request.reason_"|"_request.closedAt, "waiting|1||", "and its row is as it was")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "deciding about a question whose row is held")
    }
    do ##class(AdventDesk.Test.Holder).Release(holder)
    trollback
}

/// The sender of the test: writes down what would have left, and for where
ClassMethod Send(channel As %String, subject As %String, text As %String, Output error As %String) As %Boolean
{
    set error = "", %AdventDeskTestSent($increment(%AdventDeskTestSent)) = $listbuild(channel, subject, text)
    quit 1
}

/// A question carries the link that answers it. It does not go to the channels
/// of a server that keeps them for the alerts, and never to a public Telegram
/// channel; the API says so instead of passing it over.
Method TestKeptChannels()
{
    if '..Truck(0, .info) {
        do $$$AssertTrue(1, "no truck on the road that is not past its date")
        quit
    }
    set desk = "AdventDesk.Supplier.Desk"
    merge sent = ^AdventDesk.Alerts("channel")
    set off("email") = ##class(AdventDesk.Config).Get("alertOff.email"), off("telegram") = ##class(AdventDesk.Config).Get("alertOff.telegram")
    kill ^AdventDesk.Config("alertOff.email"), ^AdventDesk.Config("alertOff.telegram")
    set %AdventDeskAlertSender = ..%ClassName(1)
    set %AdventDeskAlertSetting("alertSmtpHost") = "smtp.test", %AdventDeskAlertSetting("alertTo") = "sam@crunchco.example"
    set %AdventDeskAlertSetting("alertTelegramToken") = "123456:TEST-TOKEN", %AdventDeskAlertSetting("alertTelegramChat") = "-1001234567890"
    tstart
    try {
        // The private chat of a desk that switches its own channels: the question goes out, with its link
        set request = ..Question(.info)
        do $$$AssertStatusOK(request.%Save(), "a question is saved")
        kill %AdventDeskTestSent
        do $$$AssertEquals($classmethod(desk, "Ways")_"|"_$classmethod(desk, "AlertsOnly"), "email,telegram|0", "an open desk with a private chat: both channels are ways")
        do $$$AssertStatusOK($classmethod(desk, "Send", request.%Id(), .left), "the question is sent")
        do request.%Reload()
        set channels = {}.%FromJSON(request.channels)
        do $$$AssertEquals(left_"|"_channels.email_"|"_channels.telegram_"|"_channels.link_"|"_$get(%AdventDeskTestSent), "1|sent|sent|sent|2", "by e-mail and into the chat")
        do $$$AssertTrue($list(%AdventDeskTestSent(2), 3) [ request.token, "with the link that answers it")

        // A public Telegram channel: never, whatever else is set
        set %AdventDeskAlertSetting("alertTelegramChat") = "@advent_desk_alerts"
        set request = ..Question(.info)
        do request.%Save()
        kill %AdventDeskTestSent
        do $$$AssertEquals($classmethod(desk, "Over", "telegram")_"|"_$classmethod(desk, "Ways")_"|"_$classmethod(desk, "AlertsOnly"), "0|email|1", "a public channel is no way for a question")
        do $classmethod(desk, "Send", request.%Id(), .left)
        do request.%Reload()
        set channels = {}.%FromJSON(request.channels)
        do $$$AssertEquals(left_"|"_channels.email_"|"_channels.telegram_"|"_$get(%AdventDeskTestSent)_"|"_$list(%AdventDeskTestSent(1), 1), "1|sent|alerts-only|1|email", "the question goes by e-mail alone, and the channel says why it got none")

        // A server that keeps its channels: nothing leaves, with a private chat too
        set %AdventDeskAlertSetting("alertsLocked") = 1
        for chat = "@advent_desk_alerts", "-1001234567890" {
            set %AdventDeskAlertSetting("alertTelegramChat") = chat
            set request = ..Question(.info)
            do request.%Save()
            kill %AdventDeskTestSent
            do $$$AssertEquals($classmethod(desk, "Ways")_"|"_$classmethod(desk, "AlertsOnly"), "|1", "kept channels, chat "_chat_": no way over the alerts")
            do $classmethod(desk, "Send", request.%Id(), .left)
            do request.%Reload()
            set channels = {}.%FromJSON(request.channels)
            do $$$AssertEquals(left_"|"_channels.email_"|"_channels.telegram_"|"_channels.link_"|"_+$get(%AdventDeskTestSent), "0|alerts-only|alerts-only|none|0", "nothing is sent, and the question says that the channels are kept for the alerts")
            // The one who holds the link is still a way, and the link stays with him
            set request = ..Question(.info), request.held = 1
            do request.%Save()
            do $classmethod(desk, "Send", request.%Id(), .left)
            do request.%Reload()
            do $$$AssertEquals(left_"|"_{}.%FromJSON(request.channels).link_"|"_+$get(%AdventDeskTestSent), "1|held|0", "a held link goes nowhere either")
        }
        set settings = ##class(AdventDesk.API.Requests).Settings()
        do $$$AssertEquals(settings.alertsOnly_"|"_settings.ways.%Size(), "1|0", "the settings say it")
        do $$$AssertTrue(settings.note [ "kept for the alerts", settings.note)
        set %AdventDeskAlertSetting("supplierSimulator") = 1
        do $$$AssertEquals($classmethod(desk, "Ways"), "simulator", "the simulator stays a way")
        // The alerts themselves still go out over the kept channels
        do $$$AssertTrue(##class(AdventDesk.Alerts.Channels).Enabled("telegram") && ##class(AdventDesk.Alerts.Channels).Enabled("email"), "and the channels still carry the alerts")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "the kept channels")
    }
    trollback
    kill %AdventDeskAlertSender, %AdventDeskTestSent
    kill ^AdventDesk.Alerts("channel")
    merge ^AdventDesk.Alerts("channel") = sent
    for channel = "email", "telegram" {
        if off(channel) '= "" do ##class(AdventDesk.Config).Set("alertOff."_channel, off(channel))
    }
}

/// What the page of the answer is given says nothing of the warehouse beyond the
/// truck, and nothing that opens another question
Method TestCardOfThePage()
{
    if '..Truck(0, .info) {
        do $$$AssertTrue(1, "no truck on the road that is not past its date")
        quit
    }
    set request = ..Question(.info)
    for answered = 0, 1 {
        if answered set request.answer = "new-date", request.promisedDate = "2026-12-17", request.note = "The driver is ill", request.answeredAt = "2026-12-14 12:30:00", request.via = "link"
        set card = ##class(AdventDesk.Supplier.PublicApi).Card(request), text = $zconvert(card.%ToJSON(), "L")
        set cargo = $zconvert(card.cargo.%ToJSON(), "L")
        // The name of a part may hold such a word ("Gift Basket & Wrap Set"): the cargo is the supplier's own
        set rest = $replace(text, cargo, "")
        for word = "basket", "revenue", "price", "slack", "latechance", "stock", "$", "supplierid", "token", "replycode", "replyurl", request.token, $zconvert(request.code, "L") {
            do $$$AssertTrue(rest '[ word, $select(answered: "answered", 1: "open")_": the page is told nothing of '"_word_"'")
        }
        do $$$AssertEquals(card.status_"|"_card.canAnswer, $select(answered: "answered|0", 1: "open|1"), "and whether it can still be answered")
    }
}

}
