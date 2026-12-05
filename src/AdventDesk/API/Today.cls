/// GET /today: the coupons, the to-do list and revenue by basket.
/// The coupons and to-dos for baskets at risk (BSK) and dock humidity (HUM) are
/// added by the stages that build those screens. Until then they are left out.
Class AdventDesk.API.Today Extends AdventDesk.API.Base
{

ClassMethod Get() As %Status
{
    quit ..Send(..Body())
}

ClassMethod Body() As %DynamicObject
{
    set today = ##class(AdventDesk.Config).Today()
    set todayH = ##class(AdventDesk.Config).TodayH()

    do ..Inventory(.inventory)
    set suppliers = ##class(AdventDesk.API.Suppliers).ListBody()
    set stores = ##class(AdventDesk.API.Stores).ListBody()
    set writeoff = ##class(AdventDesk.API.Lots).WriteoffBody()

    set body = {"today": (today)}
    do body.%Set("daysToChristmasEve", $zdateh(##class(AdventDesk.Config).ChristmasEve(today), 3) - todayH, "number")

    set body.coupons = []
    do body.coupons.%Push(..SupplierCoupon(suppliers))
    do body.coupons.%Push(..ExpiringCoupon(.inventory))
    do body.coupons.%Push(..ExpiredCoupon(writeoff))
    do body.coupons.%Push(..StoreCoupon(stores))
    do body.coupons.%Push(..IssueCoupon())

    set body.todos = []
    for todo = ..PackTodo(.inventory), ..WriteoffTodo(writeoff), ..SupplierTodo(suppliers) {
        continue:'$isobject(todo)
        do todo.%Set("rank", body.todos.%Size() + 1, "number")
        do body.todos.%Push(todo)
    }

    set body.revenueByBasket = ..Revenue()
    quit body
}

/// Lot counters over every part, and the part with the most units stuck in lots that are too close to ship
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
            set inventory("lots") = inventory("lots") + 1
            if lot.status = "too-close" set tooClose = tooClose + 1, units = units + lot.quantity
            if lot.status = "pack-next" set next = lot
        }
        set inventory("tooClose") = inventory("tooClose") + tooClose
        set inventory("tooCloseUnits") = inventory("tooCloseUnits") + units
        if $isobject(next) && (units > +$get(inventory("pack", "units"))) {
            set inventory("pack", "units") = units, inventory("pack", "lots") = tooClose
            set inventory("pack", "item") = rs.%Get("uid"), inventory("pack", "name") = rs.%Get("name")
            set inventory("pack", "next") = next
        }
    }
}

ClassMethod Coupon(code As %String, label As %String, value As %Numeric, unit As %String, display As %String, note As %String, status As %String, target As %String, source As %String = "sql") As %DynamicObject
{
    set coupon = {"code": (code), "label": (label)}
    do coupon.%Set("value", value, "number")
    set coupon.unit = unit, coupon.display = display, coupon.note = note
    set coupon.status = status, coupon.target = target, coupon.source = source
    quit coupon
}

ClassMethod SupplierCoupon(suppliers As %DynamicObject) As %DynamicObject
{
    set totals = suppliers.totals
    set note = $select(totals.weekDeliveries = 0: "no deliveries in "_suppliers.week.label, 1: "only "_..Percent(totals.weekOnTimePct)_" in "_suppliers.week.label)
    if totals.weekOnTimePct >= totals.onTimePct set note = ..Percent(totals.weekOnTimePct)_" in "_suppliers.week.label
    set status = ##class(AdventDesk.Config).RateHigh(totals.onTimePct, ##class(AdventDesk.Config).SupplierWatchingPct(), ##class(AdventDesk.Config).SupplierWarningPct())
    quit ..Coupon("SUP", "Suppliers on time", totals.onTimePct, "percent", ..Percent(totals.onTimePct), note, status, "suppliers")
}

