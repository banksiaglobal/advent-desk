/// Tests of the roads of the truck map (AdventDesk.Maps.Google). Nothing here asks
/// Google: this class plays the Routes API itself (Fetch), and its roads are
/// invented, an arc pushed north in a zigzag. The keys are made up too. Every row
/// and every count is rolled back.
Class AdventDesk.Test.Roads Extends %UnitTest.TestCase
{

Parameter SERVERKEY = "test-server-key-7f3a9c41";

Parameter BROWSERKEY = "test-browser-key-51d2e8b0";

Method OnBeforeOneTest(testname As %String) As %Status
{
    tstart
    kill %AdventDeskMapsSetting, %AdventDeskMapsFake, %AdventDeskMapsAsked
    set %AdventDeskMapsFetcher = ..%ClassName(1)
    set %AdventDeskMapsSetting("googleMapsServerKey") = ..#SERVERKEY
    set %AdventDeskMapsSetting("googleMapsBrowserKey") = ..#BROWSERKEY
    set %AdventDeskMapsSetting("googleRoutesDaily") = 100
    // A cache and a count of their own, until the rollback
    do ##class(AdventDesk.Data.RoadRoute).DeleteBefore("9999-12-31 00:00:00")
    kill ^AdventDesk.Maps
    quit $$$OK
}

Method OnAfterOneTest(testname As %String) As %Status
{
    kill %AdventDeskMapsSetting, %AdventDeskMapsFake, %AdventDeskMapsAsked, %AdventDeskMapsFetcher
    trollback
    quit $$$OK
}

/// The Routes API of the tests. %AdventDeskMapsFake says what it answers: a road
/// (the default), "denied" (and repeats the key, as an error of a service might),
/// "none" (no road between the places) or "junk".
ClassMethod Fetch(lat1 As %Numeric, lon1 As %Numeric, lat2 As %Numeric, lon2 As %Numeric) As %String
{
    set %AdventDeskMapsAsked = $get(%AdventDeskMapsAsked) + 1
    set mode = $get(%AdventDeskMapsFake, "road")
    if mode = "denied" quit {"error": {"code": 403, "status": "PERMISSION_DENIED", "message": ("The key "_..#SERVERKEY_" may not call this API. https://routes.googleapis.com/directions/v2:computeRoutes?key="_..#SERVERKEY_"&alt=json")}}.%ToJSON()
    if mode = "none" quit "{}"
    if mode = "junk" quit "<html>Service Unavailable</html>"
    for n = 0:1:20 {
        do ##class(AdventDesk.Core.Route).Point(lat1, lon1, lat2, lon2, n / 20, .lat, .lon)
        if (n > 0) && (n < 20) set lat = lat + $select(n # 2: 0.4, 1: 0.2)
        set point(n + 1) = $listbuild(lat, lon)
    }
    set point = 21
    set km = ##class(AdventDesk.Core.Route).Measure(.point)
    set route = {"polyline": {"encodedPolyline": (##class(AdventDesk.Core.Route).Encode(.point))}}
    do route.%Set("distanceMeters", (km * 1000) \ 1, "number")
    set route.duration = ((km / 80 * 3600) \ 1)_"s"
    quit {"routes": [(route)]}.%ToJSON()
}

/// How many pairs of places the trucks on the road have
ClassMethod Pairs() As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM (SELECT DISTINCT originLocationId, destinationLocationId FROM SC_Data.SupplyShipment WHERE status = 'Shipped')")
    do rs.%Next()
    quit rs.%Get("n")
}

/// The arithmetic of a line: the published example of the encoded polyline
/// algorithm, and the way along a measured line
Method TestPolyline()
{
    set encoded = "_p~iF~ps|U_ulLnnqC_mqNvxq`@"
    do ##class(AdventDesk.Core.Route).Decode(encoded, .point)
    do $$$AssertEquals(point, 3, "three points")
    do $$$AssertEquals($listtostring(point(1))_" "_$listtostring(point(2))_" "_$listtostring(point(3)), "38.5,-120.2 40.7,-120.95 43.252,-126.453", "decoded as the algorithm says")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Encode(.point), encoded, "and encoded back")
    do ##class(AdventDesk.Core.Route).Decode("", .none)
    do $$$AssertEquals(none, 0, "no text, no points")
    do ##class(AdventDesk.Core.Route).Decode("_p~iF~ps|U_ulL", .broken)
    do $$$AssertTrue(broken >= 1, "a text that breaks off gives the points it had")

    kill point
    set point(1) = $listbuild(40, -100), point(2) = $listbuild(40, -99), point(3) = $listbuild(41, -99), point = 3
    set km = ##class(AdventDesk.Core.Route).Measure(.point)
    set first = ##class(AdventDesk.Core.Route).DistanceKm(40, -100, 40, -99), second = ##class(AdventDesk.Core.Route).DistanceKm(40, -99, 41, -99)
    do $$$AssertTrue($zabs(km - first - second) < 0.2, "the length of a line is the sum of its steps: "_$normalize(km, 1)_" km")
    do ##class(AdventDesk.Core.Route).Along(.point, 0, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "40 -100", "it starts at its first point")
    do ##class(AdventDesk.Core.Route).Along(.point, 1, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "41 -99", "and ends at its last")
    do ##class(AdventDesk.Core.Route).Along(.point, 7, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "41 -99", "past the end is the end")
    do ##class(AdventDesk.Core.Route).Along(.point, first / km, .lat, .lon)
    do $$$AssertTrue(($zabs(lat - 40) < 0.001) && ($zabs(lon + 99) < 0.001), "the share of the first step is the corner: "_lat_" "_lon)
    do ##class(AdventDesk.Core.Route).Along(.point, (first + (second / 2)) / km, .lat, .lon)
    do $$$AssertTrue(($zabs(lat - 40.5) < 0.001) && (lon = -99), "half of the second step is half way up it: "_lat_" "_lon)

    kill point
    for n = 1:1:500 {
        set point(n) = $listbuild(30 + (n / 100), -100 + (n / 50))
    }
    set point = 500
    do ##class(AdventDesk.Core.Route).Measure(.point)
    set thin = ##class(AdventDesk.Core.Route).Thin(.point, 48)
    do $$$AssertEquals(thin.%Size(), 48, "a long line is thinned to 48 points")
    do $$$AssertEquals(thin.%Get(0).%ToJSON()_" "_thin.%Get(47).%ToJSON(), "[30.01,-99.98] [35,-90]", "with both of its ends")
}

/// With a key the ways are roads, asked for once for a pair of places
Method TestRoads()
{
    set second = 15 * 3600 + 1800, pairs = ..Pairs()
    set body = ##class(AdventDesk.API.Map).Body(second)
    do $$$AssertEquals($get(%AdventDeskMapsAsked), pairs, "the routing service is asked once for each of the "_pairs_" pairs of places, not once for a truck ("_body.trucks.%Size()_" trucks)")
    do $$$AssertEquals(##class(AdventDesk.Maps.Google).Calls(), pairs, "and the requests of the day are counted")
    do $$$AssertEquals(body.map.provider_" "_body.map.browserKey_" "_body.map.state, "google-maps "_..#BROWSERKEY_" ready", "the screen gets the key of the browser")
    do $$$AssertEquals(body.map.routes_" "_body.map.attribution_" "_body.map.%GetTypeOf("routesReason"), "google-routes Google Maps null", "the ways are those of Google, with its attribution")
    do $$$AssertTrue(body.map.terms [ "Google map only", "and the terms say where they may be drawn")

    set (wrong, roads) = 0, why = ""
    set iterator = body.trucks.%GetIterator()
    while iterator.%GetNext(.index, .truck) {
        set bad = ""
        if truck.route.kind_" "_truck.route.source '= "road google-routes" set bad = bad_" kind"
        if truck.route.%GetTypeOf("durationHours") '= "number" set bad = bad_" duration"
        if truck.route.distanceKm <= ##class(AdventDesk.Core.Route).DistanceKm(truck.origin.lat, truck.origin.lon, truck.destination.lat, truck.destination.lon) set bad = bad_" shorter than the arc"
        set points = truck.route.points
        if points.%Get(0).%ToJSON() '= ##class(AdventDesk.Core.Route).Pair($normalize(truck.origin.lat, 5), $normalize(truck.origin.lon, 5)).%ToJSON() set bad = bad_" start"
        if points.%Get(points.%Size() - 1).%ToJSON() '= ##class(AdventDesk.Core.Route).Pair($normalize(truck.destination.lat, 5), $normalize(truck.destination.lon, 5)).%ToJSON() set bad = bad_" end"
        // The truck is on its road: where the share of the time puts it along the line
        kill line
        for n = 0:1:(points.%Size() - 1) {
            set line(n + 1) = $listbuild(points.%Get(n).%Get(0), points.%Get(n).%Get(1))
        }
        set line = points.%Size()
        do ##class(AdventDesk.Core.Route).Measure(.line)
        for way = "planned", "expected" {
            continue:truck.progress.%GetTypeOf(way)'="number"
            do ##class(AdventDesk.Core.Route).Along(.line, truck.progress.%Get(way), .lat, .lon)
            if truck.position.%Get(way).%ToJSON() '= ##class(AdventDesk.Core.Route).Pair(lat, lon).%ToJSON() set bad = bad_" "_way_" position"
        }
        set roads = roads + 1
        if bad '= "" set wrong = wrong + 1, why = why_truck.id_":"_bad_"; "
    }
    do $$$AssertEquals(wrong, 0, "each of the "_roads_" trucks drives its road and stands on it"_$select(why = "": "", 1: " ("_$extract(why, 1, 600)_")"))

    set (whole, iterator) = 0, iterator = body.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .origin) {
        do ##class(AdventDesk.Core.Route).Decode(origin.route.encodedPolyline, .line)
        if (origin.route.source = "google-routes") && (line = 21) && (origin.route.fetchedAt ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z") && (origin.route.%GetTypeOf("points") = "unassigned") set whole = whole + 1
    }
    do $$$AssertEquals(whole, body.suppliers.%Size(), "the whole line of a road is with the place the trucks leave from, once, with the moment it was fetched")
    do $$$AssertEquals(##class(AdventDesk.Data.RoadRoute).Kept(.oldest), pairs, "and kept: one row for a pair of places")

    // Asked again, nobody is asked
    set again = ##class(AdventDesk.API.Map).Body(second)
    do $$$AssertEquals(%AdventDeskMapsAsked, pairs, "the second map asks nobody")
    do $$$AssertEquals(again.%ToJSON(), body.%ToJSON(), "and is the same map")

    // A map of tomorrow moves the trucks along the same roads: nobody is asked for it
    set ahead = ##class(AdventDesk.API.Map).Body(second, ((##class(AdventDesk.Core.Dates).ToH(body.today) + 1) * 86400) + 43200)
    do $$$AssertEquals(%AdventDeskMapsAsked_" "_##class(AdventDesk.Maps.Google).Calls(), pairs_" "_pairs, "the map of tomorrow noon asks nobody either")
    set (same, onRoad) = 0
    for i = 0:1:(body.trucks.%Size() - 1) {
        set a = body.trucks.%Get(i), b = ahead.trucks.%Get(i)
        if a.route.%ToJSON() = b.route.%ToJSON() set same = same + 1
        if b.arrived.expected && (b.position.expected.%ToJSON() = b.route.points.%Get(b.route.points.%Size() - 1).%ToJSON()) set onRoad = onRoad + 1
    }
    do $$$AssertEquals(same_" "_ahead.forecast_" "_ahead.map.routes, body.trucks.%Size()_" 1 google-routes", "every truck keeps its road, and the map says that it is a forecast")
    do $$$AssertEquals(onRoad, ahead.moment.arrived.expected, "a truck that is here by then stands at the end of its road: "_onRoad)

    set geo = ##class(AdventDesk.API.Map).GeoJson(body)
    set (lines, iterator) = 0, iterator = geo.features.%GetIterator()
    while iterator.%GetNext(.index, .feature) {
        if (feature.properties.kind = "route") && (feature.properties.source = "google-routes") set lines = lines + 1
    }
    do $$$AssertEquals(lines_" "_geo.map.routes, body.trucks.%Size()_" google-routes", "the GeoJSON says of every line where it comes from")
}

/// Without the key of the server everything is as it was: arcs, and nobody asked
Method TestWithoutKey()
{
    set %AdventDeskMapsSetting("googleMapsServerKey") = ""
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    do $$$AssertEquals(+$get(%AdventDeskMapsAsked), 0, "nobody is asked")
    do $$$AssertEquals(body.map.routes_" "_body.map.routesReason_" "_body.map.%GetTypeOf("attribution"), "arc no-key null", "the map says that its ways are arcs, and why")
    do $$$AssertTrue(body.map.routesNote [ "BACKEND_GOOGLE_MAPS_API_KEY", "and names the setting that is missing")
    do $$$AssertEquals(body.map.browserKey_" "_body.map.state, ..#BROWSERKEY_" ready", "the map itself still has its key")
    set (arcs, iterator) = 0, iterator = body.trucks.%GetIterator()
    while iterator.%GetNext(.index, .truck) {
        if (truck.route.kind = "great-circle") && (truck.route.source = "arc") && (truck.route.%GetTypeOf("durationHours") = "null") set arcs = arcs + 1
    }
    do $$$AssertEquals(arcs, body.trucks.%Size(), "every way is the arc it always was")
    do $$$AssertEquals(body.suppliers.%Get(0).route.source_" "_body.suppliers.%Get(0).route.%GetTypeOf("encodedPolyline"), "arc null", "and a place has no line of a road")
    do $$$AssertTrue(body.notes.route [ "great-circle arc", "the note about the way is the one of the arcs")
    do $$$AssertEquals(##class(AdventDesk.Data.RoadRoute).Kept(.oldest), 0, "nothing is kept")
}

/// The key of the server is in no answer; the key of the browser is the only one
/// the screen gets
Method TestKeys()
{
    set %AdventDeskMapsFake = "denied"
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    set text = body.%ToJSON()_##class(AdventDesk.API.Map).GeoJson(body).%ToJSON()
    do $$$AssertTrue(text '[ ..#SERVERKEY, "the key of the server is not in the map, even when the service repeats it in its error")
    do $$$AssertTrue(body.map.routesReason [ "403 PERMISSION_DENIED", "the reason is what the service said: "_body.map.routesReason)
    do $$$AssertTrue(body.map.routesReason [ "key=***", "with the key struck out")
    set kept = "", pair = ""
    for {
        set pair = $order(^AdventDesk.Maps("failed", pair), 1, mark)
        quit:pair=""
        set kept = kept_$list(mark, 2)
    }
    do $$$AssertTrue((kept '= "") && (kept '[ ..#SERVERKEY), "nor in what the desk remembers of the failure")
    do $$$AssertEquals(##class(AdventDesk.Maps.Google).Mask("GET /x?key=abc123&alt=json and key="_..#SERVERKEY), "GET /x?key=***&alt=json and key=***", "anything that looks like a key in an address is struck out")

    // No key for the browser: the screen is told so, and never gets the other one
    set %AdventDeskMapsFake = "road", %AdventDeskMapsSetting("googleMapsBrowserKey") = ""
    kill ^AdventDesk.Maps("failed")
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    do $$$AssertEquals(body.map.%GetTypeOf("browserKey")_" "_body.map.state_" "_body.map.routes, "null no-key google-routes", "without a key of the browser the field is null and the state says no-key")
    do $$$AssertTrue(body.%ToJSON() '[ ..#SERVERKEY, "and the key of the server is not handed out in its place")
    // One key in both settings would hand the key of the server to everyone
    set %AdventDeskMapsSetting("googleMapsBrowserKey") = ..#SERVERKEY
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    do $$$AssertEquals(body.map.%GetTypeOf("browserKey")_" "_body.map.state, "null no-key", "the same key in both settings is not given to the browser")
    do $$$AssertTrue(body.%ToJSON() '[ ..#SERVERKEY, "so it is in no answer then either")
}

/// A service that fails, or a day's limit that is used up, leaves the arcs
Method TestFailures()
{
    set pairs = ..Pairs()
    set %AdventDeskMapsFake = "denied"
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    do $$$AssertEquals(%AdventDeskMapsAsked, 1, "after the first failure a map asks no more")
    do $$$AssertEquals(body.map.routes_" "_body.trucks.%Get(0).route.source_" "_body.trucks.%Get(0).route.kind, "arc arc great-circle", "the map is there, with arcs")
    do $$$AssertEquals(body.counts.onTheRoad, body.trucks.%Size(), "and whole")
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    do $$$AssertEquals(%AdventDeskMapsAsked, 1, "a pair that failed is left alone for a while")
    do $$$AssertTrue(body.map.routesReason [ "403", "and the reason stays")

    for mode = "none", "junk" {
        kill ^AdventDesk.Maps("failed")
        set %AdventDeskMapsFake = mode
        set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
        do $$$AssertEquals(body.map.routes_" "_body.map.routesReason, "arc "_$case(mode, "none": "google: no road between the two places", : "google: an answer that is no JSON"), mode_": "_body.map.routesReason)
    }

    // The limit of the day
    kill ^AdventDesk.Maps
    set %AdventDeskMapsFake = "road", %AdventDeskMapsAsked = 0, %AdventDeskMapsSetting("googleRoutesDaily") = 2
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    do $$$AssertEquals(%AdventDeskMapsAsked, $select(pairs < 2: pairs, 1: 2), "no more requests than the limit of the day")
    if pairs > 2 {
        do $$$AssertEquals(body.map.routes_" "_body.map.routesReason, "google-routes daily-limit", "the ways that got a road are roads, the others arcs, and the map says why")
        set (roads, arcs) = 0, iterator = body.trucks.%GetIterator()
        while iterator.%GetNext(.index, .truck) {
            if truck.route.source = "google-routes" { set roads = roads + 1 } else { set arcs = arcs + 1 }
        }
        do $$$AssertTrue((roads > 0) && (arcs > 0), roads_" trucks on roads, "_arcs_" on arcs")
        do $$$AssertTrue(body.notes.route [ "Where route.source is google-routes", "the note tells the two apart")
        set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
        do $$$AssertEquals(%AdventDeskMapsAsked, 2, "and the next map does not ask either")
        set %AdventDeskMapsSetting("googleRoutesDaily") = 100
        set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
        do $$$AssertEquals(%AdventDeskMapsAsked_" "_body.map.%GetTypeOf("routesReason"), pairs_" null", "with room in the day the rest is asked for")
    }
    set %AdventDeskMapsSetting("googleRoutesDaily") = "many"
    do $$$AssertEquals(##class(AdventDesk.Maps.Google).DailyLimit(), 30, "a limit that is no number is the default")
}

/// A road is kept for 29 days, then deleted and asked for again
Method TestThirtyDays()
{
    set pairs = ..Pairs()
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    do $$$AssertEquals(%AdventDeskMapsAsked, pairs, pairs_" roads fetched")
    set now = ##class(AdventDesk.Maps.Google).Now()
    set young = $system.SQL.DATEADD("d", -28, now), old = $system.SQL.DATEADD("mi", -5, $system.SQL.DATEADD("d", -29, now))
    &sql(UPDATE AdventDesk_Data.RoadRoute SET fetchedAt = :young)
    do $$$AssertEquals(##class(AdventDesk.Maps.Google).Purge(), 0, "a road of 28 days stays")
    set first = ""
    &sql(SELECT TOP 1 %ID INTO :first FROM AdventDesk_Data.RoadRoute ORDER BY %ID)
    &sql(UPDATE AdventDesk_Data.RoadRoute SET fetchedAt = :old WHERE %ID = :first)
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    do $$$AssertEquals(%AdventDeskMapsAsked, pairs + 1, "a road older than 29 days is deleted and asked for again")
    do $$$AssertEquals(##class(AdventDesk.Data.RoadRoute).Kept(.oldest), pairs, "so no row is older than the terms allow")
    do $$$AssertTrue($system.SQL.DATEDIFF("d", oldest, now) <= 29, "the oldest is of "_oldest)
    &sql(UPDATE AdventDesk_Data.RoadRoute SET fetchedAt = :old)
    do $$$AssertEquals(##class(AdventDesk.Maps.Google).Purge(), pairs, "the purge deletes all that are too old: "_pairs)
    do $$$AssertEquals(##class(AdventDesk.Data.RoadRoute).Kept(.oldest), 0, "and nothing of them is left")
}

}
