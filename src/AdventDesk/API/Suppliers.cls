/// GET /suppliers and /suppliers/{id}: supplier on-time performance (contest task 1).
/// A delivery is on time when it arrived on or before the committed delivery date.
/// The list is computed from SC_Data by SQL. The SCO Business KPI SupplierOnTimeDelivery
/// measures the same thing on the cube AdventDeskDeliveries: it gives the thresholds
/// here and the number of the Today screen, and a unit test checks that the two agree
/// supplier by supplier. "likelyLate" counts the shipments on the road that are past
/// their committed date or that the late-delivery model expects late.
Class AdventDesk.API.Suppliers Extends AdventDesk.API.Base
{

/// Name of the SCO Business KPI that carries the thresholds
Parameter KPINAME = "SupplierOnTimeDelivery";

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

    set totals = {}
    do totals.%Set("deliveries", +$get(stats("total", "deliveries")), "number")
    do totals.%Set("onTime", +$get(stats("total", "onTime")), "number")
    do totals.%Set("onTimePct", ##class(AdventDesk.Core.Dates).Pct(+$get(stats("total", "onTime")), +$get(stats("total", "deliveries"))), "number")
    do totals.%Set("weekDeliveries", +$get(stats("total", "weekDeliveries")), "number")
    do totals.%Set("weekOnTime", +$get(stats("total", "weekOnTime")), "number")
    do totals.%Set("weekOnTimePct", ##class(AdventDesk.Core.Dates).Pct(+$get(stats("total", "weekOnTime")), +$get(stats("total", "weekDeliveries"))), "number")
    set body.totals = totals

    set body.kpi = {"name": (..#KPINAME)}
    do body.kpi.%Set("watchingThreshold", ##class(AdventDesk.Config).SupplierWatchingPct(), "number")
    do body.kpi.%Set("warningThreshold", ##class(AdventDesk.Config).SupplierWarningPct(), "number")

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
            set likelyLate = overdue || (scored && (##class(AdventDesk.ML.LateDelivery).ChancePct(rs.%Get("uid")) >= ##class(AdventDesk.ML.LateDelivery).#LIKELYLATEPCT))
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
    do supplier.%Set("avgDaysLate", $select(late = 0: 0, 1: +$fnumber(+$get(stats(id, "lateDays")) / late, "", 1)), "number")
    do supplier.%Set("openOrders", +$get(stats(id, "openOrders")), "number")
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
    set supplier.verdict = ..Verdict(status, deliveries, weekDeliveries, weekOnTimePct, $get(stats("weekName"), "this week"))
    quit supplier
}

/// The worse of the all-time rating and the rating of the reported week
ClassMethod Status(deliveries As %Integer, onTimePct As %Numeric, weekDeliveries As %Integer, weekOnTimePct As %Numeric) As %String
{
    set watching = ##class(AdventDesk.Config).SupplierWatchingPct(), warning = ##class(AdventDesk.Config).SupplierWarningPct()
    if deliveries = 0 quit "ok"
    set pct = onTimePct
    if (weekDeliveries > 0) && (weekOnTimePct < pct) set pct = weekOnTimePct
    quit ##class(AdventDesk.Config).RateHigh(pct, watching, warning)
}

/// On the naughty list: next to nothing arrived on time in the reported week.
/// SCO raises an issue about such a supplier (KPI SuppliersOnNaughtyList).
ClassMethod Naughty(weekDeliveries As %Integer, weekOnTimePct As %Numeric) As %Boolean
{
    quit (weekDeliveries > 0) && (weekOnTimePct < ##class(AdventDesk.Config).SupplierNaughtyPct())
}

ClassMethod Verdict(status As %String, deliveries As %Integer, weekDeliveries As %Integer, weekOnTimePct As %Numeric, weekName As %String = "this week") As %String
{
    if deliveries = 0 quit "No deliveries yet."
    if status = "ok" quit "Nice list."
    if status = "watching" quit "On thin ice."
    if ..Naughty(weekDeliveries, weekOnTimePct) quit "Naughty list "_weekName_"."
    quit "Coal in the stocking "_weekName_"."
}

}
