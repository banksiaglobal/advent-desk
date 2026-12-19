/// Tests of the alerts: what each rule raises and that it raises it once, the order
/// and the read mark of the list, the settings, and the delivery over the channels.
/// No test reaches a mail server or Telegram: the sending is replaced by Send() of
/// this class, and the settings of the channels by values of the test. What the
/// tests write (alerts, their events, the marks of damp days) they take out again;
/// the alerts that are on the desk already are not touched.
Class AdventDesk.Test.Alerts Extends %UnitTest.TestCase
{

/// Stands in for the network: AdventDesk.Alerts.Channels.Send() calls it when
/// %AdventDeskAlertSender names this class. Keeps what it was asked to send, and
/// fails for a channel that has a reason in %AdventDeskTestFail.
ClassMethod Send(channel As %String, subject As %String, text As %String, Output error As %String) As %Boolean
{
    set %AdventDeskTestSent($increment(%AdventDeskTestSent)) = $listbuild(channel, subject, text)
    set error = $get(%AdventDeskTestFail(channel))
    quit error = ""
}

/// Both channels configured with values of the test, the sending replaced
Method Configure()
{
    kill %AdventDeskAlertSetting, %AdventDeskTestSent, %AdventDeskTestFail
    set %AdventDeskAlertSender = ..%ClassName(1)
    set %AdventDeskAlertSetting("alertSmtpHost") = "smtp.test", %AdventDeskAlertSetting("alertSmtpPort") = 587
    set %AdventDeskAlertSetting("alertSmtpSecurity") = "", %AdventDeskAlertSetting("alertSmtpUser") = "desk", %AdventDeskAlertSetting("alertSmtpPassword") = "smtp-test-password"
    set %AdventDeskAlertSetting("alertFrom") = "desk@crunchco.example", %AdventDeskAlertSetting("alertTo") = "sam@crunchco.example, olga@crunchco.example"
    set %AdventDeskAlertSetting("alertTelegramToken") = "123456:TEST-TOKEN", %AdventDeskAlertSetting("alertTelegramChat") = "-1001234567890"
    set %AdventDeskAlertSetting("alertTelegramUrl") = "", %AdventDeskAlertSetting("publicUrl") = "http://desk.test/advent-desk/"
    // Whatever the server has: the channels are not locked, the limit is the default
    set %AdventDeskAlertSetting("alertsLocked") = "", %AdventDeskAlertSetting("alertTestsHourly") = ""
}

Method Unconfigure()
{
    kill %AdventDeskAlertSetting, %AdventDeskAlertSender, %AdventDeskTestSent, %AdventDeskTestFail
}

/// The small rules: the day a lot becomes too close, the lists, the links, the
/// masks, the moment of "since"
Method TestSmallRules()
{
    set day = $zdateh("2026-12-31", 3)
    do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).TooCloseFrom(day, 21), $zdateh("2026-12-11", 3), "a lot good until Dec 31 is too close from Dec 11 with a window of 21 days")
    do $$$AssertEquals(##class(AdventDesk.Core.Lots).Status(10, day, $zdateh("2026-12-10", 3), 21)_"|"_##class(AdventDesk.Core.Lots).Status(10, day, $zdateh("2026-12-11", 3), 21), "later|too-close", "which is the day its status changes")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).TooCloseFrom("", 21), "", "a lot without a date never is")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).List($listbuild("a")), "a", "a list of one")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).List($listbuild("a", "b")), "a and b", "of two")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).List($listbuild("a", "b", "c")), "a, b and c", "of three")

    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).MaskAddresses("sam@crunchco.example,olga@crunchco.example"), "s***@crunchco.example, o***@crunchco.example", "addresses are shown as a mask")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).MaskChat("-1001234567890"), "chat ***890", "a chat by its last three digits")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).MaskChat("12345"), "chat ***", "a short chat id not at all")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).MaskChat("@advent_desk_alerts"), "@advent_desk_alerts", "the public name of a channel is no secret and is shown as it is")

    do ..Configure()
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Link("suppliers", "{""supplier"":""SUP-0001"",""shipment"":""x""}"), "http://desk.test/advent-desk/index.html#/suppliers/SUP-0001", "the link to a supplier")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Link("lots", "{""item"":""PART 011""}"), "http://desk.test/advent-desk/index.html#/lots?item=PART%20011", "to the lots of an item")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Link("humidity", "{}"), "http://desk.test/advent-desk/index.html#/humidity", "to a screen without a selection")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Link("today", ""), "http://desk.test/advent-desk/index.html#/", "to the Today screen")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).SmtpSecurity(), "starttls", "port 587 means STARTTLS unless the setting says otherwise")
    set %AdventDeskAlertSetting("alertSmtpPort") = 465
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).SmtpSecurity(), "tls", "port 465 means TLS")
    set %AdventDeskAlertSetting("alertSmtpPort") = 1025
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).SmtpSecurity(), "none", "another port means none")
    set %AdventDeskAlertSetting("alertSmtpSecurity") = "TLS"
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).SmtpSecurity(), "tls", "and the setting wins")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Clean("ConnectionError: https://api.telegram.org/bot123456:TEST-TOKEN/sendMessage refused, smtp-test-password"), "ConnectionError: https://api.telegram.org/bot***/sendMessage refused, ***", "a reason is kept without the token and the password")
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Clean("SMTPConnectError: (111, 'smtp.test refused')"_$char(13, 10)_"second line"), "SMTPConnectError: (111, '*** refused')  second line", "without the mail server, on one line")
    do $$$AssertEquals($length(##class(AdventDesk.Alerts.Channels).Clean($translate($justify("", 400), " ", "x"))), 300, "and no longer than 300 characters")
    set %AdventDeskAlertSetting("publicUrl") = ""
    do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Link("today", ""), "", "no link when the desk does not know where the interface is")
    do ..Unconfigure()

    do $$$AssertEquals(##class(AdventDesk.API.Alerts).Moment("2026-12-13T15:00:00Z"), "2026-12-13 15:00:00", "since: a moment")
    do $$$AssertEquals(##class(AdventDesk.API.Alerts).Moment("2026-12-13T15:00:00.250Z"), "2026-12-13 15:00:00", "a moment with a fraction")
    do $$$AssertEquals(##class(AdventDesk.API.Alerts).Moment("2026-12-13"), "2026-12-13 00:00:00", "a day is its start")
    for bad = "yesterday", "2026-12-13T15:00:00", "2026-13-40", "2026-12-13T25:00:00Z" {
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).Moment(bad), "", "'"_bad_"' is no moment")
    }
}

/// A truck alerts when its chance reaches the threshold, with the price of the
/// delay endpoint, and once
Method TestLikelyLate()
{
    set about = ""
    try {
        do ##class(AdventDesk.Core.Baskets).Board(.board)
        do ##class(AdventDesk.API.Impact).Context(.board, .context)
        // A truck on the road, not past its date, that the model has scored and that has no alert
        set truck = "", chance = "", supplier = ""
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY uid")
        while rs.%Next() {
            set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
            continue:(committedH'="")&&(committedH<board("today"))
            set chance = ##class(AdventDesk.ML.LateDelivery).ChancePct(rs.%Get("uid"))
            continue:(chance="")||(chance<1)
            continue:##class(AdventDesk.Data.Alert).Has("late-chance|"_rs.%Get("uid"))
            set truck = rs.%Get("uid"), supplier = rs.%Get("supplierId")
            quit
        }
        if truck = "" {
            do $$$AssertSkipped("no scored truck on the road without an alert")
            quit
        }
        set about = "late-chance|"_truck
        do ##class(AdventDesk.Data.Alert).Counts(.unread, .total)
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).LateChance(.board, .context, chance + 1, truck), 0, "a truck with a "_chance_"% chance raises nothing at a threshold of "_(chance + 1)_"%")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).LateChance(.board, .context, chance, truck), 1, "and one alert at "_chance_"%")
        set id = ##class(AdventDesk.Data.Alert).IdOf(about)
        do $$$AssertTrue(id > 0, "the alert "_id_" is about the truck")
        do ##class(AdventDesk.Data.Alert).Row(id, .row)
        set alert = ##class(AdventDesk.API.Alerts).AlertObject(row)
        do $$$AssertEquals(alert.kind_"|"_alert.target_"|"_alert.params.supplier_"|"_alert.params.shipment, "shipment.likelyLate|suppliers|"_supplier_"|"_truck, "of the kind shipment.likelyLate, for the Suppliers screen")
        do $$$AssertTrue(alert.title [ (chance_"% chance"), "its title says the chance: "_alert.title)
        do $$$AssertTrue(alert.text [ ("the desk warns from "_chance_"%"), "its text says the threshold: "_alert.text)
        do $$$AssertEquals(alert.read_"|"_alert.%GetTypeOf("readAt")_"|"_alert.delivery.email_"|"_alert.delivery.telegram, "0|null|pending|pending", "unread, not sent yet")
        set delay = ##class(AdventDesk.API.Shipments).DelayBody(truck)
        set last = delay.options.%Get(delay.options.%Size() - 1)
        do $$$AssertEquals(alert.impact.%ToJSON(), last.impact.%ToJSON(), "its price is the last answer of GET /shipments/{id}/delay: "_alert.impact.display)
        do $$$AssertEquals(alert.severity, $select((alert.impact.kind = "revenue") && (alert.impact.baskets > 0): "high", 1: "low"), "high when baskets wait for the truck, low otherwise: "_alert.severity)
        do $$$AssertTrue(##class(AdventDesk.Data.Event).Has("alert|"_id), "the event alert.raised went into the log of events")
        do ##class(AdventDesk.Data.Event).After(##class(AdventDesk.Data.Event).LastId() - 1, 1, .found)
        set event = ##class(AdventDesk.Events.Log).Event(found(1))
        do $$$AssertEquals(event.type_"|"_event.title_"|"_event.target_"|"_event.params.alert_"|"_event.params.supplier, "alert.raised|"_alert.title_"|suppliers|"_id_"|"_supplier, "with the title, the screen and the id of the alert")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).LateChance(.board, .context, chance, truck), 0, "a second look raises nothing")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).LateChance(.board, .context, 1, truck), 0, "nor does a lower threshold: one truck, one alert")
        do ##class(AdventDesk.Data.Alert).Counts(.unreadNow, .totalNow)
        do $$$AssertEquals((unreadNow - unread)_"|"_(totalNow - total), "1|1", "one more alert, unread")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    if about '= "" do ##class(AdventDesk.Alerts.Rules).Forget(about)
}

