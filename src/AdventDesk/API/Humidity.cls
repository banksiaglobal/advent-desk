/// GET /humidity/history: what the air at the warehouse was like, day by day.
/// Reads the hourly readings of the own dataset (own-dataset/humidity-history.csv),
/// which the installer loads into the SCO object HumidityReading.
/// A day counts as damp when its average humidity is above the threshold. The daily
/// maximum is no use for that: the air is close to saturated on most nights, so the
/// maximum is above 80% on almost every day of the history.
Class AdventDesk.API.Humidity Extends AdventDesk.API.Base
{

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
