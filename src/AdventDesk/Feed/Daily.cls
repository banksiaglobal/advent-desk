/// The daily feed: keeps the CrunchCo warehouse alive after the contest dataset ends.
///
/// The dataset is a diary of what happened from Nov 20 to Dec 11, 2026 and one
/// picture of the shelves taken on Dec 11. CrunchCo is a made-up company, so there
/// is no real source for the following days. This class writes them, one day at a
/// time, following the statistics of the diary:
///
/// 1. supply shipments on the road arrive, each one as early or as late as a
///    shipment of the same supplier with the same planned transit did in the diary,
///    and every line that arrives becomes a new lot with an expiration date
/// 2. purchase orders that are due ship
/// 3. a few new purchase orders are placed
/// 4. shipments to stores arrive
/// 5. store orders that are due ship, and the parts of their baskets leave the
///    shelves by the next-lot rule of AdventDesk.Core.Lots. An order whose parts
///    are not on the shelves stays open and is tried again the next day
/// 6. new store orders are placed
///
/// Rules the feed keeps:
/// - It only adds and updates, it never deletes anything.
/// - It is deterministic: a day depends only on its date and on the days before
///   it, never on the clock or on $random. A fresh installation on Dec 20 that
///   catches up nine days ends with the same data as one that ran every night.
/// - Records it creates have ids that start with "feed-" and carry the data source
///   "advent-desk-feed" where the SCO object has such a property.
Class AdventDesk.Feed.Daily
{

Parameter SOURCE = "advent-desk-feed";

/// Most purchase orders shipped in one day, so a backlog does not leave in one burst
Parameter MAXSUPPLYSHIPMENTS = 40;

/// Most store orders shipped in one day
Parameter MAXSALESSHIPMENTS = 150;

/// Last day the feed generated, as a $HOROLOG day. The snapshot date before the first run.
ClassMethod LastDay() As %Integer
{
    quit ##class(AdventDesk.Config).DataEndH()
}

/// Number of days the feed has generated so far
ClassMethod DaysGenerated() As %Integer
{
    quit ..LastDay() - $zdateh(##class(AdventDesk.Config).#SNAPSHOTDATE, 3)
}

/// What the feed did on a day, as stored by GenerateDay(). "" for a day it did not generate.
ClassMethod Summary(day As %Integer) As %DynamicObject
{
    set json = $get(^AdventDesk.Feed("days", day))
    quit $select(json = "": "", 1: ##class(%DynamicObject).%FromJSON(json))
}

/// What the nightly task and the installer call: catch up with the calendar, then
/// retrain the late-delivery model on the new deliveries and score the new shipments,
/// look at what the suppliers promised on the phone: the trucks of the new day
/// have arrived or not (AdventDesk.Core.Promises), and raise the alerts of the new
/// day (AdventDesk.Alerts.Rules).
/// The SCO cubes follow by themselves, SCO synchronises them every minute.
ClassMethod Run() As %Status
{
    set sc = ..CatchUp(.generated)
    if $$$ISERR(sc) quit sc
    if generated > 0 set sc = ##class(AdventDesk.ML.LateDelivery).Refresh(1)
    set sc = $system.Status.AppendStatus(sc, ##class(AdventDesk.Core.Promises).Check())
    // An issue that an order of the desk answered while SCO was analysing it
    do ##class(AdventDesk.Orders.Desk).Settle()
    // What the new day is worth an alert for, and out over the channels that are on
    quit $system.Status.AppendStatus(sc, ##class(AdventDesk.Alerts.Rules).Run())
}

/// Generates every day from the last generated one up to the application date.
/// Does nothing when the data is up to date or the contest dataset is not loaded.
ClassMethod CatchUp(Output generated As %Integer) As %Status
{
    set sc = $$$OK, generated = 0
    try {
        if '##class(AdventDesk.Setup.Dataset).IsLoaded() quit
        set today = ##class(AdventDesk.Config).TodayH()
        set last = ..LastDay()
        if last >= today quit

        do ..LoadHistory(.history)
        for day = last + 1:1:today {
            tstart
            do ..GenerateDay(day, .history, .summary)
            set ^AdventDesk.Feed("lastDay") = day
            set ^AdventDesk.Feed("days", day) = summary.%ToJSON()
            tcommit
            set generated = generated + 1
            write !, "[feed] ", $zdate(day, 3), " ", summary.%ToJSON()
        }
    } catch ex {
        // A day is written whole or not at all
        while $tlevel > 0 { trollback 1 }
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Writes one day. Called inside a transaction by CatchUp().
ClassMethod GenerateDay(day As %Integer, ByRef history, Output summary As %DynamicObject)
{
    set summary = {"date": ($zdate(day, 3))}
    do ..ReceiveSupply(day, .history, summary)
    do ..ShipPurchaseOrders(day, .history, summary)
    do ..PlacePurchaseOrders(day, .history, summary)
    do ..DeliverToStores(day, .history, summary)
    do ..ShipStoreOrders(day, .history, summary)
    do ..PlaceStoreOrders(day, .history, summary)
}

/// 1. Supply shipments whose arrival day has come are delivered and become lots
ClassMethod ReceiveSupply(day As %Integer, ByRef history, summary As %DynamicObject)
{
    set arrived = 0, lots = 0, units = 0
    set rs = ..Query("SELECT uid, supplierId, actualShipDate, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY uid")
    while rs.%Next() {
        set id = rs.%Get("uid")
        set arrival = ..ArrivalDay(.history, "supply", id, rs.%Get("supplierId"), ..H(rs.%Get("actualShipDate")), ..H(rs.%Get("committedTimeOfArrival")))
        continue:arrival>day
        do ..Execute("UPDATE SC_Data.SupplyShipment SET status = 'Delivered', actualTimeOfArrival = ? WHERE uid = ?", ..Stamp(day, "09:00:00"), id)
        set arrived = arrived + 1

        set lineRs = ..Query("SELECT lineNumber, productId, quantityShipped, unitOfMeasure, purchaseOrderId FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ? ORDER BY lineNumber", id)
        while lineRs.%Next() {
            set product = lineRs.%Get("productId"), quantity = +lineRs.%Get("quantityShipped")
            if lineRs.%Get("purchaseOrderId") '= "" set orders(lineRs.%Get("purchaseOrderId")) = 1
            continue:(product="")||(quantity<=0)
            // A fresh lot keeps for 75 to 100 percent of the longest shelf life seen for the item
            set lotId = "feed-lot-"_id_"-"_lineRs.%Get("lineNumber")
            set life = $get(history("life", $zconvert(product, "U")), 45)
            set life = (life * (75 + (##class(AdventDesk.Feed.Random).Hash(lotId) # 26))) \ 100
            do ..Execute("INSERT INTO SC_Data.ProductInventory (uid, productId, siteLocationId, quantity, quantityUom, storageDate, expirationDate, lotNumber) VALUES (?,?,?,?,?,?,?,?)", lotId, product, history("warehouse"), quantity, $select(lineRs.%Get("unitOfMeasure") = "": "Each", 1: lineRs.%Get("unitOfMeasure")), ..Stamp(day, "09:00:00"), ..Stamp(day + life, "12:00:00"), "FEED-"_$zdate(day, 8)_"-"_$translate($justify(lots + 1, 3), " ", "0"))
            set lots = lots + 1, units = units + quantity
        }
    }

    // A purchase order is closed when everything on it has shipped and arrived
    set order = ""
    for {
        set order = $order(orders(order))
        quit:order=""
        continue:..CountUnshipped("purchase", order)>0
        set rs = ..Query("SELECT COUNT(*) AS onTheRoad FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE l.purchaseOrderId = ? AND s.status = 'Shipped'", order)
        if rs.%Next() && (rs.%Get("onTheRoad") = 0) do ..Execute("UPDATE SC_Data.PurchaseOrder SET orderStatus = 'Closed' WHERE uid = ?", order)
    }
    do summary.%Set("supplyArrived", arrived, "number")
    do summary.%Set("lotsCreated", lots, "number")
    do summary.%Set("unitsReceived", units, "number")
}

/// 2. Purchase orders whose requested ship date has come are shipped by the supplier.
/// A purchase order the desk placed ("order now", AdventDesk.Orders.Desk) ships
/// on its day whatever else is waiting: it is outside the day's limit and has a
/// truck id of its own, so the trucks of the other orders are the same with or
/// without it.
ClassMethod ShipPurchaseOrders(day As %Integer, ByRef history, summary As %DynamicObject)
{
    set desk = ##class(AdventDesk.Orders.Desk).#SOURCE, fromDesk = 0
    set rs = ..Query("SELECT uid, supplierId, requestedDeliveryDate FROM SC_Data.PurchaseOrder WHERE orderStatus IN ('Open', 'PartialShip') AND requestedShipDate <= ? AND dataSource = ? ORDER BY uid", ..Stamp(day, "23:59:59"), desk)
    while rs.%Next() {
        set id = "feed-"_$zdate(day, 8)_"-ss-"_$zconvert(rs.%Get("uid"), "L")
        if ..ShipPurchaseOrder(day, .history, rs.%Get("uid"), rs.%Get("supplierId"), rs.%Get("requestedDeliveryDate"), id) set fromDesk = fromDesk + 1
    }

    set shipped = 0
    set rs = ..Query("SELECT uid, supplierId, requestedDeliveryDate FROM SC_Data.PurchaseOrder WHERE orderStatus IN ('Open', 'PartialShip') AND requestedShipDate <= ? AND (dataSource IS NULL OR dataSource <> ?) ORDER BY requestedShipDate, uid", ..Stamp(day, "23:59:59"), desk)
    while rs.%Next() {
        quit:shipped>=..#MAXSUPPLYSHIPMENTS
        set id = "feed-"_$zdate(day, 8)_"-ss-"_$translate($justify(shipped + 1, 3), " ", "0")
        if ..ShipPurchaseOrder(day, .history, rs.%Get("uid"), rs.%Get("supplierId"), rs.%Get("requestedDeliveryDate"), id) set shipped = shipped + 1
    }
    do summary.%Set("supplyShipped", shipped, "number")
    // Named only on a day that has one: the summary of every other day is what it was
    if fromDesk > 0 do summary.%Set("deskOrdersShipped", fromDesk, "number")
}

/// Ships what is left of one purchase order on a truck with the given id. 0 when
/// nothing was left to ship: the order is then marked as shipped in full.
ClassMethod ShipPurchaseOrder(day As %Integer, ByRef history, order As %String, supplier As %String, requestedDelivery As %String, id As %String) As %Boolean
{
    kill lines
    do ..Unshipped("purchase", order, .lines)
    if '$data(lines) {
        do ..Execute("UPDATE SC_Data.PurchaseOrder SET orderStatus = 'FullShip' WHERE uid = ?", order)
        quit 0
    }

    // Carrier and promised dates follow a shipment of the same supplier from the diary
    set random = ##class(AdventDesk.Feed.Random).%New("ship-purchase-"_order)
    set shape = $get(history("supplyShape", $zconvert(supplier, "U"), random.Int(+$get(history("supplyShape", $zconvert(supplier, "U")))) + 1), $listbuild(4, 3, 4, "CAR001"))
    set committed = day + ..AtLeast($list(shape, 1), 0), eta = day + ..AtLeast($list(shape, 2), 1)
    set requested = ..H(requestedDelivery)
    if requested = "" set requested = day + ..AtLeast($list(shape, 3), 0)

    do ..Execute("INSERT INTO SC_Data.SupplyShipment (uid, supplierId, carrierId, status, actualShipDate, committedTimeOfArrival, estimatedTimeOfArrival, requestedTimeOfArrival, originLocationId, destinationLocationId, orderCreatedSource) VALUES (?,?,?,?,?,?,?,?,?,?,?)", id, supplier, $list(shape, 4), "Shipped", ..Stamp(day, "09:00:00"), ..Stamp(committed, "09:00:00"), ..Stamp(eta, "09:00:00"), ..Stamp(requested, "09:00:00"), supplier, history("warehouse"), ..#SOURCE)
    set number = ""
    for {
        set number = $order(lines(number), 1, line)
        quit:number=""
        do ..Execute("INSERT INTO SC_Data.SupplyShipmentLine (uid, supplyShipmentId, lineNumber, productId, quantityShipped, unitOfMeasure, purchaseOrderId, purchaseOrderLineId, purchaseOrderLineNumber) VALUES (?,?,?,?,?,?,?,?,?)", id_"-"_number, id, number, $list(line, 2), $list(line, 3), "Each", order, $list(line, 1), number)
    }
    do ..Execute("UPDATE SC_Data.PurchaseOrder SET orderStatus = 'FullShip' WHERE uid = ?", order)
    quit 1
}

/// 3. New purchase orders, to be shipped within two weeks. They are smaller than the
/// orders of the diary, so that what arrives stays close to what the stores take.
ClassMethod PlacePurchaseOrders(day As %Integer, ByRef history, summary As %DynamicObject)
{
    set random = ##class(AdventDesk.Feed.Random).%New("purchase-orders-"_$zdate(day, 8))
    set count = random.Between(6, 10)
    for n = 1:1:count {
        set id = "feed-"_$zdate(day, 8)_"-po-"_$translate($justify(n, 3), " ", "0")
        set supplier = history("suppliers", random.Int(history("suppliers")) + 1)
        set shipDay = day + random.Between(1, 12), deliveryDay = shipDay + random.Between(3, 7)

        kill chosen, lines
        set value = 0, lineCount = random.Between(1, 3)
        for line = 1:1:lineCount {
            // Distinct parts on one order
            for attempt = 1:1:20 {
                set part = history("parts", random.Int(history("parts")) + 1)
                quit:'$data(chosen(part))
            }
            continue:$data(chosen(part))
            set chosen(part) = 1
            set quantity = random.Between(3, 20) * 10
            set lineValue = +$fnumber(quantity * $get(history("cost", $zconvert(part, "U")), 5), "", 2)
            set value = value + lineValue
            set lines(line * 10) = $listbuild(part, quantity, lineValue)
        }
        // The order first, its lines refer to it
        do ..Execute("INSERT INTO SC_Data.PurchaseOrder (uid, supplierId, orderStatus, orderPlacedDate, requestedShipDate, requestedDeliveryDate, orderValue, orderCurrency, shipToLocationId, dataSource) VALUES (?,?,?,?,?,?,?,?,?,?)", id, supplier, "Open", ..Stamp(day, "00:00:00"), ..Stamp(shipDay, "00:00:00"), ..Stamp(deliveryDay, "00:00:00"), value, "USD", history("warehouse"), ..#SOURCE)
        set number = ""
        for {
            set number = $order(lines(number), 1, line)
            quit:number=""
            do ..Execute("INSERT INTO SC_Data.PurchaseOrderLine (uid, purchaseOrderId, lineNumber, productId, quantity, unitOfMeasure, ""value"", valueCurrency, status) VALUES (?,?,?,?,?,?,?,?,?)", id_"-"_number, id, number, $list(line, 1), $list(line, 2), "Each", $list(line, 3), "USD", "Active")
        }
    }
    do summary.%Set("purchaseOrders", count, "number")
}

/// 4. Shipments to stores whose arrival day has come are delivered
ClassMethod DeliverToStores(day As %Integer, ByRef history, summary As %DynamicObject)
{
    set delivered = 0
    set rs = ..Query("SELECT uid, customerId, actualShipDate, committedTimeOfArrival FROM SC_Data.SalesShipment WHERE status = 'Shipped' ORDER BY uid")
    while rs.%Next() {
        set id = rs.%Get("uid")
        set arrival = ..ArrivalDay(.history, "sales", id, rs.%Get("customerId"), ..H(rs.%Get("actualShipDate")), ..H(rs.%Get("committedTimeOfArrival")))
        continue:arrival>day
        do ..Execute("UPDATE SC_Data.SalesShipment SET status = 'Delivered', actualTimeOfArrival = ? WHERE uid = ?", ..Stamp(day, "09:00:00"), id)
        set delivered = delivered + 1
        set lineRs = ..Query("SELECT DISTINCT salesOrderId FROM SC_Data.SalesShipmentLine WHERE salesShipmentId = ?", id)
        while lineRs.%Next() {
            if lineRs.%Get("salesOrderId") '= "" set orders(lineRs.%Get("salesOrderId")) = 1
        }
    }

    // A store order is closed when everything on it has shipped and arrived
    set order = ""
    for {
        set order = $order(orders(order))
        quit:order=""
        continue:..CountUnshipped("sales", order)>0
        set rs = ..Query("SELECT COUNT(*) AS onTheRoad FROM SC_Data.SalesShipmentLine l JOIN SC_Data.SalesShipment s ON s.uid = l.salesShipmentId WHERE l.salesOrderId = ? AND s.status = 'Shipped'", order)
        if rs.%Next() && (rs.%Get("onTheRoad") = 0) do ..Execute("UPDATE SC_Data.SalesOrder SET orderStatus = 'Closed' WHERE uid = ?", order)
    }
    do summary.%Set("storeDelivered", delivered, "number")
}

/// 5. Store orders whose committed ship date has come are packed and shipped.
/// Packing a basket takes its parts off the shelves, lot by lot, by the next-lot rule.
ClassMethod ShipStoreOrders(day As %Integer, ByRef history, summary As %DynamicObject)
{
    set shipped = 0, short = 0, units = 0
    do ..LoadShelves(day, history("warehouse"), .shelves)

    set rs = ..Query("SELECT uid, customerId, shipToLocationId, requestedDeliveryDate, committedDeliveryDate FROM SC_Data.SalesOrder WHERE orderStatus IN ('Open', 'PartialShip') AND committedShipDate <= ? ORDER BY committedShipDate, uid", ..Stamp(day, "23:59:59"))
    while rs.%Next() {
        quit:shipped>=..#MAXSALESSHIPMENTS
        set order = rs.%Get("uid"), customer = rs.%Get("customerId")
        kill lines, needs
        do ..Unshipped("sales", order, .lines)
        if '$data(lines) {
            do ..Execute("UPDATE SC_Data.SalesOrder SET orderStatus = 'FullShip' WHERE uid = ?", order)
            continue
        }

        // Parts needed for every basket on the order
        set number = ""
        for {
            set number = $order(lines(number), 1, line)
            quit:number=""
            set part = ""
            for {
                set part = $order(history("bom", $zconvert($list(line, 2), "U"), part), 1, perBasket)
                quit:part=""
                set needs(part) = $get(needs(part)) + ($list(line, 3) * perBasket)
            }
        }
        if '..Take(.shelves, .needs, .taken) {
            set short = short + 1
            continue
        }
        set units = units + taken

        set random = ##class(AdventDesk.Feed.Random).%New("ship-store-"_order)
        set shape = $get(history("salesShape", $zconvert(customer, "U"), random.Int(+$get(history("salesShape", $zconvert(customer, "U")))) + 1), $listbuild(3, 2, 3, "CAR001", rs.%Get("shipToLocationId")))
        set committed = ..H(rs.%Get("committedDeliveryDate"))
        if committed = "" set committed = day + ..AtLeast($list(shape, 1), 0)
        set requested = ..H(rs.%Get("requestedDeliveryDate"))
        if requested = "" set requested = day + ..AtLeast($list(shape, 3), 0)
        set destination = $select(rs.%Get("shipToLocationId") '= "": rs.%Get("shipToLocationId"), 1: $list(shape, 5))

        set shipped = shipped + 1
        set id = "feed-"_$zdate(day, 8)_"-sh-"_$translate($justify(shipped, 3), " ", "0")
        do ..Execute("INSERT INTO SC_Data.SalesShipment (uid, customerId, carrierId, status, actualShipDate, committedTimeOfArrival, estimatedTimeOfArrival, requestedTimeOfArrival, originLocationId, destinationLocationId, orderCreatedSource) VALUES (?,?,?,?,?,?,?,?,?,?,?)", id, customer, $list(shape, 4), "Shipped", ..Stamp(day, "09:00:00"), ..Stamp(committed, "09:00:00"), ..Stamp(day + ..AtLeast($list(shape, 2), 1), "09:00:00"), ..Stamp(requested, "09:00:00"), history("warehouse"), destination, ..#SOURCE)
        set number = ""
        for {
            set number = $order(lines(number), 1, line)
            quit:number=""
            do ..Execute("INSERT INTO SC_Data.SalesShipmentLine (uid, salesShipmentId, lineNumber, productId, quantityShipped, unitOfMeasure, salesOrderId, salesOrderLineId, salesOrderLineNumber) VALUES (?,?,?,?,?,?,?,?,?)", id_"-"_number, id, number, $list(line, 2), $list(line, 3), "Each", order, $list(line, 1), number)
        }
        do ..Execute("UPDATE SC_Data.SalesOrder SET orderStatus = 'FullShip' WHERE uid = ?", order)
    }

    // Write the new quantities of the lots that were touched
    set lot = ""
    for {
        set lot = $order(shelves("changed", lot), 1, quantity)
        quit:lot=""
        do ..Execute("UPDATE SC_Data.ProductInventory SET quantity = ? WHERE uid = ?", quantity, lot)
    }
    do summary.%Set("storeShipped", shipped, "number")
    do summary.%Set("storeOrdersShort", short, "number")
    do summary.%Set("unitsPacked", units, "number")
}

/// 6. New store orders. Dates follow an order of the same store from the diary.
ClassMethod PlaceStoreOrders(day As %Integer, ByRef history, summary As %DynamicObject)
{
    set random = ##class(AdventDesk.Feed.Random).%New("store-orders-"_$zdate(day, 8))
    set count = random.Between(75, 105)
    for n = 1:1:count {
        set id = "feed-"_$zdate(day, 8)_"-so-"_$translate($justify(n, 3), " ", "0")
        set customer = history("customers", random.Int(history("customers")) + 1)
        set shape = $get(history("orderShape", $zconvert(customer, "U"), random.Int(+$get(history("orderShape", $zconvert(customer, "U")))) + 1), $listbuild(3, 3, 6, 6, ""))

        kill chosen, lines
        set value = 0, lineCount = random.Between(1, 3)
        for line = 1:1:lineCount {
            for attempt = 1:1:20 {
                set basket = history("baskets", random.Int(history("baskets")) + 1)
                quit:'$data(chosen(basket))
            }
            continue:$data(chosen(basket))
            set chosen(basket) = 1
            set price = +$get(history("price", $zconvert(basket, "U")), 39.99)
            set value = value + price
            set lines(line * 10) = $listbuild(basket, price)
        }
        do ..Execute("INSERT INTO SC_Data.SalesOrder (uid, customerId, orderStatus, orderPlacedDate, committedShipDate, requestedShipDate, committedDeliveryDate, requestedDeliveryDate, orderValue, orderCurrency, shipToLocationId, dataSource) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", id, customer, "Open", ..Stamp(day, "00:00:00"), ..Stamp(day + ..AtLeast($list(shape, 1), 0), "00:00:00"), ..Stamp(day + ..AtLeast($list(shape, 2), 0), "00:00:00"), ..Stamp(day + ..AtLeast($list(shape, 3), 1), "00:00:00"), ..Stamp(day + ..AtLeast($list(shape, 4), 1), "00:00:00"), value, "USD", $list(shape, 5), ..#SOURCE)
        set number = ""
        for {
            set number = $order(lines(number), 1, line)
            quit:number=""
            do ..Execute("INSERT INTO SC_Data.SalesOrderLine (uid, salesOrderId, lineNumber, productId, quantity, unitOfMeasure, ""value"", valueCurrency, status) VALUES (?,?,?,?,?,?,?,?,?)", id_"-"_number, id, number, $list(line, 1), 1, "Each", $list(line, 2), "USD", "Active")
        }
    }
    do summary.%Set("storeOrders", count, "number")
}

/// The day a shipment on the road arrives. It is as early or as late against its
/// committed date as a delivered shipment of the same partner with the same planned
/// transit time was in the diary. Which one is decided by the shipment id, so the
/// answer is the same whenever it is asked. It never arrives before the day after
/// it shipped, or before the day after the snapshot.
ClassMethod ArrivalDay(ByRef history, kind As %String, id As %String, partner As %String, shipH As %Integer, committedH As %Integer) As %Integer
{
    set partner = $zconvert(partner, "U")
    set floor = history("snapshot") + 1
    if (shipH '= "") && ((shipH + 1) > floor) set floor = shipH + 1
    if committedH = "" quit floor

    set bucket = $select(shipH = "": "*", 1: committedH - shipH)
    if '$data(history(kind_"Delta", partner, bucket)) set bucket = "*"
    set count = +$get(history(kind_"Delta", partner, bucket))
    set delta = $select(count = 0: 0, 1: history(kind_"Delta", partner, bucket, (##class(AdventDesk.Feed.Random).Hash(id) # count) + 1))
    set arrival = committedH + delta
    quit $select(arrival < floor: floor, 1: arrival)
}

/// Lines of an order that are not on any shipment yet:
/// lines(lineNumber) = $listbuild(line uid, product, quantity)
ClassMethod Unshipped(kind As %String, order As %String, Output lines)
{
    kill lines
    if kind = "purchase" {
        set rs = ..Query("SELECT l.uid, l.lineNumber, l.productId, l.quantity FROM SC_Data.PurchaseOrderLine l WHERE l.purchaseOrderId = ? AND NOT EXISTS (SELECT 1 FROM SC_Data.SupplyShipmentLine s WHERE s.purchaseOrderLineId = l.uid) ORDER BY l.lineNumber", order)
    } else {
        set rs = ..Query("SELECT l.uid, l.lineNumber, l.productId, l.quantity FROM SC_Data.SalesOrderLine l WHERE l.salesOrderId = ? AND NOT EXISTS (SELECT 1 FROM SC_Data.SalesShipmentLine s WHERE s.salesOrderLineId = l.uid) ORDER BY l.lineNumber", order)
    }
    while rs.%Next() {
        set lines(+rs.%Get("lineNumber")) = $listbuild(rs.%Get("uid"), rs.%Get("productId"), +rs.%Get("quantity"))
    }
}

ClassMethod CountUnshipped(kind As %String, order As %String) As %Integer
{
    do ..Unshipped(kind, order, .lines)
    set count = 0, number = ""
    for {
        set number = $order(lines(number))
        quit:number=""
        set count = count + 1
    }
    quit count
}

/// The lots that can be packed on a day, oldest first:
/// shelves("lots", PART, expiration day, lot uid) = quantity
ClassMethod LoadShelves(day As %Integer, warehouse As %String, Output shelves)
{
    kill shelves
    set window = ##class(AdventDesk.Config).ShipWindowDays()
    set rs = ..Query("SELECT uid, productId, quantity, expirationDate FROM SC_Data.ProductInventory WHERE siteLocationId = ? AND quantity > 0", warehouse)
    while rs.%Next() {
        set expH = ..H(rs.%Get("expirationDate"))
        continue:##class(AdventDesk.Core.Lots).Status(rs.%Get("quantity"), expH, day, window)'="later"
        set shelves("lots", $zconvert(rs.%Get("productId"), "U"), $select(expH = "": 9999999, 1: expH), " "_rs.%Get("uid")) = +rs.%Get("quantity")
    }
}

/// Takes the needed parts off the shelves, oldest shippable lot first.
/// needs(PART) = quantity. Takes everything or nothing: returns 0 and leaves the
/// shelves alone when a part is missing. taken is the number of units taken.
/// shelves("changed", lot uid) = new quantity for every lot that was touched.
ClassMethod Take(ByRef shelves, ByRef needs, Output taken As %Integer) As %Boolean
{
    set taken = 0
    // First make sure everything is there
    set part = ""
    for {
        set part = $order(needs(part), 1, need)
        quit:part=""
        set available = 0, expH = ""
        for {
            set expH = $order(shelves("lots", part, expH))
            quit:expH=""
            set lot = ""
            for {
                set lot = $order(shelves("lots", part, expH, lot), 1, quantity)
                quit:lot=""
                set available = available + quantity
            }
            quit:available>=need
        }
        if available < need return 0
    }

    set part = ""
    for {
        set part = $order(needs(part), 1, need)
        quit:part=""
        set expH = ""
        for {
            quit:need<=0
            set expH = $order(shelves("lots", part, expH))
            quit:expH=""
            set lot = ""
            for {
                quit:need<=0
                set lot = $order(shelves("lots", part, expH, lot), 1, quantity)
                quit:lot=""
                set take = $select(quantity > need: need, 1: quantity)
                set need = need - take, taken = taken + take
                set shelves("changed", $extract(lot, 2, *)) = quantity - take
                if quantity > take {
                    set shelves("lots", part, expH, lot) = quantity - take
                } else {
                    kill shelves("lots", part, expH, lot)
                }
            }
        }
    }
    quit 1
}

/// Reads what the feed copies from the diary. Only records from the contest dataset
/// are read, never the ones the feed wrote, so the result is the same on any day.
ClassMethod LoadHistory(Output history)
{
    kill history
    set snapshot = $zdateh(##class(AdventDesk.Config).#SNAPSHOTDATE, 3)
    set history("snapshot") = snapshot
    set history("warehouse") = ##class(AdventDesk.Config).WarehouseId()
    set end = ..Stamp(snapshot, "23:59:59")

    // Supply and store shipments: promised dates against the ship date, and how early or late they arrived
    for kind = "supply", "sales" {
        set table = $select(kind = "supply": "SC_Data.SupplyShipment", 1: "SC_Data.SalesShipment")
        set partnerColumn = $select(kind = "supply": "supplierId", 1: "customerId")
        set rs = ..Query("SELECT "_partnerColumn_" AS partner, carrierId, destinationLocationId, status, actualShipDate, committedTimeOfArrival, estimatedTimeOfArrival, requestedTimeOfArrival, actualTimeOfArrival FROM "_table_" WHERE actualShipDate <= ? ORDER BY uid", end)
        while rs.%Next() {
            set partner = $zconvert(rs.%Get("partner"), "U")
            set shipH = ..H(rs.%Get("actualShipDate")), committedH = ..H(rs.%Get("committedTimeOfArrival"))
            continue:(partner="")||(shipH="")||(committedH="")
            set etaH = ..H(rs.%Get("estimatedTimeOfArrival")), requestedH = ..H(rs.%Get("requestedTimeOfArrival"))
            set shape = $listbuild(committedH - shipH, $select(etaH = "": committedH, 1: etaH) - shipH, $select(requestedH = "": committedH, 1: requestedH) - shipH, rs.%Get("carrierId"), rs.%Get("destinationLocationId"))
            set history(kind_"Shape", partner, $increment(history(kind_"Shape", partner))) = shape

            set arrivedH = ..H(rs.%Get("actualTimeOfArrival"))
            continue:(arrivedH="")||(arrivedH>snapshot)
            for bucket = committedH - shipH, "*" {
                set history(kind_"Delta", partner, bucket, $increment(history(kind_"Delta", partner, bucket))) = arrivedH - committedH
            }
        }
    }

    // Store orders: promised dates against the day the order was placed
    set rs = ..Query("SELECT customerId, shipToLocationId, orderPlacedDate, committedShipDate, requestedShipDate, committedDeliveryDate, requestedDeliveryDate FROM SC_Data.SalesOrder WHERE orderPlacedDate <= ? ORDER BY uid", end)
    while rs.%Next() {
        set customer = $zconvert(rs.%Get("customerId"), "U"), placedH = ..H(rs.%Get("orderPlacedDate"))
        set shipH = ..H(rs.%Get("committedShipDate")), deliveryH = ..H(rs.%Get("committedDeliveryDate"))
        continue:(customer="")||(placedH="")||(shipH="")||(deliveryH="")
        set requestedShipH = ..H(rs.%Get("requestedShipDate")), requestedDeliveryH = ..H(rs.%Get("requestedDeliveryDate"))
        set shape = $listbuild(shipH - placedH, $select(requestedShipH = "": shipH, 1: requestedShipH) - placedH, deliveryH - placedH, $select(requestedDeliveryH = "": deliveryH, 1: requestedDeliveryH) - placedH, rs.%Get("shipToLocationId"))
        set history("orderShape", customer, $increment(history("orderShape", customer))) = shape
    }

    // Partners and products
    set rs = ..Query("SELECT uid FROM SC_Data.Supplier ORDER BY uid")
    while rs.%Next() { set history("suppliers", $increment(history("suppliers"))) = rs.%Get("uid") }
    set rs = ..Query("SELECT uid FROM SC_Data.Customer ORDER BY uid")
    while rs.%Next() { set history("customers", $increment(history("customers"))) = rs.%Get("uid") }
    set rs = ..Query("SELECT uid, type FROM SC_Data.Product ORDER BY uid")
    while rs.%Next() {
        set list = $select($zconvert(rs.%Get("type"), "U") = "PART": "parts", 1: "baskets")
        set history(list, $increment(history(list))) = rs.%Get("uid")
    }

    // Bill of materials: parts per basket
    set rs = ..Query("SELECT productId, itemId, quantity FROM SC_Data.BOM")
    while rs.%Next() {
        set history("bom", $zconvert(rs.%Get("productId"), "U"), $zconvert(rs.%Get("itemId"), "U")) = +rs.%Get("quantity")
    }

    // Basket prices and part costs
    set rs = ..Query("SELECT l.productId, MAX(l.""value"" / l.quantity) AS price FROM SC_Data.SalesOrderLine l JOIN SC_Data.SalesOrder o ON o.uid = l.salesOrderId WHERE o.orderPlacedDate <= ? AND l.quantity > 0 GROUP BY l.productId", end)
    while rs.%Next() { set history("price", $zconvert(rs.%Get("productId"), "U")) = +$fnumber(rs.%Get("price"), "", 2) }
    set rs = ..Query("SELECT l.productId, MAX(l.""value"" / l.quantity) AS cost FROM SC_Data.PurchaseOrderLine l JOIN SC_Data.PurchaseOrder o ON o.uid = l.purchaseOrderId WHERE o.orderPlacedDate <= ? AND l.quantity > 0 GROUP BY l.productId", end)
    while rs.%Next() { set history("cost", $zconvert(rs.%Get("productId"), "U")) = +$fnumber(rs.%Get("cost"), "", 2) }

    // Shelf life of an item: the longest time a lot of the snapshot still had to go, at least two weeks
    set rs = ..Query("SELECT productId, expirationDate FROM SC_Data.ProductInventory WHERE storageDate IS NULL")
    while rs.%Next() {
        set product = $zconvert(rs.%Get("productId"), "U"), expH = ..H(rs.%Get("expirationDate"))
        continue:(product="")||(expH="")
        if (expH - snapshot) > $get(history("life", product), 14) set history("life", product) = expH - snapshot
    }
}

/// Day number of a timestamp, "" for an empty one
ClassMethod H(value As %String) As %Integer [ CodeMode = expression ]
{
##class(AdventDesk.Core.Dates).ToH(value)
}

/// "YYYY-MM-DD hh:mm:ss" for a day number
ClassMethod Stamp(day As %Integer, time As %String) As %String [ CodeMode = expression ]
{
$zdate(day, 3)_" "_time
}

ClassMethod AtLeast(value As %Integer, minimum As %Integer) As %Integer [ CodeMode = expression ]
{
$select(value < minimum: minimum, 1: value)
}

ClassMethod Query(sql As %String, args...) As %SQL.StatementResult
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message_" ["_sql_"]")
    quit rs
}

ClassMethod Execute(sql As %String, args...)
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message_" ["_sql_"]")
}

}