/// A lot alerts on the day it comes within the ship window, and once
Method TestTooClose()
{
    set about = ""
    try {
        do ##class(AdventDesk.Core.Baskets).Board(.board)
        do ##class(AdventDesk.API.Impact).Context(.board, .context)
        set todayH = ##class(AdventDesk.Config).TodayH(), window = ##class(AdventDesk.Config).ShipWindowDays()
        // A lot that is too close to ship and has no alert
        set found = "", item = ""
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
        while rs.%Next() && (found = "") {
            set iterator = ##class(AdventDesk.Core.Lots).ForItem(rs.%Get("uid")).lots.%GetIterator()
            while iterator.%GetNext(.index, .lot) {
                continue:(lot.status'="too-close")||##class(AdventDesk.Data.Alert).Has("too-close|"_lot.lotId)
                set found = lot, item = rs.%Get("uid")
                quit
            }
        }
        if '$isobject(found) {
            do $$$AssertSkipped("no lot is too close to ship without an alert")
            quit
        }
        set about = "too-close|"_found.lotId
        set from = ##class(AdventDesk.Alerts.Rules).TooCloseFrom(##class(AdventDesk.Core.Dates).ToH(found.expirationDate), window)
        do $$$AssertTrue(from <= todayH, found.lotCode_" is too close since "_$zdate(from, 3))
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).TooClose(.board, .context, from, todayH, found.lotId), 0, "a look that has seen that day raises nothing")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).TooClose(.board, .context, from - 1, from - 1, found.lotId), 0, "nor a look that ends the day before")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).TooClose(.board, .context, from - 1, todayH, found.lotId), 1, "the look that takes that day in raises one alert")
        set id = ##class(AdventDesk.Data.Alert).IdOf(about)
        do ##class(AdventDesk.Data.Alert).Row(id, .row)
        set alert = ##class(AdventDesk.API.Alerts).AlertObject(row)
        do $$$AssertEquals(alert.kind_"|"_alert.target_"|"_alert.params.item, "lot.tooClose|lots|"_item, "of the kind lot.tooClose, for the lots of the item")
        do $$$AssertEquals($piece(alert.title, " ", 1, 5), found.lotCode_" can no longer ship:", "its title names the lot: "_alert.title)
        do $$$AssertTrue(alert.text [ ("fewer than "_window_" days from its date"), "its text says why: "_alert.text)
        if $isobject(alert.impact) {
            do $$$AssertEquals(alert.severity, $select(alert.impact.baskets > 0: "medium", 1: "low"), "medium when baskets are lost with it, low otherwise: "_alert.severity_", "_alert.impact.display)
            do ##class(AdventDesk.Core.Impact).Prices(.price)
            do ##class(AdventDesk.Core.Impact).Order(.board, item, found.quantity, .price, .worth)
            do $$$AssertEquals(alert.impact.baskets_"|"_alert.impact.revenue, worth("baskets")_"|"_worth("revenue"), "its figure is what as many more units would build: "_alert.impact.summary)
            // And what the lot cost to buy, a figure of its own next to the baskets
            do ##class(AdventDesk.Core.Impact).Costs(.cost)
            if $data(cost($zconvert(item, "U")), each) {
                do $$$AssertEquals(alert.impact.stock.units_"|"_alert.impact.stock.value, found.quantity_"|"_(+$fnumber(found.quantity * each, "", 2)), "with the units of the lot at their purchase price: "_alert.impact.stock.summary)
                do $$$AssertTrue((alert.impact.display [ alert.impact.stock.display) && (alert.text [ ("Its units cost "_##class(AdventDesk.API.Impact).Money(alert.impact.stock.value)_" to buy.")), "which the figure and the text of the alert name: "_alert.impact.display)
            }
        } else {
            do $$$AssertEquals(alert.severity, "low", "low: the plan has no basket that needs the part")
        }
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).TooClose(.board, .context, from - 1, todayH, found.lotId), 0, "a second look raises nothing")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    if about '= "" do ##class(AdventDesk.Alerts.Rules).Forget(about)
}

/// The forecast of a test: the days from a day on with these humidities
Method Forecast(first As %Integer, today As %Integer, humidities As %List, scenario As %String = "live") As %DynamicObject
{
    set body = {"today": ($zdate(today, 3)), "scenario": (scenario), "location": {"name": "Test Dock"}, "forecast": [], "softGoods": [{"item": "PART003", "itemName": "Gingerbread Cookies (6 pack)", "quantity": 300}, {"item": "PART004", "itemName": "Candy Canes (12 pack)", "quantity": 120}]}
    do body.%Set("threshold", 80, "number")
    set above = 0
    for i = 1:1:$listlength(humidities) {
        set day = {"date": ($zdate(first + i - 1, 3))}
        do day.%Set("humidityPct", $list(humidities, i), "number")
        do day.%Set("above", $list(humidities, i) > 80, "boolean")
        if $list(humidities, i) > 80 set above = above + 1
        do body.forecast.%Push(day)
    }
    do body.%Set("daysAbove", above, "number")
    quit body
}

/// Damp days in a row are one alert; a day that extends a spell the desk has told
/// about joins it silently; a new spell is a new alert
Method TestHumidity()
{
    // Days no forecast of the desk reaches
    set d = $zdateh("2031-03-01", 3)
    set abouts = ""
    for i = 1:1:9 { set abouts = abouts_$listbuild("humidity|"_$zdate(d + i, 3)) }
    try {
        for i = -1:1:12 { kill ^AdventDesk.Alerts("damp", d + i) }
        set forecast = ..Forecast(d, d, $listbuild(70, 86, 91, 60, 85, 70, 70))
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(forecast), 2, "two damp days in a row and one apart are two alerts")
        set first = ##class(AdventDesk.Data.Alert).IdOf("humidity|2031-03-02"), second = ##class(AdventDesk.Data.Alert).IdOf("humidity|2031-03-05")
        do $$$AssertTrue((first > 0) && (second > 0), "about the first day of each spell")
        do ##class(AdventDesk.Data.Alert).Row(first, .row)
        set alert = ##class(AdventDesk.API.Alerts).AlertObject(row)
        do $$$AssertEquals(alert.title, "Damp air ahead: humidity 86% "_$zdate(d + 1, 12)_" and 91% "_$zdate(d + 2, 12)_", above the 80% threshold", "the title of a spell of two days")
        do $$$AssertEquals(alert.text, "The forecast for Test Dock has 2 days in a row above 80%, 91% at the peak. 420 units of soft goods go stale first, Gingerbread Cookies most of all. Clear the loading dock by this evening.", "its text")
        do $$$AssertEquals(alert.kind_"|"_alert.severity_"|"_alert.target_"|"_alert.impact.kind, "humidity.high|high|humidity|safety", "starting tomorrow it is high, and a safety line without a basket figure")
        do ##class(AdventDesk.Data.Alert).Row(second, .row)
        do $$$AssertEquals($list(row, 5)_"|"_$list(row, 6), "medium|Damp air ahead: humidity 85% "_$zdate(d + 4, 12)_", above the 80% threshold", "a day four days ahead is medium")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(forecast), 0, "the same forecast again raises nothing")

        // The next forecast: the day between the spells is damp too, and the day after the second
        set forecast = ..Forecast(d + 1, d + 1, $listbuild(86, 91, 88, 85, 84, 70, 70))
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(forecast), 0, "days that extend a spell join it silently")
        do $$$AssertTrue($data(^AdventDesk.Alerts("damp", d + 3)) && $data(^AdventDesk.Alerts("damp", d + 5)), "and are remembered")
        // A forecast in which the spell has dried up, and a new one two days after its end
        set forecast = ..Forecast(d + 2, d + 2, $listbuild(70, 70, 70, 70, 70, 83, 70))
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(forecast), 1, "a damp day apart from the spell is a new alert")
        do $$$AssertTrue(##class(AdventDesk.Data.Alert).Has("humidity|2031-03-08"), "about that day")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(..Forecast(d + 2, d + 2, $listbuild(70, 70, 70, 70, 70, 70, 70))), 0, "a dry forecast raises nothing")

        // A damp day that is today, in the storm scenario
        for i = 20:1:22 { kill ^AdventDesk.Alerts("damp", d + i) }
        set abouts = abouts_$listbuild("humidity|"_$zdate(d + 21, 3))
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(..Forecast(d + 21, d + 21, $listbuild(90, 70), "storm")), 1, "a damp today is an alert")
        do ##class(AdventDesk.Data.Alert).Row(##class(AdventDesk.Data.Alert).IdOf("humidity|"_$zdate(d + 21, 3)), .row)
        do $$$AssertEquals($list(row, 5)_"|"_$list(row, 6), "high|Storm scenario: Damp air today: humidity 90% today, above the 80% threshold", "high, and it says today and that the storm is played")
        do $$$AssertTrue($list(row, 7) [ "Clear the loading dock today.", "its text says to clear the dock today")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for n = 1:1:$listlength(abouts) { do ##class(AdventDesk.Alerts.Rules).Forget($list(abouts, n)) }
    for i = -1:1:25 { kill ^AdventDesk.Alerts("damp", d + i) }
}

/// An alert about damp air that a later forecast takes back says so: when, why,
/// not unread any more; days that turn damp again are a new alert. All of it in a
/// transaction that is rolled back: the look takes every alert about damp air of
/// the desk, and those that are there already are not to be touched.
Method TestDampAirNoLongerTrue()
{
    // Days no forecast of the desk reaches
    set d = $zdateh("2031-03-01", 3)
    tstart
    try {
        // The alerts about damp air that are on the desk stand aside for the test
        do ##class(AdventDesk.Data.Alert).Standing("humidity.high", .there)
        for n = 1:1:there { do ##class(AdventDesk.Data.Alert).NoLongerTrue($list(there(n), 1), "Set aside by a test.") }
        for i = -1:1:30 { kill ^AdventDesk.Alerts("damp", d + i) }

        set forecast = ..Forecast(d, d, $listbuild(70, 86, 91, 60, 85, 70, 70))
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(forecast), 2, "two spells, two alerts")
        set first = ##class(AdventDesk.Data.Alert).IdOf("humidity|2031-03-02"), second = ##class(AdventDesk.Data.Alert).IdOf("humidity|2031-03-05")
        do ##class(AdventDesk.Data.Alert).Counts(.unread, .total)
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(forecast), 0, "while the forecast has their days damp, both hold")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(..Forecast(d, d, $listbuild(70, 80, 91, 60, 85, 70, 70))), 0, "a spell with one of its days still damp holds too")

        // The next forecast has both days of the first spell at or below the threshold
        set forecast = ..Forecast(d, d, $listbuild(70, 80, 78, 60, 85, 70, 70))
        set forecast.fetchedAt = "2031-03-01T18:48:03Z"
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(forecast), 1, "a spell the forecast has taken back is no longer true")
        do ##class(AdventDesk.Data.Alert).Row(first, .row)
        set alert = ##class(AdventDesk.API.Alerts).AlertObject(row)
        do $$$AssertEquals(alert.noLongerTrue.reason, "The forecast of Mar 1 has 80% for "_$zdate(d + 1, 12)_" and 78% for "_$zdate(d + 2, 12)_", not above the 80% threshold.", "the alert says why, with the forecast and its figures")
        do $$$AssertTrue(alert.noLongerTrue.at ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z", "and when: "_alert.noLongerTrue.at)
        do $$$AssertEquals(alert.read_"|"_alert.%GetTypeOf("readAt")_"|"_alert.title, "1|null|Damp air ahead: humidity 86% "_$zdate(d + 1, 12)_" and 91% "_$zdate(d + 2, 12)_", above the 80% threshold", "it asks for no look, nobody has read it, and what it said stays")
        do ##class(AdventDesk.Data.Alert).Counts(.unreadNow, .totalNow)
        do $$$AssertEquals((unreadNow - unread)_"|"_(totalNow - total), "-1|0", "one unread alert fewer, and none deleted")
        set listed = 0, iterator = ##class(AdventDesk.API.Alerts).ListBody(1, "", 500).alerts.%GetIterator()
        while iterator.%GetNext(.index, .each) {
            if each.id = first set listed = 1
        }
        do $$$AssertTrue('listed, "unread=true leaves it out")
        do $$$AssertTrue(##class(AdventDesk.Data.Event).Has("alert|"_first_"|noLongerTrue"), "the open screens are told")
        do ##class(AdventDesk.Data.Event).After(##class(AdventDesk.Data.Event).LastId() - 1, 1, .found)
        set event = ##class(AdventDesk.Events.Log).Event(found(1))
        do $$$AssertEquals(event.type_"|"_event.title_"|"_event.target_"|"_event.params.alert, "alert.noLongerTrue|No longer true: "_alert.title_"|humidity|"_first, "by the event alert.noLongerTrue, with the id of the alert")
        do ##class(AdventDesk.Data.Alert).Row(second, .row)
        do $$$AssertEquals($list(row, 17)_"|"_##class(AdventDesk.API.Alerts).AlertObject(row).%GetTypeOf("noLongerTrue"), "|null", "the other spell is still damp and holds")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(forecast), 0, "a second look marks nothing")
        do $$$AssertEquals(##class(AdventDesk.Data.Alert).MarkAllRead(), unreadNow, "marking all as read counts the unread, not the one that is no longer true")

        // The days turn damp again: a new alert, as the first time
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(..Forecast(d, d, $listbuild(70, 86, 91, 60, 85, 70, 70))), 1, "days that turn damp again are a new alert")
        set again = ##class(AdventDesk.Data.Alert).IdOf("humidity|2031-03-02")
        do $$$AssertTrue((again > 0) && (again '= first), "another one than the alert that is no longer true: "_again_" and "_first)

        // Days that have passed are damp no more
        set forecast = ..Forecast(d + 5, d + 5, $listbuild(70, 70))
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(forecast), 2, "the days of both alerts have passed")
        do ##class(AdventDesk.Data.Alert).Row(again, .row)
        do $$$AssertEquals($list(row, 18), "Mar 2 and Mar 3 have passed.", "two days")
        do ##class(AdventDesk.Data.Alert).Row(second, .row)
        do $$$AssertEquals($list(row, 18), "Mar 5 has passed.", "one day")

        // A day this forecast does not reach is not judged by it
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(..Forecast(d + 5, d + 5, $listbuild(70, 70, 70, 70, 70, 90))), 1, "a damp day five days ahead")
        set far = ##class(AdventDesk.Data.Alert).IdOf("humidity|2031-03-11")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(..Forecast(d + 5, d + 5, $listbuild(70, 70))), 0, "holds while the forecast says nothing about it")
        // A higher threshold takes it back as a drier forecast does
        set forecast = ..Forecast(d + 5, d + 5, $listbuild(70, 70, 70, 70, 70, 90))
        do forecast.%Set("threshold", 95, "number")
        do forecast.forecast.%Get(5).%Set("above", 0, "boolean")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(forecast), 1, "at a threshold of 95% a day of 90% is not damp")
        do ##class(AdventDesk.Data.Alert).Row(far, .row)
        do $$$AssertEquals($list(row, 18), "The forecast has 90% for "_$zdate(d + 10, 12)_", not above the 95% threshold.", "and the alert names the new threshold")

        // A day that joined a spell silently is one of its days
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(..Forecast(d + 20, d + 19, $listbuild(90, 70))), 1, "a spell of one day")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Humidity(..Forecast(d + 20, d + 20, $listbuild(90, 88))), 0, "that the next day joins")
        set spell = ##class(AdventDesk.Data.Alert).IdOf("humidity|2031-03-21")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(..Forecast(d + 21, d + 21, $listbuild(88, 70))), 0, "it holds while the day that joined is damp")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).Dried(..Forecast(d + 21, d + 21, $listbuild(75, 70), "storm")), 1, "and no longer when that day is dry too")
        do ##class(AdventDesk.Data.Alert).Row(spell, .row)
        do $$$AssertEquals($list(row, 18), "Mar 21 has passed, and the storm scenario has 75% for today, not above the 80% threshold.", "a day that passed and a day that dried, in the storm scenario")
        do $$$AssertTrue('$data(^AdventDesk.Alerts("damp", d + 20)) && '$data(^AdventDesk.Alerts("damp", d + 21)), "its days are forgotten")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    trollback
}

/// A request that only looks ahead raises nothing
Method TestPreviewRaisesNothing()
{
    do ##class(AdventDesk.Data.Alert).Counts(.unread, .total)
    do $$$AssertStatusOK(##class(AdventDesk.Config).StartPreview($zdate(##class(AdventDesk.Config).ActualTodayH() + 3, 3)), "looking three days ahead")
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Alerts.Rules).Run(, .report), "the rules run")
        do $$$AssertEquals(report.raised, 0, "and raise nothing")
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).ListBody().today, ##class(AdventDesk.Config).Today(), "the list answers for the day it looks at")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ##class(AdventDesk.Config).EndPreview()
    do ##class(AdventDesk.Data.Alert).Counts(.unreadNow, .totalNow)
    do $$$AssertEquals(unreadNow_"|"_totalNow, unread_"|"_total, "the alerts are as they were")
}

