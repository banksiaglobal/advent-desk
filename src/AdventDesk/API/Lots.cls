/// GET /items, /lots/next, /lots and /writeoff. The logic is in AdventDesk.Core.Lots.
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
    set today = ##class(AdventDesk.Config).Today()
    set count = 0, total = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
    while rs.%Next() {
        set item = rs.%Get("uid")
        set classified = ##class(AdventDesk.Core.Lots).ForItem(item)
        set iterator = classified.lots.%GetIterator()
        while iterator.%GetNext(.index, .lot) {
            continue:lot.status'="expired"
            set row = {"lotId": (lot.lotId), "lotCode": (lot.lotCode), "item": (item), "itemName": (rs.%Get("name"))}
            do row.%Set("quantity", lot.quantity, "number")
            set row.uom = lot.uom
            set row.expirationDate = lot.expirationDate
            do row.%Set("daysAgo", -lot.daysLeft, "number")
            set sorted(lot.expirationDate, $increment(count)) = row
            set total = total + lot.quantity
        }
    }

    set body = {"today": (today)}
    do body.%Set("lotCount", count, "number")
    do body.%Set("totalQuantity", total, "number")
    set body.lots = []
    set date = ""
    for {
        set date = $order(sorted(date))
        quit:date=""
        set n = ""
        for {
            set n = $order(sorted(date, n), 1, row)
            quit:n=""
            do body.lots.%Push(row)
        }
    }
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
