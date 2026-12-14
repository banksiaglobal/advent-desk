/// GET /contest: the four tasks of the contest, each with a figure of the day and
/// what stands behind it.
///
/// The titles are the ones of the contest statement (URL below); "asks" is the
/// task retold in our words. Nothing is stored for this answer: every figure is
/// computed when it is asked for, by the calculations the screens use, and "ok"
/// says whether the thing the task asks for answers right now. It is not a claim
/// that the task is done well.
Class AdventDesk.API.Contest Extends AdventDesk.API.Base
{

Parameter NAME = "InterSystems Programming Contest: Holiday Rush Supply Chain";

/// Where the statement of the contest is
Parameter URL = "https://community.intersystems.com/post/intersystems-programming-contest-holiday-rush-supply-chain";

ClassMethod Get() As %Status
{
    // The checklist is about the desk as it stands: ?today= does not move it
    do ##class(AdventDesk.Config).EndPreview()
    quit ..Send(..Body())
}

ClassMethod Body() As %DynamicObject
{
    // The Today screen as it is now: the coupons are the figures of the dashboard
    set today = ##class(AdventDesk.API.Today).Body()
    set iterator = today.coupons.%GetIterator()
    while iterator.%GetNext(.index, .coupon) {
        set coupons(coupon.code) = coupon
    }
    set body = {"today": (today.today), "contest": {"name": (..#NAME), "url": (..#URL)}}
    set body.tasks = []
    do body.tasks.%Push(..Suppliers())
    do body.tasks.%Push(..NextLot())
    do body.tasks.%Push(..Humidity())
    do body.tasks.%Push(..Dashboard(today, .coupons))
    set done = 0
    set iterator = body.tasks.%GetIterator()
    while iterator.%GetNext(.index, .task) {
        set done = done + task.ok
    }
    do body.%Set("done", done, "number")
    do body.%Set("total", body.tasks.%Size(), "number")
    quit body
}

/// Task 1: on-time delivery by supplier as SCO Business KPIs, over the supply
/// shipments and over the purchase orders they carried
ClassMethod Suppliers() As %DynamicObject
{
    set kpi = "SupplierOnTimeDelivery", orderKpi = ##class(AdventDesk.Analytics.Kpi).#ORDERKPI
    set suppliers = ##class(AdventDesk.API.Suppliers).ListBody()
    set onTime = suppliers.totals.onTime, deliveries = suppliers.totals.deliveries, pct = suppliers.totals.onTimePct
    // The figure of the Today coupon: the KPI when SCO answers, SQL otherwise
    set answered = ##class(AdventDesk.Analytics.Kpi).Value(kpi, .value, .raw, .base)
    if answered set pct = value, onTime = raw, deliveries = base
    set members = ..Members(kpi)
    // The purchase orders, as the Suppliers screen has them
    set orders = suppliers.totals.orders, ordersOnTime = suppliers.totals.ordersOnTime
    set ordersAnswered = (suppliers.orderKpi.source = "sco-kpi"), orderMembers = $select(ordersAnswered: ..Members(orderKpi), 1: 0)
    // The supplier that is late most often, as the Suppliers screen has it
    set worst = ""
    set iterator = suppliers.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .supplier) {
        if supplier.deliveries = 0 continue
        if '$isobject(worst) || (supplier.onTimePct < worst.onTimePct) set worst = supplier
    }

    set ok = answered && (deliveries > 0) && (members > 0) && ordersAnswered && (orders > 0) && (orderMembers > 0)
    set value = $select(deliveries = 0: "No deliveries yet", 1: ..Percent(pct)_" of "_..Count(deliveries)_" deliveries on time")
    if orders > 0 set value = value_", "_..Percent(suppliers.totals.ordersOnTimePct)_" of "_..Count(orders)_" purchase orders"
    if $isobject(worst) set value = value_"; late most often: "_worst.name_", "_..Percent(worst.onTimePct)_" on time"
    if answered {
        set evidence = "SCO Business KPI "_kpi_" on the cube AdventDeskDeliveries: "_..Count(onTime)_" of "_..Count(deliveries)_" delivered supply shipments arrived by the committed day."
    } else {
        set evidence = "SCO has no answer for the Business KPI "_kpi_" right now. The figure is counted by SQL over the supply shipments of SC_Data, the way the KPI counts it."
    }
    if ordersAnswered {
        set evidence = evidence_" SCO Business KPI "_orderKpi_" on the cube AdventDeskPurchaseOrders: "_..Count(ordersOnTime)_" of "_..Count(orders)_" closed purchase orders had every supply shipment arrive by its committed day. The purchase orders of SC_Data carry no committed date of their own, so the promise is the one of each shipment."
    } else {
        set evidence = evidence_" SCO has no answer for the Business KPI "_orderKpi_" right now. The purchase orders are counted by SQL over SC_Data, the way the KPI counts them."
    }
    if answered && ordersAnswered set evidence = evidence_" SCO expands both by supplier ("_members_" of them) and by week."
    quit ..Task("supplier-kpi", 1, "Supplier Performance KPI", "A KPI for on-time delivery by supplier, using purchase orders and supply shipments, so Sam knows who delivers late and how often.", ok, value, evidence, "suppliers", {}, "#cubes-and-business-kpis")
}

/// How many suppliers SCO has a value for when it expands a KPI by supplier
ClassMethod Members(kpi As %String) As %Integer [ Private ]
{
    set members = 0
    if ##class(AdventDesk.Analytics.Kpi).Breakdown(kpi, "supplier", .bySupplier) {
        set label = ""
        for {
            set label = $order(bySupplier(label))
            quit:label=""
            set members = members + 1
        }
    }
    quit members
}

/// Task 2: the API that returns the lot of an item to pack next
ClassMethod NextLot() As %DynamicObject
{
    // The part the Today screen tells Sam to pack: the one with the most units stuck
    do ##class(AdventDesk.API.Today).Inventory(.inventory)
    set example = $get(inventory("pack", "item")), exampleName = $get(inventory("pack", "name"))
    set parts = 0, withLot = 0, expired = 0, tooClose = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set classified = ##class(AdventDesk.Core.Lots).ForItem(rs.%Get("uid"))
        set parts = parts + 1
        set expired = expired + classified.skipped.expired, tooClose = tooClose + classified.skipped.tooCloseToShip
        if classified.nextLotId = "" continue
        set withLot = withLot + 1
        if example = "" set example = rs.%Get("uid"), exampleName = rs.%Get("name")
    }

    set ok = (withLot > 0)
    set params = {}
    if 'ok {
        set value = "No part has a lot that can be packed"
    } else {
        set classified = ##class(AdventDesk.Core.Lots).ForItem(example)
        set next = ##class(AdventDesk.Core.Lots).Next(example)
        set skipped = classified.skipped.expired + classified.skipped.tooCloseToShip
        set value = ##class(AdventDesk.API.Today).PlainName(exampleName)_": pack "_next.lotCode_", good until "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(next.expirationDate))_"; "_skipped_" older lot"_$select(skipped = 1: "", 1: "s")_" skipped"
        set params.item = example
    }
    set window = ##class(AdventDesk.Config).ShipWindowDays()
    set evidence = "GET /lots/next?item= reads the lots of the item from SC_Data.ProductInventory and returns the in-stock lot that expires next, skipping expired lots and lots that expire within "_window_" days. Today "_withLot_" of "_parts_" parts have a lot to pack; "_..Count(expired)_" expired and "_..Count(tooClose)_" too-close lots are skipped."
    quit ..Task("next-lot", 2, "Next-Expiring Lot API", "An API that takes an item and returns the in-stock lot that expires next, leaving out expired lots and lots too close to their date to ship.", ok, value, evidence, "lots", params, "#api")
}

