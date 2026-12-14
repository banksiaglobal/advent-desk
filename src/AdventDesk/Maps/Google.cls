/// Google Maps for the truck map: the road between a supplier and the warehouse
/// from the Routes API (computeRoutes), and the key the browser draws the map with.
///
/// Two keys, two jobs, never mixed:
///   BACKEND_GOOGLE_MAPS_API_KEY    the server asks the Routes API with it. It is
///                                  never part of an answer of the desk, a log or
///                                  an error text.
///   FRONTEND_GOOGLE_MAPS_API_KEY   the Maps JavaScript API needs a key in the
///                                  browser, where anyone can read it; the desk
///                                  hands this one to its screen and no other.
///
/// The service is asked seldom: a road is asked for once for a pair of places and
/// kept (AdventDesk.Data.RoadRoute), for KEEPDAYS days at most, because the terms
/// of Google Maps Platform allow coordinates of the Routes API to be kept for no
/// longer than 30 days; and never more often than a daily limit. Without the
/// server key, past the limit, or when Google does not answer, there is no road
/// and the map draws the arc it always drew: nothing here ever fails a map.
Class AdventDesk.Maps.Google
{

Parameter SOURCE = "google-routes";

Parameter URL = "https://routes.googleapis.com/directions/v2:computeRoutes";

/// Only what the map uses is asked for: the field mask is also what Google bills by
Parameter FIELDS = "routes.duration,routes.distanceMeters,routes.polyline.encodedPolyline";

/// Days a road is kept: one less than the 30 the terms allow
Parameter KEEPDAYS = 29;

/// Requests to Google in a day (UTC), unless ADVENT_DESK_GOOGLE_ROUTES_DAILY says otherwise
Parameter DAILY = 30;

/// Seconds a pair that Google did not answer for is left alone
Parameter RETRYAFTER = 900;

/// Seconds Google gets to answer
Parameter TIMEOUT = 8;

/// A setting: a test puts its own into %AdventDeskMapsSetting(name); else the
/// environment, else the settings of the desk
ClassMethod Setting(variable As %String, name As %String, default As %String = "") As %String
{
    if $data(%AdventDeskMapsSetting(name), value) quit value
    set value = $zstrip($system.Util.GetEnviron(variable), "<>W")
    if value = "" set value = ##class(AdventDesk.Config).Get(name)
    quit $select(value = "": default, 1: value)
}

/// The key of the server. Not for any answer: see Mask().
ClassMethod ServerKey() As %String [ CodeMode = expression ]
{
..Setting("BACKEND_GOOGLE_MAPS_API_KEY", "googleMapsServerKey")
}

/// The key of the browser, "" when none is set. Never the key of the server: a
/// screen without a key says that the map is not configured.
ClassMethod BrowserKey() As %String
{
    set key = ..Setting("FRONTEND_GOOGLE_MAPS_API_KEY", "googleMapsBrowserKey")
    // The same key in both places would hand the key of the server to everyone
    if (key '= "") && (key = ..ServerKey()) quit ""
    quit key
}

ClassMethod DailyLimit() As %Integer
{
    set limit = ..Setting("ADVENT_DESK_GOOGLE_ROUTES_DAILY", "googleRoutesDaily", ..#DAILY)
    quit $select($isvalidnum(limit) && (limit >= 0): limit \ 1, 1: ..#DAILY)
}

/// Requests sent to Google today (UTC)
ClassMethod Calls() As %Integer [ CodeMode = expression ]
{
+$get(^AdventDesk.Maps("calls", +$ztimestamp))
}

ClassMethod Now() As %String [ CodeMode = expression ]
{
$zdatetime($ztimestamp, 3, 1)
}

/// A text without the key of the server, whatever put it there
ClassMethod Mask(text As %String) As %String
{
    set key = ..ServerKey()
    if key '= "" set text = $replace(text, key, "***")
    // and without anything that looks like a key in an address
    set start = 1
    for {
        set at = $locate(text, "key=[^&\s""']+", start, end)
        quit:'at
        set text = $extract(text, 1, at + 3)_"***"_$extract(text, end, *)
        set start = at + 7
    }
    quit $extract($translate(text, $char(10, 13), "  "), 1, 300)
}

/// Deletes the roads that are older than the terms allow. Returns how many.
ClassMethod Purge() As %Integer
{
    quit ##class(AdventDesk.Data.RoadRoute).DeleteBefore($system.SQL.DATEADD("d", -..#KEEPDAYS, ..Now()))
}

/// The road between two places. 1 when there is one:
///   road("source")    google-routes
///   road("km"), road("seconds")
///   road("polyline")  the encoded polyline of the road
///   road("fetchedAt") when Google gave it, UTC
/// 0 when there is none, and reason says why: no-key, daily-limit, or what
/// Google answered (without the key). fetch = 0 reads what is kept and asks nobody.
ClassMethod Road(fromId As %String, lat1 As %Numeric, lon1 As %Numeric, toId As %String, lat2 As %Numeric, lon2 As %Numeric, Output road, Output reason As %String, fetch As %Boolean = 1) As %Boolean
{
    kill road
    set reason = ""
    if ..ServerKey() = "" set reason = "no-key" quit 0
    set pair = $zconvert(fromId, "U")_"|"_$zconvert(toId, "U")_"|"_$normalize(lat1, 5)_","_$normalize(lon1, 5)_"|"_$normalize(lat2, 5)_","_$normalize(lon2, 5)
    try {
        do ..Purge()
        if ..Kept(pair, .road) quit
        if 'fetch set reason = "not-fetched" quit

        // One process asks for a pair; the others read what it kept
        lock +^AdventDesk.Maps("pair", pair):..#TIMEOUT + 2
        if '$test set reason = "busy" quit
        try {
            if ..Kept(pair, .road) quit
            set failed = $get(^AdventDesk.Maps("failed", pair))
            if (failed '= "") && (($zabs(..Seconds() - $list(failed, 1))) < ..#RETRYAFTER) set reason = $list(failed, 2) quit
            if ..Calls() >= ..DailyLimit() set reason = "daily-limit" quit
            // Not $increment: a count made inside a transaction goes back with it
            set ^AdventDesk.Maps("calls", +$ztimestamp) = ..Calls() + 1
            set answer = ..Ask(lat1, lon1, lat2, lon2)
            set reason = ..Take(pair, answer)
            if reason '= "" {
                set ^AdventDesk.Maps("failed", pair) = $listbuild(..Seconds(), reason)
            } else {
                kill ^AdventDesk.Maps("failed", pair)
                if '..Kept(pair, .road) set reason = "not-kept"
            }
        } catch inner {
            set reason = ..Mask("error: "_$system.Status.GetOneErrorText(inner.AsStatus()))
        }
        lock -^AdventDesk.Maps("pair", pair)
    } catch ex {
        set reason = ..Mask("error: "_$system.Status.GetOneErrorText(ex.AsStatus()))
    }
    // The counts of the days before are of no use any more
    set day = $order(^AdventDesk.Maps("calls", ""))
    if (day '= "") && (day < +$ztimestamp) kill ^AdventDesk.Maps("calls", day)
    quit ''$data(road)
}

ClassMethod Seconds() As %Integer [ CodeMode = expression ]
{
($piece($ztimestamp, ",", 1) * 86400) + ($piece($ztimestamp, ",", 2) \ 1)
}

/// Reads the kept road of a pair into road; 0 when there is none
ClassMethod Kept(pair As %String, Output road) As %Boolean
{
    kill road
    set row = ##class(AdventDesk.Data.RoadRoute).%OpenId(##class(AdventDesk.Data.RoadRoute).ByPair(pair))
    if '$isobject(row) || (row.polyline = "") quit 0
    set road("source") = row.source, road("km") = $normalize(row.distanceMeters / 1000, 1), road("seconds") = +row.durationSeconds
    set road("polyline") = row.polyline, road("fetchedAt") = row.fetchedAt
    quit 1
}

/// Asks Google, or what a test put in its place (%AdventDeskMapsFetcher names a
/// class with a method Fetch of the same arguments). Returns the answer as JSON
/// text: that of computeRoutes, or {"error": {...}}.
ClassMethod Ask(lat1 As %Numeric, lon1 As %Numeric, lat2 As %Numeric, lon2 As %Numeric) As %String
{
    if $get(%AdventDeskMapsFetcher) '= "" quit $classmethod(%AdventDeskMapsFetcher, "Fetch", lat1, lon1, lat2, lon2)
    set request = {"travelMode": "DRIVE", "routingPreference": "TRAFFIC_UNAWARE", "polylineQuality": "OVERVIEW", "polylineEncoding": "ENCODED_POLYLINE", "units": "METRIC", "languageCode": "en-US"}
    set request.origin = {"location": {"latLng": {}}}, request.destination = {"location": {"latLng": {}}}
    do request.origin.location.latLng.%Set("latitude", +lat1, "number"), request.origin.location.latLng.%Set("longitude", +lon1, "number")
    do request.destination.location.latLng.%Set("latitude", +lat2, "number"), request.destination.location.latLng.%Set("longitude", +lon2, "number")
    quit ..Post(..#URL, ..ServerKey(), ..#FIELDS, request.%ToJSON(), ..#TIMEOUT)
}

/// Keeps the road of an answer of computeRoutes. Returns "" or why there is none.
ClassMethod Take(pair As %String, answer As %String) As %String
{
    try {
        set data = {}.%FromJSON(answer)
    } catch ex {
        return "google: an answer that is no JSON"
    }
    if $isobject(data.error) quit ..Mask("google: "_data.error.code_" "_data.error.status_$select(data.error.message = "": "", 1: ": "_data.error.message))
    if '$isobject(data.routes) || (data.routes.%Size() = 0) quit "google: no road between the two places"
    set route = data.routes.%Get(0)
    if '$isobject(route.polyline) || (route.polyline.encodedPolyline = "") quit "google: a road without a line"
    do ##class(AdventDesk.Core.Route).Decode(route.polyline.encodedPolyline, .point)
    if +$get(point) < 2 quit "google: a line of fewer than two points"

    set row = ##class(AdventDesk.Data.RoadRoute).%OpenId(##class(AdventDesk.Data.RoadRoute).ByPair(pair))
    if '$isobject(row) set row = ##class(AdventDesk.Data.RoadRoute).%New(), row.pair = pair
    set row.source = ..#SOURCE, row.fetchedAt = ..Now()
    set row.distanceMeters = +route.distanceMeters
    // "165s", with up to nine digits after the point
    set row.durationSeconds = +$piece(route.duration, "s", 1) \ 1
    set row.polyline = route.polyline.encodedPolyline
    set sc = row.%Save()
    quit $select($$$ISERR(sc): ..Mask("error: "_$system.Status.GetOneErrorText(sc)), 1: "")
}

/// Sends the request to the Routes API and returns the body of the answer as it
/// came, or {"error": {"code", "status", "message"}} when there was none. The
/// key travels in a header, never in the address.
ClassMethod Post(url As %String, key As %String, fields As %String, body As %String, timeout As %Integer) As %String [ Language = python ]
{
    import json
    import requests

    headers = {"Content-Type": "application/json", "X-Goog-Api-Key": key, "X-Goog-FieldMask": fields}
    try:
        response = requests.post(url, headers=headers, data=body.encode("utf-8"), timeout=float(timeout))
    except requests.exceptions.RequestException as error:
        return json.dumps({"error": {"code": 0, "status": type(error).__name__, "message": "no answer from the Routes API"}})
    try:
        data = response.json()
    except ValueError:
        data = None
    if not isinstance(data, dict):
        return json.dumps({"error": {"code": response.status_code, "status": "NOT_JSON", "message": ""}})
    if response.status_code != 200 and not isinstance(data.get("error"), dict):
        return json.dumps({"error": {"code": response.status_code, "status": "HTTP", "message": ""}})
    return json.dumps(data)
}

/// What the map says about itself: the MapProvider of the contract.
/// roads is how many pairs of places have a road, arcs how many have none, and
/// reason why the first of those has none.
ClassMethod Provider(roads As %Integer, arcs As %Integer, reason As %String) As %DynamicObject
{
    set map = {"provider": "google-maps"}
    do ##class(AdventDesk.API.Shipments).SetOrNull(map, "browserKey", ..BrowserKey())
    set map.state = $select(..BrowserKey() = "": "no-key", 1: "ready")
    set map.routes = $select(roads > 0: ..#SOURCE, 1: "arc")
    do ##class(AdventDesk.API.Shipments).SetOrNull(map, "routesReason", $select(arcs = 0: "", 1: reason))
    set map.routesNote = $case($select(arcs = 0: "", 1: $piece(reason, ":", 1)),
        "": "Every way is the road from the Google Maps Platform Routes API.",
        "no-key": "No server key for the Routes API (BACKEND_GOOGLE_MAPS_API_KEY): the ways are great-circle arcs.",
        "daily-limit": "The desk has asked the Routes API as often as it does in a day: the ways it has no road for are great-circle arcs.",
        "not-fetched": "The Routes API was not asked for this map: the ways the desk has no road for are great-circle arcs.",
        : "The Routes API gave no road for "_$select(roads = 0: "any way", 1: arcs_" of the ways")_": great-circle arcs there.")
    // Content of Google Maps Platform is shown on a Google map, with its attribution
    do ##class(AdventDesk.API.Shipments).SetOrNull(map, "attribution", $select(roads > 0: "Google Maps", 1: ""))
    set map.terms = $select(roads > 0: "A way with route.source google-routes is content of Google Maps Platform: draw it on a Google map only (Maps JavaScript API), where the attribution of Google is on the map. The desk keeps it for "_..#KEEPDAYS_" days at most and asks for it again.", 1: "The arcs are the desk's own arithmetic and may be drawn on any map.")
    quit map
}

}
