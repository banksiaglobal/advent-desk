/// The humidity forecast over the map of the trucks: a grid of points that covers
/// the warehouse and the places of the suppliers, with the hourly forecast of
/// Open-Meteo for every point. GET /humidity/grid gives it for a moment, so a map
/// can lay it under the trucks as a heatmap and move both with one slider.
///
/// The grid. The box around the places, wider on every side by a margin (the
/// setting humidityGridMargin, MARGIN degrees unless set), is covered by points a
/// step apart, on whole multiples of the step. The step is the smallest of STEPS
/// that needs no more points than the setting humidityGridPoints allows
/// (MAXPOINTS unless set). The margin is wide on purpose: a map that fits the
/// places on a screen shows much more than the places, and a layer that ends
/// where the places end looks cut off. For the places of the contest dataset,
/// which lie from California to Vermont, the grid is 364 points 2.5 degrees
/// apart, from 25 to 55 degrees north and from 130 to 62.5 degrees west: the
/// contiguous United States with the south of Canada and the north of Mexico.
///
/// The weather service is asked seldom. Open-Meteo takes a list of points in one
/// request and counts it as one call for every point, and as more when the days
/// asked for are more than two weeks (https://open-meteo.com/en/pricing). Its free
/// API allows 10,000 calls a day, 5,000 an hour and 600 a minute. So the forecast
/// is kept (AdventDesk.Data.HumidityCell) and renewed every REFRESHHOURS hours by
/// the weather production, which is about 1,700 calls a day for the 364 points,
/// and never past a daily limit the desk sets itself (the setting
/// humidityGridDaily, DAILY unless set; 0 switches the grid off). One renewal
/// never costs more than MINUTE calls, so it fits the limit of a minute: when
/// the points are many, fewer days are asked for. A request for the map asks the
/// service only when nothing usable is kept. Without a network, or past the
/// limit, the map has the forecast it had, or none: nothing here fails a map.
///
/// Nothing of this is in the SCO data model: it is weather around the places, not
/// a fact about one of them. The forecast for the warehouse itself, which the
/// alert stands on, is AdventDesk.Weather.Forecast.
Class AdventDesk.Weather.Grid
{

Parameter SOURCE = "open-meteo";

/// The variable asked for: relative humidity two metres above the ground, percent
Parameter VARIABLE = "relative_humidity_2m";

/// Degrees the grid reaches beyond the places on every side, unless the setting
/// humidityGridMargin says otherwise
Parameter MARGIN = 10;

/// Most points of the grid, unless the setting humidityGridPoints says otherwise
Parameter MAXPOINTS = 400;

/// The steps a grid can have, degrees. Every one divides 180.
Parameter STEPS = "0.25,0.5,1,1.5,2,2.5,3,4,5,7.5,10,15";

/// Hours after which the production renews the forecast. A request renews it
/// itself only when it is twice as old.
Parameter REFRESHHOURS = 6;

/// Calls to Open-Meteo in a day (UTC), as Open-Meteo counts them, unless the
/// setting humidityGridDaily says otherwise
Parameter DAILY = 3000;

/// Calls one renewal may cost at most, under the 600 a minute of the free API
Parameter MINUTE = 500;

/// Days one point costs one call for: more days cost in proportion
Parameter FREEDAYS = 14;

/// Seconds the service is left alone after it did not answer
Parameter RETRYAFTER = 900;

/// Most points in one request, and most hourly values in its answer
Parameter CHUNK = 100;

Parameter CHUNKVALUES = 60000;

/// Seconds Open-Meteo gets to answer a request
Parameter TIMEOUT = 12;

/// A setting: a test puts its own into %AdventDeskGridSetting(name); else the
/// settings of the desk
ClassMethod Setting(name As %String, default As %String = "") As %String
{
    if $data(%AdventDeskGridSetting(name), value) quit value
    quit ##class(AdventDesk.Config).Get(name, default)
}

ClassMethod MaxPoints() As %Integer
{
    set most = ..Setting("humidityGridPoints", ..#MAXPOINTS)
    quit $select($isvalidnum(most) && (most >= 1): most \ 1, 1: ..#MAXPOINTS)
}

/// Degrees the grid reaches beyond the places, 0 to 30
ClassMethod Margin() As %Numeric
{
    set margin = ..Setting("humidityGridMargin", ..#MARGIN)
    quit $select($isvalidnum(margin) && (margin >= 0) && (margin <= 30): +margin, 1: ..#MARGIN)
}

ClassMethod DailyLimit() As %Integer
{
    set limit = ..Setting("humidityGridDaily", ..#DAILY)
    quit $select($isvalidnum(limit) && (limit >= 0): limit \ 1, 1: ..#DAILY)
}

/// Calls to Open-Meteo today (UTC), as Open-Meteo counts them
ClassMethod Calls() As %Numeric [ CodeMode = expression ]
{
+$get(^AdventDesk.Grid("calls", +$ztimestamp))
}

ClassMethod Now() As %String [ CodeMode = expression ]
{
$zdatetime($ztimestamp, 3, 1)
}

/// The moment of the clock, seconds since the day 0 of $horolog, UTC
ClassMethod Seconds() As %Integer [ CodeMode = expression ]
{
($piece($ztimestamp, ",", 1) * 86400) + ($piece($ztimestamp, ",", 2) \ 1)
}

/// The places the grid covers: the warehouse and every location of a supplier,
/// place(n) = $listbuild(latitude, longitude); place is their number
ClassMethod Places(Output place)
{
    kill place
    set place = 0
    set warehouse = $zconvert(##class(AdventDesk.Config).WarehouseId(), "U")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, type, coordinates FROM SC_Data.Location")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        continue:($zconvert(rs.%Get("uid"), "U")'=warehouse)&&($zconvert(rs.%Get("type"), "U")'="SUPPLIER")
        continue:'##class(AdventDesk.Core.Route).Parse(rs.%Get("coordinates"), .lat, .lon)
        set place($increment(place)) = $listbuild(lat, lon)
    }
}

/// Lays the grid over places: grid("step") in degrees, grid("south") and
/// grid("west") the first point, grid("rows") from south to north and
/// grid("columns") from west to east. Returns the number of points, 0 without a
/// place. A box over the 180th meridian is not handled: the grid then goes the
/// long way round.
ClassMethod Layout(ByRef place, most As %Integer, Output grid) As %Integer
{
    kill grid
    if +$get(place) = 0 quit 0
    set (south, north) = $list(place(1), 1), (west, east) = $list(place(1), 2)
    for i = 2:1:place {
        set lat = $list(place(i), 1), lon = $list(place(i), 2)
        if lat < south set south = lat
        if lat > north set north = lat
        if lon < west set west = lon
        if lon > east set east = lon
    }
    set margin = ..Margin()
    set south = south - margin, north = north + margin, west = west - margin, east = east + margin
    if south < -85 set south = -85
    if north > 85 set north = 85
    if west < -180 set west = -180
    if east > 180 set east = 180
    set i = 0, step = 0
    for {
        // Past the list the step doubles once, to 30 degrees: wider than that, a
        // point would lie beyond the pole. The grid may then have more points
        // than asked for, and the limit of the day decides whether it is fetched.
        set i = i + 1, step = $select(i <= $length(..#STEPS, ","): +$piece(..#STEPS, ",", i), 1: step * 2)
        // In steps: the first row and column at or below the box, the last at or above it
        set bottom = ..Floor(south / step), left = ..Floor(west / step)
        set rows = -..Floor(-north / step) - bottom + 1, columns = -..Floor(-east / step) - left + 1
        quit:((rows * columns) <= most)||(step >= 30)
    }
    set grid("step") = step, grid("south") = bottom * step, grid("west") = left * step, grid("rows") = rows, grid("columns") = columns
    quit rows * columns
}

/// The whole number at or below a number
ClassMethod Floor(number As %Numeric) As %Integer
{
    set whole = number \ 1
    quit $select((number < 0) && (whole '= number): whole - 1, 1: whole)
}

/// The n-th point of a grid, counted from the south-west corner along the row
ClassMethod Point(ByRef grid, n As %Integer, Output lat As %Numeric, Output lon As %Numeric)
{
    set lat = grid("south") + (((n - 1) \ grid("columns")) * grid("step"))
    set lon = grid("west") + (((n - 1) # grid("columns")) * grid("step"))
}

/// What makes two grids the same grid
ClassMethod Signature(ByRef grid) As %String
{
    quit grid("step")_"|"_grid("south")_"|"_grid("west")_"|"_grid("rows")_"|"_grid("columns")
}

/// The days to ask for, both included: from the application date, as far back
/// as Open-Meteo goes, to the last day it forecasts. 0 when the application date
/// lies beyond that. With a number of points, no more days than a renewal of so
/// many points may cost (MINUTE): the later days are left out.
ClassMethod Window(Output fromH As %Integer, Output toH As %Integer, points As %Integer = 0) As %Boolean
{
    set clockH = +$ztimestamp
    set fromH = ##class(AdventDesk.Config).ActualTodayH(), toH = clockH + ##class(AdventDesk.Weather.OpenMeteo).#FORECASTDAYS - 1
    if fromH < (clockH - ##class(AdventDesk.Weather.OpenMeteo).#MAXPASTDAYS) set fromH = clockH - ##class(AdventDesk.Weather.OpenMeteo).#MAXPASTDAYS
    if fromH > toH quit 0
    if points > 0 {
        set most = (..#MINUTE * ..#FREEDAYS) \ points
        if most < 1 set most = 1
        if (toH - fromH + 1) > most set toH = fromH + most - 1
    }
    quit 1
}

/// What a request for so many points and days costs, in calls as Open-Meteo
/// counts them: one for a point, and in proportion more beyond FREEDAYS days
ClassMethod Cost(points As %Integer, days As %Integer) As %Numeric
{
    quit $normalize(points * $select(days > ..#FREEDAYS: days / ..#FREEDAYS, 1: 1), 1)
}

/// What is kept: kept("fetchedAt") UTC, kept("signature"), kept("step"),
/// kept("south"), kept("west"), kept("rows"), kept("columns"), kept("fromH") the
/// first day and kept("hours") the hours from its midnight. 0 when nothing is.
ClassMethod Kept(Output kept) As %Boolean
{
    kill kept
    set row = $get(^AdventDesk.Grid("kept"))
    if row = "" quit 0
    set kept("fetchedAt") = $list(row, 1), kept("signature") = $list(row, 2), kept("step") = $list(row, 3)
    set kept("south") = $list(row, 4), kept("west") = $list(row, 5), kept("rows") = $list(row, 6), kept("columns") = $list(row, 7)
    set kept("fromH") = $list(row, 8), kept("hours") = $list(row, 9)
    quit 1
}

/// True when the forecast should be asked for again: nothing is kept, what is
/// kept is older than so many hours, the places have moved the grid, or the
/// application date lies before the first day kept
ClassMethod Stale(hours As %Numeric) As %Boolean
{
    if '..Kept(.kept) quit 1
    if (..Seconds() - ##class(AdventDesk.Core.Route).Seconds(kept("fetchedAt"))) > (hours * 3600) quit 1
    do ..Places(.place)
    if ..Layout(.place, ..MaxPoints(), .grid) && (..Signature(.grid) '= kept("signature")) quit 1
    if ..Window(.fromH, .toH) && (fromH < kept("fromH")) quit 1
    quit 0
}

/// Renews the forecast when it is older than so many hours. Returns "" when
/// there was no need or it is renewed, or why it is not (see Refresh).
ClassMethod Renew(hours As %Numeric = "") As %String
{
    if '..Stale($select(hours = "": ..#REFRESHHOURS, 1: hours)) quit ""
    quit ..Refresh()
}

/// For a request: asks the service only when nothing usable is kept
ClassMethod Ensure() As %String
{
    quit ..Renew(..#REFRESHHOURS * 2)
}

/// Asks Open-Meteo for the forecast of every point and keeps it in place of
/// the one before. Returns "" when that is done, or why it is not: no-places,
/// no-window (the application date is beyond what the service forecasts), off,
/// busy (another process is at it), daily-limit, or what went wrong. What was
/// kept stays until a whole new forecast is here. After a failure the service
/// is left alone for RETRYAFTER seconds, unless force is set.
ClassMethod Refresh(force As %Boolean = 0) As %String
{
    set reason = ""
    try {
        do ..Places(.place)
        set points = ..Layout(.place, ..MaxPoints(), .grid)
        if points = 0 set reason = "no-places" quit
        if '..Window(.fromH, .toH, points) set reason = "no-window" quit
        if ..DailyLimit() = 0 set reason = "off" quit
        // One process asks; the others answer with what is kept
        lock +^AdventDesk.Grid("refresh"):1
        if '$test set reason = "busy" quit
        try {
            set reason = ..Load(.grid, points, fromH, toH, force)
        } catch inner {
            set reason = "error: "_$extract($system.Status.GetOneErrorText(inner.AsStatus()), 1, 300)
        }
        lock -^AdventDesk.Grid("refresh")
    } catch ex {
        set reason = "error: "_$extract($system.Status.GetOneErrorText(ex.AsStatus()), 1, 300)
    }
    // The counts of the days before are of no use any more
    set day = $order(^AdventDesk.Grid("calls", ""))
    if (day '= "") && (day < +$ztimestamp) kill ^AdventDesk.Grid("calls", day)
    quit reason
}

/// Why the last try to renew the forecast failed, "" when it did not
ClassMethod Failed() As %String
{
    set failed = $get(^AdventDesk.Grid("failed"))
    quit $select(failed = "": "", 1: $list(failed, 2))
}

/// Asks for the points in as many requests as they need and keeps the answers
ClassMethod Load(ByRef grid, points As %Integer, fromH As %Integer, toH As %Integer, force As %Boolean) As %String [ Private ]
{
    set failed = $get(^AdventDesk.Grid("failed"))
    if 'force && (failed '= "") && ($zabs(..Seconds() - $list(failed, 1)) < ..#RETRYAFTER) quit $list(failed, 2)
    set days = toH - fromH + 1
    set size = ..#CHUNKVALUES \ (days * 24)
    if size > ..#CHUNK set size = ..#CHUNK
    if size < 1 set size = 1
    set from = ##class(AdventDesk.Core.Dates).ToISO(fromH), to = ##class(AdventDesk.Core.Dates).ToISO(toH)
    set reason = ""
    for first = 1:size:points {
        set last = $select((first + size - 1) > points: points, 1: first + size - 1)
        set cost = ..Cost(last - first + 1, days)
        if (..Calls() + cost) > ..DailyLimit() set reason = "daily-limit" quit
        // Not $increment: a count made inside a transaction goes back with it
        set ^AdventDesk.Grid("calls", +$ztimestamp) = ..Calls() + cost
        set (latitudes, longitudes) = ""
        for n = first:1:last {
            do ..Point(.grid, n, .lat, .lon)
            set latitudes = latitudes_$select(n = first: "", 1: ",")_lat, longitudes = longitudes_$select(n = first: "", 1: ",")_lon
        }
        set reason = ##class(AdventDesk.Weather.OpenMeteo).ParseMany(..Ask(latitudes, longitudes, from, to), ..#VARIABLE, .part)
        quit:reason'=""
        if part '= (last - first + 1) set reason = ##class(AdventDesk.Weather.OpenMeteo).#SERVER_": "_part_" points answered of the "_(last - first + 1)_" asked for" quit
        for n = 1:1:part {
            if $list(part(n), 1) '= (from_" 00:00:00") set reason = ##class(AdventDesk.Weather.OpenMeteo).#SERVER_": the hours start at "_$list(part(n), 1)_", not on "_from quit
            set series(first + n - 1) = part(n)
        }
        quit:reason'=""
    }
    if reason '= "" {
        set ^AdventDesk.Grid("failed") = $listbuild(..Seconds(), reason)
        quit reason
    }
    quit ..Keep(.grid, points, fromH, .series)
}

/// Asks Open-Meteo, or what a test put in its place (%AdventDeskGridFetcher names
/// a class with a method Fetch of the same arguments). Returns the answer as
/// JSON text: a list of answers, one for a point, or {"error": true, "reason"}.
ClassMethod Ask(latitudes As %String, longitudes As %String, fromDate As %String, toDate As %String) As %String
{
    if $get(%AdventDeskGridFetcher) '= "" quit $classmethod(%AdventDeskGridFetcher, "Fetch", latitudes, longitudes, fromDate, toDate)
    quit ##class(AdventDesk.Weather.OpenMeteo).Get("https://"_##class(AdventDesk.Weather.OpenMeteo).#SERVER_##class(AdventDesk.Weather.OpenMeteo).PathMany(latitudes, longitudes, ..#VARIABLE, fromDate, toDate), ..#TIMEOUT)
}

/// Writes the forecast of every point, all of them or none, and forgets the
/// points of a grid that is no more
ClassMethod Keep(ByRef grid, points As %Integer, fromH As %Integer, ByRef series) As %String [ Private ]
{
    set stamp = ..Now(), reason = "", first = ##class(AdventDesk.Core.Dates).ToISO(fromH)_" 00:00:00"
    tstart
    try {
        // The rows there are: one that gets no forecast now is of a grid that is no more
        do ##class(AdventDesk.Data.HumidityCell).Ids(.id)
        for n = 1:1:id {
            set old(id(n)) = ""
        }
        for n = 1:1:points {
            do ..Point(.grid, n, .lat, .lon)
            set row = ##class(AdventDesk.Data.HumidityCell).%OpenId(##class(AdventDesk.Data.HumidityCell).ByCell(lat_","_lon))
            if '$isobject(row) set row = ##class(AdventDesk.Data.HumidityCell).%New(), row.cell = lat_","_lon
            set row.latitude = lat, row.longitude = lon, row.firstHour = first
            set row.hours = $list(series(n), 2), row.humidity = $list(series(n), 3)
            set row.source = ..#SOURCE, row.fetchedAt = stamp
            $$$ThrowOnError(row.%Save())
            kill old(row.%Id())
        }
        set gone = ""
        for {
            set gone = $order(old(gone))
            quit:gone=""
            $$$ThrowOnError(##class(AdventDesk.Data.HumidityCell).%DeleteId(gone))
        }
        set ^AdventDesk.Grid("kept") = $listbuild(stamp, ..Signature(.grid), grid("step"), grid("south"), grid("west"), grid("rows"), grid("columns"), fromH, $list(series(1), 2))
        kill ^AdventDesk.Grid("failed")
        tcommit
    } catch ex {
        trollback 1
        set reason = "error: "_$extract($system.Status.GetOneErrorText(ex.AsStatus()), 1, 300)
        set ^AdventDesk.Grid("failed") = $listbuild(..Seconds(), reason)
    }
    quit reason
}

/// The humidity of every point at a moment (seconds since the day 0 of
/// $horolog, UTC): cell(n) = $listbuild(latitude, longitude, percent with one
/// decimal), from south to north and in a row from west to east; cell is their
/// number. Between two hours the value lies on the line between theirs. A point
/// whose forecast does not reach the moment is left out.
ClassMethod At(moment As %Integer, Output cell)
{
    kill cell
    set cell = 0
    do ##class(AdventDesk.Data.HumidityCell).Ids(.id)
    for n = 1:1:id {
        // Opened without a lock: a reader does not wait for a forecast being written
        set row = ##class(AdventDesk.Data.HumidityCell).%OpenId(id(n), 0)
        continue:'$isobject(row)
        set past = moment - ##class(AdventDesk.Core.Route).Seconds(row.firstHour)
        continue:(past<0)||(past>((row.hours-1)*3600))
        set hour = past \ 3600, before = $piece(row.humidity, ",", hour + 1), after = $piece(row.humidity, ",", hour + 2)
        if before = "" set before = after
        if after = "" set after = before
        continue:before=""
        set cell($increment(cell)) = $listbuild(+row.latitude, +row.longitude, $normalize(before + ((after - before) * (past # 3600) / 3600), 1))
    }
}

/// Forgets the forecast, so that it is asked for again. For the terminal:
///   docker compose exec -T sco iris session IRIS -U SC '##class(AdventDesk.Weather.Grid).Forget()'
ClassMethod Forget() As %Integer
{
    kill ^AdventDesk.Grid("kept"), ^AdventDesk.Grid("failed")
    quit ##class(AdventDesk.Data.HumidityCell).DeleteAll()
}

}