/// Task 3: humidity from a weather source, and an SCO issue when it is high
ClassMethod Humidity() As %DynamicObject
{
    set humidity = ##class(AdventDesk.API.Humidity).ForecastBody()
    set days = humidity.forecast.%Size()
    set answered = ##class(AdventDesk.Analytics.Kpi).Value(##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI, .peak)
    set issues = 0, open = 0
    set iterator = ##class(AdventDesk.API.Issues).ListBody("all").issues.%GetIterator()
    while iterator.%GetNext(.index, .issue) {
        if issue.source '= "humidity" continue
        set issues = issues + 1
        if issue.status = "open" set open = open + 1
    }
    set damp = +humidity.daysAbove

    // A forecast is there, SCO answers for its KPI, and a damp day has its issue
    set ok = (days > 0) && answered && ((damp = 0) || (issues > 0))
    if days = 0 {
        set value = "No forecast has arrived yet"
    } else {
        set value = humidity.peak.humidityPct_"% peak on "_humidity.peak.label_"; "_damp_" damp day"_$select(damp = 1: "", 1: "s")_" of "_days_", "_open_" open issue"_$select(open = 1: "", 1: "s")_" in SCO"
    }
    set source = $case(humidity.source, ##class(AdventDesk.Weather.Forecast).#LIVESOURCE: "Open-Meteo", ##class(AdventDesk.Weather.Forecast).#FILESOURCE: "the storm scenario file of the own dataset", : humidity.source)
    set evidence = "A service of the SCO production reads the forecast for "_humidity.location.name_" from "_source_" into the SCO object HumidityDay"_$select(humidity.fetchedAt = "": "", 1: " (last read "_humidity.fetchedAt_")")_"."
    set evidence = evidence_" SCO Business KPI "_##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI_$select(answered: " gives the peak", 1: " has no answer right now")_", and HumidityDampDays raises an SCO issue for every day above "_humidity.threshold_"%: "_issues_" issue"_$select(issues = 1: "", 1: "s")_" so far, "_open_" open."
    quit ..Task("humidity-alerts", 3, "Humidity Alerts", "Humidity for the warehouse location from a weather source, and an issue when it is high, so Sam hears about damp weather in time.", ok, value, evidence, "humidity", {}, "#the-humidity-forecast")
}

/// Task 4: the state of the warehouse on one screen
ClassMethod Dashboard(today As %DynamicObject, ByRef coupons) As %DynamicObject
{
    // The three figures the statement names: expiring inventory, late sales orders, revenue by product
    set lots = +$select($data(coupons("LOT")): coupons("LOT").total, 1: 0), expiring = +$select($data(coupons("LOT")): coupons("LOT").value, 1: 0)
    set delivered = +$select($data(coupons("STR")): coupons("STR").total, 1: 0), late = +$select($data(coupons("STR")): coupons("STR").value, 1: 0)
    set products = today.revenueByBasket.%Size(), revenue = 0
    set iterator = today.revenueByBasket.%GetIterator()
    while iterator.%GetNext(.index, .row) {
        set revenue = revenue + row.revenue
    }
    set figures = 0, fromSco = 0, names = ""
    set code = ""
    for {
        set code = $order(coupons(code), 1, coupon)
        quit:code=""
        set figures = figures + 1
        if coupon.source = "sco-kpi" set fromSco = fromSco + 1, names = names_$select(names = "": "", 1: ", ")_coupon.kpi
    }

    set ok = (lots > 0) && (delivered > 0) && (products > 0)
    set value = ..Count(expiring)_" of "_..Count(lots)_" lots expiring"_$select(lots = 0: "", 1: " ("_..Percent(expiring / lots * 100)_")")_", "_..Count(late)_" late store deliveries, $"_..Count(revenue)_" revenue over "_products_" basket"_$select(products = 1: "", 1: "s")
    set evidence = "The Today screen (GET /today) shows "_figures_" figures on one page, and "_fromSco_" of them are SCO Business KPIs right now"_$select(names = "": "", 1: " ("_names_")")_"."
    if today.revenueSource.source = "sco-kpi" {
        set evidence = evidence_" Revenue by basket, below them, is one more: the SCO Business KPI "_today.revenueSource.kpi_" on the SCO cube SalesOrderLineCube, expanded by basket."
    } else {
        set evidence = evidence_" SCO has no answer for the Business KPI "_##class(AdventDesk.Analytics.Kpi).#REVENUEKPI_" right now: revenue by basket is summed by SQL over the sales order lines of SC_Data."
    }
    set evidence = evidence_" The same cubes and KPIs are on a dashboard in SCO Workbench (scripts/workbench.sh), which runs beside the desk and is not looked at here."
    quit ..Task("dashboard", 4, "Warehouse Dashboard", "One screen with the KPIs Sam cares about most, such as expiring inventory, late sales orders and revenue by product, together with the three tasks above.", ok, value, evidence, "today", {}, "#today")
}

/// A task in the shape of the contract
ClassMethod Task(id As %String, number As %Integer, title As %String, asks As %String, ok As %Boolean, value As %String, evidence As %String, target As %String, params As %DynamicObject, readme As %String) As %DynamicObject
{
    set task = {"id": (id)}
    do task.%Set("number", number, "number")
    set task.title = title, task.asks = asks
    do task.%Set("ok", ''ok, "boolean")
    set task.value = value, task.evidence = evidence
    set task.target = target, task.params = params, task.readme = readme
    quit task
}

/// "1,054"
ClassMethod Count(value As %Numeric) As %String
{
    quit $fnumber(value, ",")
}

/// "59.6%"
ClassMethod Percent(value As %Numeric) As %String
{
    quit ##class(AdventDesk.API.Today).Percent(value)
}

}
