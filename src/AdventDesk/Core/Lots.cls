/// Lot logic behind GET /lots/next (contest task 2), /lots, /items and /writeoff,
/// and behind POST /writeoff, the button that takes expired lots off the shelves.
/// A lot is one row of the SCO ProductInventory object. Every status is computed
/// against the application date, not the clock.
Class AdventDesk.Core.Lots
{

/// Status of one lot on its own: empty, expired, too-close or later.
/// "too-close" means the lot expires within the ship window and could not reach
/// a store in time. A lot without an expiration date never expires.
ClassMethod Status(quantity As %Numeric, expH As %Integer, todayH As %Integer, windowDays As %Integer) As %String
{
    if +quantity <= 0 quit "empty"
    if expH = "" quit "later"
    if expH < todayH quit "expired"
    if (expH - todayH) < windowDays quit "too-close"
    quit "later"
}

/// Short label for people: LOT-<item number>-<order by expiration>
ClassMethod LotCode(item As %String, rank As %Integer) As %String
{
    set number = $zstrip(item, "*E'N")
    if number = "" set number = item
    quit "LOT-"_number_"-"_$translate($justify(rank, 3), " ", "0")
}

/// Sorts the lots of one item by expiration date and decides which one to pack next:
/// the first in-stock lot that is not expired and not too close to ship.
/// rows is an array of {lotId, quantity, uom, expirationDate}. Returns
/// {lots: [Lot...], nextLotId, usableQuantity, skipped: {expired, tooCloseToShip, empty}}
/// in the shapes of api/openapi.yaml.
ClassMethod Classify(rows As %DynamicArray, item As %String, today As %String, windowDays As %Integer) As %DynamicObject
{
    set todayH = ##class(AdventDesk.Core.Dates).ToH(today)

    // Oldest first, lots without a date last, lot id breaks ties
    set iterator = rows.%GetIterator()
    while iterator.%GetNext(.index, .row) {
        set expH = ##class(AdventDesk.Core.Dates).ToH(row.expirationDate)
        set sorted($select(expH = "": 9999999, 1: expH), " "_row.lotId) = row
    }

    set lots = [], nextLotId = "", usable = 0, rank = 0
    set skipped("expired") = 0, skipped("too-close") = 0, skipped("empty") = 0
    set sortKey = ""
    for {
        set sortKey = $order(sorted(sortKey))
        quit:sortKey=""
        set id = ""
        for {
            set id = $order(sorted(sortKey, id), 1, row)
            quit:id=""
            set rank = rank + 1
            set expH = $select(sortKey = 9999999: "", 1: sortKey)
            set status = ..Status(row.quantity, expH, todayH, windowDays)
            if status = "later" {
                set usable = usable + row.quantity
                if nextLotId = "" set nextLotId = row.lotId, status = "pack-next"
            } else {
                set skipped(status) = skipped(status) + 1
            }

            set lot = {"lotId": (row.lotId), "lotCode": (..LotCode(item, rank))}
            do lot.%Set("quantity", +row.quantity, "number")
            set lot.uom = $select(row.uom = "": "Each", 1: row.uom)
            if expH = "" {
                do lot.%Set("expirationDate", "", "null")
                do lot.%Set("daysLeft", "", "null")
            } else {
                set lot.expirationDate = ##class(AdventDesk.Core.Dates).ToISO(expH)
                do lot.%Set("daysLeft", expH - todayH, "number")
            }
            set lot.status = status
            do lots.%Push(lot)
        }
    }

    set result = {"lots": (lots)}
    do result.%Set("nextLotId", nextLotId, $select(nextLotId = "": "null", 1: "string"))
    do result.%Set("usableQuantity", usable, "number")
    set result.skipped = {}
    do result.skipped.%Set("expired", skipped("expired"), "number")
    do result.skipped.%Set("tooCloseToShip", skipped("too-close"), "number")
    do result.skipped.%Set("empty", skipped("empty"), "number")
    quit result
}

/// Reads the lots of an item at a location from SC_Data.ProductInventory
ClassMethod Rows(item As %String, location As %String) As %DynamicArray
{
    set rows = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, quantity, quantityUom, expirationDate FROM SC_Data.ProductInventory WHERE productId = ? AND siteLocationId = ?", item, location)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set row = {"lotId": (rs.%Get("uid")), "uom": (rs.%Get("quantityUom"))}
        do row.%Set("quantity", +rs.%Get("quantity"), "number")
        set row.expirationDate = ##class(AdventDesk.Core.Dates).ToISO(##class(AdventDesk.Core.Dates).ToH(rs.%Get("expirationDate")))
        do rows.%Push(row)
    }
    quit rows
}

