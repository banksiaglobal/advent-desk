/// Baskets at risk before Christmas Eve: can the warehouse build what the stores
/// will ask for? Everything is read from the SCO data model and counted against
/// the application date:
///   demand    the demand plan (SC_Data.DemandPlan) of every day from today to the
///             horizon, which is Christmas Eve in the weeks before it
///   recipe    the bill of materials (SC_Data.BOM)
///   shelf     the lots the next-lot rule would ship (AdventDesk.Core.Lots): in stock,
///             not expired and not too close to their expiration
///   road      the supply shipments that are shipped and not delivered yet
/// A part that several baskets use is divided between them in proportion to what
/// each needs, so no basket is counted as built from parts another one needs too.
/// A basket is "covered" when the shelf is enough, "trucks" when it is enough only
/// together with every shipment on the road, and "short" when even that is not enough.
Class AdventDesk.Core.Baskets
{

/// Christmas Eve is the horizon while it is at most this many days away
Parameter SEASONDAYS = 31;

/// Outside the season the board looks this many days ahead
Parameter HORIZONDAYS = 14;

/// The last day the board counts demand for: Christmas Eve in the weeks before
/// it, two weeks from the day otherwise. Without this the day after Christmas
/// would count a whole year of demand against today's shelf.
ClassMethod Horizon(todayH As %Integer) As %Integer
{
    set eveH = ##class(AdventDesk.Core.Dates).ToH(##class(AdventDesk.Config).ChristmasEve(##class(AdventDesk.Core.Dates).ToISO(todayH)))
    quit $select((eveH - todayH) <= ..#SEASONDAYS: eveH, 1: todayH + ..#HORIZONDAYS)
}

/// Baskets of a product the demand plan asks for from one day to another, both
/// included, not rounded. A day belongs to the plan that covers it; when two do,
/// to the one that starts later.
ClassMethod Demand(product As %String, fromH As %Integer, toH As %Integer) As %Numeric
{
    set demand = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT startDate, timeFrameDays, quantity FROM SC_Data.DemandPlan WHERE productId = ? ORDER BY startDate", product)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set startH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("startDate")), days = +rs.%Get("timeFrameDays")
        continue:(startH="")||(days<1)
        for h = startH:1:(startH + days - 1) {
            if (h >= fromH) && (h <= toH) set daily(h) = rs.%Get("quantity") / days
        }
    }
    set h = ""
    for {
        set h = $order(daily(h), 1, quantity)
        quit:h=""
        set demand = demand + quantity
    }
    quit demand
}

/// The whole board for a day (the application date unless another is given):
///   board("today"), board("horizon")                         day numbers
///   board("basket", id, "name" | "demand" | "status")
///   board("basket", id, "canBuild")                          baskets the shelf covers
///   board("basket", id, "withTrucks")                        baskets the shelf and the road cover together
///   board("basket", id, "short")                             baskets missing even then
///   board("basket", id, "limiting")                          the part that holds the basket back, "" when covered
///   board("basket", id, "shared")                            1 when another basket needs that part too
///   board("basket", id, "part", item)                        units of the part in one basket
///   board("part", item, "name" | "needed" | "onShelf" | "onRoad" | "status")
///   board("part", item, "basket", id)                        units of the part the basket needs
///   board("order", n)                                        basket ids, worst first
///   board("count", "short" | "trucks" | "covered")
ClassMethod Board(Output board, todayH As %Integer = "")
{
    kill board
    if todayH = "" set todayH = ##class(AdventDesk.Config).TodayH()
    set horizonH = ..Horizon(todayH)
    set board("today") = todayH, board("horizon") = horizonH
    for status = "short", "trucks", "covered" {
        set board("count", status) = 0
    }

    // The baskets are the products that have a recipe
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT b.productId, b.itemId, b.quantity, p.name FROM SC_Data.BOM b LEFT JOIN SC_Data.Product p ON p.uid = b.productId ORDER BY b.productId, b.itemId")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = rs.%Get("productId"), item = rs.%Get("itemId"), quantity = +rs.%Get("quantity")
        continue:(id="")||(item="")||(quantity<=0)
        if '$data(board("basket", id)) {
            set board("basket", id, "name") = $select(rs.%Get("name") = "": id, 1: rs.%Get("name"))
            set board("basket", id, "demand") = $fnumber(..Demand(id, todayH, horizonH), "", 0) + 0
        }
        set board("basket", id, "part", item) = $get(board("basket", id, "part", item)) + quantity
    }

    // What every part is needed for, and what there is of it
    set id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        set item = ""
        for {
            set item = $order(board("basket", id, "part", item), 1, quantity)
            quit:item=""
            set need = board("basket", id, "demand") * quantity
            set board("part", item, "basket", id) = need
            set board("part", item, "needed") = $get(board("part", item, "needed")) + need
        }
    }
    do ..OnTheRoad(.road)
    set item = ""
    for {
        set item = $order(board("part", item))
        quit:item=""
        set board("part", item, "name") = ..Name(item)
        set board("part", item, "onShelf") = +##class(AdventDesk.Core.Lots).ForItem(item).usableQuantity
        set board("part", item, "onRoad") = +$get(road(item))
        set needed = board("part", item, "needed")
        set board("part", item, "status") = ..Status(needed, board("part", item, "onShelf"), board("part", item, "onShelf") + board("part", item, "onRoad"))
    }

    // Every basket gets its share of every part: of the shelf alone, then of the shelf and the road
    set item = ""
    for {
        set item = $order(board("part", item))
        quit:item=""
        set shelf(item) = board("part", item, "onShelf"), both(item) = shelf(item) + board("part", item, "onRoad")
    }
    do ..Buildable(.board, .shelf, .fromShelf)
    do ..Buildable(.board, .both, .fromBoth)
    set id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        set demand = board("basket", id, "demand")
        set canBuild = fromShelf(id), shelfPart = fromShelf(id, "limiting")
        set withTrucks = fromBoth(id), truckPart = fromBoth(id, "limiting")
        set status = ..Status(demand, canBuild, withTrucks)
        set board("basket", id, "canBuild") = canBuild, board("basket", id, "withTrucks") = withTrucks
        set board("basket", id, "short") = demand - withTrucks
        set board("basket", id, "status") = status
        // What holds it back: the part the trucks do not bring enough of, else the part the shelf lacks
        set limiting = $case(status, "short": truckPart, "trucks": shelfPart, : "")
        set board("basket", id, "limiting") = limiting
        set board("basket", id, "shared") = 0
        if limiting '= "" {
            set other = ""
            for {
                set other = $order(board("part", limiting, "basket", other), 1, need)
                quit:other=""
                if (other '= id) && (need > 0) set board("basket", id, "shared") = 1
            }
        }
        set board("count", status) = board("count", status) + 1
        // Worst first: short, then waiting for trucks, then covered; the most baskets missing first
        set sorted($case(status, "short": 1, "trucks": 2, : 3), -$select(status = "short": demand - withTrucks, 1: demand - canBuild), id) = ""
    }
    set (rank, n) = ""
    for {
        set rank = $order(sorted(rank))
        quit:rank=""
        set missing = ""
        for {
            set missing = $order(sorted(rank, missing))
            quit:missing=""
            set id = ""
            for {
                set id = $order(sorted(rank, missing, id))
                quit:id=""
                set board("order", $increment(n)) = id
            }
        }
    }
}