/// An alert of a test: about "test|<name>"
Method Raise(name As %String, severity As %String, revenue As %Numeric = "", target As %String = "suppliers", params As %DynamicObject = "") As %Integer
{
    set impact = ""
    if revenue '= "" {
        set impact = {"kind": "revenue", "currency": "USD", "summary": "", "how": "", "explain": {"steps": [], "baskets": [], "parts": [], "trucks": []}}
        do impact.%Set("baskets", revenue \ 50, "number")
        do impact.%Set("revenue", revenue, "number")
        set impact.display = (revenue \ 50)_" baskets, $"_revenue
    }
    quit ##class(AdventDesk.Alerts.Rules).Raise("shipment.likelyLate", severity, "Unit test alert "_name, "Raised by a unit test.", target, $select($isobject(params): params, 1: {"supplier": "SUP-TEST"}), impact, "test|"_name)
}

/// The list: the unread first, the most severe on top, then the most revenue,
/// then the newest; the read ones after them. And the read mark.
Method TestListAndRead()
{
    set names = $listbuild("low", "high-small", "medium", "high-big", "high-none")
    try {
        for n = 1:1:$listlength(names) { do ##class(AdventDesk.Alerts.Rules).Forget("test|"_$list(names, n)) }
        do ##class(AdventDesk.Data.Alert).Counts(.unread, .total)
        set id("low") = ..Raise("low", "low", 9000), id("high-small") = ..Raise("high-small", "high", 100)
        set id("medium") = ..Raise("medium", "medium", 5000), id("high-big") = ..Raise("high-big", "high", 700), id("high-none") = ..Raise("high-none", "high")
        do $$$AssertTrue(id("low") && id("high-small") && id("medium") && id("high-big") && id("high-none"), "five alerts of the test")
        do $$$AssertEquals(..Raise("low", "high", 1), 0, "a second alert about the same is not added")
        do ##class(AdventDesk.Data.Alert).Counts(.unreadNow, .totalNow)
        do $$$AssertEquals((unreadNow - unread)_"|"_(totalNow - total), "5|5", "five more, unread")

        do $$$AssertEquals(..Mine(##class(AdventDesk.API.Alerts).ListBody(), .id), "high-big,high-small,high-none,medium,low", "the most severe on top, the most revenue first among them")
        do $$$AssertTrue(##class(AdventDesk.Data.Alert).MarkRead(id("high-big")), "the first is marked as read")
        do $$$AssertTrue('##class(AdventDesk.Data.Alert).MarkRead(id("high-big")), "which marks it once")
        set body = ##class(AdventDesk.API.Alerts).ListBody()
        do $$$AssertEquals(..Mine(body, .id), "high-small,high-none,medium,low,high-big", "a read alert goes below the unread")
        do $$$AssertEquals(body.unread_"|"_body.total, (unread + 4)_"|"_(total + 5), "the list counts the unread and all")
        do $$$AssertEquals(..Mine(##class(AdventDesk.API.Alerts).ListBody(1), .id), "high-small,high-none,medium,low", "unread=true leaves the read out")
        do ##class(AdventDesk.Data.Alert).Row(id("high-big"), .row)
        set alert = ##class(AdventDesk.API.Alerts).AlertObject(row)
        do $$$AssertTrue(alert.read && (alert.readAt ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z"), "a read alert says when: "_alert.readAt)
        do $$$AssertEquals(alert.impact.display_"|"_alert.params.supplier_"|"_alert.raisedOn, "14 baskets, $700|SUP-TEST|"_##class(AdventDesk.Config).Today(), "and carries its impact, its params and the application date")
        do ##class(AdventDesk.Data.Alert).Row(id("high-none"), .row)
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).AlertObject(row).%GetTypeOf("impact"), "null", "an alert without a figure has a null impact")

        do $$$AssertEquals(##class(AdventDesk.API.Alerts).ListBody(0, "2099-01-01 00:00:00").alerts.%Size(), 0, "since a moment that has not come: nothing")
        do $$$AssertEquals(..Mine(##class(AdventDesk.API.Alerts).ListBody(0, $list(row, 2)), .id) [ "high-none", 1, "since the moment of an alert: that alert is in")
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).ListBody(0, "", 2).alerts.%Size(), 2, "limit=2: two alerts")

        // What POST /alerts/read takes
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).ReadRequest({"ids": [(id("low")), (id("medium")), (id("low"))]}, .all, .ids, .missing), "", "ids of alerts are taken")
        do $$$AssertEquals(all_"|"_$listtostring(ids)_"|"_missing, "0|"_id("low")_","_id("medium")_"|0", "each once")
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).ReadRequest({"all": true}, .all, .ids, .missing)_"|"_all, "|1", "all: true is taken")
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).ReadRequest({"ids": [999999999]}, .all, .ids, .missing)_"|"_missing, "Alert 999999999 does not exist.|1", "an alert that does not exist is named")
        for bad = "", {}, {"ids": []}, {"ids": "3"}, {"ids": ["3"]}, {"ids": [1.5]}, {"ids": [0]}, {"all": false}, {"all": "yes"} {
            do $$$AssertTrue((##class(AdventDesk.API.Alerts).ReadRequest(bad, .all, .ids, .missing) '= "") && 'missing, "not taken: "_$select($isobject(bad): bad.%ToJSON(), 1: "no body"))
        }
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for n = 1:1:$listlength(names) { do ##class(AdventDesk.Alerts.Rules).Forget("test|"_$list(names, n)) }
}

/// The alerts of the test in a list, by name and in the order of the list
Method Mine(body As %DynamicObject, ByRef id) As %String
{
    set order = ""
    set iterator = body.alerts.%GetIterator()
    while iterator.%GetNext(.index, .alert) {
        set name = ""
        for {
            set name = $order(id(name), 1, mine)
            quit:name=""
            if mine = alert.id set order = order_$select(order = "": "", 1: ",")_name
        }
    }
    quit order
}

/// The settings: what PUT /alerts/settings takes, and the state of the channels
/// without a secret or a whole address
Method TestSettings()
{
    do ..Configure()
    try {
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).SettingsRequest({"thresholds": {"lateChancePct": 60, "humidityPct": 85}, "channels": {"email": {"enabled": false}, "telegram": {"enabled": true}}}, .change), "", "thresholds and channels are taken")
        do $$$AssertEquals(change("lateChancePct")_"|"_change("humidityPct")_"|"_change("channel", "email")_"|"_change("channel", "telegram"), "60|85|0|1", "as they were given")
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).SettingsRequest("", .change), "The body is a JSON object with thresholds, channels or both.", "not taken: no body")
        set cases = [
            {"body": {}, "says": "Nothing to change"}, {"body": {"thresholds": {}}, "says": "Nothing to change"},
            {"body": {"limits": {}}, "says": "No setting 'limits'"}, {"body": {"thresholds": 5}, "says": "'thresholds' is a JSON object"},
            {"body": {"thresholds": {"lateChancePct": 0}}, "says": "lateChancePct is a whole number from 1 to 100"},
            {"body": {"thresholds": {"lateChancePct": 101}}, "says": "lateChancePct is"}, {"body": {"thresholds": {"lateChancePct": "60"}}, "says": "lateChancePct is"},
            {"body": {"thresholds": {"lateChancePct": 60.5}}, "says": "lateChancePct is"},
            {"body": {"thresholds": {"humidityPct": 39}}, "says": "humidityPct is a whole number from 40 to 100"},
            {"body": {"thresholds": {"shipWindowDays": 14}}, "says": "shipWindowDays is the rule of the lots"},
            {"body": {"thresholds": {"speed": 1}}, "says": "No threshold 'speed'"},
            {"body": {"channels": {"sms": {"enabled": true}}}, "says": "No channel 'sms'"},
            {"body": {"channels": {"email": true}}, "says": "A channel is switched with"},
            {"body": {"channels": {"email": {"enabled": "yes"}}}, "says": "A channel is switched with"},
            {"body": {"thresholds": {"lateChancePct": 60}, "channels": {"email": {"enabled": 1}}}, "says": "A channel is switched with"}
        ]
        set iterator = cases.%GetIterator()
        while iterator.%GetNext(.index, .case) {
            set message = ##class(AdventDesk.API.Alerts).SettingsRequest(case.body, .change)
            do $$$AssertTrue(($extract(message, 1, $length(case.says)) = case.says), "not taken: "_case.body.%ToJSON()_": "_message)
        }

        set body = ##class(AdventDesk.API.Alerts).SettingsBody()
        do $$$AssertEquals(body.thresholds.lateChancePct_"|"_body.thresholds.humidityPct_"|"_body.thresholds.shipWindowDays, ##class(AdventDesk.Alerts.Rules).LateChancePct()_"|"_##class(AdventDesk.Config).HumidityThreshold()_"|"_##class(AdventDesk.Config).ShipWindowDays(), "the thresholds are those the rules use")
        do $$$AssertEquals(body.channels.email.configured_"|"_body.channels.email.to_"|"_body.channels.email.%GetTypeOf("hint"), "1|s***@crunchco.example, o***@crunchco.example|null", "e-mail is configured and shows a mask of its recipients")
        do $$$AssertEquals(body.channels.telegram.configured_"|"_body.channels.telegram.to, "1|chat ***890", "Telegram is configured and shows a mask of its chat")
        set json = body.%ToJSON()
        do $$$AssertTrue((json '[ "TEST-TOKEN") && (json '[ "smtp-test-password") && (json '[ "sam@") && (json '[ "1001234567890") && (json '[ "smtp.test"), "the settings hold no token, no password, no address, no chat id and no server")

        // Not configured: a channel says what it needs and cannot be switched on
        set %AdventDeskAlertSetting("alertTelegramToken") = "", %AdventDeskAlertSetting("alertSmtpHost") = ""
        set state = ##class(AdventDesk.Alerts.Channels).State("telegram")
        do $$$AssertEquals(state.configured_"|"_state.enabled_"|"_state.state_"|"_state.%GetTypeOf("to")_"|"_state.hint, "0|0|not configured|null|Telegram is not configured: the operator of the server gives it the token of a bot and the chat the alerts go to, and starts the stack again.", "Telegram without a token is not configured and says what it needs")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).State("email").state, "not configured", "e-mail without a server is not configured")
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).SettingsRequest({"channels": {"telegram": {"enabled": true}}}, .change), ##class(AdventDesk.Alerts.Channels).Needs("telegram"), "it cannot be switched on from the desk")
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).SettingsRequest({"channels": {"telegram": {"enabled": false}}}, .change), "", "switching it off is taken")
        do $$$AssertStatusNotOK(##class(AdventDesk.Alerts.Channels).Switch("email", 1), "nor by the code")

        // The threshold of the late chance is a setting of the desk
        set was = ##class(AdventDesk.Config).Get("alertLateChancePct")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).LateChancePct(), $select(was = "": ##class(AdventDesk.ML.LateDelivery).#LIKELYLATEPCT, 1: +was), "the late chance warns from the line of the model unless it is set")
        do ##class(AdventDesk.Config).Set("alertLateChancePct", 65)
        do $$$AssertEquals(##class(AdventDesk.Alerts.Rules).LateChancePct(), 65, "and from the setting when it is")
        if was = "" { kill ^AdventDesk.Config("alertLateChancePct") } else { do ##class(AdventDesk.Config).Set("alertLateChancePct", was) }
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ..Unconfigure()
}

/// Delivery with the sending replaced: one message per channel for a run of
/// alerts, each alert once; a channel that fails is written down without its
/// secret and fails nothing else; a channel that is switched off sends nothing
Method TestDelivery()
{
    set names = $listbuild("one", "two", "three", "four", "five")
    merge channels = ^AdventDesk.Alerts("channel")
    set emailOff = ##class(AdventDesk.Config).Get("alertOff.email"), telegramOff = ##class(AdventDesk.Config).Get("alertOff.telegram")
    do ..Configure()
    try {
        for n = 1:1:$listlength(names) { do ##class(AdventDesk.Alerts.Rules).Forget("test|"_$list(names, n)) }
        kill ^AdventDesk.Config("alertOff.email"), ^AdventDesk.Config("alertOff.telegram")
        do $$$AssertTrue(##class(AdventDesk.Alerts.Channels).Enabled("email") && ##class(AdventDesk.Alerts.Channels).Enabled("telegram"), "both channels are configured and on")

        // Two alerts in one run: one message per channel, the most severe first
        set one = ..Raise("one", "medium", 250, "lots", {"item": "PART011"}), two = ..Raise("two", "high", 4600)
        do $$$AssertStatusOK(##class(AdventDesk.Alerts.Channels).Deliver(.report, $listbuild(one, two)), "two alerts are delivered")
        do $$$AssertEquals(report.alerts_"|"_report.email_"|"_report.telegram_"|"_%AdventDeskTestSent, "2|sent|sent|2", "in one message per channel")
        set $listbuild(channel, subject, text) = %AdventDeskTestSent(1)
        do $$$AssertEquals(channel_"|"_subject, "email|Advent Desk: 2 new alerts, first: Unit test alert two", "the e-mail names the number and the most severe")
        set nl = $char(10)
        set expected = "2 new alerts, the most severe first."_nl_nl_"1. Unit test alert two"_nl_"   Price: 92 baskets, $4600"_nl_"   Open: http://desk.test/advent-desk/index.html#/suppliers/SUP-TEST"_nl_nl_"2. Unit test alert one"_nl_"   Price: 5 baskets, $250"_nl_"   Open: http://desk.test/advent-desk/index.html#/lots?item=PART011"_nl_nl_"Advent Desk, "_##class(AdventDesk.Core.Dates).LongLabel(##class(AdventDesk.Config).TodayH())
        do $$$AssertEquals(text, expected, "and lists what happened, the price and the link of each")
        set $listbuild(channel, subject, text) = %AdventDeskTestSent(2)
        do $$$AssertEquals(channel_"|"_text, "telegram|Advent Desk: 2 new alerts, first: Unit test alert two"_nl_nl_expected, "Telegram gets the same under its first line")
        do ##class(AdventDesk.Data.Alert).Row(one, .row)
        do $$$AssertEquals($list(row, 12)_"|"_$list(row, 13)_"|"_$list(row, 14), "sent|sent|0", "an alert remembers how it left")
        do $$$AssertStatusOK(##class(AdventDesk.Alerts.Channels).Deliver(.report, $listbuild(one, two)), "a second delivery")
        do $$$AssertEquals(report.alerts_"|"_%AdventDeskTestSent, "0|2", "sends nothing: each alert leaves once")
        do $$$AssertTrue(##class(AdventDesk.Alerts.Channels).State("email").lastSentAt ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z", "the channel says when its last message left")

        // Many alerts in one run: the first eight are listed, the rest counted
        set many = ""
        for n = 1:1:10 {
            set names = names_$listbuild("many"_n)
            do ##class(AdventDesk.Alerts.Rules).Forget("test|many"_n)
            set many = many_$listbuild(..Raise("many"_n, "low", n * 50))
        }
        set before = %AdventDeskTestSent
        do ##class(AdventDesk.Alerts.Channels).Deliver(.report, many)
        set $listbuild(channel, subject, text) = %AdventDeskTestSent(before + 1)
        do $$$AssertEquals(report.alerts_"|"_subject, "10|Advent Desk: 10 new alerts, first: Unit test alert many10", "ten alerts in one message, the one with the most revenue first")
        do $$$AssertTrue((text [ ("8. Unit test alert many3"_nl)) && (text '[ "9. Unit test") && (text [ (nl_"And 2 more on the desk: http://desk.test/advent-desk/index.html#/"_nl)), "which lists eight and counts the other two")

        // One alert, and Telegram fails with a reason that holds the token
        set three = ..Raise("three", "high"), before = %AdventDeskTestSent
        set %AdventDeskTestFail("telegram") = "ConnectionError: HTTPSConnectionPool(host='api.telegram.org'): /bot123456:TEST-TOKEN/sendMessage"
        do $$$AssertStatusOK(##class(AdventDesk.Alerts.Channels).Deliver(.report, $listbuild(three)), "a delivery in which Telegram fails is no error")
        do $$$AssertEquals(report.alerts_"|"_report.email_"|"_report.telegram, "1|sent|failed", "the e-mail left, Telegram did not")
        set $listbuild(channel, subject, text) = %AdventDeskTestSent(before + 1)
        do $$$AssertEquals(subject_"|"_text, "Advent Desk: Unit test alert three|Unit test alert three"_nl_nl_"Raised by a unit test."_nl_nl_"Open: http://desk.test/advent-desk/index.html#/suppliers/SUP-TEST"_nl_nl_"Advent Desk, "_##class(AdventDesk.Core.Dates).LongLabel(##class(AdventDesk.Config).TodayH()), "one alert is told in full, without a price when it has no figure")
        do ##class(AdventDesk.Data.Alert).Row(three, .row)
        do $$$AssertEquals($list(row, 12)_"|"_$list(row, 13)_"|"_$list(row, 14), "sent|failed|0", "the alert remembers both")
        set state = ##class(AdventDesk.Alerts.Channels).State("telegram")
        do $$$AssertEquals(state.lastError, "ConnectionError: HTTPSConnectionPool(host='api.telegram.org'): /bot***/sendMessage", "the channel keeps the reason without the token")
        do $$$AssertTrue(state.lastErrorAt '= "", "and when")
        kill %AdventDeskTestFail
        set four = ..Raise("four", "low")
        do ##class(AdventDesk.Alerts.Channels).Deliver(.report, $listbuild(four))
        do $$$AssertEquals(report.telegram_"|"_##class(AdventDesk.Alerts.Channels).State("telegram").%GetTypeOf("lastError"), "sent|null", "a message that leaves clears the reason")

        // Switched off from the desk
        do $$$AssertStatusOK(##class(AdventDesk.Alerts.Channels).Switch("email", 0), "e-mail is switched off")
        set state = ##class(AdventDesk.Alerts.Channels).State("email")
        do $$$AssertEquals(state.configured_"|"_state.enabled_"|"_state.state, "1|0|off", "configured and off")
        set five = ..Raise("five", "low"), before = %AdventDeskTestSent
        do ##class(AdventDesk.Alerts.Channels).Deliver(.report, $listbuild(five))
        do $$$AssertEquals(report.email_"|"_report.telegram_"|"_(%AdventDeskTestSent - before), "off|sent|1", "it sends nothing, Telegram does")
        do ##class(AdventDesk.Data.Alert).Row(five, .row)
        do $$$AssertEquals($list(row, 12)_"|"_$list(row, 13), "off|sent", "and the alert says the channel was off")
        do $$$AssertStatusOK(##class(AdventDesk.Alerts.Channels).Switch("email", 1), "and on again")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).State("email").state, "on", "it is on")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ..Unconfigure()
    for n = 1:1:$listlength(names) { do ##class(AdventDesk.Alerts.Rules).Forget("test|"_$list(names, n)) }
    kill ^AdventDesk.Alerts("channel")
    merge ^AdventDesk.Alerts("channel") = channels
    for channel = "email", "telegram" {
        set was = $select(channel = "email": emailOff, 1: telegramOff)
        if was = "" { kill ^AdventDesk.Config("alertOff."_channel) } else { do ##class(AdventDesk.Config).Set("alertOff."_channel, was) }
    }
}

/// Starts an HTTP server on a free local port, in a thread of this process, that
/// answers as the Bot API of Telegram answers sendMessage: ok for a chat, "chat
/// not found" for @no_such_channel. Returns the port, 0 on failure.
ClassMethod StartTelegram() As %Integer [ Language = python ]
{
    import builtins
    import json
    import threading
    from http.server import BaseHTTPRequestHandler, HTTPServer

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            raw = self.rfile.read(int(self.headers.get("content-length", 0))).decode("utf-8")
            request = json.loads(raw)
            self.server.seen.append({"path": self.path, "type": self.headers.get("content-type", ""), "raw": raw, "body": request})
            if request.get("chat_id") == "@no_such_channel":
                status, body = 400, {"ok": False, "error_code": 400, "description": "Bad Request: chat not found"}
            else:
                status, body = 200, {"ok": True, "result": {"message_id": len(self.server.seen)}}
            data = json.dumps(body).encode("utf-8")
            self.send_response(status)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    try:
        server = HTTPServer(("127.0.0.1", 0), Handler)
    except OSError:
        return 0
    server.seen = []
    threading.Thread(target=server.serve_forever, daemon=True).start()
    builtins.advent_desk_telegram = server
    return server.server_address[1]
}

/// The requests the stand-in has received since it was last asked, as a JSON array
ClassMethod TelegramSeen() As %String [ Language = python ]
{
    import builtins
    import json

    server = builtins.advent_desk_telegram
    seen, server.seen = server.seen, []
    return json.dumps(seen)
}

ClassMethod StopTelegram() [ Language = python ]
{
    import builtins

    server = getattr(builtins, "advent_desk_telegram", None)
    if server is not None:
        server.shutdown()
        server.server_close()
        builtins.advent_desk_telegram = None
}

/// The chat of Telegram is the number of a chat or the public name of a channel,
/// "@advent_desk_alerts": both reach the Bot API as they were set. Telegram is
/// played by a server of this test; nothing leaves the machine.
Method TestTelegramChat()
{
    set port = ..StartTelegram()
    if 'port {
        do $$$AssertSkipped("no local port for the stand-in of Telegram")
        quit
    }
    set url = "http://127.0.0.1:"_port, token = "123456:TEST-TOKEN"
    merge before = ^AdventDesk.Alerts("channel", "telegram")
    try {
        // The request itself
        for chat = "@advent_desk_alerts", "-1001234567890", "123456789" {
            set answer = {}.%FromJSON(##class(AdventDesk.Alerts.Channels).Telegram(url, token, chat, "A test of the unit tests", 5))
            set seen = {}.%FromJSON("{""all"":"_..TelegramSeen()_"}").all
            do $$$AssertEquals(answer.ok_"|"_seen.%Size(), "1|1", chat_": one message, taken")
            set request = seen.%Get(0)
            do $$$AssertEquals(request.path, "/bot"_token_"/sendMessage", "sent to sendMessage of the bot")
            do $$$AssertEquals(request.body.%GetTypeOf("chat_id")_"|"_request.body."chat_id", "string|"_chat, "chat_id is "_chat_", as it was set")
            do $$$AssertTrue(request.raw [ ("""chat_id"": """_chat_""""), "and stands in the body as that text")
            do $$$AssertEquals(request.body.text, "A test of the unit tests", "with the text")
        }
        // A channel the bot cannot write to: the reason of Telegram, without the token
        set answer = {}.%FromJSON(##class(AdventDesk.Alerts.Channels).Telegram(url, token, "@no_such_channel", "x", 5))
        do ..TelegramSeen()
        do $$$AssertTrue(('answer.ok) && (answer.error [ "chat not found") && (answer.error '[ token), "a channel that is not there: "_answer.error)

        // The whole way: the setting of the server, with blanks around it, to the request
        do ..Configure()
        kill %AdventDeskAlertSender
        set %AdventDeskAlertSetting("alertTelegramUrl") = url, %AdventDeskAlertSetting("alertTelegramChat") = "  @advent_desk_alerts "
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TelegramChat(), "@advent_desk_alerts", "the name of the channel is read without the blanks around it")
        do $$$AssertTrue(##class(AdventDesk.Alerts.Channels).Configured("telegram"), "a name configures the channel as a number does")
        set sent = ##class(AdventDesk.Alerts.Channels).Send("telegram", "Subject", "Alerts of the desk", .error)
        set seen = {}.%FromJSON("{""all"":"_..TelegramSeen()_"}").all
        do $$$AssertEquals(sent_"|"_error_"|"_seen.%Size(), "1||1", "an alert goes out")
        do $$$AssertEquals(seen.%Get(0).body."chat_id", "@advent_desk_alerts", "to the channel by its name")
        set state = ##class(AdventDesk.Alerts.Channels).State("telegram")
        do $$$AssertEquals(state.configured_"|"_state.to, "1|@advent_desk_alerts", "and the settings show the channel by its name")
        set %AdventDeskAlertSetting("alertTelegramChat") = "-1001234567890"
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Send("telegram", "Subject", "Alerts of the desk", .error), 1, "a number still works")
        set seen = {}.%FromJSON("{""all"":"_..TelegramSeen()_"}").all
        do $$$AssertEquals(seen.%Get(0).body."chat_id"_"|"_##class(AdventDesk.Alerts.Channels).State("telegram").to, "-1001234567890|chat ***890", "and is shown as a mask")
    } catch ex {
        do $$$AssertFailure("TestTelegramChat: "_ex.DisplayString())
    }
    do ..StopTelegram()
    do ..Unconfigure()
    kill ^AdventDesk.Alerts("channel", "telegram")
    merge ^AdventDesk.Alerts("channel", "telegram") = before
}

/// A server that keeps its channels: what the operator set stands, whatever the
/// API switched before, and the API switches nothing
Method TestLockedChannels()
{
    do ..Configure()
    set off = ##class(AdventDesk.Config).Get("alertOff.telegram")
    try {
        for value = "", "0", "false", "no", "off", " " {
            set %AdventDeskAlertSetting("alertsLocked") = value
            do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Locked(), 0, "'"_value_"' does not lock")
        }
        do $$$AssertStatusOK(##class(AdventDesk.Alerts.Channels).Switch("telegram", 0), "without a lock Telegram is switched off")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Enabled("telegram")_"|"_##class(AdventDesk.Alerts.Channels).State("telegram").locked, "0|0", "and is off")

        for value = "1", "true", "yes", " 1 " {
            set %AdventDeskAlertSetting("alertsLocked") = value
            do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Locked(), 1, "'"_value_"' locks")
        }
        set state = ##class(AdventDesk.Alerts.Channels).State("telegram")
        do $$$AssertEquals(state.enabled_"|"_state.state_"|"_state.locked, "1|on|1", "with the lock the channel is on although it was switched off before")
        for on = 0, 1 {
            set sc = ##class(AdventDesk.Alerts.Channels).Switch("telegram", on)
            do $$$AssertTrue($$$ISERR(sc) && ($system.Status.GetOneErrorText(sc) [ "are set by its operator and are not switched here.") && ($system.Status.GetOneErrorText(sc) '[ "ADVENT_DESK_"), "and is not switched "_$select(on: "on", 1: "off")_" through the desk")
        }
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Enabled("telegram"), 1, "it stays on")
        do $$$AssertEquals(##class(AdventDesk.API.Alerts).SettingsRequest({"thresholds": {"lateChancePct": 60}}, .change), "", "a threshold is still a valid request")
        // A channel without its variables is not made to send by the lock
        set %AdventDeskAlertSetting("alertTelegramToken") = ""
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).Enabled("telegram")_"|"_##class(AdventDesk.Alerts.Channels).State("telegram").state, "0|not configured", "a channel that is not configured stays so")
    } catch ex {
        do $$$AssertFailure("TestLockedChannels: "_ex.DisplayString())
    }
    do ##class(AdventDesk.Config).Set("alertOff.telegram", off)
    if off = "" kill ^AdventDesk.Config("alertOff.telegram")
    do ..Unconfigure()
}

/// A channel sends a few test messages in an hour, then no more until the next
Method TestTestMessagesAreLimited()
{
    do ..Configure()
    merge before = ^AdventDesk.Alerts("tests")
    try {
        kill ^AdventDesk.Alerts("tests")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TestsHourly(), 6, "six in an hour unless the server says otherwise")
        set %AdventDeskAlertSetting("alertTestsHourly") = "many"
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TestsHourly(), 6, "a limit that is no number is the default")
        set %AdventDeskAlertSetting("alertTestsHourly") = 2
        set taken = ""
        for i = 1:1:4 {
            set taken = taken_##class(AdventDesk.Alerts.Channels).TakeTest("telegram", .wait)
        }
        do $$$AssertEquals(taken, "1100", "with a limit of 2 the third and the fourth are refused")
        do $$$AssertTrue((wait > 0) && (wait <= 3600), "until the next hour: "_wait_" s")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TakeTest("email", .wait)_"|"_wait, "1|0", "the other channel has its own count")
        // The next hour starts anew, and the count of the last one is dropped
        kill ^AdventDesk.Alerts("tests", "telegram")
        set ^AdventDesk.Alerts("tests", "telegram", ##class(AdventDesk.Alerts.Channels).Hour() - 1) = 2
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TakeTest("telegram", .wait), 1, "an hour later a test goes out again")
        do $$$AssertEquals($order(^AdventDesk.Alerts("tests", "telegram", ""))_"|"_$order(^AdventDesk.Alerts("tests", "telegram", ""), -1), ##class(AdventDesk.Alerts.Channels).Hour()_"|"_##class(AdventDesk.Alerts.Channels).Hour(), "and only this hour is kept")
        set %AdventDeskAlertSetting("alertTestsHourly") = 0
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TakeTest("email", .wait), 0, "a limit of 0 sends no test at all")
    } catch ex {
        do $$$AssertFailure("TestTestMessagesAreLimited: "_ex.DisplayString())
    }
    kill ^AdventDesk.Alerts("tests")
    merge ^AdventDesk.Alerts("tests") = before
    do ..Unconfigure()
}

/// A test that cannot have the count of its channel is refused and counts nothing
Method TestTestMessageWaitsForItsCount()
{
    do ..Configure()
    merge before = ^AdventDesk.Alerts("tests")
    set holder = 0
    try {
        kill ^AdventDesk.Alerts("tests")
        set hour = ##class(AdventDesk.Alerts.Channels).Hour()
        set ^AdventDesk.Alerts("tests", "email", hour) = 1, ^AdventDesk.Alerts("tests", "email", hour - 1) = 4
        set holder = ##class(AdventDesk.Test.Holder).Hold($name(^AdventDesk.Alerts("tests", "email")))
        do $$$AssertTrue(holder > 0, "another process holds the count of the tests by e-mail")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TakeTest("email", .wait, .busy, 0)_"|"_busy_"|"_wait, "0|1|"_##class(AdventDesk.Alerts.Channels).#TESTBUSYWAIT, "a test that cannot have the count does not go out, and may ask again in a few seconds")
        do $$$AssertEquals($get(^AdventDesk.Alerts("tests", "email", hour))_"|"_$get(^AdventDesk.Alerts("tests", "email", hour - 1)), "1|4", "the count is as it was, the hour before too")
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TakeTest("telegram", .wait, .busy, 0)_"|"_busy_"|"_wait, "1|0|0", "the other channel is not held up")
        // The refused call has let go of nothing: the count is still held
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TakeTest("email", .wait, .busy, 0)_"|"_busy, "0|1", "and it is refused again while the count is held")
        do ##class(AdventDesk.Test.Holder).Release(holder)
        set holder = 0
        do $$$AssertEquals(##class(AdventDesk.Alerts.Channels).TakeTest("email", .wait, .busy, 0)_"|"_busy_"|"_wait, "1|0|0", "once the count is free the test goes out")
        do $$$AssertEquals($get(^AdventDesk.Alerts("tests", "email", hour))_"|"_$data(^AdventDesk.Alerts("tests", "email", hour - 1)), "2|0", "and is counted")
    } catch ex {
        do $$$AssertFailure("TestTestMessageWaitsForItsCount: "_ex.DisplayString())
    }
    do ##class(AdventDesk.Test.Holder).Release(holder)
    kill ^AdventDesk.Alerts("tests")
    merge ^AdventDesk.Alerts("tests") = before
    do ..Unconfigure()
}

}
