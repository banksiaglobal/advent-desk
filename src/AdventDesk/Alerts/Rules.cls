/// The rules that turn what the desk already knows into alerts (AdventDesk.Data.Alert):
///
///   shipment.likelyLate  the late-delivery model gives a truck on the road a chance
///                        of a late arrival at or above the threshold (50% unless
///                        set: the line the model itself calls "likely late")
///   lot.tooClose         a lot came within the ship window of its date today and
///                        can no longer reach a store in time
///   humidity.high        the forecast has days above the humidity threshold, the
///                        one of the SCO Business KPI WarehouseHumidityHigh
///   promise.broken       a supplier broke a promise it made on the phone
///                        (raised by AdventDesk.Core.Promises with its event)
///
/// One cause is one alert, however often the rules look: a truck alerts once, a
/// lot once, a damp spell once (days that extend it join it silently), a promise
/// once. Run() is called by the daily feed after the day is written and by the
/// operation that stores a new weather forecast, so there is no scheduler of its
/// own. A request that only looks ahead (?today=) raises nothing.
///
/// An alert about damp air is looked at again on every run: when the forecast of
/// now has none of its days above the threshold any more, or they have passed,
/// the alert is marked as no longer true (Dried()). It stays in the list, with
/// when and why, and no longer counts as unread. Days that turn damp again later
/// are a new alert. A change of the threshold runs the same look.
///
/// What the rules remember is kept in ^AdventDesk.Alerts:
///   ("lotDay")         the last application day the lots were looked at
///   ("damp", day)      the alert a damp day belongs to, 0 for a day that joined
///                      a spell silently; the days of an alert that is no longer
///                      true are forgotten
Class AdventDesk.Alerts.Rules
{

/// Looks, raises what is new, and sends it out over the channels that are on.
/// only: "humidity" to look at the forecast alone.
ClassMethod Run(only As %String = "", Output report As %DynamicObject) As %Status
{
    set sc = ..Check(.report, only)
    // A channel that fails is written down, it does not fail the run
    do ##class(AdventDesk.Alerts.Channels).Deliver(.sent)
    if $isobject($get(sent)) set report.delivery = sent
    quit sc
}

/// Looks and raises what is new. report says how many alerts of each kind, and
/// how many alerts about damp air were found no longer true.
ClassMethod Check(Output report As %DynamicObject, only As %String = "") As %Status
{
    set report = {"raised": 0, "likelyLate": 0, "tooClose": 0, "humidity": 0, "noLongerTrue": 0}
    if ##class(AdventDesk.Config).Preview() quit $$$OK
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() quit $$$OK
    lock +^AdventDesk.Alerts("check"):5
    // Somebody else is looking
    if '$test quit $$$OK
    set sc = $$$OK
    try {
        if only = "" {
            do ##class(AdventDesk.Core.Baskets).Board(.board)
            do ##class(AdventDesk.API.Impact).Context(.board, .context)
            try {
                set report.likelyLate = ..LateChance(.board, .context, ..LateChancePct())
            } catch ex {
                set sc = $system.Status.AppendStatus(sc, ex.AsStatus())
            }
            try {
                set todayH = ##class(AdventDesk.Config).TodayH()
                // The first look takes the lots of today; a look after days without one takes the days between
                set seen = $get(^AdventDesk.Alerts("lotDay"), todayH - 1)
                set report.tooClose = ..TooClose(.board, .context, seen, todayH)
                if todayH > seen set ^AdventDesk.Alerts("lotDay") = todayH
            } catch ex {
                set sc = $system.Status.AppendStatus(sc, ex.AsStatus())
            }
        }
        if (only = "") || (only = "humidity") {
            try {
                set humidity = ##class(AdventDesk.API.Humidity).ForecastBody()
                // First the alerts the forecast has taken back: their days are forgotten,
                // so a day that is damp next to them is a spell of its own
                set report.noLongerTrue = ..Dried(humidity)
                set report.humidity = ..Humidity(humidity)
            } catch ex {
                set sc = $system.Status.AppendStatus(sc, ex.AsStatus())
            }
        }
        set report.raised = report.likelyLate + report.tooClose + report.humidity
    } catch ex {
        set sc = $system.Status.AppendStatus(sc, ex.AsStatus())
    }
    lock -^AdventDesk.Alerts("check")
    quit sc
}

/// Chance of a late arrival, in percent, from which a truck is worth an alert:
/// the line every screen calls "likely late" from, so that a truck with an alert
/// is marked on the screens and the other way round
ClassMethod LateChancePct() As %Integer
{
    quit ##class(AdventDesk.ML.LateDelivery).LikelyLatePct()
}

/// Adds an alert, and tells the screens that are open: the event alert.raised goes
/// into the log of events and over the WebSocket, with the target and the params of
/// the alert plus its id. impact is an Impact of the contract or "".
/// Returns the id, 0 when there is an alert about the same already.
ClassMethod Raise(kind As %String, severity As %String, title As %String, body As %String, target As %String, params As %DynamicObject, impact As %DynamicObject = "", about As %String) As %Integer
{
    if '$isobject(params) set params = {}
    set revenue = 0, json = ""
    if $isobject(impact) {
        set json = impact.%ToJSON()
        if (impact.kind = "revenue") && (impact.%GetTypeOf("revenue") = "number") set revenue = impact.revenue
    }
    set id = ##class(AdventDesk.Data.Alert).Add(kind, severity, title, body, target, params.%ToJSON(), json, revenue, about, ##class(AdventDesk.Config).Today())
    if 'id quit 0
    set told = {}.%FromJSON(params.%ToJSON())
    do told.%Set("alert", id, "number")
    do ##class(AdventDesk.Events.Log).Publish("alert.raised", title, target, told, "alert|"_id)
    quit id
}

/// The trucks on the road the model gives a chance of a late arrival of threshold
/// percent or more. A truck past its committed date is late already and has no
/// chance to estimate: it is not for this rule. only: look at this shipment alone.
/// Returns the number of alerts raised.
ClassMethod LateChance(ByRef board, ByRef context, threshold As %Integer, only As %String = "") As %Integer
{
    set raised = 0
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .products)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY committedTimeOfArrival, uid")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = rs.%Get("uid"), supplier = rs.%Get("supplierId")
        continue:(only'="")&&(id'=only)
        set committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        continue:(committedH'="")&&(committedH<board("today"))
        set chance = ##class(AdventDesk.ML.LateDelivery).ChancePct(id)
        continue:(chance="")||(chance<threshold)
        set about = "late-chance|"_id
        continue:##class(AdventDesk.Data.Alert).Has(about)

        set name = $get(context("supplier", $zconvert(supplier, "U")), supplier)
        set due = $select(committedH = "": "", 1: " due "_##class(AdventDesk.Core.Dates).ShortLabel(committedH))
        set title = name_": the truck"_due_" is likely late, "_chance_"% chance"
        set body = "The late-delivery model gives the truck"_$select(committedH = "": "", 1: " committed for "_##class(AdventDesk.Core.Dates).ShortLabel(committedH))_" a "_chance_"% chance of arriving late; the desk warns from "_threshold_"%."
        set cargo = ..Cargo(.context, .products, id)
        if cargo '= "" set body = body_" It brings "_cargo_"."

        // What it costs when the truck is not here by the horizon: the last answer of GET /shipments/{id}/delay
        set impact = "", option = ##class(AdventDesk.API.Impact).Delay(.board, .context, id, "")
        if $isobject(option) {
            set impact = option.impact
            if impact.summary '= "" set body = body_" "_impact.summary
        }
        // High when baskets wait for the truck; a truck the plan does not wait for is low
        set severity = $select($isobject(impact) && (impact.kind = "revenue") && (impact.baskets > 0): "high", 1: "low")
        if ..Raise("shipment.likelyLate", severity, title, body, "suppliers", {"supplier": (supplier), "shipment": (id)}, impact, about) set raised = raised + 1
    }
    quit raised
}

/// "290 Dark Chocolate Santas and 160 Honey Roasted Cashews (8 oz)" for a shipment on the road
ClassMethod Cargo(ByRef context, ByRef products, shipment As %String) As %String
{
    set lines = "", n = ""
    for {
        set n = $order(context("line", n), 1, line)
        quit:n=""
        continue:$list(line, 1)'=shipment
        set lines = lines_$listbuild(##class(AdventDesk.API.Impact).Count($list(line, 5))_" "_##class(AdventDesk.API.Today).PlainName($get(products($zconvert($list(line, 4), "U")), $list(line, 4))))
    }
    quit ..List(lines)
}

/// "a", "a and b", "a, b and c"
ClassMethod List(items As %List) As %String
{
    set text = ""
    for i = 1:1:$listlength(items) {
        set text = text_$select(i = 1: "", i = $listlength(items): " and ", 1: ", ")_$list(items, i)
    }
    quit text
}

/// The first application day a lot is too close to ship: the day fewer days than
/// the ship window are left to its date. "" for a lot without a date.
ClassMethod TooCloseFrom(expH As %String, windowDays As %Integer) As %String
{
    quit $select(expH = "": "", 1: expH - windowDays + 1)
}

/// The lots that came within the ship window on the days after one application
/// day and up to another, and are still on the shelf. only: look at this lot alone.
/// Returns the number of alerts raised.
ClassMethod TooClose(ByRef board, ByRef context, after As %Integer, upTo As %Integer, only As %String = "") As %Integer
{
    set raised = 0, window = ##class(AdventDesk.Config).ShipWindowDays()
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set item = rs.%Get("uid"), itemName = rs.%Get("name")
        set classified = ##class(AdventDesk.Core.Lots).ForItem(item)
        set next = ""
        set iterator = classified.lots.%GetIterator()
        while iterator.%GetNext(.index, .lot) {
            if lot.status = "pack-next" set next = lot.lotCode
        }
        set iterator = classified.lots.%GetIterator()
        while iterator.%GetNext(.index, .lot) {
            continue:lot.status'="too-close"
            continue:(only'="")&&(lot.lotId'=only)
            set expH = ##class(AdventDesk.Core.Dates).ToH(lot.expirationDate)
            set from = ..TooCloseFrom(expH, window)
            continue:(from="")||(from'>after)||(from>upTo)
            set about = "too-close|"_lot.lotId
            continue:##class(AdventDesk.Data.Alert).Has(about)

            set name = ##class(AdventDesk.API.Today).PlainName(itemName), units = +lot.quantity
            set date = ##class(AdventDesk.Core.Dates).ShortLabel(expH)
            set title = lot.lotCode_" can no longer ship: "_##class(AdventDesk.API.Impact).Count(units)_" "_name_", good until "_date
            set body = "Since "_##class(AdventDesk.Core.Dates).ShortLabel(from)_" the lot is fewer than "_window_" days from its date, "_date_", and cannot reach a store in time."
            // What the lot cost to buy: the figure of stock of the alert, and a sentence of its text
            kill goods
            set goods(item) = units, goods(item, "name") = itemName
            merge cost = context("cost")
            set stock = ##class(AdventDesk.API.Impact).Stock(.goods, "the "_##class(AdventDesk.API.Impact).Count(units)_" units of "_lot.lotCode_", which can no longer ship", .cost, $get(context("costCurrency")))
            set impact = ..LotImpact(.board, .context, item, name, lot.lotCode, units, stock)
            if $isobject(impact) && (impact.summary '= "") set body = body_" "_impact.summary
            if $isobject(stock) && (stock.value > 0) set body = body_" Its units cost "_##class(AdventDesk.API.Impact).Money(stock.value, stock.currency)_" to buy."
            set body = body_$select(next = "": " No other lot of "_name_" can ship now.", 1: " Pack "_name_" from "_next_".")
            set severity = $select($isobject(impact) && (impact.kind = "revenue") && (impact.baskets > 0): "medium", 1: "low")
            if ..Raise("lot.tooClose", severity, title, body, "lots", {"item": (item)}, impact, about) set raised = raised + 1
        }
    }
    quit raised
}

/// What a lot that can no longer ship costs the plan: the baskets its units would
/// build if they could still go out. The board counts only lots that can ship, so
/// this is the figure of "order as many more" (AdventDesk.Core.Impact.Order), with
/// the sentences of a lot. "" when the plan has no basket that needs the part.
/// stock is what the units of the lot cost to buy (AdventDesk.API.Impact.Stock()),
/// the second figure of the impact.
ClassMethod LotImpact(ByRef board, ByRef context, item As %String, name As %String, lotCode As %String, units As %Numeric, stock As %DynamicObject = "") As %DynamicObject
{
    if '$data(board("basket")) || '$data(board("part", item)) quit ""
    set impact = ##class(AdventDesk.API.Impact).Order(.board, .context, item, units)
    set count = ##class(AdventDesk.API.Impact).Count(units), by = context("by")
    if (impact.kind = "revenue") && (impact.baskets > 0) {
        set impact.summary = ##class(AdventDesk.API.Impact).Plural(impact.baskets, "basket")_" of the plan to "_by_" could be built with the "_count_" units of "_lotCode_" if they could still ship."
    } else {
        set impact.display = "No baskets lost"
        set impact.summary = "No basket of the plan to "_by_" is lost with "_lotCode_": its "_count_" units would add none."
    }
    set impact.how = "The baskets that the shelf, every truck on the road and the units of this lot would build, less the baskets the shelf and the trucks build without them. "_##class(AdventDesk.API.Impact).#RULE
    quit ##class(AdventDesk.API.Impact).WithStock(impact, stock)
}

/// The damp days of the forecast (the body of GET /humidity). A run of damp days
/// in a row is one spell and one alert. A damp day that is new and touches a spell
/// the desk has told about joins it silently.
/// Returns the number of alerts raised.
ClassMethod Humidity(humidity As %DynamicObject) As %Integer
{
    set raised = 0
    set todayH = ##class(AdventDesk.Core.Dates).ToH(humidity.today)
    set iterator = humidity.forecast.%GetIterator()
    while iterator.%GetNext(.index, .day) {
        if day.above set damp(##class(AdventDesk.Core.Dates).ToH(day.date)) = day.humidityPct
    }

    set h = ""
    for {
        set h = $order(damp(h))
        quit:h=""
        // One spell: from h to the last damp day in a row
        set last = h
        while $data(damp(last + 1)) { set last = last + 1 }
        set known = $data(^AdventDesk.Alerts("damp", h - 1)) || $data(^AdventDesk.Alerts("damp", last + 1))
        set fresh = 0
        for d = h:1:last {
            if $data(^AdventDesk.Alerts("damp", d)) { set known = 1 } else { set fresh = 1 }
        }
        if fresh {
            set alert = 0
            if 'known set alert = ..DampSpell(humidity, .damp, h, last, todayH)
            if alert set raised = raised + 1
            for d = h:1:last {
                if '$data(^AdventDesk.Alerts("damp", d)) set ^AdventDesk.Alerts("damp", d) = alert
            }
        }
        set h = last
    }
    quit raised
}

/// The alerts about damp air that the forecast (the body of GET /humidity) has
/// taken back. The days of an alert are its first day and the days that joined
/// its spell. When every one of them has passed or is at or below the threshold
/// in this forecast, the alert is marked as no longer true, with the reason in a
/// sentence, its days are forgotten, and the screens that are open are told (the
/// event alert.noLongerTrue). An alert with a day the forecast says nothing about
/// is left as it is. Returns the number of alerts marked.
ClassMethod Dried(humidity As %DynamicObject) As %Integer
{
    set marked = 0
    set todayH = ##class(AdventDesk.Core.Dates).ToH(humidity.today)
    set iterator = humidity.forecast.%GetIterator()
    while iterator.%GetNext(.index, .day) {
        set forecast(##class(AdventDesk.Core.Dates).ToH(day.date)) = $listbuild(day.humidityPct, ''day.above)
    }
    $$$ThrowOnError(##class(AdventDesk.Data.Alert).Standing("humidity.high", .rows))
    for n = 1:1:rows {
        set id = $list(rows(n), 1), first = ##class(AdventDesk.Core.Dates).ToH($piece($list(rows(n), 15), "|", 2))
        continue:first=""
        // Its days: the first, the days after it that are its own or joined
        // silently (0), and the days before it that joined silently
        kill days
        set days(first) = ""
        set d = first + 1
        while $data(^AdventDesk.Alerts("damp", d), owner) && ((owner = id) || (+owner = 0)) { set days(d) = "", d = d + 1 }
        set d = first - 1
        while $data(^AdventDesk.Alerts("damp", d), owner) && (+owner = 0) { set days(d) = "", d = d - 1 }

        set holds = 0, passed = "", dry = "", d = ""
        for {
            set d = $order(days(d))
            quit:d=""
            if d < todayH {
                set passed = passed_$listbuild(##class(AdventDesk.Core.Dates).ShortLabel(d))
            } elseif '$data(forecast(d), judged) || $list(judged, 2) {
                // Still damp, or a day this forecast does not reach
                set holds = 1
                quit
            } else {
                set dry = dry_$listbuild($list(judged, 1)_"% for "_$select(d = todayH: "today", 1: $zdate(d, 12)))
            }
        }
        continue:holds

        // "The forecast of Dec 16 has 80% for Tuesday, not above the 80% threshold."
        // The moment is `noLongerTrue.at`, a field of its own: no clock time in the words
        set fetched = humidity.fetchedAt
        set who = $select(humidity.scenario = "storm": "the storm scenario", fetched = "": "the forecast", 1: "the forecast of "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(fetched)))
        set why = ""
        if passed '= "" set why = ..List(passed)_$select($listlength(passed) = 1: " has", 1: " have")_" passed"
        if dry '= "" set why = why_$select(why = "": "", 1: ", and ")_who_" has "_..List(dry)_", not above the "_humidity.threshold_"% threshold"
        set why = $zconvert($extract(why), "U")_$extract(why, 2, *)_"."
        continue:'##class(AdventDesk.Data.Alert).NoLongerTrue(id, why)
        set marked = marked + 1
        set d = ""
        for {
            set d = $order(days(d))
            quit:d=""
            kill ^AdventDesk.Alerts("damp", d)
        }
        set told = {}
        do told.%Set("alert", id, "number")
        do ##class(AdventDesk.Events.Log).Publish("alert.noLongerTrue", "No longer true: "_$list(rows(n), 6), $list(rows(n), 8), told, "alert|"_id_"|noLongerTrue")
    }
    quit marked
}

/// One alert for the damp days from one day to another. Returns its id.
ClassMethod DampSpell(humidity As %DynamicObject, ByRef damp, first As %Integer, last As %Integer, todayH As %Integer) As %Integer
{
    set days = "", peak = 0
    for d = first:1:last {
        set days = days_$listbuild(damp(d)_"% "_$select(d = todayH: "today", 1: $zdate(d, 12)))
        if damp(d) > peak set peak = damp(d)
    }
    set count = last - first + 1
    set title = $select(humidity.scenario = "storm": "Storm scenario: ", 1: "")_"Damp air "_$select(first = todayH: "today", 1: "ahead")_": humidity "_..List(days)_", above the "_humidity.threshold_"% threshold"
    set body = "The forecast for "_humidity.location.name_" has "_##class(AdventDesk.API.Impact).Plural(count, "day")_" in a row above "_humidity.threshold_"%"_$select(count > 1: ", "_peak_"% at the peak", 1: "")_"."
    set units = 0, most = ""
    set iterator = humidity.softGoods.%GetIterator()
    while iterator.%GetNext(.index, .item) {
        set units = units + item.quantity
        if '$isobject(most) || (item.quantity > most.quantity) set most = item
    }
    if $isobject(most) set body = body_" "_##class(AdventDesk.API.Impact).Count(units)_" units of soft goods go stale first, "_##class(AdventDesk.API.Today).PlainName(most.itemName)_" most of all."
    set body = body_" Clear the loading dock "_$case(first - todayH, 0: "today", 1: "by this evening", : "by "_$zdate(first - 1, 12)_" evening")_"."
    // The same line as "Clear the loading dock" on the Today screen: no basket
    // figure, and what the soft goods cost to buy
    set impact = ##class(AdventDesk.API.Impact).Dock(humidity)
    set severity = $select((first - todayH) < 2: "high", 1: "medium")
    quit ..Raise("humidity.high", severity, title, body, "humidity", {}, impact, "humidity|"_##class(AdventDesk.Core.Dates).ToISO(first))
}

/// Takes the alert about something away, with its event, for a test: the desk
/// deletes none. Returns 1 when there was one.
ClassMethod Forget(about As %String) As %Boolean
{
    set id = ##class(AdventDesk.Data.Alert).IdOf(about)
    if 'id quit 0
    do ##class(AdventDesk.Data.Event).Forget("alert|"_id)
    quit ##class(AdventDesk.Data.Alert).Forget(about) > 0
}

/// The same for an alert by its id: one that is no longer true has given its
/// "about" up
ClassMethod ForgetId(id As %Integer) As %Boolean
{
    do ##class(AdventDesk.Data.Event).Forget("alert|"_id)
    do ##class(AdventDesk.Data.Event).Forget("alert|"_id_"|noLongerTrue")
    quit ##class(AdventDesk.Data.Alert).ForgetId(id) > 0
}

/// A supplier broke a promise: the alert that goes with the event promise.broken.
/// row is a row of AdventDesk.Data.Promise.Row(); arrivedH is the day the truck
/// arrived, "" when it is not here.
ClassMethod PromiseBroken(row As %List, title As %String, arrivedH As %String) As %Integer
{
    set id = $list(row, 1), supplier = $list(row, 2), shipment = $list(row, 3)
    set about = "promise|"_id
    if ##class(AdventDesk.Data.Alert).Has(about) quit 0
    set promisedH = ##class(AdventDesk.Core.Dates).ToH($list(row, 4)), committedH = ##class(AdventDesk.Core.Dates).ToH($list(row, 5)), madeH = ##class(AdventDesk.Core.Dates).ToH($list(row, 7))
    set name = ##class(AdventDesk.Core.Promises).SupplierName(supplier)
    set body = "Promised on the phone"_$select(madeH = "": "", 1: " on "_##class(AdventDesk.Core.Dates).ShortLabel(madeH))_" for "_##class(AdventDesk.Core.Dates).ShortLabel(promisedH)_$select(committedH = "": "", 1: "; the committed date was "_##class(AdventDesk.Core.Dates).ShortLabel(committedH))_"."
    set impact = ""
    if arrivedH = "" {
        // The truck is still on the road: what it costs when it is not here by the horizon
        do ##class(AdventDesk.Core.Baskets).Board(.board)
        do ##class(AdventDesk.API.Impact).Context(.board, .context)
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .context, shipment, "")
        if $isobject(option) {
            set impact = option.impact
            if impact.summary '= "" set body = body_" "_impact.summary
        }
        set body = body_" Call "_name_" again."
    } else {
        set days = arrivedH - promisedH
        set body = body_" The truck arrived on "_##class(AdventDesk.Core.Dates).ShortLabel(arrivedH)_", "_##class(AdventDesk.API.Impact).Plural(days, "day")_" after the promised day."
    }
    // A truck that is here, if late, needs no call any more
    quit ..Raise("promise.broken", $select(arrivedH = "": "high", 1: "medium"), title, body, "suppliers", {"supplier": (supplier), "shipment": (shipment)}, impact, about)
}

}