/// What a supply builds: built(id) baskets of every basket of the board when there
/// are supply(item) units of every part (a part that is not named counts as none),
/// never more than the demand, and built(id, "limiting"), the part that holds the
/// basket back, "" when its demand is met. A part that several baskets use is
/// divided between them in proportion to what each needs. The board counts the
/// shelf and the road with it, and AdventDesk.Core.Impact everything it asks
/// "what if" about, so the two can never disagree.
ClassMethod Buildable(ByRef board, ByRef supply, Output built)
{
    kill built
    set id = ""
    for {
        set id = $order(board("basket", id))
        quit:id=""
        set count = board("basket", id, "demand"), limiting = ""
        set item = ""
        for {
            set item = $order(board("basket", id, "part", item), 1, quantity)
            quit:item=""
            set needed = board("part", item, "needed")
            continue:needed=0
            set units = +$get(supply(item))
            if units < 0 set units = 0
            // Multiplied before it is divided: a supply that is exactly what is needed gives exactly the demand
            set share = ((units * board("part", item, "basket", id)) / needed) \ quantity
            if share < count set count = share, limiting = item
        }
        set built(id) = count, built(id, "limiting") = limiting
    }
}

/// covered when the shelf is enough, trucks when the shelf and the road together are, short otherwise
ClassMethod Status(needed As %Numeric, onShelf As %Numeric, withRoad As %Numeric) As %String
{
    quit $select(onShelf >= needed: "covered", withRoad >= needed: "trucks", 1: "short")
}