ClassMethod ExpiringCoupon(ByRef inventory) As %DynamicObject
{
    set lots = inventory("lots"), tooClose = inventory("tooClose")
    // Half of the lots stuck is a warning, any stuck lot is worth watching
    set status = $select(tooClose = 0: "ok", (tooClose * 2) >= lots: "warning", 1: "watching")
    set weeks = ##class(AdventDesk.Config).ShipWindowDays() / 7
    set label = "Lots expiring in "_$select(weeks = (weeks \ 1): weeks_" weeks", 1: ##class(AdventDesk.Config).ShipWindowDays()_" days")
    set coupon = ..Coupon("LOT", label, tooClose, "count", tooClose_" / "_lots, ..Count(inventory("tooCloseUnits"))_" units can't ship", status, "lots")
    do coupon.%Set("total", lots, "number")
    quit coupon
}

ClassMethod ExpiredCoupon(writeoff As %DynamicObject) As %DynamicObject
{
    set count = writeoff.lotCount
    quit ..Coupon("EXP", "Expired, still on shelves", count, "count", count_" lot"_$select(count = 1: "", 1: "s"), ..Count(writeoff.totalQuantity)_" units to write off", $select(count = 0: "ok", 1: "warning"), "writeoff")
}

ClassMethod StoreCoupon(stores As %DynamicObject) As %DynamicObject
{
    set totals = stores.totals
    // A third of the deliveries late is worth watching, half is a warning
    set status = ##class(AdventDesk.Config).RateLow(totals.latePct, 33.3, 50)
    set coupon = ..Coupon("STR", "Late store deliveries", totals.late, "count", ..Count(totals.late), ..Percent(totals.latePct)_" of "_..Count(totals.delivered)_" delivered", status, "stores")
    do coupon.%Set("total", totals.delivered, "number")
    quit coupon
}

/// Open issues in SCO Issue Management
ClassMethod IssueCoupon() As %DynamicObject
{
    set count = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS issues FROM SC_Data.Issue WHERE status IS NULL OR status <> 'closed'")
    if (rs.%SQLCODE = 0) && rs.%Next() set count = +rs.%Get("issues")
    quit ..Coupon("ISS", "Open issues", count, "count", ..Count(count), "in Supply Chain Orchestrator", $select(count = 0: "ok", 1: "watching"), "issues")
}

/// "Pack X from LOT-..." for the part with the most units that can no longer ship
ClassMethod PackTodo(ByRef inventory) As %DynamicObject
{
    if '$data(inventory("pack", "item")) quit ""
    set next = inventory("pack", "next"), lots = inventory("pack", "lots")
    set why = "Good until "_##class(AdventDesk.Core.Dates).LongLabel(##class(AdventDesk.Core.Dates).ToH(next.expirationDate))_". "
    set why = why_lots_" older lot"_$select(lots = 1: "", 1: "s")_" ("_..Count(inventory("pack", "units"))_" units) expire before they could reach a store."
    quit {"rank": 0, "title": ("Pack "_..PlainName(inventory("pack", "name"))_" from "_next.lotCode), "why": (why), "status": "watching", "target": "lots", "params": {"item": (inventory("pack", "item"))}}
}

ClassMethod WriteoffTodo(writeoff As %DynamicObject) As %DynamicObject
{
    set count = writeoff.lotCount
    if count = 0 quit ""
    set oldest = writeoff.lots.%Get(0)
    set why = ..Count(writeoff.totalQuantity)_" units, oldest is "_..PlainName(oldest.itemName)_" from "_##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(oldest.expirationDate))_"."
    quit {"rank": 0, "title": ("Pull "_count_" expired lot"_$select(count = 1: "", 1: "s")_" off the shelves"), "why": (why), "status": "warning", "target": "writeoff", "params": {}}
}

/// "Call X" for the supplier with the worst week
ClassMethod SupplierTodo(suppliers As %DynamicObject) As %DynamicObject
{
    set worst = ""
    set iterator = suppliers.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .supplier) {
        continue:supplier.weekDeliveries=0
        continue:supplier.status="ok"
        if '$isobject(worst) || (supplier.weekOnTimePct < worst.weekOnTimePct) set worst = supplier
    }
    if '$isobject(worst) quit ""
    set why = worst.weekOnTime_" of "_worst.weekDeliveries_" deliveries on time "_suppliers.week.name_". "
    set why = why_worst.inbound_" shipment"_$select(worst.inbound = 1: "", 1: "s")_" on the road, "_worst.overdue_" already past the committed date"
    if (worst.%GetTypeOf("likelyLate") = "number") && (worst.likelyLate > worst.overdue) set why = why_", "_(worst.likelyLate - worst.overdue)_" more likely late"
    set why = why_"."
    quit {"rank": 0, "title": ("Call "_worst.name), "why": (why), "status": (worst.status), "target": "suppliers", "params": {"supplier": (worst.id)}}
}

/// Revenue of the sales order lines by basket, largest first
ClassMethod Revenue() As %DynamicArray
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
