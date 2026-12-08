/// GET /meta: application date, settings and what the backend sees in SCO
Class AdventDesk.API.Meta Extends AdventDesk.API.Base
{

ClassMethod Get() As %Status
{
    set today = ##class(AdventDesk.Config).Today()
    set eve = ##class(AdventDesk.Config).ChristmasEve(today)

    set body = {"app": "advent-desk", "version": (##class(AdventDesk.Config).#VERSION), "today": (today), "clock": (##class(AdventDesk.Config).Clock()), "christmasEve": (eve)}
    do body.%Set("daysToChristmasEve", $zdateh(eve, 3) - $zdateh(today, 3), "number")
    // The day itself and how far ahead ?today= may look
    set actual = ##class(AdventDesk.Config).ActualTodayH()
    set body.applicationDate = $zdate(actual, 3), body.previewUntil = $zdate(actual + ##class(AdventDesk.Config).#PREVIEWDAYS, 3)
    // Where the contest dataset ends and how far the daily feed has continued it
    set body.data = {"snapshotDate": (##class(AdventDesk.Config).#SNAPSHOTDATE), "lastDay": ($zdate(##class(AdventDesk.Feed.Daily).LastDay(), 3))}
    do body.data.%Set("daysGenerated", ##class(AdventDesk.Feed.Daily).DaysGenerated(), "number")
    do body.%Set("shipWindowDays", ##class(AdventDesk.Config).ShipWindowDays(), "number")
    do body.%Set("warehouse", ..Warehouse())
    do body.%Set("sco", ..Sco())
    quit ..Send(body)
}

/// The warehouse record from the SCO data model
ClassMethod Warehouse() As %DynamicObject
{
    set id = ##class(AdventDesk.Config).WarehouseId()
    set warehouse = {"id": (id), "name": (id)}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name, city, stateProvince, coordinates, latitude, longitude FROM SC_Data.Location WHERE uid = ?", id)
    if (rs.%SQLCODE = 0) && rs.%Next() {
        set warehouse.name = rs.%Get("name")
        set warehouse.city = rs.%Get("city")
        set warehouse.state = rs.%Get("stateProvince")
        // The contest file fills only "coordinates" ("40.264070, -76.795410")
        set lat = rs.%Get("latitude"), lon = rs.%Get("longitude")
        if (lat = "") || (lon = "") {
            set coordinates = rs.%Get("coordinates")
            set lat = $zstrip($piece(coordinates, ",", 1), "<>W"), lon = $zstrip($piece(coordinates, ",", 2), "<>W")
        }
        if $isvalidnum(lat) && $isvalidnum(lon) {
            do warehouse.%Set("latitude", +lat, "number")
            do warehouse.%Set("longitude", +lon, "number")
        }
    }
    quit warehouse
}

/// Namespace, SCO version and whether the contest dataset is loaded
ClassMethod Sco() As %DynamicObject
{
    set sco = {"namespace": ($namespace)}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 installedVersion FROM SC_Core.Version WHERE packageName = 'isc-supply-chain' ORDER BY installationTime DESC")
    if (rs.%SQLCODE = 0) && rs.%Next() {
        set sco.version = rs.%Get("installedVersion")
    }
    do sco.%Set("dataLoaded", ##class(AdventDesk.Setup.Dataset).IsLoaded(), "boolean")
    quit sco
}

}
