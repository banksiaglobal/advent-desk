/// What the desk has to say about an issue: a title, what to do and why.
/// The analysis process of the SCO production (AdventDesk.Issues.Analysis) asks here
/// and writes the answer into the SCO issue analysis; GET /issues asks here for the
/// title of an issue the process has not reached yet.
/// Every method fills advice("title"), advice("recommendation"), advice("cause")
/// and advice("impact") and returns 0 when it has nothing to say.
Class AdventDesk.Issues.Advice
{

/// The kinds of issue the desk knows: the IssueSource of the API
Parameter KINDS = "supplier,expiry,humidity,basket,manual";

/// SCO keeps a recommendation in 128 characters
Parameter RECOMMENDATIONLENGTH = 128;

/// SCO keeps the root cause and the impact in 512 characters each
Parameter ANALYSISLENGTH = 512;

/// supplier, expiry, humidity, basket or manual: the category the API stored with
/// the issue, else the kind of the KPI that raised it, else the object it is about
ClassMethod Kind(category As %String, kpi As %String, objectType As %String) As %String
{
    set category = $zconvert(category, "L")
    if (category '= "") && $listfind($listfromstring(..#KINDS), category) quit category
    set kind = ##class(AdventDesk.Analytics.Kpi).IssueKind(kpi)
    if kind '= "" quit kind
    quit $case($zconvert(objectType, "L"), "productinventory": "expiry", "supplier": "supplier", "humidityday": "humidity", "product": "basket", : "manual")
}

/// The advice for an issue of a kind about an object. An issue that names no
/// object gets the advice for the whole shelf, for the first damp day or for the
/// basket that misses the most.
ClassMethod For(kind As %String, objectId As %String, Output advice) As %Boolean
{
    kill advice
    if kind = "expiry" quit $select(objectId = "": ..ExpiredLots(.advice), 1: ..Lot(objectId, .advice))
    // An issue about a supplier, or about one truck on the road (a shipment)
    if kind = "supplier" quit $select(..Supplier(objectId, .advice): 1, 1: ..Truck(objectId, .advice))
    if kind = "humidity" quit $select(objectId = "": ..DampSpell(.advice), 1: ..Humidity(objectId, .advice))
    if kind = "basket" quit ..Basket(objectId, .advice)
    quit 0
}

/// A truck on the road: what the plan loses when it is not here by the horizon
/// (the count of GET /shipments/{id}/delay), how late it can be, and the chance of
/// a late arrival from the model. The desk opens such an issue to have SCO count
/// the same in its scenario analysis (AdventDesk.Scenario.Desk).
ClassMethod Truck(shipmentId As %String, Output advice) As %Boolean
{
    kill advice
    if shipmentId = "" quit 0
    set body = ##class(AdventDesk.API.Shipments).DelayBody(shipmentId)
    if '$isobject(body) quit 0
    set truck = body.shipment, name = truck.supplierName
    set by = ##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(body.horizon))
    set committedH = ##class(AdventDesk.Core.Dates).ToH(truck.committedDeliveryDate)
    set due = $piece(##class(AdventDesk.Scenario.Desk).TruckLabel(committedH), "the truck ", 2)
    set never = body.options.%Get(body.options.%Size() - 1).impact
    set advice("title") = ##class(AdventDesk.Scenario.Desk).IssueTitle(name, committedH, ##class(AdventDesk.Core.Dates).ToH(body.today))
    if never.baskets > 0 {
        set advice("recommendation") = ..Fit("Call "_name_" about the truck "_due_": "_never.display_" at stake.")
        set advice("impact") = $extract(never.summary_" "_body.slack, 1, ..#ANALYSISLENGTH)
    } else {
        set advice("recommendation") = ..Fit("No call needed for the truck "_due_": no basket waits for it.")
        set advice("impact") = $extract(never.summary, 1, ..#ANALYSISLENGTH)
    }
    set lines = "", iterator = truck.lines.%GetIterator()
    while iterator.%GetNext(.index, .line) {
        set lines = lines_$select(lines = "": "", 1: ", ")_..Count(line.quantity)_" "_..Plain(line.itemName)
    }
    set chance = $select(truck.%GetTypeOf("lateChancePct") = "number": " The model gives it a "_truck.lateChancePct_"% chance of a late arrival.", 1: "")
    set advice("cause") = $extract("The truck brings "_$select(lines = "": "nothing the board counts", 1: lines)_"."_$select(truck.pastDue: " It is past due.", 1: "")_chance, 1, ..#ANALYSISLENGTH)
    quit 1
}

/// A basket on the board of baskets at risk (AdventDesk.Core.Baskets): a product
/// with a recipe. Without an id, the basket at the top of the board.
ClassMethod Basket(productId As %String, Output advice) As %Boolean
{
    kill advice
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    if productId = "" set productId = $get(board("order", 1))
    if (productId = "") || '$data(board("basket", productId)) quit 0
    set name = board("basket", productId, "name"), demand = board("basket", productId, "demand")
    set status = board("basket", productId, "status"), canBuild = board("basket", productId, "canBuild")
    set by = ##class(AdventDesk.Core.Dates).ShortLabel(board("horizon"))
    set days = ##class(AdventDesk.Core.Dates).RangeLabel(board("today"), board("horizon"))

    if status = "covered" {
        // Not at risk: somebody logged the issue by hand, or the trucks have arrived since
        set advice("title") = name_": the shelves cover all "_..Count(demand)_" by "_by
        set advice("recommendation") = "Nothing to order: every part for "_..Count(demand)_" baskets is on the shelf."
        set advice("cause") = "The demand plan asks for "_..Count(demand)_" of "_name_" in "_days_", and the lots that can still ship hold every part for them."
        set advice("impact") = "None today."
        quit 1
    }

    set item = board("basket", productId, "limiting")
    set part = ..Plain(board("part", item, "name"))
    set needed = board("part", item, "needed"), onShelf = board("part", item, "onShelf"), onRoad = board("part", item, "onRoad")
    do ##class(AdventDesk.Core.Baskets).Trucks(item, .trucks)
    set count = +$order(trucks(""), -1), (pastDue, likelyLate) = 0
    for n = 1:1:count {
        set committedH = $listget(trucks(n), 3)
        if (committedH '= "") && (committedH < board("today")) set pastDue = pastDue + 1 continue
        set chance = ##class(AdventDesk.ML.LateDelivery).ChancePct($listget(trucks(n), 1))
        if (chance '= "") && (chance >= ##class(AdventDesk.ML.LateDelivery).LikelyLatePct()) set likelyLate = likelyLate + 1
    }
    set truckText = $select(count = 1: "1 truck", 1: count_" trucks")
    // Who else needs the part
    set others = "", id = ""
    for {
        set id = $order(board("part", item, "basket", id), 1, need)
        quit:id=""
        if (id '= productId) && (need > 0) set others = others_$listbuild(board("basket", id, "name"))
    }
    set cause = part_": "_..Count(needed)_" needed by "_by_$select(others = "": "", 1: " together with "_$listtostring(others, ", "))_"; "
    set cause = cause_..Count(onShelf)_" on the shelf can still ship, "_..Count(onRoad)_" more on "_truckText_" on the road"
    if pastDue + likelyLate > 0 set cause = cause_" ("_$select(pastDue > 0: pastDue_" past the committed date", 1: "")_$select((pastDue > 0) && (likelyLate > 0): ", ", 1: "")_$select(likelyLate > 0: likelyLate_" likely late", 1: "")_")"
    set advice("cause") = ..Cut(cause_".")

    if status = "short" {
        set short = board("basket", productId, "short"), gap = needed - onShelf - onRoad
        set advice("title") = name_": "_..Count(short)_" of "_..Count(demand)_" short by "_by
        // On order already: the advice is no longer to order (AdventDesk.Orders.Desk)
        do ##class(AdventDesk.Orders.Desk).OpenOrders(.open)
        if $data(open("part", item), order) {
            set row = ##class(AdventDesk.Data.Order).%OpenId(+$get(open("order", order)))
            set first = ..Count(+$get(open("part", item, "units")))_" "_part_" are on order"_$select($isobject(row): " from "_row.supplierName, 1: "")_" ("_order_")"
            if $get(open("order", order, "delivery")) '= "" set first = first_", requested for "_##class(AdventDesk.Core.Dates).ShortLabel(open("order", order, "delivery"))
            set advice("recommendation") = ..Fit(first_".", "Watch that it ships.")
        } else {
            set advice("recommendation") = ..Fit("Order "_..Count(gap)_" more "_part_" today.", "Shelf and "_truckText_" on the road give "_..Count(onShelf + onRoad)_" of "_..Count(needed)_".")
        }
        set advice("impact") = ..Cut(..Count(short)_" of the "_..Count(demand)_" "_name_" the demand plan asks for in "_days_" cannot be built, even if every truck arrives on time. The shelf alone covers "_..Count(canBuild)_".")
        quit 1
    }

    set waiting = demand - canBuild
    set advice("title") = name_": "_..Count(waiting)_" of "_..Count(demand)_" wait for trucks"
    set first = $select(pastDue > 0: "Chase the "_$select(pastDue = 1: "truck", 1: pastDue_" trucks")_" with "_part_" past the committed date.", likelyLate > 0: "Call about the "_$select(likelyLate = 1: "truck", 1: likelyLate_" trucks")_" with "_part_" likely to be late.", 1: "Keep an eye on the "_truckText_" with "_part_".")
    set advice("recommendation") = ..Fit(first, "The shelf covers "_..Count(canBuild)_" of "_..Count(demand)_" baskets.")
    set advice("impact") = ..Cut(..Count(waiting)_" of the "_..Count(demand)_" "_name_" the demand plan asks for in "_days_" can be built only when the trucks arrive. Every truck that is late takes baskets with it.")
    quit 1
}

/// A lot: one row of SC_Data.ProductInventory
ClassMethod Lot(lotId As %String, Output advice) As %Boolean
{
    kill advice
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, siteLocationId, quantity, expirationDate FROM SC_Data.ProductInventory WHERE uid = ?", lotId)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit 0
    set item = rs.%Get("productId"), location = rs.%Get("siteLocationId"), quantity = +rs.%Get("quantity")
    set expH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("expirationDate"))
    set todayH = ##class(AdventDesk.Config).TodayH()
    set name = ..Name("SC_Data.Product", item)

    // The lot among the others of its part: its label, and what can ship instead
    set classified = ##class(AdventDesk.Core.Lots).ForItem(item, location)
    set code = "", next = "", others = 0
    set iterator = classified.lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        if lot.lotId = lotId set code = lot.lotCode
        if lot.lotId = classified.nextLotId set next = lot
        if (lot.status = "later") || (lot.status = "pack-next") set others = others + 1
    }
    if code = "" set code = "the lot"

    if (expH = "") || (expH >= todayH) {
        // Not expired: somebody logged the issue by hand
        set advice("title") = name_": "_code_", "_..Count(quantity)_" units"_$select(expH = "": "", 1: ", expires "_##class(AdventDesk.Core.Dates).ShortLabel(expH))
        set advice("recommendation") = ..Fit("Check "_code_" on the shelf before it is packed.", $select($isobject(next) && (next.lotId '= lotId): "Pack "_next.lotCode_" first.", 1: ""))
        set advice("cause") = "The lot has not expired on "_##class(AdventDesk.Core.Dates).LongLabel(todayH)_": the issue was logged by hand."
        set advice("impact") = ..Count(quantity)_" units of "_name_" in this lot."
        quit 1
    }

    set expired = ##class(AdventDesk.Core.Dates).ShortLabel(expH)
    if quantity > 0 {
        set advice("title") = name_": lot expired "_expired_", "_..Count(quantity)_" unit"_$select(quantity = 1: "", 1: "s")_" still on the shelf"
    } else {
        set advice("title") = name_": lot expired "_expired_", nothing left on the shelf"
    }
    set first = $select(quantity > 0: "Pull "_code_" off the shelf and write it off.", 1: code_" is already off the shelf.")
    if $isobject(next) {
        set second = "Pack "_next.lotCode_" next"_$select(next.expirationDate = "": ".", 1: ": it expires "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(next.expirationDate))_".")
    } else {
        set second = "No other lot of this part can ship: reorder it."
    }
    set advice("recommendation") = ..Fit(first, second)
    set advice("cause") = ..Cut("The lot expired on "_##class(AdventDesk.Core.Dates).LongLabel(expH)_", "_(todayH - expH)_" day"_$select(todayH - expH = 1: "", 1: "s")_" before "_##class(AdventDesk.Core.Dates).LongLabel(todayH)_", and "_$select(quantity > 0: ..Count(quantity)_" units were never packed: they are still on hand at "_location_".", 1: "has been written off since."))
    set advice("impact") = ..Cut($select(quantity > 0: ..Count(quantity)_" units of "_name_" cannot go into a basket. ", 1: "")_$select(others = 0: "No other lot of the part can ship.", 1: ..Count(classified.usableQuantity)_" units in "_others_" other lot"_$select(others = 1: "", 1: "s")_" can still ship."))
    quit 1
}

/// Every expired lot that is still on the shelves: for an issue logged from the
/// Write-off screen, which names no lot
ClassMethod ExpiredLots(Output advice) As %Boolean
{
    kill advice
    set lots = ##class(AdventDesk.Core.Lots).Expired()
    set count = lots.%Size()
    if count = 0 quit 0
    set units = 0
    set iterator = lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) { set units = units + lot.quantity }
    set oldest = lots.%Get(0)
    set oldestDay = ##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(oldest.expirationDate))
    set what = count_" expired lot"_$select(count = 1: "", 1: "s")
    set advice("title") = "Write off "_what_" ("_..Count(units)_" units)"
    set advice("recommendation") = ..Fit("Pull the "_what_" off the shelves and write "_$select(count = 1: "it", 1: "them")_" off.", "The oldest is "_oldest.lotCode_", expired "_oldestDay_".")
    set advice("cause") = ..Cut(what_" with "_..Count(units)_" units are still on hand on "_##class(AdventDesk.Core.Dates).LongLabel(##class(AdventDesk.Config).TodayH())_". The oldest, "_oldest.lotCode_" of "_oldest.itemName_", expired "_oldestDay_".")
    set advice("impact") = ..Count(units)_" units cannot go into a basket and take up shelf space."
    quit 1
}

/// "Order Dark Chocolate Santas urgently from Golden Oven Bakery.", when a part is
/// short: the part of the board of AdventDesk.Core.Baskets that misses the most
/// units even with every truck on the road, and a supplier that delivers that
/// part (it has shipped it before) other than the one the advice is about. Of
/// those, the one that did best in the reported days when it is judged by them
/// (AdventDesk.API.Suppliers.Judged()), else the one with the best record over
/// all its deliveries. "" when no part is short, or nobody else delivers it:
/// nothing is to be ordered urgently then, and the advice does not say so.
/// stats is AdventDesk.API.Suppliers.Collect().
ClassMethod UrgentOrder(supplierId As %String, ByRef stats) As %String
{
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    set part = "", worst = "", most = 0
    for {
        set part = $order(board("part", part))
        quit:part=""
        continue:$get(board("part", part, "status"))'="short"
        set missing = board("part", part, "needed") - board("part", part, "onShelf") - board("part", part, "onRoad")
        if missing > most set most = missing, worst = part
    }
    if worst = "" quit ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT s.supplierId FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE l.productId = ? ORDER BY s.supplierId", worst)
    if rs.%SQLCODE < 0 quit ""
    set best = "", bestKey = ""
    while rs.%Next() {
        set other = rs.%Get("supplierId")
        continue:(other="")||($zconvert(other, "U")=$zconvert(supplierId, "U"))
        set deliveries = +$get(stats(other, "deliveries")), weekDeliveries = +$get(stats(other, "weekDeliveries"))
        // Judged by the reported days first, then by the whole record, then one that has delivered nothing yet
        set key = $select(##class(AdventDesk.API.Suppliers).Judged(weekDeliveries): 2 + (+$get(stats(other, "weekOnTime")) / weekDeliveries), deliveries > 0: +$get(stats(other, "onTime")) / deliveries, 1: -1)
        if (best = "") || (key > bestKey) set best = other, bestKey = key
    }
    if best = "" quit ""
    quit "Order "_##class(AdventDesk.API.Today).PlainName(board("part", worst, "name"))_" urgently from "_..Name("SC_Data.Supplier", best)_"."
}

/// A supplier, by its deliveries in the reported days (the last 7), when they
/// are enough to judge it by (AdventDesk.API.Suppliers.Judged())
ClassMethod Supplier(supplierId As %String, Output advice) As %Boolean
{
    kill advice
    if supplierId = "" quit 0
    set name = ..Name("SC_Data.Supplier", supplierId, .found)
    if 'found quit 0
    do ##class(AdventDesk.API.Suppliers).Collect(.stats)
    set todayH = ##class(AdventDesk.Config).TodayH()
    do ##class(AdventDesk.Core.Dates).ReportWeek(todayH, .weekStart, .weekEnd)
    set weekLabel = ##class(AdventDesk.Core.Dates).RangeLabel(weekStart, weekEnd)

    set deliveries = +$get(stats(supplierId, "deliveries")), onTime = +$get(stats(supplierId, "onTime"))
    set weekDeliveries = +$get(stats(supplierId, "weekDeliveries")), weekOnTime = +$get(stats(supplierId, "weekOnTime"))
    set inbound = +$get(stats(supplierId, "inbound")), overdue = +$get(stats(supplierId, "overdue"))
    set late = +$get(stats(supplierId, "late"))

    set judged = ##class(AdventDesk.API.Suppliers).Judged(weekDeliveries)
    if judged {
        set advice("title") = name_": "_weekOnTime_" of "_weekDeliveries_" deliveries on time, "_weekLabel
    } else {
        set advice("title") = name_": "_..Count(onTime)_" of "_..Count(deliveries)_" deliveries on time so far"
    }

    // Who did best in the same days: every supplier of the dataset ships every part
    set best = "", bestPct = $select(judged: weekOnTime / weekDeliveries, 1: -1)
    set other = ""
    for {
        set other = $order(stats(other))
        quit:other=""
        continue:(other="total")||(other=supplierId)||'##class(AdventDesk.API.Suppliers).Judged(+$get(stats(other, "weekDeliveries")))
        set pct = +$get(stats(other, "weekOnTime")) / stats(other, "weekDeliveries")
        if pct > bestPct set best = other, bestPct = pct
    }

    if inbound > 0 {
        set first = "Call "_name_" about its "_inbound_" shipment"_$select(inbound = 1: "", 1: "s")_" on the road"_$select(overdue > 0: ", "_overdue_" past due", 1: "")_"."
    } else {
        set first = "Call "_name_" before the next order goes out."
    }
    // What the supplier promised on the phone comes first (AdventDesk.Core.Promises)
    do ##class(AdventDesk.Core.Promises).Standing(supplierId, todayH, .standing)
    if standing("waiting") > 0 {
        set first = "Call "_name_" again: "_$select(standing("waiting") = 1: "the truck promised for "_##class(AdventDesk.Core.Dates).ShortLabel(standing("waitingDay"))_" is", 1: standing("waiting")_" trucks promised by "_##class(AdventDesk.Core.Dates).ShortLabel(standing("waitingDay"))_" are")_" not here."
    } elseif standing("open") > 0 {
        set first = name_" promised "_$select(standing("open") = 1: "a truck for ", 1: standing("open")_" trucks, the first for ")_##class(AdventDesk.Core.Dates).ShortLabel(standing("nextDay"))_". Check on "_##class(AdventDesk.Core.Dates).ShortLabel(standing("nextDay") + 1)_"."
    }
    // An urgent order is advice only when a part is short (UrgentOrder())
    set advice("recommendation") = ..Fit(first, ..UrgentOrder(supplierId, .stats))

    set cause = name_" delivered "_weekOnTime_" of "_weekDeliveries_" shipments on time "_$get(stats("weekName"), "in the last 7 days")_", "_weekLabel
    if weekDeliveries > 0 set cause = cause_" ("_##class(AdventDesk.Core.Dates).Pct(weekOnTime, weekDeliveries)_"%"_$select(judged: "", 1: ", too few deliveries to judge by")_")"
    set cause = cause_", against "_##class(AdventDesk.Core.Dates).Pct(onTime, deliveries)_"% of "_..Count(deliveries)_" deliveries over the whole history."
    if late > 0 set cause = cause_" A late delivery is "_$fnumber(+$get(stats(supplierId, "lateDays")) / late, "", 1)_" days late on average."
    set advice("cause") = ..Cut(cause)

    set impact = inbound_" shipment"_$select(inbound = 1: " is", 1: "s are")_" on the road, "_overdue_" past due"
    if $get(stats("scored")) set impact = impact_", "_(+$get(stats(supplierId, "likelyLate")))_" likely to be late by the late-delivery model"
    set impact = impact_". "_(+$get(stats(supplierId, "openOrders")))_" purchase orders are open."
    if best '= "" set impact = impact_" "_..Name("SC_Data.Supplier", best)_" did best in those days: "_##class(AdventDesk.Core.Dates).Pct(+$get(stats(best, "weekOnTime")), stats(best, "weekDeliveries"))_"% on time."
    if (standing("open") + standing("kept") + standing("broken")) > 0 set impact = impact_" Promises on the phone: "_##class(AdventDesk.Core.Promises).Record(.standing)
    set advice("impact") = ..Cut(impact)
    quit 1
}

/// A day of the humidity forecast: one record of the SCO object HumidityDay
ClassMethod Humidity(dayId As %String, Output advice) As %Boolean
{
    kill advice
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT locationId, forecastDate, scenario, humidity, peakHumidity FROM SC_Data.HumidityDay WHERE uid = ?", dayId)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit 0
    set h = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("forecastDate"))
    if h = "" quit 0
    set pct = ##class(AdventDesk.Weather.Forecast).Pct(rs.%Get("humidity"))
    set todayH = ##class(AdventDesk.Config).TodayH()
    set threshold = ##class(AdventDesk.Config).HumidityThreshold()
    set storm = (rs.%Get("scenario") = ##class(AdventDesk.Weather.Forecast).#STORM)
    set day = $zdate(h, 12)_", "_##class(AdventDesk.Core.Dates).ShortLabel(h)

    set advice("title") = "Loading dock: "_pct_"% humidity "_$select(h = todayH: "today", h < todayH: "on "_day, storm: "in the storm scenario for "_day, 1: "forecast for "_day)

    set units = 0, most = "", list = ""
    set goods = ##class(AdventDesk.API.Humidity).SoftGoods(todayH)
    set iterator = goods.%GetIterator()
    while iterator.%GetNext(.index, .item) {
        set units = units + item.quantity
        if '$isobject(most) || (item.quantity > most.quantity) set most = item
        set list = list_$select(list = "": "", 1: ", ")_item.itemName_" "_..Count(item.quantity)
    }
    set when = $select(h <= todayH: "today", h - todayH = 1: "by this evening", 1: "by "_$zdate(h - 1, 12)_" evening")
    if units > 0 {
        set advice("recommendation") = ..Fit("Clear the loading dock "_when_": "_..Count(units)_" units of soft goods go stale first.", ..Plain(most.itemName)_" most of all.")
        set advice("impact") = ..Cut("Soft goods on the shelves soak up the damp first: "_list_".")
    } else {
        set advice("recommendation") = "Clear the loading dock "_when_" and keep the doors shut."
        set advice("impact") = "No soft goods are on the shelves."
    }
    set peak = ##class(AdventDesk.Weather.Forecast).Pct(rs.%Get("peakHumidity"))
    set advice("cause") = ..Cut($select(storm: "The storm scenario has", 1: "The Open-Meteo forecast has")_" a daily average of "_pct_"% relative humidity"_$select(peak > pct: " (peak "_peak_"%)", 1: "")_" on "_##class(AdventDesk.Core.Dates).LongLabel(h)_" at "_rs.%Get("locationId")_". A day is damp above "_threshold_"%, the warning threshold of the KPI "_##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI_".")
    quit 1
}

/// The first damp day of the forecast: for an issue logged from the Humidity
/// screen, which names no day
ClassMethod DampSpell(Output advice) As %Boolean
{
    kill advice
    do ##class(AdventDesk.Weather.Forecast).Ahead(.day)
    set threshold = ##class(AdventDesk.Config).HumidityThreshold()
    set h = "", first = ""
    for {
        set h = $order(day(h))
        quit:h=""
        if ##class(AdventDesk.Weather.Forecast).Pct($get(day(h, "humidity"))) > threshold set first = h quit
    }
    if first = "" quit 0
    set location = ##class(AdventDesk.Config).WarehouseId()
    quit ..Humidity(##class(AdventDesk.Weather.Forecast).DayUid(##class(AdventDesk.Weather.Forecast).Scenario(), location, first), .advice)
}

/// Both sentences when they fit into a recommendation, else the first one
ClassMethod Fit(first As %String, second As %String = "") As %String
{
    if (second '= "") && ($length(first_" "_second) <= ..#RECOMMENDATIONLENGTH) quit first_" "_second
    quit $extract(first, 1, ..#RECOMMENDATIONLENGTH)
}

ClassMethod Cut(text As %String) As %String
{
    quit $extract(text, 1, ..#ANALYSISLENGTH)
}

/// The name of a record, its id when it has no name
ClassMethod Name(table As %String, id As %String, Output found As %Boolean) As %String
{
    set found = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name FROM "_table_" WHERE uid = ?", id)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit id
    set found = 1
    quit $select(rs.%Get("name") = "": id, 1: rs.%Get("name"))
}

/// "Butter Sugar Cookies (12 ct)" without the pack size
ClassMethod Plain(name As %String) As %String
{
    quit $zstrip($piece(name, " (", 1), "<>W")
}

/// 5091 as "5,091"
ClassMethod Count(value As %Numeric) As %String
{
    quit $fnumber(value, ",")
}

}