/// Classified lots of an item against the application date and the configured ship window
ClassMethod ForItem(item As %String, location As %String = "") As %DynamicObject
{
    if location = "" set location = ##class(AdventDesk.Config).WarehouseId()
    quit ..Classify(..Rows(item, location), item, ##class(AdventDesk.Config).Today(), ##class(AdventDesk.Config).ShipWindowDays())
}

/// Expired lots that are still on the shelves, oldest first: an array of
/// {lotId, lotCode, item, itemName, quantity, uom, expirationDate, daysAgo}
ClassMethod Expired() As %DynamicArray
{
    set count = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Product WHERE type = 'Part' ORDER BY uid")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set item = rs.%Get("uid")
        set classified = ..ForItem(item)
        set iterator = classified.lots.%GetIterator()
        while iterator.%GetNext(.index, .lot) {
            continue:lot.status'="expired"
            set row = {"lotId": (lot.lotId), "lotCode": (lot.lotCode), "item": (item), "itemName": (rs.%Get("name"))}
            do row.%Set("quantity", lot.quantity, "number")
            set row.uom = lot.uom
            set row.expirationDate = lot.expirationDate
            do row.%Set("daysAgo", -lot.daysLeft, "number")
            set sorted(lot.expirationDate, $increment(count)) = row
        }
    }

    set lots = [], date = ""
    for {
        set date = $order(sorted(date))
        quit:date=""
        set n = ""
        for {
            set n = $order(sorted(date, n), 1, row)
            quit:n=""
            do lots.%Push(row)
        }
    }
    quit lots
}

/// Writes expired lots off: the quantity of each lot becomes 0 in
/// SC_Data.ProductInventory and the lot is recorded in AdventDesk_Data.WriteOff.
/// Nothing is deleted. lotIds is an array of lot ids, "" for every expired lot on
/// the shelves. Only an expired lot with stock can be written off: when lotIds
/// names anything else, nothing changes and rejected lists those ids.
/// done is what was written off, in the shape of Expired().
ClassMethod WriteOff(lotIds As %DynamicArray = "", by As %String = "", Output done As %DynamicArray, Output rejected As %DynamicArray) As %Status
{
    set done = [], rejected = []
    set sc = $$$OK, started = 0
    try {
        set expired = ..Expired()
        set iterator = expired.%GetIterator()
        while iterator.%GetNext(.index, .row) {
            set known($zconvert(row.lotId, "U")) = 1
        }
        if $isobject(lotIds) {
            set iterator = lotIds.%GetIterator()
            while iterator.%GetNext(.index, .id) {
                if $isobject(id) || (id = "") || '$data(known($zconvert(id, "U"))) {
                    do rejected.%Push($select($isobject(id): "(not a lot id)", 1: id))
                } else {
                    set chosen($zconvert(id, "U")) = 1
                }
            }
            if rejected.%Size() > 0 quit
        }

        set today = ##class(AdventDesk.Config).Today(), now = $zdatetime($ztimestamp, 3, 1)
        tstart
        set started = 1
        set iterator = expired.%GetIterator()
        while iterator.%GetNext(.index, .row) {
            if $isobject(lotIds) && '$data(chosen($zconvert(row.lotId, "U"))) continue

            // The lot as it is now, under a lock: the quantity may have changed since it was listed
            set quantity = 0
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM SC_Data.ProductInventory WHERE uid = ?", row.lotId)
            if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
            while rs.%Next() {
                set lot = ##class(SC.Data.ProductInventory).%OpenId(rs.%Get("ID"), 4, .openSc)
                $$$ThrowOnError(openSc)
                set quantity = quantity + lot.quantity
                set lot.quantity = 0
                $$$ThrowOnError(lot.%Save())
            }
            continue:quantity'>0

            set entry = ##class(AdventDesk.Data.WriteOff).%New()
            set entry.lotId = row.lotId, entry.lotCode = row.lotCode
            set entry.item = row.item, entry.itemName = row.itemName
            set entry.quantity = quantity, entry.uom = row.uom
            set entry.expirationDate = row.expirationDate
            set entry.writtenOffOn = today, entry.writtenOffAt = now, entry.writtenOffBy = by
            $$$ThrowOnError(entry.%Save())

            do row.%Set("quantity", quantity, "number")
            do done.%Push(row)
        }
        tcommit
        set started = 0
    } catch ex {
        set sc = ex.AsStatus()
        if started trollback 1
        set done = []
    }
    quit sc
}

/// The lot to pack next for an item, "" when nothing is shippable
ClassMethod Next(item As %String, location As %String = "") As %DynamicObject
{
    set classified = ..ForItem(item, location)
    set iterator = classified.lots.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        if lot.status = "pack-next" return lot
    }
    quit ""
}

}
