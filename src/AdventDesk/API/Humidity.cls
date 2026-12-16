/// The humidity at the warehouse: what it was and what it is forecast to be.
/// 
/// GET /humidity/history reads the hourly readings of the own dataset
/// (own-dataset/humidity-history.csv), which the installer loads into the SCO
/// object HumidityReading.
/// GET /humidity reads the days of the forecast, which the weather production
/// writes into the SCO object HumidityDay (AdventDesk.Weather.Forecast).
/// PUT /humidity/threshold changes the threshold, which is the warning threshold of
/// the SCO Business KPI WarehouseHumidityHigh.
/// GET /humidity/grid gives the forecast over the map of the trucks for a moment,
/// as GeoJSON: a layer for that map (AdventDesk.Weather.Grid).
/// 
/// A day counts as damp when its average humidity is above the threshold. The daily
/// maximum is no use for that: the air is close to saturated on most nights, so the
/// maximum is above 80% on almost every day of the history.
Class AdventDesk.API.Humidity Extends AdventDesk.API.Base
{

/// Credit for the forecast, as the licence of Open-Meteo asks
Parameter FORECASTATTRIBUTION = "Weather data by Open-Meteo.com, CC BY 4.0";

/// The goods that spoil first in damp air, the most delicate first, unless the
/// setting softGoods names others
Parameter SOFTGOODS = "PART003,PART004,PART006,PART001";

ClassMethod Forecast() As %Status
{
    quit ..Send(..ForecastBody())
}

/// PUT /humidity/threshold with {"threshold": 85}
ClassMethod SetThreshold() As %Status
{
    set threshold = ""
    try {
        set content = %request.Content
        if $isobject(content) {
            set request = {}.%FromJSON(content)
            // An array would answer for "threshold" with its first element
            if request.%IsA("%DynamicObject") && (request.%GetTypeOf("threshold") = "number") set threshold = request.threshold
        }
    } catch ex {
        set threshold = ""
    }
    if '..ValidThreshold(threshold) quit ..BadRequest("threshold is a whole number from 40 to 100.")
    set sc = ..StoreThreshold(+threshold)
    if $$$ISERR(sc) quit ..SendError("500 Internal Server Error", "internal", $system.Status.GetOneErrorText(sc))
    // The SCO issues follow the threshold now, not a minute later: a day that is no
    // longer damp loses its issue, a day that is damp again gets it back
    do ##class(AdventDesk.Issues.UpdateService).Ask("humidity threshold "_(+threshold))
    // And so do the alerts: one about days that are not damp by the new threshold
    // says that it is no longer true, days that are damp by it are a new alert
    do ##class(AdventDesk.Alerts.Rules).Run("humidity")
    set body = {}
    do body.%Set("threshold", ##class(AdventDesk.Config).HumidityThreshold(), "number")
    quit ..Send(body)
}

/// Writes the threshold into the SCO Business KPI (the watching threshold follows
/// it at a fixed distance) and has the days judged again. Until SCO has the KPI the
/// threshold is kept in the settings.
ClassMethod StoreThreshold(threshold As %Integer) As %Status
{
    set watching = threshold - ##class(AdventDesk.Analytics.Kpi).#HUMIDITYWATCHGAP
    set sc = ##class(AdventDesk.Analytics.Kpi).SetThresholds(##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI, watching, threshold, .found)
    if $$$ISERR(sc) quit sc
    do ##class(AdventDesk.Config).Set("humidityThreshold", threshold)
    if 'found quit $$$OK
    // The cube holds which days are damp. When it cannot be built now, the KPI has
    // no answer until the next build and the desk computes the peak by SQL.
    do ##class(AdventDesk.Analytics.Kpi).BuildHumidity()
    quit $$$OK
}

ClassMethod ForecastBody() As %DynamicObject
{
    set todayH = ##class(AdventDesk.Config).TodayH()
    set threshold = ##class(AdventDesk.Config).HumidityThreshold()
    set scenario = ##class(AdventDesk.Weather.Forecast).Scenario()
    do ##class(AdventDesk.Weather.Forecast).Ahead(.day)

    set body = {"today": (##class(AdventDesk.Config).Today())}
    set warehouse = ##class(AdventDesk.API.Meta).Warehouse()
    set body.location = {"id": (warehouse.id), "name": (warehouse.name)}
    if warehouse.%GetTypeOf("latitude") = "number" {
        do body.location.%Set("latitude", warehouse.latitude, "number")
        do body.location.%Set("longitude", warehouse.longitude, "number")
    }
    set first = $order(day(""))
    set body.source = $select(first '= "": day(first, "source"), scenario = ##class(AdventDesk.Weather.Forecast).#STORM: ##class(AdventDesk.Weather.Forecast).#FILESOURCE, 1: ##class(AdventDesk.Weather.Forecast).#LIVESOURCE)
    set body.scenario = scenario
    if body.source = ##class(AdventDesk.Weather.Forecast).#LIVESOURCE set body.attribution = ..#FORECASTATTRIBUTION
    do body.%Set("threshold", threshold, "number")
    set body.kpi = {"name": (##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI)}
    do body.kpi.%Set("watchingThreshold", ##class(AdventDesk.Config).HumidityWatching(), "number")
    do body.kpi.%Set("warningThreshold", threshold, "number")

    set body.forecast = []
    set daysAbove = 0, peak = "", fetched = ""
    set h = ""
    for {
        set h = $order(day(h))
        quit:h=""
        set pct = ##class(AdventDesk.Weather.Forecast).Pct(day(h, "humidity"))
        set entry = {"date": (##class(AdventDesk.Core.Dates).ToISO(h)), "label": (..DayLabel(h))}
        do entry.%Set("humidityPct", pct, "number")
        do ..SetOrNull(entry, "peakPct", day(h, "peak"), 0)
        do ..SetOrNull(entry, "lowPct", day(h, "low"), 0)
        do ..SetOrNull(entry, "temperatureC", day(h, "temperature"), 1)
        do ..SetOrNull(entry, "precipitationMm", day(h, "precipitation"), 1)
        do entry.%Set("above", pct > threshold, "boolean")
        do body.forecast.%Push(entry)
        if pct > threshold set daysAbove = daysAbove + 1
        // The peak is the earliest of the days with the highest average
        if (peak = "") || (pct > ##class(AdventDesk.Weather.Forecast).Pct(day(peak, "humidity"))) set peak = h
        if day(h, "fetched") ] fetched set fetched = day(h, "fetched")
    }
    do body.%Set("fetchedAt", $select(fetched = "": "", 1: $translate(fetched, " ", "T")_"Z"), $select(fetched = "": "null", 1: "string"))
    do body.%Set("daysAbove", daysAbove, "number")
    if peak = "" {
        do body.%Set("peak", "", "null")
    } else {
        set body.peak = {"date": (##class(AdventDesk.Core.Dates).ToISO(peak)), "label": (..DayLabel(peak))}
        do body.peak.%Set("humidityPct", ##class(AdventDesk.Weather.Forecast).Pct(day(peak, "humidity")), "number")
    }
    set body.softGoods = ..SoftGoods(todayH)
    quit body
}

/// GET /humidity/grid?at=...: the humidity over the map of the trucks at a
/// moment. 'at' is the one of GET /shipments/map, read by the same code.
ClassMethod Grid() As %Status
{
    set problem = ##class(AdventDesk.API.Map).ReadAt($get(%request.Data("at", 1)), .second, .moment)
    if problem '= "" quit ..BadRequest(problem)
    // GeoJSON by its own name, unless the client asks for JSON and not for GeoJSON
    set accept = $zconvert(%request.GetCgiEnv("HTTP_ACCEPT"), "L")
    set %response.Status = "200 OK", %response.CharSet = "utf-8"
    set %response.ContentType = $select((accept [ "application/json") && (accept '[ "geo+json"): "application/json", 1: "application/geo+json")
    do ..GridBody(second, moment).%ToJSON()
    quit $$$OK
}

/// The HumidityGrid of the contract: a GeoJSON feature collection (RFC 7946) with
/// a point for every point of the grid that has a forecast for the moment.
/// second and moment are those of AdventDesk.API.Map.Body(). With fetch = 0 the
/// weather service is not asked, whatever is kept.
ClassMethod GridBody(second As %Integer, moment As %String = "", fetch As %Boolean = 1) As %DynamicObject
{
    set todayH = ##class(AdventDesk.Config).TodayH(), threshold = ##class(AdventDesk.Config).HumidityThreshold()
    // now is the moment of the layer, base the moment of the clock: as on the map
    set base = (todayH * 86400) + second
    set now = $select(moment = "": base, 1: moment)
    if now < base set base = now
    set failure = $select(fetch: ##class(AdventDesk.Weather.Grid).Ensure(), 1: "")
    set has = ##class(AdventDesk.Weather.Grid).Kept(.kept)
    if has {
        do ##class(AdventDesk.Weather.Grid).At(now, .cell)
    } else {
        set cell = 0
        // The grid the desk would ask for, so that a map can say where it will be
        do ##class(AdventDesk.Weather.Grid).Places(.place)
        if ##class(AdventDesk.Weather.Grid).Layout(.place, ##class(AdventDesk.Weather.Grid).MaxPoints(), .kept) set kept("hours") = 0
    }

    set body = {"type": "FeatureCollection", "today": (##class(AdventDesk.Core.Dates).ToISO(todayH)), "at": (##class(AdventDesk.Core.Route).Stamp(now)), "asOf": (##class(AdventDesk.Core.Route).Stamp(base))}
    do body.%Set("forecast", now > base, "boolean")
    set state = $select('has: "no-forecast", cell = 0: "outside", 1: "ready")
    set body.state = state
    if failure = "" set failure = ##class(AdventDesk.Weather.Grid).Failed()
    do ##class(AdventDesk.API.Shipments).SetOrNull(body, "reason", $case(state, "ready": "", "outside": "outside-coverage", : $select(failure = "": "not-fetched", 1: failure)))
    set body.source = ##class(AdventDesk.Weather.Grid).#SOURCE, body.attribution = ..#FORECASTATTRIBUTION
    do ##class(AdventDesk.API.Shipments).SetOrNull(body, "fetchedAt", $select(has: $translate(kept("fetchedAt"), " ", "T")_"Z", 1: ""))
    do body.%Set("threshold", threshold, "number")

    // Where the points are, and from when to when they have a forecast
    if $data(kept("step")) {
        set north = kept("south") + ((kept("rows") - 1) * kept("step")), east = kept("west") + ((kept("columns") - 1) * kept("step"))
        set body.bbox = []
        for edge = kept("west"), kept("south"), east, north {
            do body.bbox.%Push(+edge, "number")
        }
        set body.grid = {}
        do body.grid.%Set("points", kept("rows") * kept("columns"), "number")
        do body.grid.%Set("rows", kept("rows"), "number")
        do body.grid.%Set("columns", kept("columns"), "number")
        do body.grid.%Set("stepDegrees", +kept("step"), "number")
    } else {
        do body.%Set("grid", "", "null")
    }
    if has && (kept("hours") > 0) {
        set body.coverage = {"from": (##class(AdventDesk.Core.Route).Stamp(kept("fromH") * 86400)), "to": (##class(AdventDesk.Core.Route).Stamp((kept("fromH") * 86400) + ((kept("hours") - 1) * 3600)))}
    } else {
        do body.%Set("coverage", "", "null")
    }

    set body.features = []
    set above = 0, sum = 0, (low, high) = ""
    for n = 1:1:cell {
        set lat = $list(cell(n), 1), lon = $list(cell(n), 2), humidity = $list(cell(n), 3)
        // Damp as the desk judges a day: by the whole percentage it shows
        set damp = ##class(AdventDesk.Weather.Forecast).Pct(humidity) > threshold
        set properties = {}
        do properties.%Set("humidityPct", humidity, "number")
        do properties.%Set("above", damp, "boolean")
        set feature = ##class(AdventDesk.API.Map).Feature("humidity", ##class(AdventDesk.API.Map).LonLat(lat, lon), properties)
        set feature.id = "cell:"_lat_","_lon
        do body.features.%Push(feature)
        set sum = sum + humidity, above = above + damp
        if (low = "") || (humidity < low) set low = humidity
        if (high = "") || (humidity > high) set high = humidity
    }
    set body.summary = {}
    do body.summary.%Set("points", cell, "number")
    do body.summary.%Set("above", above, "number")
    do ..SetOrNull(body.summary, "minPct", low, 1)
    do ..SetOrNull(body.summary, "maxPct", high, 1)
    do ..SetOrNull(body.summary, "averagePct", $select(cell = 0: "", 1: sum / cell), 1)

    set body.notes = {}
    set body.notes.source = "The forecast of Open-Meteo for every point of the grid: relative humidity two metres above the ground, hour by hour, in UTC. Between two hours the value lies on the line between theirs. The desk keeps the forecast and asks for it again about every "_##class(AdventDesk.Weather.Grid).#REFRESHHOURS_" hours."
    set body.notes.grid = "The points cover the warehouse and the places of the suppliers of SC_Data.Location, "_##class(AdventDesk.Weather.Grid).Margin()_" degrees beyond them on every side, so that the layer fills a map that shows them all. They are weather around the ways of the trucks, not measurements: the desk has no sensor on a truck."
    set body.notes.threshold = "above is true where the humidity, as a whole percentage, is above the threshold of the humidity alert (PUT /humidity/threshold). The alert itself stands on the daily average at the warehouse (GET /humidity), not on these points."
    set body.notes.moment = "'at' is the moment of GET /shipments/map: asked with the same 'at', the two answers are of the same moment. forecast is true when it is ahead of asOf, the moment of the clock. The storm scenario (?scenario=storm) is a file for the warehouse alone and does not change these points."
    set body.notes.state = $case(state,
        "ready": "A forecast for "_cell_" point"_$select(cell = 1: "", 1: "s")_" at this moment.",
        "outside": "The forecast the desk keeps does not reach this moment: Open-Meteo forecasts "_##class(AdventDesk.Weather.OpenMeteo).#FORECASTDAYS_" days from the day of the clock. coverage says from when to when there are points.",
        : "The desk has no forecast for the grid"_$case($piece(body.reason, ":", 1), "daily-limit": ": it has asked Open-Meteo as often as it does in a day.", "off": ": the grid is switched off (the setting humidityGridDaily is 0).", "no-places": ": no place of SC_Data.Location has coordinates.", "no-window": ": the day of the desk is further ahead than Open-Meteo forecasts.", "busy": " yet: it is being fetched, ask again in a moment.", "not-fetched": " yet.", : ": Open-Meteo did not answer, and the desk asks again in a while.")_" The map is drawn without this layer.")
    quit body
}

/// "Tue 15"
ClassMethod DayLabel(h As %Integer) As %String
{
    quit $zdate(h, 11)_" "_(+$piece($zdate(h, 3), "-", 3))
}

/// A number rounded to so many decimals, null when there is none
ClassMethod SetOrNull(object As %DynamicObject, name As %String, value As %String, decimals As %Integer) [ Private ]
{
    if value = "" {
        do object.%Set(name, "", "null")
    } else {
        do object.%Set(name, +$fnumber(value, "", decimals), "number")
    }
}

/// The goods that spoil first in damp air, with their stock at the warehouse that
/// has not expired. A part with no such stock is left out.
ClassMethod SoftGoods(todayH As %Integer) As %DynamicArray
{
    set list = []
    set items = ##class(AdventDesk.Config).Get("softGoods", ..#SOFTGOODS)
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .names)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT productId, quantity, expirationDate FROM SC_Data.ProductInventory WHERE siteLocationId = ? AND quantity > 0", ##class(AdventDesk.Config).WarehouseId())
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set expH = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("expirationDate"))
        // A lot without a date does not expire
        continue:(expH'="")&&(expH<todayH)
        do $increment(stock($zconvert(rs.%Get("productId"), "U")), +rs.%Get("quantity"))
    }
    for i = 1:1:$length(items, ",") {
        set item = $zstrip($piece(items, ",", i), "<>W")
        continue:(item="")||(+$get(stock($zconvert(item, "U")))'>0)
        set entry = {"item": (item), "itemName": ($get(names($zconvert(item, "U")), item))}
        do entry.%Set("quantity", stock($zconvert(item, "U")), "number")
        do list.%Push(entry)
    }
    quit list
}

/// Where the history comes from: the value of HumidityReading.source
Parameter SOURCE = "open-meteo-archive";

Parameter ATTRIBUTION = "Weather data by Open-Meteo.com (ERA5 reanalysis), CC BY 4.0";

/// Thresholds the answer counts damp days for, next to the one asked for
Parameter WHATIF = "70,75,80,85,90";

ClassMethod History() As %Status
{
    set threshold = $get(%request.Data("threshold", 1))
    if threshold = "" set threshold = ##class(AdventDesk.Config).HumidityThreshold()
    if '..ValidThreshold(threshold) quit ..BadRequest("threshold is a whole number from 40 to 100.")
    quit ..Send(..HistoryBody(+threshold))
}

ClassMethod ValidThreshold(threshold As %String) As %Boolean
{
    quit (threshold ? 1.3N) && (+threshold >= 40) && (+threshold <= 100)
}

ClassMethod HistoryBody(threshold As %Integer) As %DynamicObject
{
    set warehouse = ##class(AdventDesk.Config).WarehouseId()
    do ..Days(warehouse, .day, .total)

    set body = {"today": (##class(AdventDesk.Config).Today())}
    set body.location = {"id": (warehouse), "name": (..LocationName(warehouse))}
    set body.source = ..#SOURCE
    set body.attribution = ..#ATTRIBUTION
    set first = $order(day("")), last = $order(day(""), -1)
    do body.%Set("from", $select(first = "": "", 1: ##class(AdventDesk.Core.Dates).ToISO(first)), $select(first = "": "null", 1: "string"))
    do body.%Set("to", $select(last = "": "", 1: ##class(AdventDesk.Core.Dates).ToISO(last)), $select(last = "": "null", 1: "string"))
    do body.%Set("rangeLabel", $select(first = "": "", 1: ##class(AdventDesk.Core.Dates).RangeLabel(first, last)), $select(first = "": "null", 1: "string"))
    do body.%Set("readings", +$get(total("readings")), "number")
    do body.%Set("threshold", threshold, "number")
    do body.%Set("averagePct", $select(+$get(total("readings")) = 0: 0, 1: +$fnumber(total("humidity") / total("readings"), "", 1)), "number")

    set body.days = []
    set daysAbove = 0, run = 0, runFrom = "", spell = 0, spellFrom = "", spellTo = "", dampest = "", previous = ""
    set h = ""
    for {
        set h = $order(day(h))
        quit:h=""
        set pct = ..DayPct(.day, h)
        set entry = {"date": (##class(AdventDesk.Core.Dates).ToISO(h)), "label": (##class(AdventDesk.Core.Dates).ShortLabel(h))}
        do entry.%Set("humidityPct", pct, "number")
        do entry.%Set("peakPct", +$fnumber(day(h, "peak"), "", 0), "number")
        do entry.%Set("lowPct", +$fnumber(day(h, "low"), "", 0), "number")
        do entry.%Set("temperatureC", +$fnumber(day(h, "temperature") / day(h, "readings"), "", 1), "number")
        do entry.%Set("precipitationMm", +$fnumber(day(h, "precipitation"), "", 1), "number")
        do entry.%Set("above", pct > threshold, "boolean")
        do body.days.%Push(entry)

        // The dampest day is the earliest of the days with the highest average
        if (dampest = "") || (pct > ..DayPct(.day, dampest)) set dampest = h
        // A damp spell is a run of days above the threshold with no day missing
        if pct > threshold {
            set daysAbove = daysAbove + 1
            if (run = 0) || (h '= (previous + 1)) set run = 0, runFrom = h
            set run = run + 1, previous = h
            if run > spell set spell = run, spellFrom = runFrom, spellTo = h
        } else {
            set run = 0
        }
    }
    do body.%Set("daysAbove", daysAbove, "number")

    if dampest = "" {
        do body.%Set("dampest", "", "null")
    } else {
        set body.dampest = {"date": (##class(AdventDesk.Core.Dates).ToISO(dampest)), "label": (##class(AdventDesk.Core.Dates).ShortLabel(dampest))}
        do body.dampest.%Set("humidityPct", ..DayPct(.day, dampest), "number")
    }
    if spell = 0 {
        do body.%Set("longestSpell", "", "null")
    } else {
        set body.longestSpell = {"from": (##class(AdventDesk.Core.Dates).ToISO(spellFrom)), "to": (##class(AdventDesk.Core.Dates).ToISO(spellTo)), "label": (##class(AdventDesk.Core.Dates).RangeLabel(spellFrom, spellTo))}
        do body.longestSpell.%Set("days", spell, "number")
    }

    // How many days would have been damp at other thresholds: helps to pick one
    set body.thresholds = []
    for i = 1:1:$length(..#WHATIF, ",") {
        set other = +$piece(..#WHATIF, ",", i), count = 0, h = ""
        for {
            set h = $order(day(h))
            quit:h=""
            if ..DayPct(.day, h) > other set count = count + 1
        }
        set entry = {}
        do entry.%Set("threshold", other, "number")
        do entry.%Set("daysAbove", count, "number")
        do body.thresholds.%Push(entry)
    }
    quit body
}

/// Average humidity of a day, as a whole percentage
ClassMethod DayPct(ByRef day, h As %Integer) As %Integer
{
    quit +$fnumber(day(h, "humidity") / day(h, "readings"), "", 0)
}

/// Gathers the hourly readings of a location into days (UTC days, as the readings are):
/// day(h, "readings" | "humidity" | "peak" | "low" | "temperature" | "precipitation").
/// The days are added up here and not with GROUP BY, to keep the query plain.
ClassMethod Days(location As %String, Output day, Output total)
{
    kill day, total
    quit:'##class(AdventDesk.Setup.OwnDataset).HasObject()
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT readingTime, relativeHumidity, temperature, precipitation FROM SC_Data.HumidityReading WHERE kind = 'history' AND locationId = ?", location)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set h = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("readingTime")), humidity = rs.%Get("relativeHumidity")
        continue:(h="")||(humidity="")
        do $increment(day(h, "readings"))
        do $increment(day(h, "humidity"), humidity)
        do $increment(day(h, "temperature"), +rs.%Get("temperature"))
        do $increment(day(h, "precipitation"), +rs.%Get("precipitation"))
        if '$data(day(h, "peak")) || (humidity > day(h, "peak")) set day(h, "peak") = humidity
        if '$data(day(h, "low")) || (humidity < day(h, "low")) set day(h, "low") = humidity
        do $increment(total("readings"))
        do $increment(total("humidity"), humidity)
    }
}

ClassMethod LocationName(id As %String) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT name FROM SC_Data.Location WHERE uid = ?", id)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit id
    quit rs.%Get("name")
}

}
