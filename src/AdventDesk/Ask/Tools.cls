/// What a question to the desk may read: the answers of the desk's own operations,
/// taken inside the process, not over HTTP. Every tool only reads. The language
/// model calls them by name (AdventDesk.Ask.Model), the answers without a model
/// are put together from the same bodies (AdventDesk.Ask.Template).
/// While a question is answered the tools note in %AdventDeskAsk what was read
/// ("source") and which screens the names in the answers lead to ("entity"):
/// the answer of POST /ask shows the first as sources and makes links of the second.
Class AdventDesk.Ask.Tools
{

/// The longest result a tool hands to the model, in characters. A longer one is
/// answered with an error that asks for a narrower question: nothing is cut off.
Parameter MAXRESULT = 60000;

/// The tools as the Messages API takes them: name, description, input_schema
ClassMethod Definitions() As %DynamicArray
{
    set tools = []
    do tools.%Push(..Tool("today", "The Today screen: the numbers of the morning with their status, and the to-do list in the order Sam should work in, each line with what it is worth in gift baskets and revenue. Call it for questions about what to do first, what matters most today or how the day looks."))
    do tools.%Push(..Tool("suppliers", "Every supplier with its on-time record, in the last 7 days and overall, the trucks it has on the road, how many of them are past the committed date and how many the late-delivery model calls likely late. Call it to compare suppliers or to find which one a question means."))
    do tools.%Push(..Tool("supplier_call_sheet", "One supplier before a phone call: its trucks on the road with what each brings, the committed date, the chance of a late arrival, how many days late each can be and still arrive by the horizon, what each costs in baskets and revenue if it is not here by then, the figure for all its trucks together, and what the supplier promised on the phone. Call it for any question about one supplier or its trucks.", {"supplier": {"type": "string", "description": "The supplier: its id as SUP-0001, or its name or part of it as North Pole"}}, ["supplier"]))
    do tools.%Push(..Tool("shipment_delay", "One truck on the road: what it costs in gift baskets and revenue when it is 1, 2 or 3 days late, or the number of days given, and when it does not arrive by the horizon at all. Take the shipment id from supplier_call_sheet, inbound_shipments or basket.", {"shipment": {"type": "string", "description": "The id of the shipment, as the other tools give it"}, "days": {"type": "integer", "description": "A delay in whole days, 1 to 60. Without it the answer has 1, 2 and 3 days"}}, ["shipment"]))
    do tools.%Push(..Tool("inbound_shipments", "The trucks on the road, soonest first: supplier, committed date, whether it is past due, the chance of a late arrival and what each brings. All of them, or those of one supplier, or those that bring one part.", {"supplier": {"type": "string", "description": "Only this supplier: id or name"}, "item": {"type": "string", "description": "Only trucks that bring this part: id as PART008, or its name or part of it as Santas"}}))
    do tools.%Push(..Tool("baskets", "Every gift basket of the plan to the horizon: how many the stores ordered, how many the shelf builds today, how many with the trucks on the road, how many are short, and the part that limits it. Call it for questions about baskets at risk."))
    do tools.%Push(..Tool("basket", "One gift basket: demand, what the shelf and the trucks build, what is short, the verdict of the desk in a sentence, every part of its recipe with what the plan needs, what is on the shelf and on the road, and the trucks that bring the limiting part.", {"basket": {"type": "string", "description": "The basket: its id as PROD003, or its name or part of it as Chocolate Deluxe"}}, ["basket"]))
    do tools.%Push(..Tool("items", "Every part the warehouse stocks: id, name, category, how many lots and how many units can still ship. Call it to find the id of a part a question names."))
    do tools.%Push(..Tool("lots", "The lots of one part with quantity, expiration date and status (pack-next, ok, too-close to ship, expired), the lot to pack next, and the baskets that use the part.", {"item": {"type": "string", "description": "The part: its id as PART008, or its name or part of it as Santas"}}, ["item"]))
    do tools.%Push(..Tool("alerts", "The alerts of the desk, the unread and most severe first: likely late trucks, lots that can no longer ship, damp days ahead, broken promises, each with its price. Call it for questions about what is new or what the desk warns about.", {"unread": {"type": "boolean", "description": "true for the unread alerts only"}}))
    do tools.%Push(..Tool("supplier_promises", "What one supplier promised on the phone about its trucks and how each promise ended: kept, broken or still open, with its record.", {"supplier": {"type": "string", "description": "The supplier: id or name"}}, ["supplier"]))
    do tools.%Push(..Tool("humidity_forecast", "The humidity forecast for the warehouse for the next days, the threshold of the desk, which days are above it and the soft goods that go stale first."))
    quit tools
}

ClassMethod Tool(name As %String, description As %String, properties As %DynamicObject = "", required As %DynamicArray = "") As %DynamicObject [ Private ]
{
    set schema = {"type": "object", "properties": ($select($isobject(properties): properties, 1: {})), "additionalProperties": false}
    if $isobject(required) set schema.required = required
    quit {"name": (name), "description": (description), "input_schema": (schema)}
}

/// Forgets what the tools noted for the last question
ClassMethod Begin()
{
    kill %AdventDeskAsk
}

/// Runs a tool for the model. Returns JSON: {"ok": true, "result": {...}} or
/// {"ok": false, "error": "what to tell the model"}. Never throws.
ClassMethod Run(name As %String, inputJson As %String = "") As %String
{
    set answer = {}
    try {
        set input = ""
        if inputJson '= "" set input = ##class(%DynamicAbstractObject).%FromJSON(inputJson)
        if '$isobject(input) || 'input.%IsA("%DynamicObject") set input = {}
        set result = ..Read(name, input, .error)
        if error = "" {
            set text = result.%ToJSON()
            if $length(text) > ..#MAXRESULT set error = "The answer of "_name_" is too long to read at once. Ask for less: one supplier, one part or one basket."
        }
        if error = "" {
            do answer.%Set("ok", 1, "boolean")
            set answer.result = result
            // Kept for the check of the numbers of the answer (AdventDesk.Ask.Model)
            set %AdventDeskAsk("read", $increment(%AdventDeskAsk("read"))) = text
        } else {
            do answer.%Set("ok", 0, "boolean")
            set answer.error = error
        }
    } catch ex {
        set answer = {"error": "The desk could not read that."}
        do answer.%Set("ok", 0, "boolean")
    }
    quit answer.%ToJSON()
}

/// The result of a tool, or error: what is wrong with the call, in words for the model
ClassMethod Read(name As %String, input As %DynamicObject, Output error As %String) As %DynamicObject
{
    set error = ""
    if name = "today" quit ..Today()
    if name = "suppliers" quit ..Suppliers()
    if name = "baskets" quit ..Baskets()
    if name = "items" quit ..Items()
    if name = "humidity_forecast" quit ..Humidity()
    if name = "alerts" quit ..Alerts(input.%Get("unread") = 1)

    if (name = "supplier_call_sheet") || (name = "supplier_promises") {
        if '..Supplier(..Text(input, "supplier"), .id, .label, .error) quit ""
        quit $select(name = "supplier_call_sheet": ..CallSheet(id), 1: ..Promises(id))
    }
    if name = "basket" {
        if '..Basket(..Text(input, "basket"), .id, .label, .error) quit ""
        quit ..BasketDetail(id)
    }
    if name = "lots" {
        if '..Item(..Text(input, "item"), .id, .label, .error) quit ""
        quit ..Lots(id, label)
    }
    if name = "inbound_shipments" {
        set (supplier, item) = ""
        if (..Text(input, "supplier") '= "") && '..Supplier(..Text(input, "supplier"), .supplier, .label, .error) quit ""
        if (..Text(input, "item") '= "") && '..Item(..Text(input, "item"), .item, .label, .error) quit ""
        quit ..Inbound(supplier, item)
    }
    if name = "shipment_delay" {
        set shipment = ..Text(input, "shipment"), days = input.%Get("days")
        if shipment = "" set error = "shipment_delay needs the id of a shipment, as supplier_call_sheet gives it."  quit ""
        if (days '= "") && ((input.%GetTypeOf("days") '= "number") || (days '? 1.2N) || (days < 1) || (days > ##class(AdventDesk.API.Shipments).#MAXDELAYDAYS)) set error = "days is a delay in whole days, from 1 to "_##class(AdventDesk.API.Shipments).#MAXDELAYDAYS_"."  quit ""
        quit ..Delay(shipment, days, .error)
    }
    set error = "No tool '"_name_"'."
    quit ""
}

/// A string argument of a tool, trimmed; "" when it is missing or not a string
ClassMethod Text(input As %DynamicObject, name As %String) As %String [ Private ]
{
    if input.%GetTypeOf(name) '= "string" quit ""
    quit $extract($zstrip(input.%Get(name), "<>W"), 1, 200)
}

ClassMethod Today() As %DynamicObject
{
    set body = ##class(AdventDesk.API.Today).Body()
    do ..Source("GET /today")
    // A to-do line is about a supplier, a basket or a part: "Call North Pole
    // Confections" makes the name of the supplier lead to its screen
    set iterator = body.todos.%GetIterator()
    while iterator.%GetNext(, .todo) {
        if '$isobject(todo.params) continue
        if todo.params.supplier '= "" do ..Entity(..NameOf(..SupplierNames(), todo.params.supplier), todo.target, todo.params)
        if todo.params.basket '= "" do ..Entity(..NameOf(..BasketNames(), todo.params.basket), todo.target, todo.params)
        if todo.params.item '= "" do ..Entity(..NameOf(..ItemNames(), todo.params.item), todo.target, todo.params)
        do ..Screen(todo.target)
    }
    // How a coupon was computed is for the screen: an answer in a sentence or two
    // has no room for it, and it would be read, and paid for, with every question
    set iterator = body.coupons.%GetIterator()
    while iterator.%GetNext(, .coupon) {
        do coupon.%Remove("how")
    }
    quit ..Lean(body)
}

ClassMethod Suppliers() As %DynamicObject
{
    set body = ##class(AdventDesk.API.Suppliers).ListBody()
    do ..Source("GET /suppliers")
    set iterator = body.suppliers.%GetIterator()
    while iterator.%GetNext(, .supplier) {
        do ..Entity(supplier.name, "suppliers", {"supplier": (supplier.id)})
    }
    quit body
}

ClassMethod CallSheet(id As %String) As %DynamicObject
{
    set body = ##class(AdventDesk.API.Promises).CallSheetBody(id)
    do ..Source("GET /suppliers/{id}/call-sheet", {"id": (id)})
    do ..Entity(body.supplier.name, "suppliers", {"supplier": (id)})
    quit ..Lean(body)
}

ClassMethod Promises(id As %String) As %DynamicObject
{
    set body = ##class(AdventDesk.API.Promises).ListBody(id)
    do ..Source("GET /suppliers/{id}/promises", {"id": (id)})
    do ..Entity(body.supplier.name, "suppliers", {"supplier": (id)})
    quit ..Lean(body)
}

ClassMethod Delay(shipment As %String, days As %String, Output error As %String) As %DynamicObject
{
    set error = ""
    set body = ##class(AdventDesk.API.Shipments).DelayBody(shipment, days)
    if '$isobject(body) {
        set error = "Shipment '"_shipment_"' is not on the road. Take the id of a truck from supplier_call_sheet or inbound_shipments."
        quit ""
    }
    set params = {"id": (body.shipment.id)}
    if days '= "" do params.%Set("days", +days, "number")
    do ..Source("GET /shipments/{id}/delay", params)
    do ..Entity(body.shipment.supplierName, "suppliers", {"supplier": (body.shipment.supplierId), "shipment": (body.shipment.id)})
    quit ..Lean(body)
}

ClassMethod Inbound(supplier As %String = "", item As %String = "") As %DynamicObject
{
    set body = ##class(AdventDesk.API.Shipments).InboundBody(supplier, item)
    set params = {}
    if supplier '= "" set params.supplier = supplier
    if item '= "" set params.item = item
    do ..Source("GET /shipments/inbound", params)
    // The model behind the chance and the moment of each scoring are not for an answer
    do body.%Remove("model")
    set iterator = body.shipments.%GetIterator()
    while iterator.%GetNext(, .shipment) {
        do shipment.%Remove("scoredAt")
        do shipment.%Remove("purchaseOrders")
        do ..Entity(shipment.supplierName, "suppliers", {"supplier": (shipment.supplierId)})
    }
    quit body
}

ClassMethod Baskets() As %DynamicObject
{
    set body = ##class(AdventDesk.API.Baskets).ListBody()
    do ..Source("GET /baskets")
    set iterator = body.baskets.%GetIterator()
    while iterator.%GetNext(, .basket) {
        do ..Entity(basket.name, "baskets", {"basket": (basket.id)})
        if basket.limitingItem '= "" do ..Entity(basket.limitingItemName, "lots", {"item": (basket.limitingItem)})
    }
    quit body
}

ClassMethod BasketDetail(id As %String) As %DynamicObject
{
    set body = ##class(AdventDesk.API.Baskets).DetailBody(id)
    do ..Source("GET /baskets/{id}", {"id": (body.id)})
    do ..Entity(body.name, "baskets", {"basket": (body.id)})
    set iterator = body.parts.%GetIterator()
    while iterator.%GetNext(, .part) {
        do ..Entity(part.itemName, "lots", {"item": (part.item)})
    }
    set iterator = body.trucks.%GetIterator()
    while iterator.%GetNext(, .truck) {
        do ..Entity(truck.supplierName, "suppliers", {"supplier": (truck.supplierId)})
    }
    quit body
}

ClassMethod Items() As %DynamicObject
{
    set items = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name, productCategory FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
    while rs.%Next() {
        set classified = ##class(AdventDesk.Core.Lots).ForItem(rs.%Get("uid"))
        set item = {"id": (rs.%Get("uid")), "name": (rs.%Get("name")), "category": (rs.%Get("productCategory"))}
        do item.%Set("lots", classified.lots.%Size(), "number")
        do item.%Set("usableQuantity", classified.usableQuantity, "number")
        do items.%Push(item)
        do ..Entity(item.name, "lots", {"item": (item.id)})
    }
    do ..Source("GET /items")
    quit {"items": (items)}
}

/// The lots of a part, as GET /lots?item= and GET /lots/next?item= show them
ClassMethod Lots(item As %String, itemName As %String) As %DynamicObject
{
    set classified = ##class(AdventDesk.Core.Lots).ForItem(item)
    set body = ##class(AdventDesk.API.Lots).Header(item, itemName)
    do body.%Set("nextLotId", classified.nextLotId, $select(classified.nextLotId = "": "null", 1: "string"))
    do body.%Set("usableQuantity", classified.usableQuantity, "number")
    set body.usedInBaskets = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT b.productId, p.name, b.quantity FROM SC_Data.BOM b LEFT JOIN SC_Data.Product p ON p.uid = b.productId WHERE b.itemId = ? ORDER BY b.productId", item)
    while rs.%Next() {
        set basket = {"productId": (rs.%Get("productId")), "name": (rs.%Get("name"))}
        do basket.%Set("quantityPerBasket", +rs.%Get("quantity"), "number")
        do body.usedInBaskets.%Push(basket)
        do ..Entity(basket.name, "baskets", {"basket": (basket.productId)})
    }
    set body.lots = classified.lots
    do ..Source("GET /lots", {"item": (item)})
    do ..Entity(itemName, "lots", {"item": (item)})
    quit body
}

ClassMethod Alerts(unread As %Boolean = 0) As %DynamicObject
{
    set body = ##class(AdventDesk.API.Alerts).ListBody(unread, "", 30)
    set params = {}
    if unread do params.%Set("unread", 1, "boolean")
    do ..Source("GET /alerts", params)
    set iterator = body.alerts.%GetIterator()
    while iterator.%GetNext(, .alert) {
        // How it was delivered and when it was read say nothing about the warehouse
        do alert.%Remove("delivery")
        do alert.%Remove("readAt")
        do alert.%Remove("at")
        // The supplier or the part of an alert leads where the alert does: to the truck, to the lots
        if $isobject(alert.params) && (alert.params.supplier '= "") do ..Entity(..NameOf(..SupplierNames(), alert.params.supplier), alert.target, alert.params)
        if $isobject(alert.params) && (alert.params.item '= "") do ..Entity(..NameOf(..ItemNames(), alert.params.item), alert.target, alert.params)
        do ..Screen(alert.target)
    }
    quit ..Lean(body)
}

ClassMethod Humidity() As %DynamicObject
{
    do ..Source("GET /humidity")
    do ..Screen("humidity")
    quit ##class(AdventDesk.API.Humidity).ForecastBody()
}

/// An operation of the desk that was read for the question
ClassMethod Source(operation As %String, params As %DynamicObject = "")
{
    if '$isobject(params) set params = {}
    set key = operation_" "_params.%ToJSON()
    if $data(%AdventDeskAsk("sourceKey", key)) quit
    set %AdventDeskAsk("sourceKey", key) = ""
    set %AdventDeskAsk("source", $increment(%AdventDeskAsk("source"))) = $listbuild(operation, params.%ToJSON())
}

/// A name an answer may use, and the screen it leads to. The first screen noted
/// for a name is kept.
ClassMethod Entity(label As %String, target As %String, params As %DynamicObject = "")
{
    if (label = "") || (target = "") quit
    if '$isobject(params) set params = {}
    set key = $zconvert(label, "U")
    if $data(%AdventDeskAsk("entityKey", key)) quit
    set %AdventDeskAsk("entityKey", key) = ""
    set %AdventDeskAsk("entity", $increment(%AdventDeskAsk("entity"))) = $listbuild(label, target, params.%ToJSON())
}

/// The screens that have no supplier, basket or part to go by lead from their own
/// word: an answer that speaks of humidity opens the humidity screen
ClassMethod Screen(target As %String)
{
    if target = "humidity" do ..Entity("Humidity", "humidity")
    if target = "writeoff" do ..Entity("Expired lots", "writeoff")
}

/// The sources noted so far, as the answer of POST /ask shows them
ClassMethod Sources() As %DynamicArray
{
    set sources = []
    for n = 1:1:+$get(%AdventDeskAsk("source")) {
        set row = %AdventDeskAsk("source", n)
        do sources.%Push({"operation": ($list(row, 1)), "params": (##class(%DynamicAbstractObject).%FromJSON($list(row, 2)))})
    }
    quit sources
}

/// The names noted so far: [{"label": ..., "target": ..., "params": {...}}]
ClassMethod Entities() As %DynamicArray
{
    set entities = []
    for n = 1:1:+$get(%AdventDeskAsk("entity")) {
        set row = %AdventDeskAsk("entity", n)
        do entities.%Push({"label": ($list(row, 1)), "target": ($list(row, 2)), "params": (##class(%DynamicAbstractObject).%FromJSON($list(row, 3)))})
    }
    quit entities
}

/// The body without what only a screen needs: "how" and "explain" of an impact
/// are the rows behind the figure, long and of no use in a sentence
ClassMethod Lean(value As %DynamicAbstractObject) As %DynamicAbstractObject
{
    if '$isobject(value) quit value
    if value.%IsA("%DynamicObject") && value.%IsDefined("display") && value.%IsDefined("summary") {
        do value.%Remove("how")
        do value.%Remove("explain")
    }
    set iterator = value.%GetIterator()
    while iterator.%GetNext(.key, .child) {
        if $isobject(child) do ..Lean(child)
    }
    quit value
}

/// The supplier a tool was given: an id, or a name or part of one.
/// error says what is wrong when there is none or more than one.
ClassMethod Supplier(text As %String, Output id As %String, Output label As %String, Output error As %String) As %Boolean
{
    quit ..Named("supplier", text, "SELECT uid, name FROM SC_Data.Supplier ORDER BY uid", .id, .label, .error)
}

ClassMethod Basket(text As %String, Output id As %String, Output label As %String, Output error As %String) As %Boolean
{
    quit ..Named("basket", text, "SELECT uid, name FROM SC_Data.Product WHERE type = 'Product' ORDER BY uid", .id, .label, .error)
}

ClassMethod Item(text As %String, Output id As %String, Output label As %String, Output error As %String) As %Boolean
{
    quit ..Named("part", text, "SELECT uid, name FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid", .id, .label, .error)
}

ClassMethod Named(kind As %String, text As %String, sql As %String, Output id As %String, Output label As %String, Output error As %String) As %Boolean [ Private ]
{
    set (id, label, error) = ""
    if text = "" set error = "Name the "_kind_": its id or its name."  quit 0
    set names = ..Names(sql)
    set found = ##class(AdventDesk.Ask.Words).Mention(text, names.%ToJSON(), 1)
    if found = "" {
        set known = "", iterator = names.%GetIterator()
        while iterator.%GetNext(, .row) {
            set known = known_$select(known = "": "", 1: ", ")_row.name_" ("_row.id_")"
        }
        set error = "No "_kind_" '"_text_"', or more than one. The "_kind_"s are: "_known_"."
        quit 0
    }
    set iterator = names.%GetIterator()
    while iterator.%GetNext(, .row) {
        if row.id = found set id = row.id, label = row.name
    }
    quit 1
}

/// [{"id": ..., "name": ...}] of a query that returns uid and name
ClassMethod Names(sql As %String) As %DynamicArray
{
    set names = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        do names.%Push({"id": (rs.%Get("uid")), "name": (rs.%Get("name"))})
    }
    quit names
}

/// The name of an id in a list of Names(), "" when it is not there
ClassMethod NameOf(names As %DynamicArray, id As %String) As %String
{
    set name = "", iterator = names.%GetIterator()
    while iterator.%GetNext(, .row) {
        if $zconvert(row.id, "U") = $zconvert(id, "U") set name = row.name
    }
    quit name
}

ClassMethod SupplierNames() As %DynamicArray
{
    quit ..Names("SELECT uid, name FROM SC_Data.Supplier ORDER BY uid")
}

ClassMethod BasketNames() As %DynamicArray
{
    quit ..Names("SELECT uid, name FROM SC_Data.Product WHERE type = 'Product' ORDER BY uid")
}

ClassMethod ItemNames() As %DynamicArray
{
    quit ..Names("SELECT uid, name FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
}

}
