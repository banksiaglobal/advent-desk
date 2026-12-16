/// GET /suppliers and /suppliers/{id}: supplier on-time performance (contest task 1).
/// A delivery is on time when it arrived on or before the committed delivery date.
/// The list is computed from SC_Data by SQL. The SCO Business KPI SupplierOnTimeDelivery
/// measures the same thing on the cube AdventDeskDeliveries: it gives the thresholds
/// here and the number of the Today screen, and a unit test checks that the two agree
/// supplier by supplier. "likelyLate" counts the shipments on the road that are past
/// their committed date or that the late-delivery model expects late.
/// The statement of the task speaks of purchase orders and supply shipments, so
/// every supplier also has its closed purchase orders (`orders`) and how many of
/// them were delivered on time (`ordersOnTime`): an order is on time when every
/// supply shipment that carried it arrived on or before its committed day. These
/// are read from the SCO Business KPI PurchaseOrdersOnTime (cube
/// AdventDeskPurchaseOrders), expanded by supplier; when SCO has no answer they
/// are counted by SQL, by the same rule, and `orderKpi.source` says which it was.
Class AdventDesk.API.Suppliers Extends AdventDesk.API.Base
{

/// Name of the SCO Business KPI that carries the thresholds
Parameter KPINAME = "SupplierOnTimeDelivery";

/// A supplier is judged by the reported days only with at least this many
/// deliveries in them: Judged()
Parameter MINWEEKDELIVERIES = 3;

ClassMethod List() As %Status
{
    quit ..Send(..ListBody())
}

ClassMethod Get(id As %String) As %Status
{
    do ..Collect(.stats)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Supplier WHERE uid = ?", id)
    if 'rs.%Next() quit ..NotFound("Supplier '"_id_"' does not exist.")
    set id = rs.%Get("uid")

    set body = ..SupplierObject(id, rs.%Get("name"), .stats)
    set body.weeks = []
    // Every week from the first delivery in the data to the current one, so the chart has no gaps
    set week = $order(stats("weeks", "")), last = ##class(AdventDesk.Core.Dates).WeekStart(##class(AdventDesk.Config).TodayH())
    while (week '= "") && (week <= last) {
        set deliveries = +$get(stats(id, "weeks", week, "deliveries")), onTime = +$get(stats(id, "weeks", week, "onTime"))
        set point = {"weekStart": (##class(AdventDesk.Core.Dates).ToISO(week)), "label": (##class(AdventDesk.Core.Dates).ShortLabel(week))}
        do point.%Set("deliveries", deliveries, "number")
        do point.%Set("onTime", onTime, "number")
        do point.%Set("onTimePct", ##class(AdventDesk.Core.Dates).Pct(onTime, deliveries), "number")
        do body.weeks.%Push(point)
        set week = week + 7
    }
    quit ..Send(body)
}

ClassMethod ListBody() As %DynamicObject
{
    do ..Collect(.stats)
    set weekName = ##class(AdventDesk.Core.Dates).ReportWeek(##class(AdventDesk.Config).TodayH(), .weekStart, .weekEnd)

    set body = {"today": (##class(AdventDesk.Config).Today())}
    set body.week = {"from": (##class(AdventDesk.Core.Dates).ToISO(weekStart)), "to": (##class(AdventDesk.Core.Dates).ToISO(weekEnd)), "label": (##class(AdventDesk.Core.Dates).RangeLabel(weekStart, weekEnd)), "name": (weekName)}
    // The rule of the reported days, for a screen that explains it
    do body.week.%Set("days", ##class(AdventDesk.Core.Dates).#REPORTDAYS, "number")
    do body.week.%Set("minDeliveries", ..#MINWEEKDELIVERIES, "number")

    set totals = {}
    do totals.%Set("deliveries", +$get(stats("total", "deliveries")), "number")
    do totals.%Set("onTime", +$get(stats("total", "onTime")), "number")
    do totals.%Set("onTimePct", ##class(AdventDesk.Core.Dates).Pct(+$get(stats("total", "onTime")), +$get(stats("total", "deliveries"))), "number")
    do totals.%Set("weekDeliveries", +$get(stats("total", "weekDeliveries")), "number")
    do totals.%Set("weekOnTime", +$get(stats("total", "weekOnTime")), "number")
    do totals.%Set("weekOnTimePct", ##class(AdventDesk.Core.Dates).Pct(+$get(stats("total", "weekOnTime")), +$get(stats("total", "weekDeliveries"))), "number")
    set body.totals = totals

    do totals.%Set("orders", +$get(stats("total", "orders")), "number")
    do totals.%Set("ordersOnTime", +$get(stats("total", "ordersOnTime")), "number")
    do totals.%Set("ordersOnTimePct", ##class(AdventDesk.Core.Dates).Pct(+$get(stats("total", "ordersOnTime")), +$get(stats("total", "orders"))), "number")

    set body.kpi = {"name": (..#KPINAME)}
    do body.kpi.%Set("watchingThreshold", ##class(AdventDesk.Config).SupplierWatchingPct(), "number")
    do body.kpi.%Set("warningThreshold", ##class(AdventDesk.Config).SupplierWarningPct(), "number")
    // The KPI of the purchase orders, and whether SCO answered for it just now
    set orderKpi = ##class(AdventDesk.Analytics.Kpi).#ORDERKPI
    set body.orderKpi = {"name": (orderKpi)}
    do body.orderKpi.%Set("watchingThreshold", ##class(AdventDesk.Analytics.Kpi).Threshold(orderKpi, "watching", ##class(AdventDesk.Config).SupplierWatchingPct()), "number")
    do body.orderKpi.%Set("warningThreshold", ##class(AdventDesk.Analytics.Kpi).Threshold(orderKpi, "warning", ##class(AdventDesk.Config).SupplierWarningPct()), "number")
    set body.orderKpi.source = $get(stats("orderSource"), "sql")

    set body.suppliers = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Supplier ORDER BY uid")
    while rs.%Next() {
        do body.suppliers.%Push(..SupplierObject(rs.%Get("uid"), rs.%Get("name"), .stats))
    }
    quit body
}

/// One pass over the supply shipments and purchase orders.
/// stats(supplier, counter), stats("total", counter), stats(supplier, "weeks", weekStart, counter)
/// and stats("weeks", weekStart) for the weeks that have deliveries at all.
ClassMethod Collect(Output stats)
{
    kill stats
    set todayH = ##class(AdventDesk.Config).TodayH()
    set stats("weekName") = ##class(AdventDesk.Core.Dates).ReportWeek(todayH, .weekStart, .weekEnd)

    set scored = $isobject(##class(AdventDesk.ML.LateDelivery).Model())
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, status, actualTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set supplier = rs.%Get("supplierId")
        continue:supplier=""
        set status = $zconvert(rs.%Get("status"), "U")
        set committed = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))

        if status = "DELIVERED" {
            set arrived = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival"))
            continue:(arrived="")||(committed="")
            set onTime = (arrived <= committed)
            set week = ##class(AdventDesk.Core.Dates).WeekStart(arrived)
            for key = supplier, "total" {
                do $increment(stats(key, "deliveries"))
                do $increment(stats(key, "onTime"), onTime)
                if 'onTime {
                    do $increment(stats(key, "late"))
                    do $increment(stats(key, "lateDays"), arrived - committed)
                }
                if (arrived >= weekStart) && (arrived <= weekEnd) {
                    do $increment(stats(key, "weekDeliveries"))
                    do $increment(stats(key, "weekOnTime"), onTime)
                }
                do $increment(stats(key, "weeks", week, "deliveries"))
                do $increment(stats(key, "weeks", week, "onTime"), onTime)
            }
            set stats("weeks", week) = 1
        } elseif status = "SHIPPED" {
            set overdue = (committed '= "") && (committed < todayH)
            set likelyLate = overdue || (scored && (##class(AdventDesk.ML.LateDelivery).ChancePct(rs.%Get("uid")) >= ##class(AdventDesk.ML.LateDelivery).LikelyLatePct()))
            for key = supplier, "total" {
                do $increment(stats(key, "inbound"))
                do $increment(stats(key, "overdue"), overdue)
                do $increment(stats(key, "likelyLate"), likelyLate)
            }
        }
    }

    set stats("scored") = scored

    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId, COUNT(*) AS orders FROM SC_Data.PurchaseOrder WHERE orderStatus = 'Open' GROUP BY supplierId")
    while rs.%Next() {
        continue:rs.%Get("supplierId")=""
        set stats(rs.%Get("supplierId"), "openOrders") = +rs.%Get("orders")
        do $increment(stats("total", "openOrders"), +rs.%Get("orders"))
    }

    do ..CollectOrders(.stats)
}

/// The closed purchase orders of every supplier and how many of them were delivered
/// on time: stats(supplier, "orders"), stats(supplier, "ordersOnTime"), the same
/// under "total", and stats("orderSource"). They are the SCO Business KPI
/// PurchaseOrdersOnTime, expanded by supplier; while SCO has no answer for it they
/// are counted by SQL.
ClassMethod CollectOrders(ByRef stats)
{
    set kpi = ##class(AdventDesk.Analytics.Kpi).#ORDERKPI
    if ##class(AdventDesk.Analytics.Kpi).Value(kpi, .value, .onTime, .orders) && ##class(AdventDesk.Analytics.Kpi).Breakdown(kpi, "supplier", .bySupplier) {
        set stats("total", "orders") = orders, stats("total", "ordersOnTime") = onTime
        set supplier = ""
        for {
            set supplier = $order(bySupplier(supplier), 1, entry)
            quit:supplier=""
            set stats(supplier, "orders") = $list(entry, 3), stats(supplier, "ordersOnTime") = $list(entry, 2)
        }
        set stats("orderSource") = "sco-kpi"
        quit
    }
    do ..CountOrders(.counted)
    merge stats = counted
    set stats("orderSource") = "sql"
}

/// The same figures counted by SQL over the purchase orders and the supply
/// shipments of SC_Data, by the rule of the cube (AdventDesk.Analytics.Facts):
/// counted(supplier, "orders"), counted(supplier, "ordersOnTime"), and under "total".
ClassMethod CountOrders(Output counted)
{
    kill counted
    // Every supply shipment once for each purchase order it carries. A shipment has
    // a line per part, and DISTINCT would return the ids in upper case.
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT l.purchaseOrderId, s.uid, s.status, s.actualTimeOfArrival, s.committedTimeOfArrival FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE l.purchaseOrderId IS NOT NULL")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set order = rs.%Get("purchaseOrderId")
        continue:$data(carried(order, "shipment", rs.%Get("uid")))
        set carried(order, "shipment", rs.%Get("uid")) = 1
        set shipments = +$get(carried(order, "shipments")), late = +$get(carried(order, "late")), waiting = +$get(carried(order, "waiting")), last = ""
        do ##class(AdventDesk.Analytics.Facts).CountShipment(rs.%Get("status"), rs.%Get("committedTimeOfArrival"), rs.%Get("actualTimeOfArrival"), .shipments, .late, .waiting, .last)
        set carried(order, "shipments") = shipments, carried(order, "late") = late, carried(order, "waiting") = waiting
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId FROM SC_Data.PurchaseOrder WHERE orderStatus = 'Closed'")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set order = rs.%Get("uid"), supplier = rs.%Get("supplierId")
        set verdict = ##class(AdventDesk.Analytics.Facts).OrderVerdict(+$get(carried(order, "shipments")), +$get(carried(order, "late")), +$get(carried(order, "waiting")))
        continue:verdict="Not delivered"
        for key = $select(supplier = "": "Unknown", 1: supplier), "total" {
            do $increment(counted(key, "orders"))
            do $increment(counted(key, "ordersOnTime"), verdict = "On time")
        }
    }
}

/// The Supplier schema of the contract for one supplier
ClassMethod SupplierObject(id As %String, name As %String, ByRef stats) As %DynamicObject
{
    set deliveries = +$get(stats(id, "deliveries")), onTime = +$get(stats(id, "onTime"))
    set weekDeliveries = +$get(stats(id, "weekDeliveries")), weekOnTime = +$get(stats(id, "weekOnTime"))
    set late = +$get(stats(id, "late"))
    set onTimePct = ##class(AdventDesk.Core.Dates).Pct(onTime, deliveries)
    set weekOnTimePct = ##class(AdventDesk.Core.Dates).Pct(weekOnTime, weekDeliveries)

    set supplier = {"id": (id), "name": (name)}
    do supplier.%Set("deliveries", deliveries, "number")
    do supplier.%Set("onTime", onTime, "number")
    do supplier.%Set("onTimePct", onTimePct, "number")
    do supplier.%Set("weekDeliveries", weekDeliveries, "number")
    do supplier.%Set("weekOnTime", weekOnTime, "number")
    do supplier.%Set("weekOnTimePct", weekOnTimePct, "number")
    do supplier.%Set("weekJudged", ..Judged(weekDeliveries), "boolean")
    do supplier.%Set("avgDaysLate", $select(late = 0: 0, 1: +$fnumber(+$get(stats(id, "lateDays")) / late, "", 1)), "number")
    do supplier.%Set("openOrders", +$get(stats(id, "openOrders")), "number")
    set orders = +$get(stats(id, "orders")), ordersOnTime = +$get(stats(id, "ordersOnTime"))
    do supplier.%Set("orders", orders, "number")
    do supplier.%Set("ordersOnTime", ordersOnTime, "number")
    do supplier.%Set("ordersOnTimePct", ##class(AdventDesk.Core.Dates).Pct(ordersOnTime, orders), "number")
    do supplier.%Set("inbound", +$get(stats(id, "inbound")), "number")
    do supplier.%Set("overdue", +$get(stats(id, "overdue")), "number")
    // Null until the late-delivery model is trained
    if $get(stats("scored")) {
        do supplier.%Set("likelyLate", +$get(stats(id, "likelyLate")), "number")
    } else {
        do supplier.%Set("likelyLate", "", "null")
    }

    set status = ..Status(deliveries, onTimePct, weekDeliveries, weekOnTimePct)
    set supplier.status = status
    set supplier.verdict = ..Verdict(status, deliveries, weekDeliveries, weekOnTimePct, $get(stats("weekName"), "in the last 7 days"))
    // Who keeps their word: the promises of the supplier and its answers to the questions of the desk
    set supplier.word = ##class(AdventDesk.Supplier.Word).Of(id, $select(name = "": id, 1: name), ##class(AdventDesk.Config).TodayH())
    quit supplier
}

/// The one rule of the reported days (AdventDesk.Core.Dates.ReportWeek(), the
/// last 7 days): a supplier is judged by them only when it delivered at least
/// MINWEEKDELIVERIES times in them. One late truck out of one is 0% on time and
/// says nothing about a supplier. With fewer deliveries the supplier stands by
/// all its deliveries and is not on the naughty list. Everything that judges a
/// supplier by the reported days asks here: the status and the verdict of the
/// list, the naughty list with its cube and KPI, the "Call" line of Today, the
/// advice of an issue, the brief and the report.
ClassMethod Judged(weekDeliveries As %Integer) As %Boolean
{
    quit weekDeliveries >= ..#MINWEEKDELIVERIES
}

/// The worse of the all-time rating and the rating of the reported days, when
/// the supplier is judged by them (Judged())
ClassMethod Status(deliveries As %Integer, onTimePct As %Numeric, weekDeliveries As %Integer, weekOnTimePct As %Numeric) As %String
{
    set watching = ##class(AdventDesk.Config).SupplierWatchingPct(), warning = ##class(AdventDesk.Config).SupplierWarningPct()
    if deliveries = 0 quit "ok"
    set pct = onTimePct
    if ..Judged(weekDeliveries) && (weekOnTimePct < pct) set pct = weekOnTimePct
    quit ##class(AdventDesk.Config).RateHigh(pct, watching, warning)
}

/// On the naughty list: next to nothing arrived on time in the reported days, of
/// enough deliveries to judge by (Judged()). SCO raises an issue about such a
/// supplier (KPI SuppliersOnNaughtyList).
ClassMethod Naughty(weekDeliveries As %Integer, weekOnTimePct As %Numeric) As %Boolean
{
    quit ..Judged(weekDeliveries) && (weekOnTimePct < ##class(AdventDesk.Config).SupplierNaughtyPct())
}

/// The standing in a sentence. weekName is how the reported days are called
/// (AdventDesk.Core.Dates.ReportWeek()). A supplier that is not judged by them
/// has its warning from all its deliveries, and the verdict names no days.
ClassMethod Verdict(status As %String, deliveries As %Integer, weekDeliveries As %Integer, weekOnTimePct As %Numeric, weekName As %String = "in the last 7 days") As %String
{
    if deliveries = 0 quit "No deliveries yet."
    if status = "ok" quit "Nice list."
    if status = "watching" quit "On thin ice."
    if ..Naughty(weekDeliveries, weekOnTimePct) quit "Naughty list "_weekName_"."
    if '..Judged(weekDeliveries) quit "Coal in the stocking."
    quit "Coal in the stocking "_weekName_"."
}

}
