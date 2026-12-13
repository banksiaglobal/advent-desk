/// Tests of the humidity forecast: the answer of Open-Meteo taken apart, hours
/// gathered into days, the days in the SCO data model, the scenario file,
/// GET /humidity, the threshold in the SCO Business KPI and the coupon of Today.
/// None of them needs the network: the answer of Open-Meteo is a text here, and the
/// numbers come from the storm scenario, which is a file of the own dataset.
/// What a test stores goes into a transaction that is rolled back; the settings a
/// test changes are put back.
Class AdventDesk.Test.Forecast Extends %UnitTest.TestCase
{

/// An answer of Open-Meteo, cut down to two days of three hours
Parameter ANSWER = "{""latitude"":40.26,""longitude"":-76.8,""hourly_units"":{""time"":""iso8601""},""hourly"":{""time"":[""2026-12-15T00:00"",""2026-12-15T01:00"",""2026-12-15T02:00"",""2026-12-16T00:00"",""2026-12-16T01:00"",""2026-12-16T02:00""],""relative_humidity_2m"":[90,null,81,60,70,71],""temperature_2m"":[8.4,8.0,7.5,2.0,null,3.0],""dew_point_2m"":[7.6,7.0,6.1,-1.0,-0.5,0],""precipitation"":[0.4,0.0,1.1,0.0,0.0,0.0]}}";

Method TestOpenMeteoAnswer()
{
    do ##class(AdventDesk.Weather.OpenMeteo).Parse({}.%FromJSON(..#ANSWER), .hours)
    do $$$AssertEquals(hours, 5, "an hour without humidity is left out")
    do $$$AssertEquals($listtostring(hours(1)), "2026-12-15 00:00:00,90,8.4,7.6,.4", "the first hour, with its time as SCO keeps it")
    do $$$AssertEquals($list(hours(2), 1)_" "_$list(hours(2), 2), "2026-12-15 02:00:00 81", "the hour after the gap")
    do $$$AssertEquals($list(hours(4), 3), "", "a missing temperature stays empty")
    do ##class(AdventDesk.Weather.OpenMeteo).Parse({"error": true}, .hours)
    do $$$AssertEquals(hours, 0, "an answer without hours gives none")

    set path = ##class(AdventDesk.Weather.OpenMeteo).Path(40.26407, -76.79541)
    do $$$AssertTrue(path [ "latitude=40.26407&longitude=-76.79541", "the point on the map")
    do $$$AssertTrue(path [ "relative_humidity_2m", "humidity is asked for")
    do $$$AssertTrue(path [ "timezone=UTC", "in UTC, as the history is")
    do $$$AssertTrue(path '[ "past_days", "no days back unless asked")
    do $$$AssertTrue(##class(AdventDesk.Weather.OpenMeteo).Path(40, -76, 3) [ "&past_days=3", "days back for a frozen date")
    do $$$AssertTrue(##class(AdventDesk.Weather.OpenMeteo).Path(40, -76, 400) [ "&past_days=92", "as far back as the API goes")
}

Method TestHoursIntoDays()
{
    do ##class(AdventDesk.Weather.OpenMeteo).Parse({}.%FromJSON(..#ANSWER), .hours)
    do ##class(AdventDesk.Weather.Forecast).Summarise(.hours, .day)
    set first = $zdateh("2026-12-15", 3)
    do $$$AssertEquals($order(day(""))_" "_$order(day(""), -1), first_" "_(first + 1), "two days")
    do $$$AssertEquals($listtostring(day(first)), "85.5,90,81,8,1.5,2", "average, peak, low, temperature, rain and hours of the first")
    do $$$AssertEquals($listtostring(day(first + 1)), "67,71,60,2.5,0,3", "and of the second: the temperature is averaged over the hours that have one")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Pct(85.5), 86, "the desk shows whole percentages")
}

Method TestOutlook()
{
    set today = $zdateh("2026-12-11", 3)
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Outlook(today, 86, "live", today, 80, "live"), "damp", "above the threshold")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Outlook(today, 80, "live", today, 80, "live"), "normal", "at the threshold is not above it")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Outlook(today, 80.4, "live", today, 80, "live"), "normal", "judged as the desk shows it: 80.4 is 80")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Outlook(today, 80.5, "live", today, 80, "live"), "damp", "and 80.5 is 81")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Outlook(today + 6, 95, "live", today, 80, "live"), "damp", "the seventh day is still looked at")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Outlook(today + 7, 95, "live", today, 80, "live"), "later", "the eighth is not")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Outlook(today - 1, 95, "live", today, 80, "live"), "past", "yesterday is over")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Outlook(today, 95, "storm", today, 80, "live"), "unused", "a day of the scenario that is not in use")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).Outlook("2020-01-01 00:00:00", 95, ##class(AdventDesk.Weather.Forecast).Scenario()), "Past", "the cube says it with a capital")
    do $$$AssertEquals(##class(AdventDesk.Analytics.Facts).HumidityAhead("2020-01-01 00:00:00", 95, ##class(AdventDesk.Weather.Forecast).Scenario()), "", "and measures only the days ahead")
}

Method TestObjectsAreInSco()
{
    do $$$AssertTrue(##class(AdventDesk.Weather.Forecast).HasObjects(), "HumidityReading and HumidityDay are objects of the SCO data model")
    do $$$AssertTrue(##class(%Dictionary.CompiledClass).%OpenId("SC.Data.HumidityDay").PrimarySuper [ "~SC.Core.Data.CustomObjectBase~", "the day object was made by SCO as a custom object")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).DayUid("live", "LOC-WARE-001", $zdateh("2026-12-15", 3)), "hum-day-live-LOC-WARE-001-20261215", "scenario, location and date make the uid of a day")
    do $$$AssertStatusOK(##class(AdventDesk.Analytics.HumidityCube).Ensure(.made), "the cube class is there")
    do $$$AssertEquals(made, 0, "and is not made twice")
    do $$$AssertTrue(##class(%DeepSee.Utils).%CubeExists("AdventDeskHumidity"), "with its cube")
}

/// Stores a forecast for a location that does not exist, twice, and rolls it back
Method TestStore()
{
    set location = "TEST-LOC-FORECAST", todayH = ##class(AdventDesk.Config).TodayH()
    set today = $zdate(todayH, 3), tomorrow = $zdate(todayH + 1, 3), yesterday = $zdate(todayH - 1, 3)
    set hours = 5
    set hours(1) = $listbuild(yesterday_" 23:00:00", 99, 1, 0, 0)
    set hours(2) = $listbuild(today_" 00:00:00", 70, 5, 1, 0)
    set hours(3) = $listbuild(today_" 01:00:00", 90, 7, 3, 2.5)
    set hours(4) = $listbuild(tomorrow_" 00:00:00", 60, 4, 0, 0)
    set hours(5) = $listbuild(tomorrow_" 01:00:00", 61, "", "", "")

    tstart
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Weather.Forecast).Store(location, .hours, "2026-12-11 06:00:00", .days), "a forecast is stored")
        do $$$AssertEquals(days, 2, "the application date and the day after: yesterday is left out")
        do ##class(AdventDesk.Weather.Forecast).Days(location, "live", todayH - 5, todayH + 5, .day)
        do $$$AssertEquals($order(day(""))_" "_$order(day(""), -1), todayH_" "_(todayH + 1), "the days read back")
        do $$$AssertEquals(day(todayH, "humidity")_" "_day(todayH, "peak")_" "_day(todayH, "low")_" "_day(todayH, "temperature")_" "_day(todayH, "precipitation"), "80 90 70 6 2.5", "the application date")
        do $$$AssertEquals(day(todayH, "source")_" "_day(todayH, "fetched"), "open-meteo 2026-12-11 06:00:00", "where it comes from and when it was read")
        do $$$AssertEquals(..Count("SC_Data.HumidityReading", location), 4, "the hours are kept as readings")
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT relativeHumidity, kind, source FROM SC_Data.HumidityReading WHERE uid = ?", ##class(AdventDesk.Setup.OwnDataset).ReadingUid("forecast", location, today_" 01:00:00"))
        do $$$AssertTrue(rs.%Next() && (rs.%Get("relativeHumidity") = 90) && (rs.%Get("kind") = "forecast") && (rs.%Get("source") = "open-meteo"), "as a forecast of Open-Meteo")

        // A newer forecast replaces the older one
        set hours(3) = $listbuild(today_" 01:00:00", 100, 7, 3, 2.5)
        do $$$AssertStatusOK(##class(AdventDesk.Weather.Forecast).Store(location, .hours, "2026-12-11 07:00:00", .days), "a newer forecast is stored")
        do ##class(AdventDesk.Weather.Forecast).Days(location, "live", todayH, todayH, .day)
        do $$$AssertEquals(day(todayH, "humidity")_" "_day(todayH, "fetched"), "85 2026-12-11 07:00:00", "the day is updated")
        do $$$AssertEquals(..Count("SC_Data.HumidityReading", location)_" "_..Count("SC_Data.HumidityDay", location), "4 2", "and nothing is there twice")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    trollback
    do $$$AssertEquals(..Count("SC_Data.HumidityReading", location)_" "_..Count("SC_Data.HumidityDay", location), "0 0", "nothing is left behind")
}

/// The scenario file is the last week of the humidity history
Method TestStormFile()
{
    set file = ##class(AdventDesk.Weather.Forecast).StormFile()
    if file = "" {
        do $$$AssertSkipped("this instance was installed without the own-dataset folder")
        quit
    }
    set todayH = $zdateh("2026-12-11", 3)
    do $$$AssertStatusOK(##class(AdventDesk.Weather.Forecast).ReadStorm(file, todayH, .day), "the file is read")
    do $$$AssertEquals($order(day(""))_" "_$order(day(""), -1), todayH_" "_(todayH + 6), "seven days from the date given")
    do $$$AssertEquals($listtostring(day(todayH)), "64.3,83,44,7.2,0.0,24", "the first day: November 29 of the history")
    do $$$AssertEquals($list(day(todayH + 6), 1)_" "_$list(day(todayH + 6), 2), "93 100", "the last: December 5, the dampest day of the history")
}

/// GET /humidity, the coupon and the to-do of Today, on the storm scenario
Method TestStormOnTheDesk()
{
    if ##class(AdventDesk.Weather.Forecast).StormFile() = "" {
        do $$$AssertSkipped("this instance was installed without the own-dataset folder")
        quit
    }
    set todayH = ##class(AdventDesk.Config).TodayH()
    set scenario = ##class(AdventDesk.Config).Get("humidityScenario"), threshold = ##class(AdventDesk.Config).HumidityThreshold()
    do ..StormIssues(.before)
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Weather.Forecast).StoreStorm(.stored), "the week of the file is in SCO")
        do $$$AssertEquals(stored, 7, "seven days")
        do ##class(AdventDesk.Config).Set("humidityScenario", "storm")
        do $$$AssertStatusOK(##class(AdventDesk.API.Humidity).StoreThreshold(80), "the threshold is 80")

        set body = ##class(AdventDesk.API.Humidity).ForecastBody()
        do $$$AssertEquals(body.today, ##class(AdventDesk.Config).Today(), "the application date")
        do $$$AssertEquals(body.location.id_" "_body.location.name, "LOC-WARE-001 CrunchCo Distribution Center", "the warehouse")
        do $$$AssertEquals(body.source_" "_body.scenario, "scenario-file storm", "the scenario and where its days come from")
        do $$$AssertEquals(body.%IsDefined("attribution"), 0, "no credit to a weather service for a file")
        do $$$AssertEquals(body.threshold_" "_body.kpi.name_" "_body.kpi.watchingThreshold_" "_body.kpi.warningThreshold, "80 WarehouseHumidityHigh 70 80", "the threshold and the KPI it lives in")
        do $$$AssertEquals(body.forecast.%Size(), 7, "seven days")
        set list = ""
        set iterator = body.forecast.%GetIterator()
        while iterator.%GetNext(.index, .day) {
            set list = list_$select(list = "": "", 1: " ")_day.humidityPct_$select(day.above: "!", 1: "")
            do $$$AssertEquals(day.date_" "_day.label, $zdate(todayH + index, 3)_" "_$zdate(todayH + index, 11)_" "_(+$piece($zdate(todayH + index, 3), "-", 3)), "day "_(index + 1)_" has its date and label")
        }
        do $$$AssertEquals(list, "64 75 65 82! 83! 84! 93!", "the averages, damp above 80")
        do $$$AssertEquals(body.daysAbove, 4, "four damp days")
        do $$$AssertEquals(body.peak.date_" "_body.peak.humidityPct, $zdate(todayH + 6, 3)_" 93", "the peak on the last day")
        set first = body.forecast.%Get(0)
        do $$$AssertEquals(first.peakPct_" "_first.lowPct_" "_first.temperatureC_" "_first.precipitationMm_" "_first.%GetTypeOf("above"), "83 44 7.2 0 boolean", "peak, low, temperature and rain of a day")
        do $$$AssertTrue(body.fetchedAt ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z", "when the days were read, in ISO 8601")

        set goods = body.softGoods
        do $$$AssertTrue(goods.%Size() > 0, "soft goods on the shelves")
        do $$$AssertEquals(goods.%Get(0).item_" "_goods.%Get(0).itemName, "PART003 Butter Sugar Cookies (12 ct)", "the most delicate first")
        do $$$AssertTrue(goods.%Get(0).quantity > 0, "with stock that has not expired")

        set coupon = ##class(AdventDesk.API.Today).HumidityCoupon(body)
        do $$$AssertEquals(coupon.code_" "_coupon.value_" "_coupon.display_" "_coupon.unit_" "_coupon.status_" "_coupon.target, "HUM 93 93% percent warning humidity", "the coupon of Today")
        do $$$AssertEquals(coupon.note, $zdate(todayH + 6, 11)_", storm scenario", "says which day and that it is the scenario")
        set todo = ##class(AdventDesk.API.Today).HumidityTodo(body)
        do $$$AssertEquals(todo.title, "Clear the loading dock by "_$zdate(todayH + 2, 12)_" evening", "the to-do names the evening before the first damp day")
        do $$$AssertTrue(todo.why [ ("82% "_$zdate(todayH + 3, 12)), "and the damp days")
        do $$$AssertTrue(todo.why [ (" and 93% "_$zdate(todayH + 6, 12)_"."), "to the last one")
        do $$$AssertEquals(todo.status_" "_todo.target, "warning humidity", "it opens the humidity screen")

        // A higher threshold: SCO takes it into the KPI definition, and fewer days are damp
        do $$$AssertStatusOK(##class(AdventDesk.API.Humidity).StoreThreshold(90), "the threshold is raised to 90")
        do $$$AssertEquals(##class(AdventDesk.Config).HumidityThreshold()_" "_##class(AdventDesk.Config).HumidityWatching(), "90 80", "the settings follow")
        if ##class(AdventDesk.Setup.Dataset).IsLoaded() {
            do $$$AssertEquals(##class(AdventDesk.Analytics.Kpi).Definition("WarehouseHumidityHigh").warningThreshold, 90, "the SCO Business KPI holds it")
            do $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).HumidityIsCurrent(), "the cube was built for the storm and the new threshold")
            do $$$AssertTrue(##class(AdventDesk.Analytics.Kpi).Value("WarehouseHumidityHigh", .value), "so SCO answers for the KPI")
            do $$$AssertEquals(value, 93, "with the peak of the storm")
            do $$$AssertEquals(..Members("Damp"), 1, "one damp day on the cube")
            do $$$AssertEquals(##class(AdventDesk.API.Today).HumidityCoupon(##class(AdventDesk.API.Humidity).ForecastBody()).source, "sco-kpi", "and the coupon is the KPI")
        }
        set body = ##class(AdventDesk.API.Humidity).ForecastBody()
        do $$$AssertEquals(body.daysAbove_" "_body.threshold_" "_body.kpi.watchingThreshold, "1 90 80", "one damp day at 90")
        do $$$AssertEquals(##class(AdventDesk.API.Today).HumidityTodo(body).title, "Clear the loading dock by "_$zdate(todayH + 5, 12)_" evening", "and the dock can wait")
        do $$$AssertStatusOK(##class(AdventDesk.API.Humidity).StoreThreshold(100), "the threshold is raised to 100")
        set body = ##class(AdventDesk.API.Humidity).ForecastBody()
        do $$$AssertEquals(body.daysAbove, 0, "no damp day at 100")
        do $$$AssertEquals(##class(AdventDesk.API.Today).HumidityTodo(body), "", "and no to-do")
        do $$$AssertEquals(##class(AdventDesk.API.Today).HumidityCoupon(body).status, "watching", "the coupon is still worth watching")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    // Back to what it was
    if scenario = "" { kill ^AdventDesk.Config("humidityScenario") } else { do ##class(AdventDesk.Config).Set("humidityScenario", scenario) }
    do $$$AssertStatusOK(##class(AdventDesk.API.Humidity).StoreThreshold(threshold), "the threshold is put back")
    do $$$AssertEquals(##class(AdventDesk.Config).HumidityThreshold(), threshold, "as it was")
    do $$$AssertStatusOK(##class(AdventDesk.Analytics.Kpi).BuildHumidity(), "and the cube is built for it")
    // SCO looks at the issue KPIs every minute. When that minute fell into this
    // test, the damp days of the storm got issues and those of the scenario in use
    // lost theirs: the first are deleted, the second are opened again.
    if ##class(AdventDesk.Setup.Dataset).IsLoaded() do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Raise(), "the SCO issues are those of the scenario in use again")
    do ..StormIssues(.after)
    set uid = ""
    for {
        set uid = $order(after(uid))
        quit:uid=""
        if '$data(before(uid)) do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(uid), "an issue the storm of this test raised is deleted")
    }
}

/// The storm week played for one request (?scenario=storm): the desk answers as in
/// the storm, and neither the setting, the cube, the brief nor the SCO issues change
Method TestStormPlayed()
{
    if ##class(AdventDesk.Weather.Forecast).StormFile() = "" {
        do $$$AssertSkipped("this instance was installed without the own-dataset folder")
        quit
    }
    set todayH = ##class(AdventDesk.Config).TodayH()
    set setting = ##class(AdventDesk.Config).Get("humidityScenario"), key = ##class(AdventDesk.Config).Get("humidityCubeKey")
    set inUse = ##class(AdventDesk.Weather.Forecast).Scenario(), threshold = ##class(AdventDesk.Config).HumidityThreshold()
    set kept = $data(^AdventDesk.Summary)
    do ..StormIssues(.before)

    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Playing(), 0, "no scenario is played to begin with")
    do $$$AssertStatusNotOK(##class(AdventDesk.Weather.Forecast).Play("blizzard"), "a scenario the desk does not have")
    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Playing()_" "_##class(AdventDesk.Weather.Forecast).Scenario(), "0 "_inUse, "is not played")
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Weather.Forecast).Play("storm"), "the storm is played")
        do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Playing()_" "_##class(AdventDesk.Weather.Forecast).Scenario(), "1 storm", "the desk shows it")
        do $$$AssertEquals(##class(AdventDesk.Config).Get("humidityScenario"), setting, "and the setting stays as it was")

        set body = ##class(AdventDesk.API.Humidity).ForecastBody()
        do $$$AssertEquals(body.source_" "_body.scenario, "scenario-file storm", "GET /humidity answers with the week of the file")
        do $$$AssertEquals(body.forecast.%Size(), 7, "seven days, as the installer stored them")
        do $$$AssertEquals(body.forecast.%Get(0).date_" "_body.forecast.%Get(6).humidityPct, $zdate(todayH, 3)_" 93", "from the application date to the dampest day")
        if threshold = 80 do $$$AssertEquals(body.daysAbove, 4, "four damp days at 80")

        set today = ##class(AdventDesk.API.Today).Body()
        set coupon = "", todo = ""
        set iterator = today.coupons.%GetIterator()
        while iterator.%GetNext(.index, .entry) { if entry.code = "HUM" set coupon = entry }
        set iterator = today.todos.%GetIterator()
        while iterator.%GetNext(.index, .entry) { if entry.target = "humidity" set todo = entry }
        do $$$AssertEquals(coupon.display_" "_coupon.note, "93% "_$zdate(todayH + 6, 11)_", storm scenario", "the coupon of Today is the peak of the storm")
        if inUse '= "storm" do $$$AssertEquals(coupon.source, "sql", "not the KPI: its cube is of the scenario in use")
        if threshold < 93 {
            do $$$AssertTrue($isobject(todo), "and Today has the to-do of the dock")
            if $isobject(todo) do $$$AssertTrue(todo.why [ "Storm scenario: humidity ", "which says it is the scenario")
        }
        set brief = ##class(AdventDesk.Summary.Brief).Body()
        do $$$AssertEquals(brief.source_"|"_brief.reason, "template|preview", "the brief is the template")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    do ##class(AdventDesk.Weather.Forecast).EndPlay()

    do $$$AssertEquals(##class(AdventDesk.Weather.Forecast).Playing()_" "_##class(AdventDesk.Weather.Forecast).Scenario(), "0 "_inUse, "afterwards the desk shows its own scenario again")
    do $$$AssertEquals(##class(AdventDesk.Config).Get("humidityScenario")_"|"_##class(AdventDesk.Config).Get("humidityCubeKey"), setting_"|"_key, "the setting and the cube were left alone")
    do $$$AssertEquals($data(^AdventDesk.Summary), kept, "no brief was kept")
    do ..StormIssues(.after)
    set raised = 0, uid = ""
    for {
        set uid = $order(after(uid))
        quit:uid=""
        if '$data(before(uid)) set raised = raised + 1
    }
    do $$$AssertEquals(raised, 0, "and SCO raised no issue about a day of the storm")
}

/// The SCO issues about a day of the storm scenario: issue(uid) = 1
Method StormIssues(Output issue)
{
    kill issue
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Issue WHERE impactedObjectType = 'HumidityDay' AND impactedObjectId %STARTSWITH 'hum-day-storm-'")
    quit:rs.%SQLCODE<0
    while rs.%Next() { set issue(rs.%Get("uid")) = 1 }
}

/// The answer as it stands, whatever the forecast is: it agrees with itself
Method TestForecastAgreesWithItself()
{
    set body = ##class(AdventDesk.API.Humidity).ForecastBody()
    set todayH = ##class(AdventDesk.Config).TodayH()
    do $$$AssertTrue(body.forecast.%Size() <= 7, "seven days at most")
    set above = 0, highest = "", previous = todayH - 1, ordered = 1
    set iterator = body.forecast.%GetIterator()
    while iterator.%GetNext(.index, .day) {
        set h = $zdateh(day.date, 3)
        if (h <= previous) || (h > (todayH + 6)) set ordered = 0
        set previous = h
        if day.above '= (day.humidityPct > body.threshold) set ordered = 0
        if day.above set above = above + 1
        if (highest = "") || (day.humidityPct > highest) set highest = day.humidityPct
    }
    do $$$AssertTrue(ordered, "the days are in order, within the week, and damp when above the threshold")
    do $$$AssertEquals(body.daysAbove, above, "the damp days are counted")
    if highest = "" {
        do $$$AssertEquals(body.%GetTypeOf("peak"), "null", "no forecast, no peak")
        do $$$AssertEquals(##class(AdventDesk.API.Today).HumidityCoupon(body), "", "and no coupon")
    } else {
        do $$$AssertEquals(body.peak.humidityPct, highest, "the peak is the highest average")
        do $$$AssertEquals(##class(AdventDesk.API.Today).HumidityCoupon(body).code, "HUM", "and Today has its coupon")
    }
    do $$$AssertEquals(body.threshold, ##class(AdventDesk.Config).HumidityThreshold(), "the threshold of the settings")
}

/// Records of a table for a location
Method Count(table As %String, location As %String) As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM "_table_" WHERE locationId = ?", location)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit -1
    quit +rs.%Get("n")
}

/// Days of the humidity cube with this outlook
Method Members(outlook As %String) As %Integer
{
    set rs = ##class(%DeepSee.ResultSet).%New()
    if $$$ISERR(rs.%PrepareMDX("SELECT MEASURES.[%COUNT] ON 0 FROM [AdventDeskHumidity] %FILTER [Outlook].[H1].[Outlook].&["_outlook_"]")) quit -1
    if $$$ISERR(rs.%Execute()) quit -1
    quit +rs.%GetOrdinalValue(1, 1)
}

}
