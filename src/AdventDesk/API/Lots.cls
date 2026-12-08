/// GET /items, /lots/next, /lots and /writeoff, POST /writeoff. The logic is in AdventDesk.Core.Lots.
Class AdventDesk.API.Lots Extends AdventDesk.API.Base
{

/// GET /items: the parts kept in the warehouse, for the picker
ClassMethod Items() As %Status
{
    set items = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name, productCategory FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
    while rs.%Next() {
        set classified = ##class(AdventDesk.Core.Lots).ForItem(rs.%Get("uid"))
        set item = {"id": (rs.%Get("uid")), "name": (rs.%Get("name")), "category": (rs.%Get("productCategory"))}
        do item.%Set("lots", classified.lots.%Size(), "number")
        do item.%Set("usableQuantity", classified.usableQuantity, "number")
        do items.%Push(item)
    }
    quit ..Send({"items": (items)})
}

/// GET /lots/next?item=: the lot to pack next (contest task 2)
ClassMethod Next() As %Status
{
    if '..ReadItem(.item, .itemName, .location, .sc) quit sc
    set classified = ##class(AdventDesk.Core.Lots).ForItem(item, location)

    set body = ..Header(item, itemName)
    set next = ""
    set iterator = classified.lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        if lot.status = "pack-next" set next = lot quit
    }
    if $isobject(next) {
        set body.lot = next
    } else {
        do body.%Set("lot", "", "null")
        set body.reason = $select(classified.lots.%Size() = 0: "no lots in stock", 1: "no eligible lot")
    }
    set body.skipped = classified.skipped
    quit ..Send(body)
}

/// GET /lots?item=: every lot of the item with its status
ClassMethod List() As %Status
{
    if '..ReadItem(.item, .itemName, .location, .sc) quit sc
    set classified = ##class(AdventDesk.Core.Lots).ForItem(item, location)

    set body = ..Header(item, itemName)
    do body.%Set("nextLotId", classified.nextLotId, $select(classified.nextLotId = "": "null", 1: "string"))
    do body.%Set("usableQuantity", classified.usableQuantity, "number")

    do body.%Set("reorderPoint", "", "null")
    do body.%Set("upperThreshold", "", "null")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT quantityLowerThreshold, quantityUpperThreshold FROM SC_Data.InventoryThreshold WHERE productId = ? AND siteLocationId = ?", item, location)
    if rs.%Next() {
        if rs.%Get("quantityLowerThreshold") '= "" do body.%Set("reorderPoint", +rs.%Get("quantityLowerThreshold"), "number")
        if rs.%Get("quantityUpperThreshold") '= "" do body.%Set("upperThreshold", +rs.%Get("quantityUpperThreshold"), "number")
    }

    set body.usedInBaskets = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT b.productId, p.name, b.quantity FROM SC_Data.BOM b LEFT JOIN SC_Data.Product p ON p.uid = b.productId WHERE b.itemId = ? ORDER BY b.productId", item)
    while rs.%Next() {
        set basket = {"productId": (rs.%Get("productId")), "name": (rs.%Get("name"))}
        do basket.%Set("quantityPerBasket", +rs.%Get("quantity"), "number")
        do body.usedInBaskets.%Push(basket)
    }

    set body.lots = classified.lots
    quit ..Send(body)
}

/// GET /writeoff: expired lots that are still on the shelves, oldest first
ClassMethod Writeoff() As %Status
{
    quit ..Send(..WriteoffBody())
}

