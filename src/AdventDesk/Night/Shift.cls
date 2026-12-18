/// The night shift of the desk. Once a night, after the daily feed, the desk looks
/// at what the new day brought and acts on it as far as its policy lets it
/// (AdventDesk.Night.Policy): some things it does itself, some it prepares for a
/// signature. Everything goes into a journal (AdventDesk.Data.NightAction) with
/// what was done, why, when, on whose authority and whether it can be taken back,
/// so that Sam reads in the morning what happened while nobody was there.
///
///   truck.issue    an issue in SCO for a truck at risk that baskets wait for
///   truck.ask      a question to the supplier of such a truck (the supplier answers himself)
///   lot.writeoff   the expired lots that are still on the shelves: never without a person
///   store.letter   a letter to a store whose baskets will be short: a draft until a
///                  person approves it, and sent only where the server was told to
///
/// The figures are those of the desk everywhere: AdventDesk.API.Impact on the board
/// of AdventDesk.Core.Baskets. A look ahead (?today=) and a played scenario store
/// nothing: they get the list of what the desk would do.
Class AdventDesk.Night.Shift
{

/// Most trucks a night logs issues for, and proposes questions about
Parameter MAXTRUCKS = 10;

/// Most letters to stores a night drafts: the stores with the most on order
Parameter MAXLETTERS = 5;

/// How often POST /night/run may be called in a day (UTC)
Parameter DAILYRUNS = 20;

/// How the result of a truck.issue action begins when the desk logged nothing,
/// because an issue about the truck was open already or the truck was here. The
/// issue such an action names is somebody else's: see Logged()
Parameter NOTLOGGED = "Nothing logged";

ClassMethod Now() As %String [ CodeMode = expression ]
{
$zdatetime($ztimestamp, 3, 1)
}

/// The run of a night. by is who started it: desk for the nightly feed. With
/// dry = 1 nothing is stored and nothing is done: planned gets the actions the
/// desk would make, as the objects of the contract. report counts what was made.
ClassMethod Run(by As %String = "desk", Output report As %DynamicObject, dry As %Boolean = 0, Output planned As %DynamicArray) As %Status
{
    set sc = $$$OK, planned = []
    set report = {}
    for key = "made", "done", "awaiting", "failed", "closed" {
        do report.%Set(key, 0, "number")
    }
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() quit sc
    if 'dry && (##class(AdventDesk.Config).Preview() || ##class(AdventDesk.Weather.Forecast).Playing()) quit $$$ERROR($$$GeneralError, "A day that is only looked at has no night shift")
    if 'dry {
        lock +^AdventDesk.Night("run"):30
        if '$test quit $$$ERROR($$$GeneralError, "The night shift is running already")
    }
    try {
        set date = ##class(AdventDesk.Config).Today()
        do ##class(AdventDesk.Core.Baskets).Board(.board)
        do ##class(AdventDesk.API.Impact).Context(.board, .ctx)
        if 'dry do ..Tidy(report)
        do ..Trucks(.board, .ctx, date, by, report, dry, planned)
        do ..Lots(date, by, report, dry, planned)
        do ..Letters(.board, .ctx, date, by, report, dry, planned)
        if 'dry {
            set ^AdventDesk.Night("ran", date) = ..Now()
            // One line for the screens that are open, when the night brought something
            if report.made > 0 do ##class(AdventDesk.Events.Log).Publish("night.report", ..Line(date), "today", {"night": (date)}, "night|"_date_"|"_$increment(^AdventDesk.Night("reports", date)))
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    if 'dry lock -^AdventDesk.Night("run")
    quit sc
}

/// The trucks at risk that baskets wait for, the most revenue first: an issue in
/// SCO for each, and a question to its supplier where nobody has asked
ClassMethod Trucks(ByRef board, ByRef ctx, date As %String, by As %String, report As %DynamicObject, dry As %Boolean, planned As %DynamicArray)
{
    set issueLevel = ##class(AdventDesk.Night.Policy).Level("truck.issue"), askLevel = ##class(AdventDesk.Night.Policy).Level("truck.ask")
    if (issueLevel = "off") && (askLevel = "off") quit
    set shipment = ""
    for {
        set shipment = $order(ctx("late", shipment))
        quit:shipment=""
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .ctx, shipment, "")
        continue:'$isobject(option)||(+option.impact.baskets'>0)
        set sorted(-option.impact.revenue, -option.impact.baskets, shipment) = option.impact
    }
    set (revenue, baskets, shipment) = "", count = 0
    for {
        set revenue = $order(sorted(revenue))
        quit:(revenue="")||(count>=..#MAXTRUCKS)
        for {
            set baskets = $order(sorted(revenue, baskets))
            quit:(baskets="")||(count>=..#MAXTRUCKS)
            for {
                set shipment = $order(sorted(revenue, baskets, shipment), 1, impact)
                quit:(shipment="")||(count>=..#MAXTRUCKS)
                continue:'##class(AdventDesk.Core.Promises).Shipment(shipment, .info)||'info("onTheRoad")
                set count = count + 1
                set name = ##class(AdventDesk.Core.Promises).SupplierName(info("supplier")), truck = ##class(AdventDesk.Scenario.Desk).TruckWords(info("id"), info("committedH"))
                set risk = ..Risk(.ctx, .board, info("id"), info("committedH"))
                set params = {"supplier": (info("supplier")), "shipment": (info("id"))}

                if (issueLevel '= "off") && (dry || '##class(AdventDesk.Data.NightAction).ByCause("truck.issue|"_info("id"))) && (##class(AdventDesk.Issues.Sco).OpenAbout("SupplyShipment", info("id")) = "") {
                    set action = ..New("truck.issue", "truck.issue|"_info("id"), issueLevel, date, by)
                    set action.what = "Log an issue in SCO: "_truck_" of "_name_" is "_risk
                    set action.why = impact.summary_" The truck is "_risk_", and SCO Issue Management has no open issue about it."
                    do ..Price(action, impact)
                    set action.shipmentId = info("id"), action.supplierId = info("supplier"), action.target = "suppliers", action.params = params.%ToJSON()
                    do ..Put(action, by, report, dry, planned)
                }
                // Asking is the desk's own work where the policy says auto: the rounds of the
                // production do it (AdventDesk.Supplier.Desk.AskAll) and Asked() writes it down
                if (askLevel = "sign") && (dry || '##class(AdventDesk.Data.NightAction).ByCause("truck.ask|"_info("id")_"|"_date)) && ..Unasked(info("id"), date) {
                    set action = ..New("truck.ask", "truck.ask|"_info("id")_"|"_date, askLevel, date, by)
                    set action.what = "Ask "_name_" when "_truck_" arrives"
                    set action.why = impact.summary_" The truck is "_risk_". Nobody has asked the supplier today and nothing is promised."
                    do ..Price(action, impact)
                    set action.shipmentId = info("id"), action.supplierId = info("supplier"), action.target = "suppliers", action.params = params.%ToJSON()
                    do ..Put(action, by, report, dry, planned)
                }
            }
        }
    }
}

/// "past its committed date by 2 days" or "likely late (86% by the model)"
ClassMethod Risk(ByRef ctx, ByRef board, shipment As %String, committedH As %String) As %String
{
    set truck = $get(ctx("truck", shipment))
    if (truck '= "") && $list(truck, 1) {
        set days = board("today") - committedH
        quit "past its committed date by "_days_" day"_$select(days = 1: "", 1: "s")
    }
    quit "likely late"_$select((truck '= "") && ($list(truck, 2) '= ""): " ("_$list(truck, 2)_"% by the model)", 1: "")
}

/// Is a truck one nobody has asked about and nothing is open about?
ClassMethod Unasked(shipment As %String, date As %String) As %Boolean
{
    if ##class(AdventDesk.Data.Promise).OpenFor(shipment) quit 0
    if ##class(AdventDesk.Data.Request).ActiveFor(shipment) || ##class(AdventDesk.Data.Request).AskedOn(shipment, date) quit 0
    quit ##class(AdventDesk.Scenario.Desk).OpenTask(shipment) = ""
}

/// The expired lots on the shelves: one standing proposal to write them off.
/// Never done by the desk itself, whatever the policy says.
ClassMethod Lots(date As %String, by As %String, report As %DynamicObject, dry As %Boolean, planned As %DynamicArray)
{
    if ##class(AdventDesk.Night.Policy).Level("lot.writeoff") = "off" quit
    set expired = ##class(AdventDesk.Core.Lots).Expired()
    if expired.%Size() = 0 quit
    set ids = [], units = 0, oldest = 0, iterator = expired.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        set list($zconvert(lot.lotId, "U")) = lot.lotId, units = units + lot.quantity
        if lot.daysAgo > oldest set oldest = lot.daysAgo
    }
    set key = "", joined = ""
    for {
        set key = $order(list(key), 1, id)
        quit:key=""
        do ids.%Push(id)
        set joined = joined_"|"_key
    }
    // The same lots are one proposal: asked once, also when it was rejected
    set cause = "lot.writeoff|"_##class(%xsd.hexBinary).LogicalToXSD($system.Encryption.SHA1Hash(joined))
    if 'dry && ##class(AdventDesk.Data.NightAction).ByCause(cause) quit
    set totals = {}
    do totals.%Set("lotCount", expired.%Size(), "number")
    do totals.%Set("totalQuantity", units, "number")
    // With the lots, so the proposal names what the expired units cost to buy
    set totals.lots = expired
    set impact = ##class(AdventDesk.API.Impact).Expired(totals)
    set action = ..New("lot.writeoff", cause, "sign", date, by)
    set action.what = "Write off "_##class(AdventDesk.API.Impact).Plural(expired.%Size(), "expired lot")_": "_##class(AdventDesk.API.Impact).Count(units)_" units"
    set action.why = impact.protects_" The oldest expired "_oldest_" day"_$select(oldest = 1: "", 1: "s")_" ago. "_impact.summary_" Expired lots are never written off without a person."
    set action.display = impact.display, action.lots = ids.%ToJSON(), action.target = "writeoff", action.params = "{}"
    do ..Put(action, by, report, dry, planned)
}

/// The stores that have baskets on order which the warehouse cannot build even
/// if every truck arrives: a letter for each, a draft until a person approves it
ClassMethod Letters(ByRef board, ByRef ctx, date As %String, by As %String, report As %DynamicObject, dry As %Boolean, planned As %DynamicArray)
{
    if ##class(AdventDesk.Night.Policy).Level("store.letter") = "off" quit
    set id = "", any = 0
    for {
        set id = $order(board("basket", id))
        quit:id=""
        if board("basket", id, "status") = "short" set short($zconvert(id, "U")) = id, any = 1
    }
    if 'any quit
    // What every store has on order of those baskets, due by the horizon
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT o.customerId, l.productId, SUM(l.quantity) AS units FROM SC_Data.SalesOrder o JOIN SC_Data.SalesOrderLine l ON l.salesOrderId = o.uid WHERE o.orderStatus = 'Open' AND o.committedDeliveryDate <= ? GROUP BY o.customerId, l.productId", ##class(AdventDesk.Core.Dates).ToISO(board("horizon"))_" 23:59:59")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set product = $zconvert(rs.%Get("productId"), "U"), store = $zconvert(rs.%Get("customerId"), "U")
        continue:(store="")||'$data(short(product))||(+rs.%Get("units")'>0)
        set order(store, short(product)) = +rs.%Get("units")
        set order(store) = $get(order(store)) + rs.%Get("units")
        set worth(store) = $get(worth(store)) + (rs.%Get("units") * $get(ctx("price", product)))
    }
    set store = ""
    for {
        set store = $order(order(store))
        quit:store=""
        set sorted(-worth(store), -order(store), store) = ""
    }
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Customer", .names)
    set (value, units, store) = "", count = 0
    for {
        set value = $order(sorted(value))
        quit:(value="")||(count>=..#MAXLETTERS)
        for {
            set units = $order(sorted(value, units))
            quit:(units="")||(count>=..#MAXLETTERS)
            for {
                set store = $order(sorted(value, units, store))
                quit:(store="")||(count>=..#MAXLETTERS)
                set count = count + 1
                // One letter for a store about the same baskets, however many nights they stay short
                set cause = "store.letter|"_store, basket = ""
                for {
                    set basket = $order(order(store, basket))
                    quit:basket=""
                    set cause = cause_"|"_basket
                }
                continue:'dry&&##class(AdventDesk.Data.NightAction).ByCause(cause)
                kill lines
                merge lines = order(store)
                set name = $get(names(store), store)
                set action = ..New("store.letter", cause, "sign", date, by)
                set action.what = "Write to "_name_": "_##class(AdventDesk.API.Impact).Plural(order(store), "basket")_" it has on order may be short"
                set action.why = ##class(AdventDesk.Night.Letter).Why(.board, .lines, name, ctx("by"))
                set action.baskets = order(store), action.revenue = +$fnumber(worth(store), "", 2)
                set action.display = ##class(AdventDesk.Scenario.Desk).Stake(action.baskets, action.revenue)
                set action.storeId = store, action.target = "baskets", action.params = "{}"
                set action.draft = ##class(AdventDesk.Night.Letter).Draft(.board, .lines, name, ctx("by")).%ToJSON()
                do ..Put(action, by, report, dry, planned)
            }
        }
    }
}

/// A new row of the journal, not saved
ClassMethod New(kind As %String, cause As %String, level As %String, date As %String, by As %String) As AdventDesk.Data.NightAction
{
    set action = ##class(AdventDesk.Data.NightAction).%New()
    set action.kind = kind, action.cause = cause, action.level = level, action.nightOf = date
    set action.createdAt = ..Now(), action.createdBy = by
    set action.status = $select(level = "auto": "done", 1: "awaiting")
    quit action
}

ClassMethod Price(action As AdventDesk.Data.NightAction, impact As %DynamicObject)
{
    set action.baskets = +impact.baskets, action.revenue = +impact.revenue
    set action.display = $select(action.baskets > 0: ##class(AdventDesk.Scenario.Desk).Stake(action.baskets, action.revenue), 1: "No basket waits for it")
}

/// Puts a new action into the journal, and does it when the desk may. A dry run
/// only lists it.
ClassMethod Put(action As AdventDesk.Data.NightAction, by As %String, report As %DynamicObject, dry As %Boolean, planned As %DynamicArray)
{
    if dry {
        set action.status = "planned"
        do planned.%Push(..ActionObject(action))
        do report.%Set("made", report.made + 1, "number")
        quit
    }
    if action.level = "auto" {
        set ok = ..Execute(action, by)
        set action.status = $select(ok: "done", 1: "failed")
    }
    set sc = action.%Save()
    if $$$ISERR(sc) {
        do ##class(AdventDesk.Alerts.Channels).Log("[night] "_$system.Status.GetOneErrorText(sc))
        quit
    }
    do report.%Set("made", report.made + 1, "number")
    do report.%Set(action.status, report.%Get(action.status) + 1, "number")
}

/// Does what an action says. 1 when it was done; action.result says what came of
/// it either way. by is who has the authority: the desk, or the person who signed.
ClassMethod Execute(action As AdventDesk.Data.NightAction, by As %String) As %Boolean
{
    set ok = 0
    try {
        if action.kind = "truck.issue" {
            if '##class(AdventDesk.Core.Promises).Shipment(action.shipmentId, .info) || 'info("onTheRoad") {
                set action.result = ..#NOTLOGGED_": the truck is not on the road any more."
                quit
            }
            set open = ##class(AdventDesk.Issues.Sco).OpenAbout("SupplyShipment", info("id"))
            if open '= "" {
                // The action names the issue it found, so that the journal leads to it: it
                // stays the issue of whoever logged it (Logged)
                set action.issueId = open, action.result = ..#NOTLOGGED_": issue "_open_" about the truck is open already.", ok = 1
                quit
            }
            set title = ##class(AdventDesk.Core.Promises).SupplierName(info("supplier"))_": "_##class(AdventDesk.Scenario.Desk).TruckLabel(info("committedH"))_" is at risk, "_action.display_" wait for it"
            $$$ThrowOnError(##class(AdventDesk.Issues.Sco).Create(title, "supplier", $select(action.baskets > 0: 2, 1: 3), "SupplyShipment", info("id"), .issueId))
            // The process of the production writes the recommendation within half a minute
            do ##class(AdventDesk.Issues.Sco).Analyse(issueId)
            set action.issueId = issueId, action.result = "Issue "_issueId_" is in SCO Issue Management.", ok = 1
        } elseif action.kind = "truck.ask" {
            set held = (##class(AdventDesk.Supplier.Desk).Ways() = "")
            set sc = ##class(AdventDesk.Supplier.Desk).Start(action.shipmentId, by, "", held, .request, .started)
            if $$$ISERR(sc) || '$isobject(request) {
                set action.result = "Not asked: "_$system.Status.GetOneErrorText(sc)
                quit
            }
            set action.requestId = request.%Id(), ok = 1
            set action.result = $select('started: "The truck had an open question already (question "_request.%Id()_").", held: "Question "_request.%Id()_" is made. Nothing reaches a supplier from this server, so its link is yours to pass on: GET /supplier-requests.", 1: "Asked: question "_request.%Id()_" waits for the answer.")
        } elseif action.kind = "lot.writeoff" {
            // Only what is still expired and on the shelves: some may have gone since the proposal
            set expired = ##class(AdventDesk.Core.Lots).Expired(), iterator = expired.%GetIterator()
            while iterator.%GetNext(.index, .lot) {
                set still($zconvert(lot.lotId, "U")) = 1
            }
            set lots = [], asked = [].%FromJSON(action.lots), iterator = asked.%GetIterator()
            while iterator.%GetNext(.index, .id) {
                if $data(still($zconvert(id, "U"))) do lots.%Push(id)
            }
            if lots.%Size() = 0 {
                set action.result = "Nothing written off: none of the "_asked.%Size()_" lots is on the shelves any more.", ok = 1
                quit
            }
            $$$ThrowOnError(##class(AdventDesk.Core.Lots).WriteOff(lots, by, .done, .rejected))
            set units = 0, iterator = done.%GetIterator()
            while iterator.%GetNext(.index, .lot) {
                set units = units + lot.quantity
            }
            if done.%Size() > 0 {
                do ##class(AdventDesk.Events.Log).WrittenOff(done)
                do ##class(AdventDesk.Analytics.Kpi).SynchronizeLots()
                do ##class(AdventDesk.Issues.UpdateService).Ask("write-off of "_done.%Size()_" lot(s)")
            }
            set gone = asked.%Size() - done.%Size()
            set action.result = "Wrote off "_##class(AdventDesk.API.Impact).Plural(done.%Size(), "lot")_", "_##class(AdventDesk.API.Impact).Count(units)_" units."_$select(gone > 0: " "_gone_" of the proposal "_$select(gone = 1: "was", 1: "were")_" off the shelves already.", 1: ""), ok = 1
        } elseif action.kind = "store.letter" {
            set draft = {}.%FromJSON(action.draft)
            if '##class(AdventDesk.Night.Policy).LettersLeave() {
                set action.result = "Approved. No letter leaves this server: it stays a draft.", ok = 1
                quit
            }
            set action.sent = ''##class(AdventDesk.Alerts.Channels).Send("email", draft.subject, draft.text, .error)
            set action.result = $select(action.sent: "Sent by e-mail to the address of the alerts, for "_draft.toName_".", 1: "Not sent: "_error)
            set ok = action.sent
        } else {
            set action.result = "The desk does not know how to do "_action.kind_"."
        }
    } catch ex {
        set ok = 0, action.result = "Not done: "_##class(AdventDesk.Alerts.Channels).Clean($system.Status.GetOneErrorText(ex.AsStatus()))
    }
    quit ok
}

/// Did the desk log the issue of a truck.issue action itself? An action that was
/// approved when somebody had logged an issue about the truck already names that
/// issue and logged none: that one is not the desk's to close or to take back.
ClassMethod Logged(action As AdventDesk.Data.NightAction) As %Boolean [ CodeMode = expression ]
{
(action.kind = "truck.issue") && (action.issueId '= "") && ($extract(action.result, 1, $length(..#NOTLOGGED)) '= ..#NOTLOGGED)
}

/// Closes the issues the night shift logged for trucks that have arrived since:
/// the desk tidies up what it opened, and nothing else. An issue a person or SCO
/// logged about the same truck stays open for whoever logged it.
ClassMethod Tidy(report As %DynamicObject)
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %ID AS id FROM AdventDesk_Data.NightAction WHERE kind = 'truck.issue' AND status IN ('done', 'approved') AND issueId IS NOT NULL")
    while (rs.%SQLCODE = 0) && rs.%Next() {
        set action = ##class(AdventDesk.Data.NightAction).%OpenId(rs.%Get("id"))
        continue:'$isobject(action)||'..Logged(action)||(action.result [ "The truck arrived")
        continue:##class(AdventDesk.Issues.Sco).Status(action.issueId)'="open"
        continue:'##class(AdventDesk.Core.Promises).Shipment(action.shipmentId, .info)||info("onTheRoad")
        set arrived = $select($get(info("arrivedH")) = "": "", 1: " on "_##class(AdventDesk.Core.Dates).ShortLabel(info("arrivedH")))
        if $$$ISOK(##class(AdventDesk.Issues.Sco).Close(action.issueId, "The truck arrived"_arrived_": closed by the night shift of the desk, which logged it.", 1)) {
            set action.result = action.result_" The truck arrived"_arrived_": the desk closed the issue."
            do action.%Save()
            do report.%Set("closed", report.closed + 1, "number")
        }
    }
}

/// The rounds of the production asked a supplier by the desk's own authority
/// (AdventDesk.Supplier.Desk.AskAll): it is written into the journal
ClassMethod Asked(request As AdventDesk.Data.Request)
{
    try {
        set cause = "truck.ask|"_request.shipmentId_"|"_request.askedOn
        if ##class(AdventDesk.Data.NightAction).ByCause(cause) quit
        set card = {}.%FromJSON(request.card)
        set action = ..New("truck.ask", cause, "auto", request.askedOn, "desk")
        set action.what = "Asked "_card.supplierName_" when "_##class(AdventDesk.Scenario.Desk).TruckWords(request.shipmentId, ##class(AdventDesk.Core.Dates).ToH(card.committedDeliveryDate))_" arrives"
        do ##class(AdventDesk.Core.Baskets).Board(.board)
        do ##class(AdventDesk.API.Impact).Context(.board, .ctx)
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .ctx, request.shipmentId, "")
        set committedH = ##class(AdventDesk.Core.Dates).ToH(card.committedDeliveryDate)
        set action.why = "The truck is "_..Risk(.ctx, .board, request.shipmentId, committedH)_". "_$select($isobject(option): option.impact.summary, 1: "")
        if $isobject(option) do ..Price(action, option.impact)
        set action.shipmentId = request.shipmentId, action.supplierId = request.supplierId, action.requestId = request.%Id()
        set action.target = "suppliers", action.params = {"supplier": (request.supplierId), "shipment": (request.shipmentId)}.%ToJSON()
        set action.result = "Question "_request.%Id()_" waits for the answer."
        do action.%Save()
    } catch ex {
        do ##class(AdventDesk.Alerts.Channels).Log("[night] "_$system.Status.GetOneErrorText(ex.AsStatus()))
    }
}

/// A person signs: approve does what was prepared, reject leaves it undone.
/// Returns "" or why it cannot be; code is the kind of refusal: not_found or conflict.
ClassMethod Sign(id As %Integer, approve As %Boolean, by As %String, Output action As AdventDesk.Data.NightAction, Output code As %String) As %String
{
    set code = "", action = ""
    lock +^AdventDesk.Night("action", id):5
    if '$test set code = "conflict" quit "Somebody else is deciding action "_id_" right now."
    set why = ""
    try {
        set action = ##class(AdventDesk.Data.NightAction).%OpenId(id)
        if '$isobject(action) {
            set code = "not_found", why = "The journal of the night shift has no action "_id_"."
            quit
        }
        if action.status '= "awaiting" {
            set code = "conflict", why = "Action "_id_" does not wait for a signature: it is "_action.status_"."_$select(action.decidedBy = "": "", 1: " ("_action.decidedBy_")")
            quit
        }
        set action.decidedBy = by, action.decidedAt = ..Now()
        if approve {
            set action.status = $select(..Execute(action, by): "approved", 1: "failed")
        } else {
            set action.status = "rejected", action.result = "Rejected: the desk leaves it alone and does not propose it again."
        }
        $$$ThrowOnError(action.%Save())
    } catch ex {
        set code = "internal", why = $system.Status.GetOneErrorText(ex.AsStatus())
    }
    lock -^AdventDesk.Night("action", id)
    quit why
}

/// Takes back what was done, where that is honestly possible. Returns "" or why
/// it cannot be.
ClassMethod Cancel(id As %Integer, by As %String, Output action As AdventDesk.Data.NightAction, Output code As %String) As %String
{
    set code = "", action = ""
    lock +^AdventDesk.Night("action", id):5
    if '$test set code = "conflict" quit "Somebody else is deciding action "_id_" right now."
    set why = ""
    try {
        set action = ##class(AdventDesk.Data.NightAction).%OpenId(id)
        if '$isobject(action) {
            set code = "not_found", why = "The journal of the night shift has no action "_id_"."
            quit
        }
        set code = "conflict"
        if action.status = "awaiting" set why = "Nothing was done yet, so there is nothing to take back: reject it instead." quit
        if (action.status '= "done") && (action.status '= "approved") set why = "Action "_id_" is "_action.status_": there is nothing to take back." quit
        set note = ..CanUndo(action)
        if note '= "" set why = note quit
        if action.kind = "truck.issue" {
            set sc = ##class(AdventDesk.Issues.Sco).Close(action.issueId, "Withdrawn by "_by_": logged by the night shift of the desk.", 1)
            if $$$ISERR(sc) {
                set text = $system.Status.GetOneErrorText(sc)
                // SCO closes no issue while it analyses it: a matter of a minute or two
                if text [ "is in progress" { set code = "conflict", why = "SCO is still analysing issue "_action.issueId_" and closes none meanwhile: take it back when the analysis is done, usually within a minute or two." } else { set code = "sco_unavailable", why = "SCO did not close issue "_action.issueId_": "_text }
                quit
            }
            set action.result = action.result_" Taken back: issue "_action.issueId_" is closed in SCO."
        } else {
            set action.result = action.result_" Taken back: the letter is withdrawn, it was never sent."
        }
        set code = "", action.status = "cancelled", action.cancelledBy = by, action.cancelledAt = ..Now()
        $$$ThrowOnError(action.%Save())
    } catch ex {
        set code = "internal", why = $system.Status.GetOneErrorText(ex.AsStatus())
    }
    lock -^AdventDesk.Night("action", id)
    quit why
}

/// "" when a done action can be taken back now, else why not
ClassMethod CanUndo(action As AdventDesk.Data.NightAction) As %String
{
    if action.kind = "truck.issue" {
        if action.issueId = "" quit "Nothing was logged, so there is nothing to take back."
        if ##class(AdventDesk.Issues.Sco).Status(action.issueId) '= "open" quit "Issue "_action.issueId_" is closed already: there is nothing to take back."
        // The issue may be one that was open before the night: that one is not the desk's to close
        if '..Logged(action) quit "The desk logged nothing here: issue "_action.issueId_" was open before, and is not the desk's to close."
        quit ""
    }
    if (action.kind = "store.letter") && 'action.sent quit ""
    quit ##class(AdventDesk.Night.Policy).Undo(action.kind)
}

/// The NightAction of the contract
ClassMethod ActionObject(action As AdventDesk.Data.NightAction) As %DynamicObject
{
    set null = "AdventDesk.API.Shipments"
    set body = {}
    do body.%Set("id", $select(action.%Id() = "": "", 1: +action.%Id()), $select(action.%Id() = "": "null", 1: "number"))
    set body.kind = action.kind, body.level = action.level, body.status = action.status, body.nightOf = action.nightOf
    set body.at = ##class(AdventDesk.API.Scenario).Stamp(action.createdAt)
    do $classmethod(null, "SetOrNull", body, "by", action.createdBy)
    set body.what = action.what, body.why = action.why
    if (action.baskets = "") && (action.display = "") {
        do body.%Set("impact", "", "null")
    } else {
        set body.impact = {"currency": "USD", "display": (action.display)}
        do body.impact.%Set("baskets", action.baskets, $select(action.baskets = "": "null", 1: "number"))
        do body.impact.%Set("revenue", action.revenue, $select(action.revenue = "": "null", 1: "number"))
    }
    do $classmethod(null, "SetOrNull", body, "result", action.result)
    do $classmethod(null, "SetOrNull", body, "decidedBy", action.decidedBy)
    do $classmethod(null, "SetOrNull", body, "decidedAt", ##class(AdventDesk.API.Scenario).Stamp(action.decidedAt))
    do $classmethod(null, "SetOrNull", body, "cancelledBy", action.cancelledBy)
    do $classmethod(null, "SetOrNull", body, "cancelledAt", ##class(AdventDesk.API.Scenario).Stamp(action.cancelledAt))
    // What a person can do about it now, and whether what was done can be taken back
    set done = (action.status = "done") || (action.status = "approved")
    set note = $select(done: ..CanUndo(action), action.status = "cancelled": "Taken back already.", 1: ##class(AdventDesk.Night.Policy).Undo(action.kind))
    set body.can = {}
    do body.can.%Set("approve", action.status = "awaiting", "boolean")
    do body.can.%Set("reject", action.status = "awaiting", "boolean")
    do body.can.%Set("cancel", done && (note = ""), "boolean")
    set body.undo = $select(done && (note = ""): ##class(AdventDesk.Night.Policy).Undo(action.kind), 1: note)
    do $classmethod(null, "SetOrNull", body, "shipmentId", action.shipmentId)
    do $classmethod(null, "SetOrNull", body, "supplierId", action.supplierId)
    do $classmethod(null, "SetOrNull", body, "storeId", action.storeId)
    do $classmethod(null, "SetOrNull", body, "issueId", action.issueId)
    do body.%Set("requestId", $select(action.requestId: +action.requestId, 1: ""), $select(action.requestId: "number", 1: "null"))
    // How the question stands now: the journal keeps what was done, the answer comes later
    set request = $select(action.requestId: ##class(AdventDesk.Data.Request).%OpenId(action.requestId), 1: "")
    if $isobject(request) {
        set body.request = {"status": (request.status), "summary": (##class(AdventDesk.API.Requests).Summary(request, {}.%FromJSON(request.card)))}
        do body.request.%Set("id", +request.%Id(), "number")
        // Until when the desk waits for the answer: a moment for the screen to format, not words of `result`
        do $classmethod(null, "SetOrNull", body.request, "waitUntil", ##class(AdventDesk.API.Scenario).Stamp($select(request.askedAt = "": "", 1: $system.SQL.DATEADD("s", +request.waitSeconds, request.askedAt))))
    } else {
        do body.%Set("request", "", "null")
    }
    if action.lots = "" { do body.%Set("lots", "", "null") } else { set body.lots = [].%FromJSON(action.lots) }
    if action.draft = "" {
        do body.%Set("letter", "", "null")
    } else {
        set body.letter = {}.%FromJSON(action.draft)
        do body.letter.%Set("sent", action.sent, "boolean")
    }
    do $classmethod(null, "SetOrNull", body, "target", action.target)
    set body.params = $select(action.params = "": {}, 1: {}.%FromJSON(action.params))
    quit body
}

/// The NightReport of the contract for a night: the journal of that date with
/// what still waits from the nights before. On a day that is only looked at:
/// what the desk would do, nothing stored.
ClassMethod Body(date As %String = "") As %DynamicObject
{
    set today = ##class(AdventDesk.Config).Today()
    if date = "" set date = today
    set body = {"today": (today), "night": (date)}
    set preview = ##class(AdventDesk.Config).Preview() || ##class(AdventDesk.Weather.Forecast).Playing()
    do body.%Set("preview", preview, "boolean")
    set body.counts = {}
    for status = "done", "awaiting", "approved", "rejected", "cancelled", "failed", "planned" {
        do body.counts.%Set(status, 0, "number")
    }
    if preview {
        do ..Run("preview", .report, 1, .planned)
        set body.actions = planned
        do body.counts.%Set("planned", planned.%Size(), "number")
        do body.%Set("ranAt", "", "null")
        set body.headline = $select(planned.%Size() = 0: "On this day the desk would find nothing to do.", 1: "On this day the desk would make "_##class(AdventDesk.API.Impact).Plural(planned.%Size(), "action")_". Nothing is stored for a day that is only looked at.")
        set body.line = body.headline
    } else {
        set body.actions = []
        do ##class(AdventDesk.Data.NightAction).ForNight(date, .ids)
        for n = 1:1:+$get(ids) {
            set action = ##class(AdventDesk.Data.NightAction).%OpenId(ids(n))
            continue:'$isobject(action)
            do body.counts.%Set(action.status, body.counts.%Get(action.status) + 1, "number")
            do body.actions.%Push(..ActionObject(action))
        }
        do ##class(AdventDesk.API.Shipments).SetOrNull(body, "ranAt", ##class(AdventDesk.API.Scenario).Stamp($get(^AdventDesk.Night("ran", date))))
        set body.headline = ..Headline(date, body.ranAt)
        set body.line = ..Line(date)
    }
    set body.policy = ##class(AdventDesk.Night.Policy).Body()
    quit body
}

/// What a night came to: t("own") things the desk did itself, t("prepared") it
/// prepared for a signature, of which t("waiting") still wait, t("back") taken
/// back and t("failed") it could not do
ClassMethod Tally(date As %String, Output t)
{
    kill t
    set (t("own"), t("prepared"), t("waiting"), t("back"), t("failed")) = 0
    do ##class(AdventDesk.Data.NightAction).ForNight(date, .ids)
    for n = 1:1:+$get(ids) {
        set action = ##class(AdventDesk.Data.NightAction).%OpenId(ids(n))
        continue:'$isobject(action)
        if action.status = "failed" set t("failed") = t("failed") + 1 continue
        if action.level = "auto" { set t("own") = t("own") + 1 } else { set t("prepared") = t("prepared") + 1 }
        if action.status = "awaiting" set t("waiting") = t("waiting") + 1
        if action.status = "cancelled" set t("back") = t("back") + 1
    }
}

/// "While the desk was closed it did 3 things itself and prepared 4 for a signature: 2 still wait."
ClassMethod Headline(date As %String, ranAt As %String) As %String
{
    do ..Tally(date, .t)
    if (t("own") + t("prepared") + t("failed")) = 0 quit $select(ranAt = "": "The night shift has not run for this day yet.", 1: "The night shift found nothing to do.")
    set text = "While the desk was closed it did "_..Things(t("own"))_" itself"
    set text = text_$select(t("prepared") = 0: ".", t("waiting") = 0: " and prepared "_t("prepared")_" for a signature, all signed.", t("waiting") = t("prepared"): " and prepared "_t("prepared")_" for a signature.", 1: " and prepared "_t("prepared")_" for a signature: "_t("waiting")_" still wait"_$select(t("waiting") = 1: "s", 1: "")_".")
    if t("back") > 0 set text = text_" "_$select(t("back") = 1: "1 thing was", 1: t("back")_" things were")_" taken back."
    if t("failed") > 0 set text = text_" "_$select(t("failed") = 1: "1 thing", 1: t("failed")_" things")_" could not be done."
    quit text
}

ClassMethod Things(count As %Integer) As %String [ CodeMode = expression ]
{
$select(count = 0: "nothing", count = 1: "1 thing", 1: count_" things")
}

/// One line for the morning brief, the report and the event: "" when the night
/// has nothing in the journal
ClassMethod Line(date As %String = "") As %String
{
    if date = "" set date = ##class(AdventDesk.Config).Today()
    do ..Tally(date, .t)
    if (t("own") + t("prepared")) = 0 quit ""
    quit "Night shift: the desk did "_..Things(t("own"))_" itself"_$select(t("waiting") > 0: ", "_..Things(t("waiting"))_" wait"_$select(t("waiting") = 1: "s", 1: "")_" for a signature", t("prepared") > 0: ", everything it prepared is signed", 1: "")_"."
}

/// May POST /night/run run once more today (UTC)? Counts the call when it may.
ClassMethod MayRun() As %Boolean
{
    set day = +$ztimestamp
    if $get(^AdventDesk.Night("runs", day)) >= ..#DAILYRUNS quit 0
    set runs = $increment(^AdventDesk.Night("runs", day))
    // The counts of the days before are of no use any more
    set old = ""
    for {
        set old = $order(^AdventDesk.Night("runs", old))
        quit:(old="")||(old>=day)
        kill ^AdventDesk.Night("runs", old)
    }
    quit 1
}

}
