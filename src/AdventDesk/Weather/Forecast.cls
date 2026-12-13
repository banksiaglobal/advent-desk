/// The humidity forecast for the warehouse, kept in the SCO data model.
///
/// The hours of the forecast go into HumidityReading (kind = forecast), next to the
/// history of the own dataset. The days go into HumidityDay, a second object this
/// class adds to the SCO data model: one record per location, day and scenario,
/// with the average humidity of the day. The cube AdventDeskHumidity and the SCO
/// Business KPI WarehouseHumidityHigh stand on those days.
///
/// There are two scenarios. "live" is the forecast of Open-Meteo. "storm" is a week
/// from a file of the own dataset (storm-forecast.csv), counted from the application
/// date, so the alert can be shown in a dry week. Both are kept; the setting
/// humidityScenario says which one the desk shows. To switch, in the terminal:
///   docker compose exec -T sco iris session IRIS -U SC '##class(AdventDesk.Weather.Forecast).Use("storm")'
/// A single request can play a scenario without switching (?scenario=storm, see Play()).
///
/// Nothing here deletes a record. A day that has passed stays as it was forecast.
Class AdventDesk.Weather.Forecast
{

/// Name of the day object in the SCO data model
Parameter OBJECT = "HumidityDay";

/// The class SCO generates for it
Parameter OBJECTCLASS = "SC.Data.HumidityDay";

/// The class of the hourly readings (see AdventDesk.Setup.OwnDataset)
Parameter READINGCLASS = "SC.Data.HumidityReading";

/// Days the desk looks ahead, the application date included
Parameter DAYS = 7;

Parameter LIVE = "live";

Parameter STORM = "storm";

/// HumidityDay.source of a live day and of a day from the scenario file
Parameter LIVESOURCE = "open-meteo";

Parameter FILESOURCE = "scenario-file";

/// The scenario file in the folder of the own dataset
Parameter STORMFILE = "storm-forecast.csv";

/// The definition of the day object, as the SCO data model API takes it.
/// SCO refuses a description with a colon, an underscore or a hyphen in it.
ClassMethod Definition() As %DynamicObject
{
    set definition = {"objectName": (..#OBJECT), "attributes": []}
    set definition.description = "Humidity forecast for a location, one record per day and scenario. Added by Advent Desk. The weather production writes it from the hourly forecast."
    do definition.attributes.%Push({"name": "locationId", "dataType": "String", "maxLength": 128, "required": 1, "description": "Location the day belongs to, a uid of the Location object"})
    do definition.attributes.%Push({"name": "forecastDate", "dataType": "DateTime", "required": 1, "description": "Start of the day the record is for, UTC"})
    do definition.attributes.%Push({"name": "scenario", "dataType": "String", "maxLength": 32, "required": 1, "description": "live for the forecast of the weather service, storm for the week of the scenario file"})
    do definition.attributes.%Push({"name": "humidity", "dataType": "Numeric", "required": 1, "description": "Average relative humidity of the day, percent"})
    do definition.attributes.%Push({"name": "peakHumidity", "dataType": "Numeric", "required": 0, "description": "Highest hourly relative humidity of the day, percent"})
    do definition.attributes.%Push({"name": "lowHumidity", "dataType": "Numeric", "required": 0, "description": "Lowest hourly relative humidity of the day, percent"})
    do definition.attributes.%Push({"name": "temperature", "dataType": "Numeric", "required": 0, "description": "Average air temperature of the day, degrees Celsius"})
    do definition.attributes.%Push({"name": "precipitation", "dataType": "Numeric", "required": 0, "description": "Rain and snow of the day, millimetres"})
    do definition.attributes.%Push({"name": "hours", "dataType": "Numeric", "required": 0, "description": "Hourly values the day stands on"})
    do definition.attributes.%Push({"name": "source", "dataType": "String", "maxLength": 64, "required": 0, "description": "Where the day comes from, the weather service or the scenario file"})
    do definition.attributes.%Push({"name": "fetchedTime", "dataType": "DateTime", "required": 0, "description": "When the forecast was last read, UTC"})
    quit definition
}

/// Adds the day object to the SCO data model when it is not there yet
ClassMethod EnsureObject(Output created As %Boolean) As %Status
{
    quit ##class(AdventDesk.Setup.OwnDataset).Ensure(..Definition(), ..#OBJECTCLASS, .created)
}

/// True when both humidity objects are in the SCO data model
ClassMethod HasObjects() As %Boolean
{
    quit ##class(%Dictionary.CompiledClass).%ExistsId(..#OBJECTCLASS) && ##class(%Dictionary.CompiledClass).%ExistsId(..#READINGCLASS)
}

/// The scenario the desk shows: live or storm. For a request that plays a scenario,
/// the one it plays.
ClassMethod Scenario() As %String
{
    if $get(%AdventDeskScenario) '= "" quit %AdventDeskScenario
    set scenario = ##class(AdventDesk.Config).Get("humidityScenario", ..#LIVE)
    quit $select(scenario = ..#STORM: ..#STORM, 1: ..#LIVE)
}

/// Has this process answer for a scenario until EndPlay(), whatever the setting
/// says: "what would the desk say in the storm week?". Nothing is stored and no
/// issue is raised: the scenario lives in a variable of the process, the days of
/// both scenarios are in SCO already, and the REST dispatcher ends the play with
/// the request (AdventDesk.API.Dispatch). The setting itself is changed by Use().
ClassMethod Play(scenario As %String) As %Status
{
    do ..EndPlay()
    if (scenario '= ..#LIVE) && (scenario '= ..#STORM) quit $$$ERROR($$$GeneralError, "The scenario is "_..#LIVE_" or "_..#STORM_", not '"_scenario_"'")
    set %AdventDeskScenario = scenario
    quit $$$OK
}

ClassMethod EndPlay()
{
    kill %AdventDeskScenario
}

/// True while this process plays a scenario
ClassMethod Playing() As %Boolean
{
    quit $get(%AdventDeskScenario) '= ""
}

/// Switches the scenario and brings the days and the cube up to date. For the terminal.
ClassMethod Use(scenario As %String = "live") As %Status
{
    if (scenario '= ..#LIVE) && (scenario '= ..#STORM) {
        write !, "[humidity] the scenario is ", ..#LIVE, " or ", ..#STORM, !
        quit $$$ERROR($$$GeneralError, "Unknown scenario '"_scenario_"'")
    }
    if (scenario = ..#STORM) && (..StormFile() = "") {
        write !, "[humidity] no ", ..#STORMFILE, " in the folder of the own dataset, run the installation first", !
        quit $$$ERROR($$$GeneralError, "No scenario file")
    }
    do ##class(AdventDesk.Config).Set("humidityScenario", scenario)
    set sc = ..Refresh(.report)
    write !, "[humidity] scenario ", scenario, ": ", report, !
    // The damp days of this scenario get their SCO issues, those of the other lose them
    quit $system.Status.AppendStatus(sc, ##class(AdventDesk.Issues.Sco).Raise())
}

/// Reads the live forecast and stores it, renews the days of the storm scenario and
/// builds the cube again. Called by the installer and by the nightly task; the
/// production does the same in two steps, every hour. Without a network the live
/// days stay as they are and the status says why.
ClassMethod Refresh(Output report As %String) As %Status
{
    set report = ""
    if '..HasObjects() {
        set report = "the humidity objects are not in the SCO data model"
        quit $$$ERROR($$$GeneralError, report)
    }
    set fetched = ..Fetch(.hours)
    if $$$ISOK(fetched) {
        set sc = ..Store(##class(AdventDesk.Config).WarehouseId(), .hours, ..Now(), .stored)
        set report = stored_" live day(s)"
    } else {
        set sc = fetched
        set report = "no live forecast ("_$system.Status.GetOneErrorText(fetched)_")"
    }
    set sc = $system.Status.AppendStatus(sc, ..Roll(.storm))
    set report = report_", "_storm_" storm day(s)"
    quit sc
}

/// What does not need the network: the days of the storm scenario from the
/// application date on, and the cube, which judges every day against that date.
ClassMethod Roll(Output storm As %Integer) As %Status
{
    set storm = 0
    if '..HasObjects() quit $$$OK
    set sc = ..StoreStorm(.storm)
    quit $system.Status.AppendStatus(sc, ##class(AdventDesk.Analytics.Kpi).BuildHumidity())
}

/// The forecast for the warehouse from Open-Meteo, from the application date on
ClassMethod Fetch(Output hours) As %Status
{
    kill hours
    set hours = 0
    set warehouse = ##class(AdventDesk.API.Meta).Warehouse()
    if (warehouse.latitude = "") || (warehouse.longitude = "") quit $$$ERROR($$$GeneralError, "The warehouse has no coordinates")
    // A frozen application date may lie before the day of the clock (UTC, as the forecast is)
    set pastDays = $piece($ztimestamp, ",", 1) - ##class(AdventDesk.Config).TodayH()
    quit ##class(AdventDesk.Weather.OpenMeteo).Fetch(warehouse.latitude, warehouse.longitude, $select(pastDays > 0: pastDays, 1: 0), .hours)
}

/// Stores hours of the live forecast for a location: the hours themselves as
/// HumidityReading (kind = forecast) and their days as HumidityDay (scenario = live).
/// Only the application date and the days after it are stored. A record that is
/// already there is updated: a forecast gets better as the day comes closer.
ClassMethod Store(location As %String, ByRef hours, fetchedTime As %String, Output days As %Integer) As %Status
{
    set days = 0
    set sc = $$$OK
    try {
        set todayH = ##class(AdventDesk.Config).TodayH()
        for i = 1:1:+$get(hours) {
            set time = $list(hours(i), 1)
            continue:##class(AdventDesk.Core.Dates).ToH(time)<todayH
            set uid = ##class(AdventDesk.Setup.OwnDataset).ReadingUid("forecast", location, time)
            set reading = ..Open(..#READINGCLASS, uid)
            set reading.locationId = location, reading.readingTime = time, reading.kind = "forecast", reading.source = ..#LIVESOURCE
            set reading.relativeHumidity = $list(hours(i), 2), reading.temperature = $listget(hours(i), 3)
            set reading.dewPoint = $listget(hours(i), 4), reading.precipitation = $listget(hours(i), 5)
            $$$ThrowOnError(reading.%Save())
        }
        do ..Summarise(.hours, .day)
        $$$ThrowOnError(..StoreDays(location, ..#LIVE, ..#LIVESOURCE, .day, fetchedTime, todayH, .days))
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Gathers hours into UTC days:
/// day(h) = $listbuild(average humidity, peak, low, average temperature, precipitation, hours)
ClassMethod Summarise(ByRef hours, Output day)
{
    kill day
    for i = 1:1:+$get(hours) {
        set h = ##class(AdventDesk.Core.Dates).ToH($list(hours(i), 1)), humidity = $list(hours(i), 2)
        continue:(h="")||(humidity="")
        do $increment(sum(h, "hours"))
        do $increment(sum(h, "humidity"), humidity)
        if '$data(sum(h, "peak")) || (humidity > sum(h, "peak")) set sum(h, "peak") = humidity
        if '$data(sum(h, "low")) || (humidity < sum(h, "low")) set sum(h, "low") = humidity
        if $listget(hours(i), 3) '= "" do $increment(sum(h, "temperature"), $list(hours(i), 3)), $increment(sum(h, "temperatures"))
        if $listget(hours(i), 5) '= "" do $increment(sum(h, "precipitation"), $list(hours(i), 5))
    }
    set h = ""
    for {
        set h = $order(sum(h))
        quit:h=""
        set temperature = $select(+$get(sum(h, "temperatures")) = 0: "", 1: +$fnumber(sum(h, "temperature") / sum(h, "temperatures"), "", 1))
        set precipitation = $select($data(sum(h, "precipitation")): +$fnumber(sum(h, "precipitation"), "", 1), 1: "")
        set day(h) = $listbuild(+$fnumber(sum(h, "humidity") / sum(h, "hours"), "", 1), +sum(h, "peak"), +sum(h, "low"), temperature, precipitation, sum(h, "hours"))
    }
}

/// Stores days of one scenario for a location, from fromH on.
/// The uid of a day is made of its scenario, location and date: hum-day-live-LOC-WARE-001-20261215
ClassMethod StoreDays(location As %String, scenario As %String, source As %String, ByRef day, fetchedTime As %String, fromH As %Integer, Output stored As %Integer) As %Status
{
    set stored = 0
    set sc = $$$OK
    try {
        set h = ""
        for {
            set h = $order(day(h), 1, values)
            quit:h=""
            continue:h<fromH
            set record = ..Open(..#OBJECTCLASS, ..DayUid(scenario, location, h))
            set record.locationId = location, record.forecastDate = ##class(AdventDesk.Core.Dates).ToISO(h)_" 00:00:00"
            set record.scenario = scenario, record.source = source, record.fetchedTime = fetchedTime
            set record.humidity = $list(values, 1), record.peakHumidity = $listget(values, 2), record.lowHumidity = $listget(values, 3)
            set record.temperature = $listget(values, 4), record.precipitation = $listget(values, 5), record.hours = $listget(values, 6)
            $$$ThrowOnError(record.%Save())
            set stored = stored + 1
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

ClassMethod DayUid(scenario As %String, location As %String, h As %Integer) As %String
{
    quit "hum-day-"_scenario_"-"_location_"-"_$translate(##class(AdventDesk.Core.Dates).ToISO(h), "-")
}

/// The record with this uid, a new one when there is none
ClassMethod Open(class As %String, uid As %String) As %Persistent [ Private ]
{
    set record = $classmethod(class, "uidIndexOpen", uid)
    if $isobject(record) quit record
    set record = $classmethod(class, "%New")
    set record.uid = uid
    quit record
}

/// The scenario file, "" when the folder of the own dataset is not known or has none
ClassMethod StormFile() As %String
{
    set dir = ##class(AdventDesk.Setup.OwnDataset).KnownDir()
    if dir = "" quit ""
    quit $select(##class(%File).Exists(dir_..#STORMFILE): dir_..#STORMFILE, 1: "")
}

/// Stores the week of the scenario file as the days from the application date on.
/// Without the file nothing is done.
ClassMethod StoreStorm(Output stored As %Integer) As %Status
{
    set stored = 0
    set file = ..StormFile()
    if file = "" quit $$$OK
    set todayH = ##class(AdventDesk.Config).TodayH()
    set sc = ..ReadStorm(file, todayH, .day)
    if $$$ISERR(sc) quit sc
    quit ..StoreDays(##class(AdventDesk.Config).WarehouseId(), ..#STORM, ..#FILESOURCE, .day, ..Now(), todayH, .stored)
}

/// Reads the scenario file into days counted from todayH, in the form of Summarise().
/// Header: DayOffset,RelativeHumidity,PeakHumidity,LowHumidity,Temperature,Precipitation
ClassMethod ReadStorm(file As %String, todayH As %Integer, Output day) As %Status
{
    kill day
    set sc = $$$OK
    try {
        $$$ThrowOnError(##class(AdventDesk.Setup.OwnDataset).OpenCsv(file, .stream, .col))
        for name = "dayoffset", "relativehumidity" {
            if '$data(col(name)) $$$ThrowStatus($$$ERROR($$$GeneralError, file_" has no '"_name_"' column"))
        }
        while 'stream.AtEnd {
            set line = $zstrip(stream.ReadLine(), "*C")
            continue:line=""
            set row = ##class(AdventDesk.Setup.Dataset).SplitCsvLine(line)
            set offset = ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "dayoffset"), humidity = ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "relativehumidity")
            continue:(offset'?1.3N)||'$isvalidnum(humidity)
            set day(todayH + offset) = $listbuild(+humidity, ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "peakhumidity"), ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "lowhumidity"), ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "temperature"), ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "precipitation"), 24)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// The stored days of a scenario for a location, both ends included:
/// day(h, "humidity" | "peak" | "low" | "temperature" | "precipitation" | "source" | "fetched")
ClassMethod Days(location As %String, scenario As %String, fromH As %Integer, toH As %Integer, Output day)
{
    kill day
    quit:'##class(%Dictionary.CompiledClass).%ExistsId(..#OBJECTCLASS)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT forecastDate, humidity, peakHumidity, lowHumidity, temperature, precipitation, source, fetchedTime FROM SC_Data."_..#OBJECT_" WHERE locationId = ? AND scenario = ?", location, scenario)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set h = ##class(AdventDesk.Core.Dates).ToH(rs.%Get("forecastDate"))
        continue:(h="")||(h<fromH)||(h>toH)||(rs.%Get("humidity")="")
        set day(h, "humidity") = +rs.%Get("humidity")
        set day(h, "peak") = rs.%Get("peakHumidity"), day(h, "low") = rs.%Get("lowHumidity")
        set day(h, "temperature") = rs.%Get("temperature"), day(h, "precipitation") = rs.%Get("precipitation")
        set day(h, "source") = rs.%Get("source"), day(h, "fetched") = rs.%Get("fetchedTime")
    }
}

/// The days the desk shows: the scenario in use, DAYS days from the application date
ClassMethod Ahead(Output day)
{
    set todayH = ##class(AdventDesk.Config).TodayH()
    do ..Days(##class(AdventDesk.Config).WarehouseId(), ..Scenario(), todayH, todayH + ..#DAYS - 1, .day)
}

/// Average humidity of a stored day as a whole percentage, as the desk shows it
ClassMethod Pct(humidity As %Numeric) As %Integer
{
    quit +$fnumber(humidity, "", 0)
}

/// How a day of a scenario stands on the application date:
/// "unused" when its scenario is not the one in use, "past", "later" when it lies
/// beyond the days the desk looks ahead, "damp" when its average humidity, as the
/// desk shows it, is above the threshold, "normal" otherwise.
ClassMethod Outlook(dayH As %Integer, humidity As %Numeric, scenario As %String, todayH As %Integer, threshold As %Numeric, inUse As %String) As %String
{
    if scenario '= inUse quit "unused"
    if dayH < todayH quit "past"
    if dayH > (todayH + ..#DAYS - 1) quit "later"
    quit $select(..Pct(humidity) > threshold: "damp", 1: "normal")
}

/// The moment of the server clock in UTC, YYYY-MM-DD HH:MM:SS
ClassMethod Now() As %String
{
    quit $zdatetime($ztimestamp, 3, 1)
}

}