/// Units of every part on the supply shipments that are on the road: road(item)
ClassMethod OnTheRoad(Output road)
{
    kill road
    // No GROUP BY: it would return the ids in upper case
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT l.productId, l.quantityShipped FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE s.status = 'Shipped'")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        if rs.%Get("productId") '= "" set road(rs.%Get("productId")) = $get(road(rs.%Get("productId"))) + rs.%Get("quantityShipped")
    }
}

/// Every line of the supply shipments on the road, soonest first:
/// lines(n) = $listbuild(shipment id, supplier id, committed day number, part, units)
ClassMethod RoadLines(Output lines)
{
    kill lines
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT s.uid, s.supplierId, s.committedTimeOfArrival, l.productId, l.quantityShipped FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE s.status = 'Shipped'")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = rs.%Get("uid"), item = rs.%Get("productId"), committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        continue:(id="")||(item="")
        // A shipment may carry the part on more than one line
        set units = rs.%Get("quantityShipped") + $listget($get(sorted(+committedH, id, item)), 5)
        set sorted(+committedH, id, item) = $listbuild(id, rs.%Get("supplierId"), committedH, item, units)
    }
    set (day, n) = ""
    for {
        set day = $order(sorted(day))
        quit:day=""
        set id = ""
        for {
            set id = $order(sorted(day, id))
            quit:id=""
            set item = ""
            for {
                set item = $order(sorted(day, id, item), 1, line)
                quit:item=""
                set lines($increment(n)) = line
            }
        }
    }
}

/// The shipments on the road that bring a part, soonest first:
/// trucks(n) = $listbuild(shipment id, supplier id, committed day number, units of the part)
ClassMethod Trucks(item As %String, Output trucks)
{
    kill trucks
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT s.uid, s.supplierId, s.committedTimeOfArrival, l.quantityShipped FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE s.status = 'Shipped' AND l.productId = ?", item)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = rs.%Get("uid"), committedH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("committedTimeOfArrival"))
        // A shipment may carry the part on more than one line
        set units = rs.%Get("quantityShipped") + $listget($get(sorted(+committedH, id)), 4)
        set sorted(+committedH, id) = $listbuild(id, rs.%Get("supplierId"), committedH, units)
    }
    set (day, n) = ""
    for {
        set day = $order(sorted(day))
        quit:day=""
        set id = ""
        for {
            set id = $order(sorted(day, id), 1, truck)
            quit:id=""
            set trucks($increment(n)) = truck
        }
    }
}

/// How a product stands on the board: "Short", "Waiting for trucks", "Covered",
/// or "Not a basket" for a product without a recipe. For the basket cube, which
/// asks about every product in a row: the board is counted once and kept by the
/// process for a few seconds.
ClassMethod Standing(product As %String) As %String
{
    set standing = "Not a basket"
    try {
        if ($zhorolog - $get(^||AdventDesk.Baskets("at"), -100)) > 5 {
            kill ^||AdventDesk.Baskets
            do ..Board(.board)
            set id = ""
            for {
                set id = $order(board("basket", id))
                quit:id=""
                set ^||AdventDesk.Baskets("status", id) = board("basket", id, "status")
            }
            set ^||AdventDesk.Baskets("at") = $zhorolog
        }
        if $data(^||AdventDesk.Baskets("status", product), status) set standing = $case(status, "short": "Short", "trucks": "Waiting for trucks", : "Covered")
    } catch ex {
    }
    quit standing
}

ClassMethod Name(product As %String) As %String [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name FROM SC_Data.Product WHERE uid = ?", product)
    if (rs.%SQLCODE = 0) && rs.%Next() && (rs.%Get("name") '= "") quit rs.%Get("name")
    quit product
}

}
