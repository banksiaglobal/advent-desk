/// Lot logic behind GET /lots/next (contest task 2), /lots, /items and /writeoff.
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
