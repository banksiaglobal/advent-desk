/// GET /stores: deliveries to stores and how many were late.
/// A delivery is late when it arrived after the committed delivery date.
Class AdventDesk.API.Stores Extends AdventDesk.API.Base
{

ClassMethod List() As %Status
{
    quit ..Send(..ListBody())
}

ClassMethod ListBody() As %DynamicObject
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT customerId, actualTimeOfArrival, committedTimeOfArrival FROM SC_Data.SalesShipment WHERE status = 'Delivered'")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set store = rs.%Get("customerId")
        set arrived = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("actualTimeOfArrival"))
        set committed = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        continue:(store="")||(arrived="")||(committed="")
        for key = store, "total" {
            do $increment(stats(key, "delivered"))
            if arrived > committed {
                do $increment(stats(key, "late"))
                do $increment(stats(key, "lateDays"), arrived - committed)
                if (arrived - committed) > +$get(stats(key, "worst")) set stats(key, "worst") = arrived - committed
            }
        }
    }

    set body = {"today": (##class(AdventDesk.Config).Today())}
    set delivered = +$get(stats("total", "delivered")), late = +$get(stats("total", "late"))
    set body.totals = {}
    do body.totals.%Set("delivered", delivered, "number")
    do body.totals.%Set("late", late, "number")
    do body.totals.%Set("latePct", ##class(AdventDesk.Core.Dates).Pct(late, delivered), "number")
    do body.totals.%Set("lateOrders", ..LateOrders(), "number")

    // Worst store first
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Customer ORDER BY uid")
    while rs.%Next() {
        set id = rs.%Get("uid")
        set delivered = +$get(stats(id, "delivered")), late = +$get(stats(id, "late"))
        set store = {"id": (id), "name": (rs.%Get("name"))}
        do store.%Set("delivered", delivered, "number")
        do store.%Set("late", late, "number")
        set latePct = ##class(AdventDesk.Core.Dates).Pct(late, delivered)
        do store.%Set("latePct", latePct, "number")
        do store.%Set("avgDaysLate", $select(late = 0: 0, 1: +$fnumber(+$get(stats(id, "lateDays")) / late, "", 1)), "number")
        do store.%Set("worstDaysLate", +$get(stats(id, "worst")), "number")
        set sorted(-latePct, id) = store
    }
    set body.stores = []
    set pct = ""
    for {
        set pct = $order(sorted(pct))
        quit:pct=""
        set id = ""
        for {
            set id = $order(sorted(pct, id), 1, store)
            quit:id=""
            do body.stores.%Push(store)
        }
    }
    quit body
}

/// Sales orders that were delivered late, or are still open past the committed delivery date
ClassMethod LateOrders() As %Integer
{
    set today = ##class(AdventDesk.Config).Today()_" 00:00:00"
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT l.salesOrderId FROM SC_Data.SalesShipment s JOIN SC_Data.SalesShipmentLine l ON l.salesShipmentId = s.uid WHERE s.status = 'Delivered' AND s.actualTimeOfArrival > s.committedTimeOfArrival")
    while rs.%Next() {
        if rs.%Get("salesOrderId") '= "" set orders(rs.%Get("salesOrderId")) = 1
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.SalesOrder WHERE orderStatus <> 'Closed' AND committedDeliveryDate < ?", today)
    while rs.%Next() {
        set orders(rs.%Get("uid")) = 1
    }
    set count = 0, id = ""
    for {
        set id = $order(orders(id))
        quit:id=""
        set count = count + 1
    }
    quit count
}

}
