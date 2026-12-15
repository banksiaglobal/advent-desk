/// Tests of the humidity over the map of the trucks (AdventDesk.Weather.Grid and
/// GET /humidity/grid). Nothing here asks Open-Meteo: this class plays the weather
/// service itself (Fetch), with a humidity made of the place and the hour. Every
/// row, every count and every setting is rolled back.
Class AdventDesk.Test.HumidityGrid Extends %UnitTest.TestCase
{

Method OnBeforeOneTest(testname As %String) As %Status
{
    tstart
    kill %AdventDeskGridSetting, %AdventDeskGridFake, %AdventDeskGridAsked
    set %AdventDeskGridFetcher = ..%ClassName(1)
    // A small grid, so that a test is quick, and room for every call of a test
    set %AdventDeskGridSetting("humidityGridPoints") = 40
    set %AdventDeskGridSetting("humidityGridMargin") = 1.5
    set %AdventDeskGridSetting("humidityGridDaily") = 100000
    // A cache and a count of their own, until the rollback
    do ##class(AdventDesk.Data.HumidityCell).DeleteAll()
    kill ^AdventDesk.Grid
    quit $$$OK
}

Method OnAfterOneTest(testname As %String) As %Status
{
    kill %AdventDeskGridSetting, %AdventDeskGridFake, %AdventDeskGridAsked, %AdventDeskGridFetcher
    trollback
    quit $$$OK
}

/// The humidity the weather service of the tests gives a point at an hour,
/// counted from the first hour asked for: 40 to 89, another one every hour
ClassMethod Humidity(lat As %Numeric, lon As %Numeric, hour As %Integer) As %Integer [ CodeMode = expression ]
{
40 + (((hour * 3) + (lat \ 1) + (lon \ 1)) # 50)
}

/// The Open-Meteo of the tests. %AdventDeskGridFake says what it answers: the
/// forecast (the default), "gaps" (the same without a value for every fifth
/// hour), "down" (the error of a service that cannot be reached), "short" (one
/// point too few) or "junk".
ClassMethod Fetch(latitudes As %String, longitudes As %String, fromDate As %String, toDate As %String) As %String
{
    set %AdventDeskGridAsked = $get(%AdventDeskGridAsked) + 1
    set %AdventDeskGridAsked("points") = $get(%AdventDeskGridAsked("points")) + $length(latitudes, ",")
    set mode = $get(%AdventDeskGridFake, "forecast")
    if mode = "down" quit {"error": true, "reason": "ConnectionError: no route to the weather"}.%ToJSON()
    if mode = "junk" quit "<html>Bad Gateway</html>"
    set fromH = $zdateh(fromDate, 3), hours = ($zdateh(toDate, 3) - fromH + 1) * 24
    set answer = []
    for n = 1:1:$length(latitudes, ",") - (mode = "short") {
        set lat = $piece(latitudes, ",", n), lon = $piece(longitudes, ",", n)
        set time = [], humidity = []
        for hour = 0:1:hours - 1 {
            do time.%Push($zdate(fromH + (hour \ 24), 3)_"T"_$extract(100 + (hour # 24), 2, 3)_":00")
            if (mode = "gaps") && ((hour # 5) = 4) {
                do humidity.%Push("", "null")
            } else {
                do humidity.%Push(..Humidity(lat, lon, hour), "number")
            }
        }
        set place = {"hourly": {"time": (time)}}
        do place.%Set("latitude", lat, "number"), place.%Set("longitude", lon, "number")
        do place.hourly.%Set("relative_humidity_2m", humidity)
        do answer.%Push(place)
    }
    quit answer.%ToJSON()
}

/// Where the points go: a box around the places, on whole steps
Method TestLayout()
{
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Floor(2.5)_" "_##class(AdventDesk.Weather.Grid).Floor(-2.5)_" "_##class(AdventDesk.Weather.Grid).Floor(-3)_" "_##class(AdventDesk.Weather.Grid).Floor(0), "2 -3 -3 0", "the whole number at or below")

    // The warehouse alone: a degree and a half around Harrisburg
    set place = 1, place(1) = $listbuild(40.26407, -76.79541)
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Layout(.place, 150, .grid), 64, "one place gets a grid of its own")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Signature(.grid), ".5|38.5|-78.5|8|8", "half a degree apart, from 38.5 north and 78.5 west, eight by eight")
    do ##class(AdventDesk.Weather.Grid).Point(.grid, 1, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "38.5 -78.5", "the first point is the south-west corner")
    do ##class(AdventDesk.Weather.Grid).Point(.grid, 8, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "38.5 -75", "a row goes east")
    do ##class(AdventDesk.Weather.Grid).Point(.grid, 9, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "39 -78.5", "the next row lies north of it")
    do ##class(AdventDesk.Weather.Grid).Point(.grid, 64, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "42 -75", "the last point is the north-east corner")

    // Fresno and Burlington, the two ends of the places of the contest dataset
    set place = 2, place(1) = $listbuild(36.737798, -119.787125), place(2) = $listbuild(44.475882, -73.212072)
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Layout(.place, 150, .grid), 132, "from California to Vermont in 132 points")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Signature(.grid), "2.5|35|-122.5|6|22", "two and a half degrees apart")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Layout(.place, 100, .grid), 75, "fewer points allowed, a wider step")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Signature(.grid), "4|32|-124|5|15", "four degrees")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Layout(.place, 1, .grid)_" "_##class(AdventDesk.Weather.Grid).Signature(.grid), "8 30|30|-150|2|4", "the widest step is 30 degrees, however few points are allowed")
    set none = 0
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Layout(.none, 150, .grid), 0, "no place, no grid")

    // The margin of the desk, unless a setting says otherwise: ten degrees, so that
    // the layer fills a map that shows all the places
    kill %AdventDeskGridSetting("humidityGridMargin")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Margin(), 10, "ten degrees beyond the places")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Layout(.place, ##class(AdventDesk.Weather.Grid).#MAXPOINTS, .grid), 364, "the same two places with the margin of the desk: 364 points")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Signature(.grid), "2.5|25|-130|13|28", "still two and a half degrees apart, from 25 to 55 north and from 130 to 62.5 west")
    for margin = -1, 31, "wide" {
        set %AdventDeskGridSetting("humidityGridMargin") = margin
        do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Margin(), 10, "a margin of '"_margin_"' is none: the one of the desk stands")
    }
    set %AdventDeskGridSetting("humidityGridMargin") = 0
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Layout(.place, 400, .grid)_" "_##class(AdventDesk.Weather.Grid).Signature(.grid), "231 1.5|36|-120|7|33", "no margin at all: the box of the places, on whole steps")
    kill %AdventDeskGridSetting("humidityGridMargin")

    // The places of the desk: the warehouse and the suppliers, inside their grid
    do ##class(AdventDesk.Weather.Grid).Places(.place)
    do $$$AssertTrue(place >= 2, place_" places: the warehouse and the suppliers")
    set points = ##class(AdventDesk.Weather.Grid).Layout(.place, ##class(AdventDesk.Weather.Grid).#MAXPOINTS, .grid)
    do $$$AssertTrue((points > 0) && (points <= ##class(AdventDesk.Weather.Grid).#MAXPOINTS), points_" points, "_grid("step")_" degrees apart")
    set north = grid("south") + ((grid("rows") - 1) * grid("step")), east = grid("west") + ((grid("columns") - 1) * grid("step")), inside = 1
    for i = 1:1:place {
        set lat = $list(place(i), 1), lon = $list(place(i), 2)
        if (lat < grid("south")) || (lat > north) || (lon < grid("west")) || (lon > east) set inside = 0
    }
    do $$$AssertTrue(inside, "every place lies inside the grid")
    do ##class(AdventDesk.Core.Route).Parse(##class(AdventDesk.Test.Map).#HARRISBURG, .lat, .lon)
    do $$$AssertTrue((lat - grid("south") >= ##class(AdventDesk.Weather.Grid).Margin()) && (east - lon >= ##class(AdventDesk.Weather.Grid).Margin()), "with room around the warehouse")
}

/// What a request costs, as Open-Meteo counts, and how it is written
Method TestRequest()
{
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Cost(132, 14), 132, "a point is a call for up to two weeks")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Cost(132, 7), 132, "also for fewer days")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Cost(132, 16), 150.9, "sixteen days cost a seventh more")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Cost(10, 28), 20, "four weeks cost twice")
    do $$$AssertTrue((##class(AdventDesk.Weather.Grid).Cost(##class(AdventDesk.Weather.Grid).#MAXPOINTS, 16) * 24 / ##class(AdventDesk.Weather.Grid).#REFRESHHOURS) < ##class(AdventDesk.Weather.Grid).#DAILY, "a day of renewing the largest grid stays under the limit of the desk")
    do $$$AssertTrue(##class(AdventDesk.Weather.Grid).#DAILY < 10000, "which is far under the 10,000 calls a day of the free API")

    set path = ##class(AdventDesk.Weather.OpenMeteo).PathMany("35,35,37.5", "-122.5,-120,-122.5", "relative_humidity_2m", "2026-12-15", "2026-12-30")
    do $$$AssertTrue(path [ "latitude=35,35,37.5&longitude=-122.5,-120,-122.5", "the points as two lists")
    do $$$AssertTrue(path [ "&hourly=relative_humidity_2m&", "one variable")
    do $$$AssertTrue(path [ "&start_date=2026-12-15&end_date=2026-12-30", "whole days, both named")
    do $$$AssertTrue(path [ "timezone=UTC", "in UTC")

    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Cost(364, 16), 416, "the grid of the contest places costs 416 calls to renew")
    do $$$AssertTrue(##class(AdventDesk.Weather.Grid).#MINUTE < 600, "one renewal stays under the 600 calls a minute of the free API")

    do ##class(AdventDesk.Weather.Grid).Window(.fromH, .toH)
    do $$$AssertEquals(toH, +$ztimestamp + 15, "the forecast reaches sixteen days, the day of the clock included")
    // Many points, fewer days: a renewal never costs more than a minute allows
    do ##class(AdventDesk.Weather.Grid).Window(.from364, .to364, 364)
    do $$$AssertEquals(from364_" "_to364, fromH_" "_$select((toH - fromH + 1) > 19: fromH + 18, 1: toH), "364 points get nineteen days at most, from the day of the desk")
    do $$$AssertTrue(##class(AdventDesk.Weather.Grid).Cost(364, to364 - from364 + 1) <= ##class(AdventDesk.Weather.Grid).#MINUTE, "which costs "_##class(AdventDesk.Weather.Grid).Cost(364, to364 - from364 + 1)_" calls")
    do ##class(AdventDesk.Weather.Grid).Window(.fromMany, .toMany, 100000)
    do $$$AssertEquals(toMany, fromMany, "and a grid of very many points gets one day")
    do $$$AssertTrue((fromH <= ##class(AdventDesk.Config).ActualTodayH()) || (fromH = (+$ztimestamp - 92)), "and starts on the day of the desk, as far back as the service goes")
}

/// The answer for several points taken apart
Method TestAnswer()
{
    set two = "[{""latitude"":35.01,""longitude"":-122.4,""hourly"":{""time"":[""2026-12-15T00:00"",""2026-12-15T01:00"",""2026-12-15T02:00""],""relative_humidity_2m"":[90,null,81]}},{""latitude"":35,""longitude"":-120,""location_id"":1,""hourly"":{""time"":[""2026-12-15T00:00"",""2026-12-15T01:00"",""2026-12-15T02:00""],""relative_humidity_2m"":[55,56.5,57]}}]"
    do $$$AssertEquals(##class(AdventDesk.Weather.OpenMeteo).ParseMany(two, "relative_humidity_2m", .series), "", "a list of two answers")
    do $$$AssertEquals(series, 2, "is two points")
    do $$$AssertEquals($listtostring(series(1), "|"), "2026-12-15 00:00:00|3|90,,81", "the first hour, the hours and their values, nothing for a null")
    do $$$AssertEquals($list(series(2), 3), "55,56.5,57", "in the order asked")
    set one = "{""latitude"":35,""longitude"":-120,""hourly"":{""time"":[""2026-12-15T00:00""],""relative_humidity_2m"":[70]}}"
    do $$$AssertEquals(##class(AdventDesk.Weather.OpenMeteo).ParseMany(one, "relative_humidity_2m", .series)_"|"_series_"|"_$list(series(1), 3), "|1|70", "a single point is answered without a list")
    do $$$AssertEquals(##class(AdventDesk.Weather.OpenMeteo).ParseMany("{""error"":true,""reason"":""Minutely API request limit exceeded.""}", "relative_humidity_2m", .series), "api.open-meteo.com: Minutely API request limit exceeded.", "an error of the service is the reason")
    do $$$AssertEquals(series, 0, "and no points")
    do $$$AssertEquals(##class(AdventDesk.Weather.OpenMeteo).ParseMany("<html>", "relative_humidity_2m", .series), "api.open-meteo.com: an answer that is no JSON", "junk is said to be junk")
    do $$$AssertTrue(##class(AdventDesk.Weather.OpenMeteo).ParseMany(one, "temperature_2m", .series) [ "no hourly temperature_2m for point 1", "a variable that is not there")
    set skips = "{""hourly"":{""time"":[""2026-12-15T00:00"",""2026-12-15T03:00""],""relative_humidity_2m"":[70,71]}}"
    do $$$AssertTrue(##class(AdventDesk.Weather.OpenMeteo).ParseMany(skips, "relative_humidity_2m", .series) [ "do not follow each other", "hours that skip are not taken for hourly")
}

/// The forecast is asked for in a few requests, kept, and read for a moment
Method TestKeepAndRead()
{
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Kept(.kept), 0, "nothing kept yet")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Stale(1000), 1, "which is as stale as can be")
    do ##class(AdventDesk.Weather.Grid).Places(.place)
    set points = ##class(AdventDesk.Weather.Grid).Layout(.place, 40, .grid)
    do ##class(AdventDesk.Weather.Grid).Window(.fromH, .toH)
    set days = toH - fromH + 1

    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(), "", "the forecast is fetched")
    do $$$AssertEquals(%AdventDeskGridAsked("points"), points, "every point was asked for once: "_points)
    do $$$AssertTrue(%AdventDeskGridAsked < points, "in "_%AdventDeskGridAsked_" request(s), not one for a point")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Calls(), ##class(AdventDesk.Weather.Grid).Cost(points, days), "and counted as Open-Meteo counts: "_##class(AdventDesk.Weather.Grid).Calls()_" calls")
    do $$$AssertEquals(##class(AdventDesk.Data.HumidityCell).Kept(), points, "a row for every point")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Kept(.kept), 1, "the desk knows what it keeps")
    do $$$AssertEquals(kept("signature")_" "_kept("fromH")_" "_kept("hours"), ##class(AdventDesk.Weather.Grid).Signature(.grid)_" "_fromH_" "_(days * 24), "the grid, the first day and the hours")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Stale(6), 0, "fresh")

    // On the hour: the value of the hour. Between two hours: on the line between theirs.
    set start = fromH * 86400
    do ##class(AdventDesk.Weather.Grid).At(start + (5 * 3600), .cell)
    do $$$AssertEquals(cell, points, "every point has a value at an hour of the forecast")
    do ##class(AdventDesk.Weather.Grid).Point(.grid, 1, .lat, .lon)
    do $$$AssertEquals($listtostring(cell(1)), lat_","_lon_","_..Humidity(lat, lon, 5), "the first is the south-west corner, with the humidity of the hour")
    do ##class(AdventDesk.Weather.Grid).Point(.grid, points, .lat, .lon)
    do $$$AssertEquals($listtostring(cell(points)), lat_","_lon_","_..Humidity(lat, lon, 5), "the last is the north-east corner")
    do ##class(AdventDesk.Weather.Grid).At(start + (5 * 3600) + 900, .cell)
    do ##class(AdventDesk.Weather.Grid).Point(.grid, 1, .lat, .lon)
    do $$$AssertEquals($list(cell(1), 3), $normalize(..Humidity(lat, lon, 5) + ((..Humidity(lat, lon, 6) - ..Humidity(lat, lon, 5)) / 4), 1), "a quarter past is a quarter of the way to the next hour: "_$list(cell(1), 3))
    do ##class(AdventDesk.Weather.Grid).At(start + ((days * 24 - 1) * 3600), .cell)
    do $$$AssertEquals(cell_" "_$list(cell(1), 3), points_" "_..Humidity($list(cell(1), 1), $list(cell(1), 2), days * 24 - 1), "the last hour is still there")
    do ##class(AdventDesk.Weather.Grid).At(start + ((days * 24 - 1) * 3600) + 1, .cell)
    do $$$AssertEquals(cell, 0, "a second later the forecast has ended")
    do ##class(AdventDesk.Weather.Grid).At(start - 1, .cell)
    do $$$AssertEquals(cell, 0, "and it does not start before its first hour")

    // A second forecast writes over the first, row for row
    set asked = %AdventDeskGridAsked
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Renew(), "", "nothing to renew while it is fresh")
    do $$$AssertEquals(%AdventDeskGridAsked, asked, "so nobody is asked")
    set %AdventDeskGridFake = "gaps"
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(), "", "fetched again")
    do $$$AssertEquals(##class(AdventDesk.Data.HumidityCell).Kept(), points, "still a row for every point")
    do ##class(AdventDesk.Weather.Grid).Point(.grid, 1, .lat, .lon)
    do ##class(AdventDesk.Weather.Grid).At(start + (4 * 3600), .cell)
    do $$$AssertEquals($list(cell(1), 3), ..Humidity(lat, lon, 5), "an hour without a value takes that of the next")
    do ##class(AdventDesk.Weather.Grid).At(start + (3 * 3600) + 1800, .cell)
    do $$$AssertEquals($list(cell(1), 3), ..Humidity(lat, lon, 3), "and half an hour before it, the hour before stands")

    // Other places, another grid: the points of the old one go
    set %AdventDeskGridSetting("humidityGridPoints") = 12
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Stale(6), 1, "a grid that has changed is stale")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Renew(), "", "and is fetched")
    set fewer = ##class(AdventDesk.Weather.Grid).Layout(.place, 12, .grid)
    do $$$AssertTrue(fewer < points, fewer_" points now")
    do $$$AssertEquals(##class(AdventDesk.Data.HumidityCell).Kept(), fewer, "and as many rows")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Forget(), fewer, "forgotten on request")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Kept(.kept), 0, "nothing kept again")
}

/// When the service does not answer, or has been asked enough, what is kept stays
Method TestLimitsAndFailures()
{
    do ##class(AdventDesk.Weather.Grid).Places(.place)
    set points = ##class(AdventDesk.Weather.Grid).Layout(.place, 40, .grid)

    set %AdventDeskGridSetting("humidityGridDaily") = 0
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(), "off", "a limit of 0 switches the grid off")
    set %AdventDeskGridSetting("humidityGridDaily") = points - 1
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(1), "daily-limit", "a request that would pass the limit of the day is not sent")
    do $$$AssertEquals(+$get(%AdventDeskGridAsked), 0, "nobody was asked")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Calls(), 0, "and nothing counted")
    set %AdventDeskGridSetting("humidityGridDaily") = 100000

    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(1), "", "a forecast to lose")
    set asked = %AdventDeskGridAsked, stamp = $list(^AdventDesk.Grid("kept"), 1)
    for mode = "down", "junk", "short" {
        set %AdventDeskGridFake = mode
        set reason = ##class(AdventDesk.Weather.Grid).Refresh(1)
        do $$$AssertTrue(reason [ "api.open-meteo.com: ", mode_": "_reason)
        do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Failed(), reason, "remembered")
        do $$$AssertEquals(##class(AdventDesk.Data.HumidityCell).Kept()_" "_$list(^AdventDesk.Grid("kept"), 1), points_" "_stamp, "the forecast of before is still kept")
    }
    set asked = %AdventDeskGridAsked, %AdventDeskGridFake = "forecast"
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(), reason, "after a failure the service is left alone for a while")
    do $$$AssertEquals(%AdventDeskGridAsked, asked, "nobody is asked")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(1), "", "unless told to")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Failed(), "", "a forecast that came makes the failure forgotten")

    // How old is too old: six hours for the production, twelve for a request
    set row = ^AdventDesk.Grid("kept")
    set $list(row, 1) = $system.SQL.DATEADD("hh", -7, $zdatetime($ztimestamp, 3, 1))
    set ^AdventDesk.Grid("kept") = row
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Stale(6)_" "_##class(AdventDesk.Weather.Grid).Stale(12), "1 0", "seven hours old: due for the production, good enough for a request")
    set asked = %AdventDeskGridAsked
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Ensure(), "", "a request does not ask")
    do $$$AssertEquals(%AdventDeskGridAsked, asked, "nobody is asked")
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Renew(), "", "the production does")
    do $$$AssertTrue(%AdventDeskGridAsked > asked, "and the forecast is new")
}

/// 'at' is read as GET /shipments/map reads it
Method TestAt()
{
    do $$$AssertEquals(##class(AdventDesk.API.Map).ReadAt("15:30", .second, .moment)_"|"_second_"|"_moment, "|55800|", "a time of the day is a second of the day of the desk")
    do $$$AssertEquals(##class(AdventDesk.API.Map).ReadAt("", .second, .moment)_"|"_moment, "|", "no 'at' is now")
    do $$$AssertTrue($zabs(second - ($piece($ztimestamp, ",", 2) \ 1)) < 5, "by the clock")
    do $$$AssertEquals(##class(AdventDesk.API.Map).ReadAt("25:99", .second, .moment), ##class(AdventDesk.API.Map).#NOTIME, "no time of the day")
    do $$$AssertEquals(##class(AdventDesk.API.Map).ReadAt("2026-13-01", .second, .moment), ##class(AdventDesk.API.Map).#NOMOMENT, "no moment")
    do ##class(AdventDesk.API.Map).Range(.first, .last)
    do $$$AssertEquals(##class(AdventDesk.API.Map).ReadAt(##class(AdventDesk.Core.Route).Stamp(last), .second, .moment)_"|"_moment, "|"_last, "the last second of the horizon is a moment")
    do $$$AssertTrue(##class(AdventDesk.API.Map).ReadAt(##class(AdventDesk.Core.Route).Stamp(last + 1), .second, .moment) [ "is outside.", "the next one is outside")
    do $$$AssertTrue(##class(AdventDesk.API.Map).ReadAt(##class(AdventDesk.Core.Route).Stamp(first - 1), .second, .moment) [ "is outside.", "and so is yesterday")
}

/// The answer of GET /humidity/grid: GeoJSON for a moment, and what it says when
/// there is nothing to draw
Method TestAnswerOfTheApi()
{
    set todayH = ##class(AdventDesk.Config).TodayH(), threshold = ##class(AdventDesk.Config).HumidityThreshold()
    // Nothing kept and nobody asked: the map is drawn without the layer
    set body = ##class(AdventDesk.API.Humidity).GridBody(55800, "", 0)
    do $$$AssertEquals(body.type_" "_body.state_" "_body.reason_" "_body.features.%Size(), "FeatureCollection no-forecast not-fetched 0", "no forecast yet")
    do $$$AssertEquals(body.%GetTypeOf("coverage")_" "_body.%GetTypeOf("fetchedAt")_" "_body.summary.%GetTypeOf("averagePct"), "null null null", "nothing to say about it")
    do $$$AssertTrue(body.grid.points > 0, "but the grid is known: "_body.grid.points_" points")
    do $$$AssertTrue(body.notes.state [ "The map is drawn without this layer.", "and the answer says what to do")

    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(), "", "a forecast")
    do ##class(AdventDesk.Weather.Grid).Kept(.kept)
    set body = ##class(AdventDesk.API.Humidity).GridBody(55800, "", 0)
    set at = ##class(AdventDesk.Core.Dates).ToISO(todayH)_"T15:30:00Z"
    do $$$AssertEquals(body.today_" "_body.at_" "_body.asOf, ##class(AdventDesk.Core.Dates).ToISO(todayH)_" "_at_" "_at, "a time of the day of the desk")
    do $$$AssertEquals(body.state_" "_body.%GetTypeOf("reason")_" "_body.%GetTypeOf("forecast")_" "_body.forecast, "ready null boolean 0", "ready, and no forecast of a moment ahead")
    do $$$AssertEquals(body.source_" | "_body.attribution, "open-meteo | Weather data by Open-Meteo.com, CC BY 4.0", "with the credit the licence asks for")
    do $$$AssertEquals(body.threshold, threshold, "the threshold of the alert")
    do $$$AssertEquals(body.grid.points_" "_(body.grid.rows * body.grid.columns)_" "_body.features.%Size()_" "_body.summary.points, kept("rows") * kept("columns")_" "_body.grid.points_" "_body.grid.points_" "_body.grid.points, "a feature for every point")
    do $$$AssertEquals(body.bbox.%ToJSON(), "["_+kept("west")_","_+kept("south")_","_+(kept("west") + ((kept("columns") - 1) * kept("step")))_","_+(kept("south") + ((kept("rows") - 1) * kept("step")))_"]", "the box as GeoJSON has it: west, south, east, north")
    do $$$AssertEquals(body.coverage.from_" "_body.coverage.to, ##class(AdventDesk.Core.Route).Stamp(kept("fromH") * 86400)_" "_##class(AdventDesk.Core.Route).Stamp((kept("fromH") * 86400) + ((kept("hours") - 1) * 3600)), "from its first hour to its last")

    set first = body.features.%Get(0), hour = ((todayH - kept("fromH")) * 24) + 15
    set lat = +kept("south"), lon = +kept("west")
    do $$$AssertEquals(first.type_" "_first.geometry.type_" "_first.geometry.coordinates.%ToJSON()_" "_first.id, "Feature Point ["_lon_","_lat_"] cell:"_lat_","_lon, "a point, longitude first")
    set humidity = $normalize((..Humidity(lat, lon, hour) + ..Humidity(lat, lon, hour + 1)) / 2, 1)
    do $$$AssertEquals(first.properties.kind_" "_first.properties.humidityPct_" "_first.properties.%GetTypeOf("above"), "humidity "_humidity_" boolean", "with its humidity at half past, between two hours")
    set (above, wrong, sum) = 0, (low, high) = first.properties.humidityPct
    set iterator = body.features.%GetIterator()
    while iterator.%GetNext(.index, .feature) {
        set value = feature.properties.humidityPct, sum = sum + value
        if feature.properties.above set above = above + 1
        if feature.properties.above '= (##class(AdventDesk.Weather.Forecast).Pct(value) > threshold) set wrong = wrong + 1
        if value < low set low = value
        if value > high set high = value
    }
    do $$$AssertEquals(wrong, 0, "a point is above when its whole percentage is above the threshold")
    do $$$AssertEquals(body.summary.above_" "_body.summary.minPct_" "_body.summary.maxPct_" "_body.summary.averagePct, above_" "_low_" "_high_" "_(+$fnumber(sum / body.features.%Size(), "", 1)), "counted, with the lowest, the highest and the average")

    // A moment ahead: the same points, another hour, and said to be a forecast
    set moment = ((todayH + 1) * 86400) + 43200
    set ahead = ##class(AdventDesk.API.Humidity).GridBody(55800, moment, 0)
    do $$$AssertEquals(ahead.at_" "_ahead.asOf_" "_ahead.forecast, ##class(AdventDesk.Core.Route).Stamp(moment)_" "_at_" 1", "noon of tomorrow, seen from now")
    do $$$AssertEquals(ahead.features.%Size()_" "_ahead.features.%Get(0).properties.humidityPct, body.features.%Size()_" "_..Humidity(lat, lon, hour + 21), "on the hour, the humidity of the hour")
    do $$$AssertEquals(##class(AdventDesk.API.Humidity).GridBody(55800, moment, 0).%ToJSON(), ahead.%ToJSON(), "the same moment gives the same answer")

    // Beyond the forecast: no points, and the answer says how far it reaches
    set beyond = ##class(AdventDesk.API.Humidity).GridBody(55800, (kept("fromH") * 86400) + (kept("hours") * 3600), 0)
    do $$$AssertEquals(beyond.state_" "_beyond.reason_" "_beyond.features.%Size()_" "_beyond.summary.points, "outside outside-coverage 0 0", "an hour past the last is outside")
    do $$$AssertEquals(beyond.coverage.to, body.coverage.to, "and coverage says where the forecast ends")

    // The service is down and nothing is kept: the reason is in the answer
    do ##class(AdventDesk.Weather.Grid).Forget()
    set %AdventDeskGridFake = "down"
    set body = ##class(AdventDesk.API.Humidity).GridBody(55800)
    do $$$AssertEquals(body.state_" | "_body.reason_" | "_body.features.%Size(), "no-forecast | api.open-meteo.com: ConnectionError: no route to the weather | 0", "a request asks when nothing is kept, and says why there is nothing")
    do $$$AssertTrue(body.notes.state [ "Open-Meteo did not answer", "in a sentence too")
    set %AdventDeskGridFake = "forecast"
    do $$$AssertEquals(##class(AdventDesk.Weather.Grid).Refresh(1), "", "the service is back")
    do $$$AssertEquals(##class(AdventDesk.API.Humidity).GridBody(55800).state, "ready", "and so is the layer")
}

}