ClassMethod WriteoffBody() As %DynamicObject
{
    set body = ..Totals(##class(AdventDesk.Core.Lots).Expired())
    do ##class(AdventDesk.Data.WriteOff).Totals(.lots, .quantity)
    set body.writtenOff = {}
    do body.writtenOff.%Set("lotCount", lots, "number")
    do body.writtenOff.%Set("totalQuantity", quantity, "number")
    quit body
}

/// POST /writeoff: Sam takes expired lots off the shelves. Without a body, every
/// expired lot; with {"lotIds": [...]}, only those. Nothing is written off by itself.
ClassMethod WriteoffPost() As %Status
{
    set lotIds = ""
    set content = %request.Content
    if $isobject(content) set content = content.Read(1000000)
    if $zstrip(content, "<>W") '= "" {
        try {
            set request = {}.%FromJSON(content)
        } catch ex {
            set request = ""
        }
        if '$isobject(request) || 'request.%IsA("%DynamicObject") quit ..BadRequest("The body must be a JSON object, or empty to write off every expired lot.")
        if request.%IsDefined("lotIds") {
            set lotIds = request.lotIds
            if '$isobject(lotIds) || 'lotIds.%IsA("%DynamicArray") quit ..BadRequest("'lotIds' must be an array of lot ids.")
            if lotIds.%Size() = 0 quit ..BadRequest("'lotIds' is empty. Leave it out to write off every expired lot.")
        }
    }

    set sc = ##class(AdventDesk.Core.Lots).WriteOff(lotIds, $username, .done, .rejected)
    if $$$ISERR(sc) quit sc
    if rejected.%Size() > 0 {
        set list = ""
        set iterator = rejected.%GetIterator()
        while iterator.%GetNext(.index, .id) {
            set list = list_$select(list = "": "", 1: ", ")_id
        }
        quit ..BadRequest("Nothing was written off. Not expired lots with stock: "_list)
    }

    // The lot cube learns about it now, so the KPI numbers of the Today screen agree with this answer
    if done.%Size() > 0 {
        do ##class(AdventDesk.Events.Log).WrittenOff(done)
        do ##class(AdventDesk.Analytics.Kpi).SynchronizeLots()
        // and SCO closes the issues of the lots that are off the shelves
        do ##class(AdventDesk.Issues.UpdateService).Ask("write-off of "_done.%Size()_" lot(s)")
    }

    set body = ..Totals(done)
    set left = ..Totals(##class(AdventDesk.Core.Lots).Expired())
    set body.remaining = {}
    do body.remaining.%Set("lotCount", left.lotCount, "number")
    do body.remaining.%Set("totalQuantity", left.totalQuantity, "number")
    quit ..Send(body)
}

/// {today, lotCount, totalQuantity, lots} over an array of lots
ClassMethod Totals(lots As %DynamicArray) As %DynamicObject
{
    set total = 0
    set iterator = lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        set total = total + lot.quantity
    }
    set body = {"today": (##class(AdventDesk.Config).Today())}
    do body.%Set("lotCount", lots.%Size(), "number")
    do body.%Set("totalQuantity", total, "number")
    set body.lots = lots
    quit body
}

/// Reads and checks the "item" and "location" query parameters. Returns 0 after
/// answering 400 or 404 itself, with the status to return in sc.
ClassMethod ReadItem(Output item As %String, Output itemName As %String, Output location As %String, Output sc As %Status) As %Boolean
{
    set sc = $$$OK, itemName = ""
    set item = $get(%request.Data("item", 1))
    set location = $get(%request.Data("location", 1))
    if location = "" set location = ##class(AdventDesk.Config).WarehouseId()
    if item = "" {
        set sc = ..BadRequest("Query parameter 'item' is required.")
        quit 0
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product WHERE uid = ?", item)
    if 'rs.%Next() {
        set sc = ..NotFound("Item '"_item_"' does not exist.")
        quit 0
    }
    set item = rs.%Get("uid"), itemName = rs.%Get("name")
    quit 1
}

ClassMethod Header(item As %String, itemName As %String) As %DynamicObject
{
    set body = {"item": (item), "itemName": (itemName), "today": (##class(AdventDesk.Config).Today())}
    do body.%Set("shipWindowDays", ##class(AdventDesk.Config).ShipWindowDays(), "number")
    quit body
}

}
