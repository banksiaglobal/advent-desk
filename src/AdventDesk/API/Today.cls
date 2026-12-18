/// GET /today: the coupons, the to-do list, the calls that are open and revenue
/// by basket.
/// A line of the to-do list can be marked done for the day (PUT and DELETE
/// /today/todos/{key}/done): the mark is kept for the application day only, in
/// ^AdventDesk.Todo("done", day, key), and the line stays in the list.
/// Every line of the to-do list carries its `impact`, the gift baskets and the
/// revenue that depend on it (AdventDesk.API.Impact), and the list is in the
/// order of that value: see AdventDesk.API.Impact.Sort().
/// The coupon for baskets at risk (BSK) is there when the data has baskets, its
/// to-do when a part is short even with every truck on the road. The coupon for
/// dock humidity (HUM) is there when there is a forecast, its to-do when the
/// forecast has a damp day.
Class AdventDesk.API.Today Extends AdventDesk.API.Base
{

ClassMethod Get() As %Status
{
    quit ..Send(..Body())
}

/// PUT /today/todos/{key}/done: the line is done for today. Marking twice keeps
/// the first mark: when it was done and by whom.
ClassMethod SetDone(key As %String) As %Status
{
    quit ..Mark(key, 1)
}

/// DELETE /today/todos/{key}/done: the mark is taken back
ClassMethod ClearDone(key As %String) As %Status
{
    quit ..Mark(key, 0)
}

/// Marks a line of today's list, or takes its mark back, and answers with the line
/// as GET /today has it. A line is known by its key, its kind and what it is about,
/// never by its place: the order of the list follows the data.
ClassMethod Mark(key As %String, done As %Boolean) As %Status
{
    set today = ##class(AdventDesk.Config).Today()
    if '..MarkLine(key, done, $username, .line) quit ..NotFound("The to-do list of "_today_" has no line '"_key_"'.")
    quit ..Send({"today": (today), "todo": (line)})
}

/// The work of Mark(): 0 when today's list has no line with the key, else the line
/// with its mark set or taken back
ClassMethod MarkLine(key As %String, done As %Boolean, by As %String, Output found As %DynamicObject) As %Boolean
{
    set today = ##class(AdventDesk.Config).Today(), found = ""
    set iterator = ..Body().todos.%GetIterator()
    while iterator.%GetNext(.index, .todo) {
        if todo.key = key set found = todo quit
    }
    if '$isobject(found) quit 0
    if done {
        // Only the application day keeps marks: those of other days go
        set day = ""
        for {
            set day = $order(^AdventDesk.Todo("done", day))
            quit:day=""
            if day '= today kill ^AdventDesk.Todo("done", day)
        }
        if '$data(^AdventDesk.Todo("done", today, key)) set ^AdventDesk.Todo("done", today, key) = $listbuild($zdatetime($ztimestamp, 3, 1), by)
    } else {
        kill ^AdventDesk.Todo("done", today, key)
    }
    do ..SetMark(found, today)
    quit 1
}

/// The key of a line: its kind and what it is about, safe in a path.
/// "pack-PART003", "order-PROD008", "writeoff", "call-<truck>" for the call of an
/// open task and "call-SUP-0001" for the call about a supplier, "dock".
ClassMethod TodoKey(kind As %String, todo As %DynamicObject) As %String
{
    set about = $case(kind, "pack": todo.params.item, "order": todo.params.basket, "call": $select(todo.params.shipment '= "": todo.params.shipment, 1: todo.params.supplier), : "")
    quit kind_$select(about = "": "", 1: "-"_about)
}

/// Gives a line its mark of the day: `done` is {"at", "by"}, or null while it is
/// not marked. A look at a later day has the marks of that day, which are none.
ClassMethod SetMark(todo As %DynamicObject, today As %String)
{
    set mark = $get(^AdventDesk.Todo("done", today, todo.key))
    if mark = "" {
        do todo.%Set("done", "", "null")
    } else {
        set todo.done = {"at": (##class(AdventDesk.API.Scenario).Stamp($list(mark, 1))), "by": ($list(mark, 2))}
    }
}

ClassMethod Body() As %DynamicObject
{
    set today = ##class(AdventDesk.Config).Today()
    set todayH = ##class(AdventDesk.Config).TodayH()

    do ..Inventory(.inventory)
    set suppliers = ##class(AdventDesk.API.Suppliers).ListBody()
    set stores = ##class(AdventDesk.API.Stores).ListBody()
    set writeoff = ##class(AdventDesk.API.Lots).WriteoffBody()
    set humidity = ##class(AdventDesk.API.Humidity).ForecastBody()
    do ##class(AdventDesk.Core.Baskets).Board(.baskets)

    set body = {"today": (today)}
    do body.%Set("daysToChristmasEve", $zdateh(##class(AdventDesk.Config).ChristmasEve(today), 3) - todayH, "number")

    do ##class(AdventDesk.API.Impact).Context(.baskets, .context)
    // What a unit of a part costs to buy, for the lines and the coupon about stock
    merge cost = context("cost")
    set currency = context("costCurrency")

    set body.coupons = []
    set coupon = ..BasketCoupon(.baskets)
    if $isobject(coupon) do body.coupons.%Push(coupon)
    do body.coupons.%Push(..SupplierCoupon(suppliers))
    do body.coupons.%Push(..ExpiringCoupon(.inventory, .cost, currency))
    do body.coupons.%Push(..ExpiredCoupon(writeoff))
    set coupon = ..HumidityCoupon(humidity)
    if $isobject(coupon) do body.coupons.%Push(coupon)
    do body.coupons.%Push(..StoreCoupon(stores))
    do body.coupons.%Push(..IssueCoupon())

    // The calls the warehouse manager is asked to make (GET /tasks). While one is
    // open the "Call" line of the list is the first of them, and not the supplier
    // with the worst week: the list and the tasks name the same call
    set open = ..OpenCalls(.baskets, .context, .call)
    set todos = []
    set kinds = $listbuild("pack", "order", "writeoff", "call", "dock"), n = 0
    for todo = ..PackTodo(.inventory, .baskets, .context), ..BasketTodo(.baskets, .context), ..WriteoffTodo(writeoff, .cost, currency), $select($isobject(call): call, 1: ..SupplierTodo(suppliers, .baskets, .context)), ..HumidityTodo(humidity, .cost, currency) {
        set n = n + 1
        continue:'$isobject(todo)
        // What the line is, and the key it is marked done by
        set todo.kind = $list(kinds, n), todo.key = ..TodoKey(todo.kind, todo)
        do todos.%Push(todo)
    }
    set body.todos = ##class(AdventDesk.API.Impact).Sort(todos)
    // A line that was marked done today stays in its place and says when and by whom
    set iterator = body.todos.%GetIterator()
    while iterator.%GetNext(.index, .todo) {
        do ..SetMark(todo, today)
    }
    set body.todoOrder = ##class(AdventDesk.API.Impact).#ORDER
    set body.calls = {}
    do body.calls.%Set("open", open, "number")

    set body.revenueByBasket = ..Revenue(.source)
    // Where the revenue comes from, as `source` and `kpi` say it for a coupon
    set body.revenueSource = {"source": (source)}
    if source = "sco-kpi" set body.revenueSource.kpi = ##class(AdventDesk.Analytics.Kpi).#REVENUEKPI
    quit body
}

/// Lot counters over every part, and the part with the most units stuck in lots that are too close to ship.
/// inventory("lots") counts the lots that have stock: the row of a lot that was packed out or written off
/// stays in SCO with quantity 0 and is no lot on the shelves (the base of the KPI InventoryExpiringSoon).
/// inventory("stuck", part) = the units of a part in lots too close to ship, with its name in ("stuck", part, "name").
/// inventory("top", "item") is the part with the most such units, the one the coupon LOT opens the lots of;
/// inventory("pack", ...) is the same part when it has a lot to pack next, and else the next one that has.
ClassMethod Inventory(Output inventory)
{
    kill inventory
    set inventory("lots") = 0, inventory("tooClose") = 0, inventory("tooCloseUnits") = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
    while rs.%Next() {
        set classified = ##class(AdventDesk.Core.Lots).ForItem(rs.%Get("uid"))
        set tooClose = 0, units = 0, next = ""
        set iterator = classified.lots.%GetIterator()
        while iterator.%GetNext(.index, .lot) {
            if lot.status '= "empty" set inventory("lots") = inventory("lots") + 1
            if lot.status = "too-close" set tooClose = tooClose + 1, units = units + lot.quantity
            if lot.status = "pack-next" set next = lot
        }
        set inventory("tooClose") = inventory("tooClose") + tooClose
        set inventory("tooCloseUnits") = inventory("tooCloseUnits") + units
        if units > 0 set inventory("stuck", rs.%Get("uid")) = units, inventory("stuck", rs.%Get("uid"), "name") = rs.%Get("name")
        if units > +$get(inventory("top", "units")) set inventory("top", "units") = units, inventory("top", "item") = rs.%Get("uid"), inventory("top", "name") = rs.%Get("name")
        if $isobject(next) && (units > +$get(inventory("pack", "units"))) {
            set inventory("pack", "units") = units, inventory("pack", "lots") = tooClose
            set inventory("pack", "item") = rs.%Get("uid"), inventory("pack", "name") = rs.%Get("name")
            set inventory("pack", "next") = next
        }
    }
}

/// kpi is the name of the SCO Business KPI the value was read from, "" when it was computed by SQL
ClassMethod Coupon(code As %String, label As %String, value As %Numeric, unit As %String, display As %String, note As %String, status As %String, target As %String, kpi As %String = "") As %DynamicObject
{
    set coupon = {"code": (code), "label": (label)}
    do coupon.%Set("value", value, "number")
    set coupon.unit = unit, coupon.display = display, coupon.note = note
    set coupon.status = status, coupon.target = target
    set coupon.source = $select(kpi = "": "sql", 1: "sco-kpi")
    if kpi '= "" set coupon.kpi = kpi
    quit coupon
}

/// The headline is the share on time in the days the supplier numbers are
/// reported on (the last 7 days, `week` of GET /suppliers): what the suppliers
/// do now. The note has the share over all deliveries with the day they start
/// from. With no delivery in those days the headline is the share over all
/// deliveries. Each is an SCO Business KPI, the SQL figure standing in while SCO
/// has no answer: SupplierOnTimeLast7Days on the level Window of the delivery
/// cube, which is built for the application date, and SupplierOnTimeDelivery.
ClassMethod SupplierCoupon(suppliers As %DynamicObject) As %DynamicObject
{
    set totals = suppliers.totals
    set first = ..FirstDelivery("SC_Data.SupplyShipment"), last = ..LastDelivery("SC_Data.SupplyShipment")
    // Over all deliveries
    set allPct = totals.onTimePct, allOnTime = totals.onTime, allDeliveries = totals.deliveries, allKpi = ""
    if ##class(AdventDesk.Analytics.Kpi).Value("SupplierOnTimeDelivery", .value, .raw, .base) set allPct = value, allOnTime = raw, allDeliveries = base, allKpi = "SupplierOnTimeDelivery"
    if totals.weekDeliveries = 0 {
        set pct = allPct, kpi = allKpi
        set note = "no deliveries in "_suppliers.week.label
        set how = ..How("share", "Delivered supply shipments that arrived on the committed day or earlier, as a share of all delivered supply shipments. No shipment was delivered "_suppliers.week.name_", so this is the share over all of them.", $select(kpi = "": "SQL over SC_Data.SupplyShipment (API/Suppliers)", 1: "SCO Business KPI "_kpi_" (cube AdventDeskDeliveries)"), first, last)
        do ..Share(how, allOnTime, "arrived on the committed day or earlier", allDeliveries, "delivered supply shipments")
    } else {
        set pct = totals.weekOnTimePct, onTime = totals.weekOnTime, deliveries = totals.weekDeliveries, kpi = ""
        if ##class(AdventDesk.Analytics.Kpi).Value(##class(AdventDesk.Analytics.Kpi).#WINDOWKPI, .value, .raw, .base) && (base > 0) set pct = value, onTime = raw, deliveries = base, kpi = ##class(AdventDesk.Analytics.Kpi).#WINDOWKPI
        set note = "in "_suppliers.week.label_"; "_..Percent(allPct)_" of all deliveries"_$select(first = "": "", 1: " since "_##class(AdventDesk.Core.Dates).ShortLabel(first))
        set how = ..How("share", "Supply shipments delivered "_suppliers.week.name_" ("_suppliers.week.label_") that arrived on the committed day or earlier, as a share of all supply shipments delivered in those days. Over all deliveries"_$select(first = "": "", 1: " since "_##class(AdventDesk.Core.Dates).ShortLabel(first))_" the share is "_..Percent(allPct)_" ("_..Count(allOnTime)_" of "_..Count(allDeliveries)_").", $select(kpi = "": "SQL over SC_Data.SupplyShipment (API/Suppliers)", 1: "SCO Business KPI "_kpi_" (cube AdventDeskDeliveries, level Window)"), ##class(AdventDesk.Core.Dates).ToH(suppliers.week.from), ##class(AdventDesk.Core.Dates).ToH(suppliers.week.to))
        do ..Share(how, onTime, "arrived on the committed day or earlier", deliveries, "supply shipments delivered "_suppliers.week.name)
    }
    set status = ##class(AdventDesk.Config).RateHigh(pct, suppliers.kpi.watchingThreshold, suppliers.kpi.warningThreshold)
    set coupon = ..Coupon("SUP", "Suppliers on time", pct, "percent", ..Percent(pct), note, status, "suppliers", kpi)
    quit ..Explain(coupon, how)
}

/// The lots that can no longer ship, out of the lots that have stock. Its note
/// and its "how" name what their units cost to buy, and `stock` has the parts
/// behind that value. cost is AdventDesk.Core.Impact.Costs(). The coupon leads
/// to the lots of the part with the most units in such lots (params.item, as a
/// line of the to-do list carries it): the screen it opens shows what the figure
/// is about.
ClassMethod ExpiringCoupon(ByRef inventory, ByRef cost, currency As %String = "") As %DynamicObject
{
    set lots = inventory("lots"), tooClose = inventory("tooClose"), kpi = ""
    if ##class(AdventDesk.Analytics.Kpi).Value("InventoryExpiringSoon", .value, .raw, .base) set tooClose = raw, lots = base, kpi = "InventoryExpiringSoon"
    // Half of the lots stuck is a warning, any stuck lot is worth watching
    set status = $select(tooClose = 0: "ok", (tooClose * 2) >= lots: "warning", 1: "watching")
    set weeks = ##class(AdventDesk.Config).ShipWindowDays() / 7
    set label = "Lots expiring in "_$select(weeks = (weeks \ 1): weeks_" weeks", 1: ##class(AdventDesk.Config).ShipWindowDays()_" days")
    merge goods = inventory("stuck")
    set stock = ##class(AdventDesk.API.Impact).Stock(.goods, "the "_..Count(inventory("tooCloseUnits"))_" units in lots that can no longer ship", .cost, currency)
    set worth = $select($isobject(stock) && (stock.value > 0): ", "_stock.display, 1: "")
    set coupon = ..Coupon("LOT", label, tooClose, "count", tooClose_" / "_lots, ..Count(inventory("tooCloseUnits"))_" units can't ship"_worth, status, "lots", kpi)
    do coupon.%Set("total", lots, "number")
    set coupon.params = {}
    if $get(inventory("top", "item")) '= "" set coupon.params.item = inventory("top", "item")
    if $isobject(stock) set coupon.stock = stock
    set window = ##class(AdventDesk.Config).ShipWindowDays(), todayH = ##class(AdventDesk.Config).TodayH()
    set how = ..How("share", "Lots of the warehouse that are not expired yet but expire within the ship window of "_window_" days, too soon to reach a store, out of the lots of the warehouse with stock. An expired lot still on the shelves is one of them; the row of a lot that was packed out or written off is not."_$select($isobject(stock): " "_stock.summary, 1: ""), $select(kpi = "": "Core/Lots (SQL over SC_Data.ProductInventory)", 1: "SCO Business KPI "_kpi_" (cube AdventDeskLots)"), todayH, todayH + window)
    do ..Share(how, tooClose, "lots that expire within "_window_" days", lots, "lots of the warehouse with stock")
    quit ..Explain(coupon, how)
}

ClassMethod ExpiredCoupon(writeoff As %DynamicObject) As %DynamicObject
{
    set count = writeoff.lotCount, kpi = ""
    if ##class(AdventDesk.Analytics.Kpi).Value("InventoryExpired", .value) set count = value, kpi = "InventoryExpired"
    set coupon = ..Coupon("EXP", "Expired, still on shelves", count, "count", count_" lot"_$select(count = 1: "", 1: "s"), ..Count(writeoff.totalQuantity)_" units to write off", $select(count = 0: "ok", 1: "warning"), "writeoff", kpi)
    set how = ..How("sum", "Lots past their expiration date that still have stock, counted part by part.", $select(kpi = "": "Core/Lots (SQL over SC_Data.ProductInventory)", 1: "SCO Business KPI "_kpi_" (cube AdventDeskLots); the parts are the write-off list of Core/Lots"))
    // The lots of the write-off list by part, the part with the most lots first
    set iterator = writeoff.lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        set byPart(lot.itemName) = $get(byPart(lot.itemName)) + 1
    }
    set name = ""
    for {
        set name = $order(byPart(name), 1, lots)
        quit:name=""
        set sorted(-lots, name) = ""
    }
    set lots = ""
    for {
        set lots = $order(sorted(lots))
        quit:lots=""
        set name = ""
        for {
            set name = $order(sorted(lots, name))
            quit:name=""
            do ..Term(how, ..PlainName(name), -lots)
        }
    }
    quit ..Explain(coupon, how)
}

ClassMethod StoreCoupon(stores As %DynamicObject) As %DynamicObject
{
    set totals = stores.totals
    // A third of the deliveries late is worth watching, half is a warning
    set late = totals.late, delivered = totals.delivered, latePct = totals.latePct, kpi = ""
    if ##class(AdventDesk.Analytics.Kpi).Value("SalesOrdersLate", .value, .raw, .base) set late = raw, delivered = base, latePct = value, kpi = "SalesOrdersLate"
    set status = ##class(AdventDesk.Config).RateLow(latePct, ##class(AdventDesk.Analytics.Kpi).Threshold("SalesOrdersLate", "watching", 33.3), ##class(AdventDesk.Analytics.Kpi).Threshold("SalesOrdersLate", "warning", 50))
    // The note names the days the figure covers: every delivery since the first one
    set first = ..FirstDelivery("SC_Data.SalesShipment")
    set coupon = ..Coupon("STR", "Late store deliveries", late, "count", ..Count(late), ..Percent(latePct)_" of "_..Count(delivered)_" delivered"_$select(first = "": "", 1: " since "_##class(AdventDesk.Core.Dates).ShortLabel(first)), status, "stores", kpi)
    do coupon.%Set("total", delivered, "number")
    set how = ..How("share", "Delivered store shipments that arrived after the committed time, out of all delivered store shipments.", $select(kpi = "": "SQL over SC_Data.SalesShipment (API/Stores)", 1: "SCO Business KPI "_kpi_" (cube SalesShipmentCube of SCO)"), first, ..LastDelivery("SC_Data.SalesShipment"))
    do ..Share(how, late, "arrived after the committed time", delivered, "delivered store shipments")
    quit ..Explain(coupon, how)
}

/// The dampest day of the forecast: its average humidity. "" while there is no forecast.
/// "Dampest day ahead" and not a "peak": the forecast also has peakPct, the
/// dampest hour of a day, which is another number.
ClassMethod HumidityCoupon(humidity As %DynamicObject) As %DynamicObject
{
    if humidity.%GetTypeOf("peak") '= "object" quit ""
    set pct = humidity.peak.humidityPct, kpi = ""
    if ##class(AdventDesk.Analytics.Kpi).Value(##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI, .value) set pct = value, kpi = ##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI
    set status = $select(pct > humidity.threshold: "warning", pct > humidity.kpi.watchingThreshold: "watching", 1: "ok")
    set note = $zdate(##class(AdventDesk.Core.Dates).ToH(humidity.peak.date), 11)_", "_$select(humidity.scenario = "storm": "storm scenario", 1: "forecast")
    set coupon = ..Coupon("HUM", "Dampest day ahead", pct, "percent", pct_"%", note, status, "humidity", kpi)
    set forecast = $case(humidity.source, ##class(AdventDesk.Weather.Forecast).#LIVESOURCE: "the forecast of Open-Meteo", ##class(AdventDesk.Weather.Forecast).#FILESOURCE: "the storm scenario file of the desk", : "the forecast ("_humidity.source_")")_$select(humidity.fetchedAt = "": "", 1: ", read "_humidity.fetchedAt)
    set days = humidity.forecast.%Size()
    set how = ..How("highest", "The highest daily average humidity among the days of the forecast for the warehouse, percent.", $select(kpi = "": "The days of "_forecast, 1: "SCO Business KPI "_kpi_" (cube AdventDeskHumidity); the days are "_forecast), ##class(AdventDesk.Core.Dates).ToH(humidity.forecast.%Get(0).date), ##class(AdventDesk.Core.Dates).ToH(humidity.forecast.%Get(days - 1).date))
    set iterator = humidity.forecast.%GetIterator()
    while iterator.%GetNext(.index, .day) {
        do ..Term(how, day.label, day.humidityPct)
    }
    quit ..Explain(coupon, how)
}

/// "Clear the loading dock by Monday evening" when the forecast has a damp day
ClassMethod HumidityTodo(humidity As %DynamicObject, ByRef cost, currency As %String = "") As %DynamicObject
{
    if humidity.daysAbove = 0 quit ""
    set todayH = ##class(AdventDesk.Core.Dates).ToH(humidity.today)
    set first = "", days = ""
    set iterator = humidity.forecast.%GetIterator()
    while iterator.%GetNext(.index, .day) {
        continue:'day.above
        set h = ##class(AdventDesk.Core.Dates).ToH(day.date)
        if first = "" set first = h
        set days = days_$listbuild(day.humidityPct_"% "_$select(h = todayH: "today", 1: $zdate(h, 12)))
    }
    set title = "Clear the loading dock "_$case(first - todayH, 0: "today", 1: "by this evening", : "by "_$zdate(first - 1, 12)_" evening")
    // "86% Tuesday and 91% Wednesday", "85% today, 85% Monday and 92% Tuesday"
    set list = $list(days, 1)
    for i = 2:1:$listlength(days) {
        set list = list_$select(i = $listlength(days): " and ", 1: ", ")_$list(days, i)
    }
    set why = $select(humidity.scenario = "storm": "Storm scenario: humidity ", 1: "Humidity forecast ")_list_"."
    set units = 0, most = ""
    set iterator = humidity.softGoods.%GetIterator()
    while iterator.%GetNext(.index, .item) {
        set units = units + item.quantity
        if '$isobject(most) || (item.quantity > most.quantity) set most = item
    }
    if $isobject(most) set why = why_" "_..Count(units)_" units of soft goods go stale first, "_..PlainName(most.itemName)_" most of all."
    quit {"rank": 0, "title": (title), "why": (why), "status": "warning", "target": "humidity", "params": {}, "impact": (##class(AdventDesk.API.Impact).Dock(humidity, .cost, currency))}
}

/// Baskets that stay short by the horizon even if every truck on the road
/// arrives, out of all baskets: the ones only an order can save. The note says how
/// many more wait for trucks on the road, or that the shelves cover the rest.
ClassMethod BasketCoupon(ByRef baskets) As %DynamicObject
{
    set short = baskets("count", "short"), trucks = baskets("count", "trucks")
    set total = short + trucks + baskets("count", "covered")
    if total = 0 quit ""
    set note = $select(trucks = 1: "1 more waits for trucks on the road", trucks > 1: trucks_" more wait for trucks on the road", short > 0: "the shelves cover the others", 1: "the shelves cover every one")
    set horizon = ##class(AdventDesk.Core.Dates).ShortLabel(baskets("horizon"))
    set coupon = ..Coupon("BSK", "Baskets short by "_horizon, short, "count", short_" / "_total, note, $select(short > 0: "warning", trucks > 0: "watching", 1: "ok"), "baskets")
    do coupon.%Set("total", total, "number")
    set how = ..How("share", "Baskets whose store orders due by "_horizon_" cannot be filled even if every truck on the road arrives, out of all baskets. "_$select(trucks = 0: "No other basket waits for a truck: the shelves cover the rest.", trucks = 1: "1 more basket is covered only when the trucks on the road arrive, and is not counted here.", 1: trucks_" more baskets are covered only when the trucks on the road arrive, and are not counted here."), "Core/Baskets (bills of materials, sales orders, lots and supply shipments of SC_Data)", baskets("today"), baskets("horizon"))
    do ..Share(how, short, "baskets short even if every truck arrives", total, "baskets")
    quit ..Explain(coupon, how)
}

/// "Order N more X today" for the part that is the most units short even with
/// every truck on the road. A part the desk has on an open purchase order
/// already (AdventDesk.Orders.Desk) is not to be ordered again.
ClassMethod BasketTodo(ByRef baskets, ByRef context) As %DynamicObject
{
    set worst = "", missing = 0
    do ##class(AdventDesk.Orders.Desk).OpenOrders(.open)
    set item = ""
    for {
        set item = $order(baskets("part", item))
        quit:item=""
        continue:(baskets("part", item, "status") '= "short")
        continue:$data(open("part", item))
        set gap = baskets("part", item, "needed") - baskets("part", item, "onShelf") - baskets("part", item, "onRoad")
        if gap > missing set worst = item, missing = gap
    }
    if worst = "" quit ""

    // The baskets that need the part, the one that misses the most first
    set names = "", first = "", n = ""
    for {
        set n = $order(baskets("order", n), 1, id)
        quit:n=""
        continue:(+$get(baskets("part", worst, "basket", id)) = 0)
        if first = "" set first = id
        set names = names_$listbuild(..BasketName(baskets("basket", id, "name")))
    }
    set who = $listget(names, 1)
    if $listlength(names) > 1 set who = $listtostring($list(names, 1, * - 1), ", ")_" and "_$listget(names, *)
    set why = who_" need"_$select($listlength(names) = 1: "s", 1: "")_" "_..Count(baskets("part", worst, "needed"))_" by "_##class(AdventDesk.Core.Dates).ShortLabel(baskets("horizon"))_". "
    set why = why_"Shelf plus every truck on the road gives "_..Count(baskets("part", worst, "onShelf") + baskets("part", worst, "onRoad"))_"."
    quit {"rank": 0, "title": ("Order "_..Count(missing)_" more "_..PlainName(baskets("part", worst, "name"))_" today"), "why": (why), "status": "warning", "target": "baskets", "params": {"basket": (first)}, "impact": (##class(AdventDesk.API.Impact).Order(.baskets, .context, worst, missing))}
}

/// "Chocolate Deluxe Basket" becomes "Chocolate Deluxe"
ClassMethod BasketName(name As %String) As %String
{
    quit $select($extract(name, * - 6, *) = " Basket": $extract(name, 1, * - 7), 1: name)
}

/// Open issues in SCO Issue Management: a warning when one of them has high
/// severity, worth watching when there are open issues without one, ok with none
ClassMethod IssueCoupon() As %DynamicObject
{
    set count = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS issues FROM SC_Data.Issue WHERE status IS NULL OR status <> 'closed'")
    if (rs.%SQLCODE = 0) && rs.%Next() set count = +rs.%Get("issues")
    // The open issues of the Issues screen by their source, in the order of the screen,
    // and how many of them have high severity: those make the coupon a warning
    set high = 0
    set iterator = ##class(AdventDesk.API.Issues).ListBody("open").issues.%GetIterator()
    while iterator.%GetNext(.index, .issue) {
        if '$data(bySource(issue.sourceLabel)) set order($increment(order)) = issue.sourceLabel
        set bySource(issue.sourceLabel) = $get(bySource(issue.sourceLabel)) + 1
        if issue.severity = "high" set high = high + 1
    }
    set status = $select(count = 0: "ok", high > 0: "warning", 1: "watching")
    set note = $select(high > 0: high_" of high severity", 1: "in Supply Chain Orchestrator")
    set coupon = ..Coupon("ISS", "Open issues", count, "count", ..Count(count), note, status, "issues")
    set how = ..How("sum", "Issues in SCO Issue Management that are not closed, by what raised them."_$select(high > 0: " "_high_" of them "_$select(high = 1: "has", 1: "have")_" high severity, which makes the coupon a warning.", 1: ""), "SQL over SC_Data.Issue (API/Issues)")
    for n = 1:1:+$get(order) {
        do ..Term(how, order(n), bySource(order(n)))
    }
    quit ..Explain(coupon, how)
}

/// "Pack X from LOT-..." for the part with the most units that can no longer ship
ClassMethod PackTodo(ByRef inventory, ByRef baskets, ByRef context) As %DynamicObject
{
    if '$data(inventory("pack", "item")) quit ""
    set next = inventory("pack", "next"), lots = inventory("pack", "lots")
    set why = "Good until "_##class(AdventDesk.Core.Dates).LongLabel(##class(AdventDesk.Core.Dates).ToH(next.expirationDate))_". "
    set why = why_lots_" older lot"_$select(lots = 1: "", 1: "s")_" ("_..Count(inventory("pack", "units"))_" units) expire before they could reach a store."
    quit {"rank": 0, "title": ("Pack "_..PlainName(inventory("pack", "name"))_" from "_next.lotCode), "why": (why), "status": "watching", "target": "lots", "params": {"item": (inventory("pack", "item"))}, "impact": (##class(AdventDesk.API.Impact).Lot(.baskets, .context, inventory("pack", "item"), inventory("pack", "name"), next, inventory("pack", "units"), lots))}
}

ClassMethod WriteoffTodo(writeoff As %DynamicObject, ByRef cost, currency As %String = "") As %DynamicObject
{
    set count = writeoff.lotCount
    if count = 0 quit ""
    set oldest = writeoff.lots.%Get(0)
    set why = ..Count(writeoff.totalQuantity)_" units, oldest is "_..PlainName(oldest.itemName)_" from "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(oldest.expirationDate))_"."
    quit {"rank": 0, "title": ("Pull "_count_" expired lot"_$select(count = 1: "", 1: "s")_" off the shelves"), "why": (why), "status": "warning", "target": "writeoff", "params": {}, "impact": (##class(AdventDesk.API.Impact).Expired(writeoff, .cost, currency))}
}

/// "Call X" for the supplier with the worst reported days (the last 7), of those
/// that delivered often enough in them to be judged by them (AdventDesk.API.
/// Suppliers.Judged()). The line of a day without an open task to call: with one,
/// the line is OpenCalls().
ClassMethod SupplierTodo(suppliers As %DynamicObject, ByRef baskets, ByRef context) As %DynamicObject
{
    set worst = ""
    set iterator = suppliers.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .supplier) {
        continue:'##class(AdventDesk.API.Suppliers).Judged(supplier.weekDeliveries)
        continue:supplier.status="ok"
        if '$isobject(worst) || (supplier.weekOnTimePct < worst.weekOnTimePct) set worst = supplier
    }
    if '$isobject(worst) quit ""
    set why = worst.weekOnTime_" of "_worst.weekDeliveries_" deliveries on time "_suppliers.week.name_". "
    set why = why_worst.inbound_" shipment"_$select(worst.inbound = 1: "", 1: "s")_" on the road, "_worst.overdue_" already past the committed date"
    if (worst.%GetTypeOf("likelyLate") = "number") && (worst.likelyLate > worst.overdue) set why = why_", "_(worst.likelyLate - worst.overdue)_" more likely late"
    set why = why_"."
    quit {"rank": 0, "title": ("Call "_worst.name), "why": (why), "status": (worst.status), "target": "suppliers", "params": {"supplier": (worst.id)}, "impact": (##class(AdventDesk.API.Impact).Supplier(.baskets, .context, worst.id, worst.name))}
}

/// The open tasks to call a supplier about a truck: the call action of a scenario
/// analysis of SCO (AdventDesk.Scenario.TruckCall) and the question of the desk
/// that settled nothing (AdventDesk.Supplier.Desk). Returns how many are open.
/// call is the to-do line of the one to make first, "" when none is open: the truck with the most
/// revenue waiting for it, then with the most baskets, then a truck past its
/// committed date before one that is not, then the oldest task. The figure is the
/// count of the desk for that truck on the day of the answer, not the one the
/// task was made with: a truck that has arrived since has nothing waiting for it.
ClassMethod OpenCalls(ByRef baskets, ByRef context, Output call As %DynamicObject) As %Integer
{
    set call = "", open = 0
    set todayH = ##class(AdventDesk.Config).TodayH()
    do ##class(AdventDesk.Data.Scenario).WithTask(.ids)
    for n = 1:1:+$get(ids) {
        set run = ##class(AdventDesk.Data.Scenario).%OpenId(ids(n))
        continue:'$isobject(run)||(run.taskId="")||(run.taskStatus'="open")
        set open = open + 1
        set name = ##class(AdventDesk.Core.Promises).SupplierName(run.supplierId)
        set impact = ##class(AdventDesk.API.Impact).Truck(.baskets, .context, run.shipmentId, name)
        set onTheRoad = ##class(AdventDesk.Core.Promises).Shipment(run.shipmentId, .info) && info("onTheRoad")
        set committedH = $get(info("committedH"))
        set pastDue = onTheRoad && (committedH '= "") && (committedH < todayH)
        set sorted(-impact.revenue, -impact.baskets, 'pastDue, +run.%Id()) = $listbuild(onTheRoad, committedH)
        set impacts(+run.%Id()) = impact
    }
    if open = 0 quit 0

    set revenue = $order(sorted("")), count = $order(sorted(revenue, "")), notDue = $order(sorted(revenue, count, ""))
    set id = $order(sorted(revenue, count, notDue, ""), 1, truck)
    set run = ##class(AdventDesk.Data.Scenario).%OpenId(id), impact = impacts(id)
    set $listbuild(onTheRoad, committedH) = truck
    set name = ##class(AdventDesk.Core.Promises).SupplierName(run.supplierId)

    // Which truck and when it is due, then why the call is asked for
    set label = ##class(AdventDesk.Scenario.Desk).TruckLabel(committedH), days = committedH - todayH
    set label = $zconvert($extract(label), "U")_$extract(label, 2, *)
    set why = $select('onTheRoad: label_" is no longer on the road: answer the task to close it.",
        committedH = "": "The truck has no committed date.",
        days < 0: label_" is "_(-days)_" day"_$select(days = -1: "", 1: "s")_" past its committed date.",
        days = 0: "The truck is due today.",
        1: "The truck is due on "_##class(AdventDesk.Core.Dates).ShortLabel(committedH)_", in "_days_" day"_$select(days = 1: "", 1: "s")_".")
    set why = why_" "_..CallReason(run, name)
    if open > 1 set why = why_" "_(open - 1)_" more call"_$select(open = 2: " is", 1: "s are")_" open."

    set params = {"supplier": (run.supplierId), "shipment": (run.shipmentId)}
    do params.%Set("task", +run.taskId, "number")
    set call = {"rank": 0, "title": ("Call "_name), "why": (why), "status": ($select(impact.baskets > 0: "warning", 1: "watching")), "target": "suppliers", "params": (params), "impact": (impact)}
    quit open
}

/// Why a task to call was made, in a sentence: what the supplier said to the
/// question of the desk, or that SCO asked for the call
ClassMethod CallReason(run As AdventDesk.Data.Scenario, name As %String) As %String
{
    if run.kind '= "supplier-request" quit "The scenario analysis of SCO found baskets at stake if it is late and asked for the call."
    set request = ##class(AdventDesk.Data.Request).%OpenId(+$piece(run.analysisId, ":", 2))
    if '$isobject(request) quit "A question of the desk to "_name_" settled nothing."
    set by = ##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(run.horizon))
    set said = $case(request.reason,
        "silent": name_" did not answer the question of the desk.",
        "not-sent": "The question of the desk could not be sent to "_name_".",
        "dont-know": name_" told the desk it does not know when the truck arrives.",
        "not-coming": name_" told the desk the truck is not coming.",
        "past-horizon": name_" told the desk it arrives on "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(request.promisedDate))_", after the plan to "_by_".",
        : "A question of the desk to "_name_" settled nothing.")
    quit said_$select(request.note = "": "", 1: " The supplier added: "_request.note)
}

/// The start of a "how it was computed" block of a coupon.
/// kind: "share" (numerator out of denominator), "sum" (the terms add up to the
/// figure) or "highest" (the figure is the largest term).
/// source: the SCO Business KPI by name, or the calculation and the tables behind it.
/// fromH and toH: the days the figure covers, none for a figure about this moment.
ClassMethod How(kind As %String, formula As %String, source As %String, fromH As %Integer = "", toH As %Integer = "") As %DynamicObject
{
    set how = {"kind": (kind), "formula": (formula)}
    do how.%Set("numerator", "", "null")
    do how.%Set("denominator", "", "null")
    do how.%Set("pct", "", "null")
    set how.terms = []
    set how.source = source, how.asOf = ##class(AdventDesk.Config).Today()
    if (fromH = "") || (toH = "") {
        do how.%Set("period", "", "null")
    } else {
        set how.period = {"from": ($zdate(fromH, 3)), "to": ($zdate(toH, 3))}
    }
    quit how
}

/// The two counts of a share, and the share itself in percent with one decimal
ClassMethod Share(how As %DynamicObject, numerator As %Numeric, numeratorLabel As %String, denominator As %Numeric, denominatorLabel As %String)
{
    set how.numerator = {"label": (numeratorLabel)}
    do how.numerator.%Set("value", +numerator, "number")
    set how.denominator = {"label": (denominatorLabel)}
    do how.denominator.%Set("value", +denominator, "number")
    if denominator > 0 do how.%Set("pct", +$fnumber(numerator / denominator * 100, "", 1), "number")
}

ClassMethod Term(how As %DynamicObject, label As %String, value As %Numeric)
{
    set term = {"label": (label)}
    do term.%Set("value", +value, "number")
    do how.terms.%Push(term)
}

/// Gives the coupon its "how" when the block and the figure of the coupon agree,
/// and leaves the coupon without one when they do not: two sources can differ
/// for a moment (a cube that is being rebuilt), and an explanation that does not
/// add up to the figure is worse than none.
ClassMethod Explain(coupon As %DynamicObject, how As %DynamicObject) As %DynamicObject
{
    if ..Agrees(coupon, how) set coupon.how = how
    quit coupon
}

/// True when the block gives the figure of the coupon:
///   share    the share is the figure (a coupon in percent), or the numerator is
///            the figure and the denominator its total; terms, when there are
///            any, add up to the numerator
///   sum      the terms add up to the figure
///   highest  the largest term is the figure
ClassMethod Agrees(coupon As %DynamicObject, how As %DynamicObject) As %Boolean
{
    set sum = 0, highest = ""
    set iterator = how.terms.%GetIterator()
    while iterator.%GetNext(.index, .term) {
        set sum = sum + term.value
        if (highest = "") || (term.value > highest) set highest = term.value
    }
    if how.kind = "sum" quit (sum = coupon.value)
    if how.kind = "highest" quit (highest '= "") && (highest = coupon.value)
    if how.kind '= "share" quit 0
    if (how.%GetTypeOf("numerator") '= "object") || (how.denominator.value <= 0) quit 0
    if (how.terms.%Size() > 0) && (sum '= how.numerator.value) quit 0
    if coupon.unit = "percent" quit (how.pct = coupon.value)
    quit (how.numerator.value = coupon.value) && (how.denominator.value = coupon.total)
}

/// The day of the first delivered shipment of a table of SC_Data, "" without one
ClassMethod FirstDelivery(table As %String) As %Integer
{
    quit ..DeliveryDay(table, "MIN")
}

/// The day of the latest one
ClassMethod LastDelivery(table As %String) As %Integer
{
    quit ..DeliveryDay(table, "MAX")
}

ClassMethod DeliveryDay(table As %String, which As %String) As %Integer [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT "_which_"(actualTimeOfArrival) AS arrival FROM "_table_" WHERE status = 'Delivered'")
    if (rs.%SQLCODE < 0) || 'rs.%Next() || (rs.%Get("arrival") = "") quit ""
    quit ##class(AdventDesk.Core.Dates).ToH(rs.%Get("arrival"))
}

/// Revenue of the store orders by basket, largest first. It is the SCO Business KPI
/// RevenueByBasket (the measure lineValue of the SCO cube SalesOrderLineCube),
/// expanded by basket; the SQL figure stands in while SCO has no answer.
/// source: "sco-kpi" or "sql".
ClassMethod Revenue(Output source As %String) As %DynamicArray
{
    set source = "sco-kpi"
    set list = ..RevenueKpi()
    if '$isobject(list) set list = ..RevenueSql(), source = "sql"
    quit list
}

/// Revenue by basket as SCO answers for the KPI, "" when it has no answer or the
/// answer cannot be told basket by basket: SCO names a member of the breakdown by
/// the name of the product, and the cube adds the values up whatever their
/// currency, so every name has to be one product and the lines one currency.
ClassMethod RevenueKpi() As %DynamicArray
{
    // A test switches the KPI off for its process, to see the SQL figure stand in
    if $get(%AdventDeskNoRevenueKpi) quit ""
    if '##class(AdventDesk.Analytics.Kpi).Breakdown(##class(AdventDesk.Analytics.Kpi).#REVENUEKPI, ##class(AdventDesk.Analytics.Kpi).#REVENUEDIMENSION, .byName) quit ""
    if '$data(byName) quit ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product")
    while rs.%Next() {
        continue:rs.%Get("name")=""
        if $data(ids(rs.%Get("name"))) set twice(rs.%Get("name")) = 1
        set ids(rs.%Get("name")) = rs.%Get("uid")
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT MIN(valueCurrency) AS low, MAX(valueCurrency) AS high FROM SC_Data.SalesOrderLine")
    if (rs.%SQLCODE < 0) || 'rs.%Next() || (rs.%Get("low") '= rs.%Get("high")) quit ""
    set currency = $select(rs.%Get("low") = "": "USD", 1: rs.%Get("low"))

    set name = ""
    for {
        set name = $order(byName(name), 1, entry)
        quit:name=""
        if '$data(ids(name)) || $data(twice(name)) return ""
        set revenue = +$fnumber($list(entry, 1), "", 0)
        // Largest first, and by name among equals
        set sorted(-revenue, name) = ""
    }
    set list = [], revenue = ""
    for {
        set revenue = $order(sorted(revenue))
        quit:revenue=""
        set name = ""
        for {
            set name = $order(sorted(revenue, name))
            quit:name=""
            set row = {"productId": (ids(name)), "name": (name)}
            do row.%Set("revenue", -revenue, "number")
            set row.currency = currency
            do list.%Push(row)
        }
    }
    quit list
}

/// The same by SQL: the sum of the sales order lines of SC_Data by product
ClassMethod RevenueSql() As %DynamicArray
{
    set list = []
    // Names are read separately: GROUP BY would return them in upper case
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product")
    while rs.%Next() {
        set names($zconvert(rs.%Get("uid"), "U")) = rs.%Get("name")
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, SUM(""value"") AS revenue, MAX(valueCurrency) AS currency FROM SC_Data.SalesOrderLine GROUP BY productId ORDER BY 2 DESC")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = rs.%Get("productId")
        continue:id=""
        set row = {"productId": (id), "name": ($get(names($zconvert(id, "U")), id))}
        do row.%Set("revenue", +$fnumber(rs.%Get("revenue"), "", 0), "number")
        set row.currency = $select(rs.%Get("currency") = "": "USD", 1: rs.%Get("currency"))
        do list.%Push(row)
    }
    quit list
}

/// "1,054"
ClassMethod Count(value As %Numeric) As %String
{
    quit $fnumber(value, ",")
}

/// "59.6%"
ClassMethod Percent(value As %Numeric) As %String
{
    quit $fnumber(value, "", 1)_"%"
}

/// Item name without the pack size: "Butter Sugar Cookies (12 ct)" becomes "Butter Sugar Cookies"
ClassMethod PlainName(name As %String) As %String
{
    quit $zstrip($piece(name, " (", 1), "<>W")
}

}
