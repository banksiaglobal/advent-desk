/// GET /shipments/map: the trucks on the road for a map. The warehouse, the place
/// each truck left from, the arc between them, where the truck would be now by
/// its plan and by the forecast of the late-delivery model, what it carries and
/// what it costs when it is not here by the horizon.
///
/// What is data and what is drawn. The places and their coordinates are those of
/// SC_Data.Location, the times those of SC_Data.SupplyShipment, the chance of a
/// late arrival is the model's and the price is the count of AdventDesk.Core.Impact.
/// The line is the great-circle arc, not a road, and the position is where an
/// evenly moving truck would be: SCO has no tracking for these shipments
/// (latestCoordinate is empty). The answer says so itself.
Class AdventDesk.API.Map Extends AdventDesk.API.Base
{

/// The hour the trucks of the dataset arrive, UTC: an arrival that the forecast
/// puts into the past is moved to this hour of the next day
Parameter ARRIVALHOUR = 9;

/// As far as a truck on the road is drawn by the forecast: it is not at the dock
/// until it is received, however late it is
Parameter ALMOSTTHERE = 0.97;

/// Most points of a road a truck carries: the whole line is with the place it
/// leaves from (suppliers[].route.encodedPolyline)
Parameter ROADPOINTS = 48;

/// What an 'at' without a date is told when it is no time of the day
Parameter NOTIME = "'at' is a time of the day, UTC, as HH:MM or HH:MM:SS.";

/// What an 'at' with a date is told when it is no moment
Parameter NOMOMENT = "'at' with a date is a moment, UTC, as 2026-12-15T12:00:00Z or 2026-12-15T12:00, or a day as 2026-12-15, which is its noon.";

ClassMethod Get() As %Status
{
    set problem = ..ReadAt($get(%request.Data("at", 1)), .second, .moment)
    if problem '= "" quit ..BadRequest(problem)
    set format = $zconvert($get(%request.Data("format", 1), "json"), "L")
    if (format '= "json") && (format '= "geojson") quit ..BadRequest("format is json or geojson.")
    set body = ..Body(second, moment)
    if format = "geojson" {
        set %response.Status = "200 OK", %response.ContentType = "application/geo+json", %response.CharSet = "utf-8"
        do ..GeoJson(body).%ToJSON()
        quit $$$OK
    }
    quit ..Send(body)
}

/// Reads the 'at' of a request, for every layer of the map (the trucks here, the
/// humidity in AdventDesk.API.Humidity), so that one slider moves them all.
/// second is the second of the application date the facts are of: now, or the
/// time of the day 'at' names. moment is "" unless 'at' has a date; then it is
/// that moment, in seconds since the day 0 of $horolog. Returns "", or what a
/// 400 says about an 'at' that is none.
ClassMethod ReadAt(at As %String, Output second As %Integer, Output moment As %String) As %String
{
    set moment = "", second = $piece($ztimestamp, ",", 2) \ 1
    if at [ "-" {
        // A moment with its date: today, or ahead as far as the board looks
        set moment = ..Moment(at)
        if moment = "" quit ..#NOMOMENT
        do ..Range(.first, .last)
        if (moment < first) || (moment > last) quit "'at' is a moment from "_##class(AdventDesk.Core.Route).Stamp(first)_" to "_##class(AdventDesk.Core.Route).Stamp(last)_", the day of the desk to the end of its horizon. "_##class(AdventDesk.Core.Route).Stamp(moment)_" is outside."
        quit ""
    }
    if (at '= "") && (at '? 2N1":"2N) && (at '? 2N1":"2N1":"2N) quit ..#NOTIME
    if at '= "" set second = $ztimeh(at, 1, "")
    if second = "" quit ..#NOTIME
    quit ""
}

/// "2026-12-15T12:00:00Z", "2026-12-15T12:00" or "2026-12-15" (its noon) as
/// seconds since the day 0 of $horolog; "" for anything else. UTC, with or
/// without the Z.
ClassMethod Moment(at As %String) As %String
{
    set text = $zconvert(at, "U")
    if $extract(text, *) = "Z" set text = $extract(text, 1, *-1)
    if text ? 4N1"-"2N1"-"2N set text = text_"T12:00:00"
    if text ? 4N1"-"2N1"-"2N1"T"2N1":"2N set text = text_":00"
    if text '? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N quit ""
    quit ##class(AdventDesk.Core.Route).Seconds($translate(text, "T", " "))
}

/// The moments a map can be asked for: from the first second of the day of the
/// desk to the last of its horizon (AdventDesk.Core.Baskets.Horizon())
ClassMethod Range(Output first As %Integer, Output last As %Integer, todayH As %Integer = "")
{
    if todayH = "" set todayH = ##class(AdventDesk.Config).TodayH()
    set first = todayH * 86400, last = (##class(AdventDesk.Core.Baskets).Horizon(todayH) * 86400) + 86399
}

/// The TruckMap of the contract. second is the second of the application date
/// the facts are of. Without a moment the map is of that second. With a moment
/// (seconds since the day 0 of $horolog) the map is of the moment: when it is
/// ahead of the second, a forecast.
ClassMethod Body(second As %Integer, moment As %String = "") As %DynamicObject
{
    do ##class(AdventDesk.Core.Baskets).Board(.board)
    do ##class(AdventDesk.API.Impact).Context(.board, .context)
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Product", .products)
    do ##class(AdventDesk.API.Shipments).Names("SC_Data.Carrier", .carriers)
    do ..Places(.place)
    do ..Lateness(.lateness)
    // now is the moment of the map, base the moment its facts are of
    set todayH = board("today"), base = (todayH * 86400) + second
    set now = $select(moment = "": base, 1: moment)
    if now < base set base = now
    set ahead = now > base
    set (notLeft, herePlanned, hereForecasted, lateThen, riskThen) = 0

    set body = {"today": (##class(AdventDesk.Core.Dates).ToISO(todayH)), "at": (##class(AdventDesk.Core.Route).Stamp(now)), "horizon": (##class(AdventDesk.Core.Dates).ToISO(board("horizon")))}
    set body.notes = {"coordinates": "The places and their coordinates are those of SC_Data.Location, from the contest dataset.", "route": "Illustrative: the great-circle arc between the two places, not a road. The desk has no routes and asks no routing service.", "position": "Illustrative: where a truck moving evenly from its ship time would be at 'at', by its committed arrival (planned) and by the forecast (expected). SCO has no tracking for these shipments."}
    // The roads: asked for until the routing service fails once, then only read
    set fetch = 1, (roads, arcs) = 0, noRoad = ""
    set body.notes.forecast = "expectedArrival is the committed arrival plus the chance of a late arrival from the late-delivery model times the average lateness of the late deliveries of the supplier. A truck past its committed date gets the committed arrival plus that average. When that moment has passed and the truck is not here, overdue is true and expectedArrival is "_..#ARRIVALHOUR_":00 UTC of the next day. progress.expected is the share of the time to the forecast that has passed, and stops at "_..#ALMOSTTHERE_": a truck on the road is not at the dock."
    set body.notes.price = "notHere is the count of GET /shipments/{id}/delay for a truck that does not arrive by the horizon."
    do body.%Set("warehouse", "", "null")
    set body.counts = {}, body.suppliers = [], body.trucks = []
    set (count, atRisk, pastDue, withoutPlace) = 0

    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, originLocationId, destinationLocationId, carrierId, actualShipDate, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE status = 'Shipped' ORDER BY committedTimeOfArrival, uid")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set id = rs.%Get("uid"), supplier = rs.%Get("supplierId")
        set from = $zconvert(rs.%Get("originLocationId"), "U"), to = $zconvert(rs.%Get("destinationLocationId"), "U")
        set committed = rs.%Get("committedTimeOfArrival"), committedH = ##class(AdventDesk.Core.Dates).ToH(committed)
        set count = count + 1
        set truck = ##class(AdventDesk.API.Shipments).Truck(.board, .context, .products, id, supplier, committedH, .slack, .slackText)
        if truck.pastDue set pastDue = pastDue + 1
        do ..SetOrNull(truck, "carrier", $get(carriers($zconvert(rs.%Get("carrierId"), "U")), rs.%Get("carrierId")))
        set truck.cargo = truck.lines
        do truck.%Remove("lines")

        // The times: left, due, and expected with the forecast of the model
        set left = ##class(AdventDesk.Core.Route).Seconds(rs.%Get("actualShipDate")), due = ##class(AdventDesk.Core.Route).Seconds(committed)
        set average = +$get(lateness($zconvert(supplier, "U")))
        set (expected, forecast) = ""
        if due '= "" {
            set delay = $select(truck.pastDue: average, truck.%GetTypeOf("lateChancePct") = "number": truck.lateChancePct / 100 * average, 1: 0)
            set forecast = due + ((delay * 86400) \ 1)
            set expected = $select(forecast > base: forecast, 1: ((todayH + 1) * 86400) + (..#ARRIVALHOUR * 3600))
        }
        do ..SetOrNull(truck, "departedAt", ##class(AdventDesk.Core.Route).Stamp(left))
        do ..SetOrNull(truck, "plannedArrival", ##class(AdventDesk.Core.Route).Stamp(due))
        do ..SetOrNull(truck, "expectedArrival", ##class(AdventDesk.Core.Route).Stamp(expected))
        if (due = "") || (expected = "") {
            do truck.%Set("expectedDelayHours", "", "null")
        } else {
            do truck.%Set("expectedDelayHours", $normalize((expected - due) / 3600, 1), "number")
        }
        // The forecast has passed and the truck is not here
        do truck.%Set("overdue", (forecast '= "") && (forecast <= base), "boolean")
        // At the moment of the map: has it left, and is it at the dock, by its plan
        // and by the forecast? By the forecast only a moment ahead can say so: a
        // truck on the road is not here.
        set departed = (left = "") || (left <= now)
        set herePlan = (due '= "") && (due <= now), hereForecast = ahead && (expected '= "") && (expected <= now)
        do truck.%Set("slackDays", slack, $select(slack = "": "null", 1: "number"))
        set truck.slack = slackText

        // The places and the way between them
        set hasPlaces = $data(place(from)) && $data(place(to))
        if '$isobject(body.warehouse) && $data(place(to)) set body.warehouse = ..Place(.place, to)
        if $data(place(from)) && '$data(origins(from)) {
            set origins(from) = body.suppliers.%Size()
            set origin = ..Place(.place, from)
            set origin.supplierId = supplier, origin.supplierName = truck.supplierName
            do origin.%Set("trucks", 0, "number")
            do body.suppliers.%Push(origin)
        }
        if $data(origins(from), at) do body.suppliers.%Get(at).%Set("trucks", body.suppliers.%Get(at).trucks + 1, "number")
        if hasPlaces {
            set lat1 = $list(place(from), 1), lon1 = $list(place(from), 2), lat2 = $list(place(to), 1), lon2 = $list(place(to), 2)
            set truck.origin = ..Place(.place, from), truck.destination = ..Place(.place, to)
            // The way: the road when a routing service gave one, the arc otherwise.
            // A pair of places is looked up once for the whole map.
            if '$data(way(from, to)) {
                set way(from, to) = ##class(AdventDesk.Maps.Google).Road(from, lat1, lon1, to, lat2, lon2, .road, .reason, fetch)
                if way(from, to) {
                    set roads = roads + 1
                    merge way(from, to, "road") = road
                    do ##class(AdventDesk.Core.Route).Decode(road("polyline"), .line)
                    do ##class(AdventDesk.Core.Route).Measure(.line)
                    merge way(from, to, "line") = line
                    set way(from, to, "points") = ##class(AdventDesk.Core.Route).Thin(.line, ..#ROADPOINTS)
                } else {
                    set arcs = arcs + 1
                    if noRoad = "" set noRoad = reason
                    // One map does not wait for a service that does not answer, way after way
                    set fetch = 0
                    set way(from, to, "points") = ##class(AdventDesk.Core.Route).Line(lat1, lon1, lat2, lon2)
                }
                // The whole line of the way, once: with the place the trucks leave from
                if $data(origins(from), at) && (body.suppliers.%Get(at).%GetTypeOf("route") = "unassigned") set body.suppliers.%Get(at).route = ..Way(.way, from, to, lat1, lon1, lat2, lon2, 1)
            }
            set onRoad = way(from, to)
            set truck.route = ..Way(.way, from, to, lat1, lon1, lat2, lon2, 0)
            set truck.progress = {}, truck.position = {}
            for way = "planned", "expected" {
                set arrives = $select(way = "planned": due, 1: forecast)
                if (left = "") || (arrives = "") {
                    do truck.progress.%Set(way, "", "null")
                    do truck.position.%Set(way, "", "null")
                    continue
                }
                if way = "planned" {
                    set fraction = ##class(AdventDesk.Core.Route).Fraction(left, arrives, now)
                } else {
                    // Where the truck is taken to be at the moment of the facts, short of the dock
                    set fraction = ##class(AdventDesk.Core.Route).Fraction(left, arrives, base), held = fraction > ..#ALMOSTTHERE
                    if held set fraction = ..#ALMOSTTHERE
                    // And ahead of it: on to the dock, where it is from expectedArrival
                    if ahead set fraction = $select(hereForecast: 1, held: $normalize(fraction + ((1 - fraction) * (now - base) / (expected - base)), 4), 1: ##class(AdventDesk.Core.Route).Fraction(left, expected, now))
                }
                do truck.progress.%Set(way, fraction, "number")
                if onRoad {
                    kill line
                    merge line = way(from, to, "line")
                    do ##class(AdventDesk.Core.Route).Along(.line, fraction, .lat, .lon)
                } else {
                    do ##class(AdventDesk.Core.Route).Point(lat1, lon1, lat2, lon2, fraction, .lat, .lon)
                }
                do truck.position.%Set(way, ##class(AdventDesk.Core.Route).Pair(lat, lon))
            }
        } else {
            set withoutPlace = withoutPlace + 1
            for key = "origin", "destination", "route", "progress", "position" {
                do truck.%Set(key, "", "null")
            }
        }

        // The price: what the plan loses when the truck is not here by the horizon
        set option = ##class(AdventDesk.API.Impact).Delay(.board, .context, id, "")
        set notHere = {"baskets": 0, "revenue": 0, "currency": "USD", "display": "No baskets lost", "summary": "The truck brings nothing the board counts."}
        if $isobject(option) {
            set notHere = {"kind": (option.impact.kind), "currency": (option.impact.currency), "display": (option.impact.display), "summary": (option.impact.summary)}
            do notHere.%Set("baskets", option.impact.baskets, "number")
            do notHere.%Set("revenue", option.impact.revenue, "number")
        }
        set truck.notHere = notHere

        // At risk: past its date, or likely late by the model
        set risky = truck.pastDue || (truck.likelyLate = 1)
        do truck.%Set("atRisk", risky, "boolean")
        if risky {
            set atRisk = atRisk + 1
            set days = todayH - committedH
            set why = $select(truck.pastDue: "Past its committed date by "_days_" day"_$select(days = 1: "", 1: "s"), 1: truck.lateChancePct_"% chance of a late arrival")
            set truck.risk = why_$select(notHere.baskets > 0: ": "_notHere.display_" wait for it.", 1: "; no basket waits for it.")
        } else {
            do truck.%Set("risk", "", "null")
        }

        // What is open about it: a promise of the supplier, a task to call
        set promise = ##class(AdventDesk.Data.Promise).OpenFor(id)
        if promise && ##class(AdventDesk.Data.Promise).Row(promise, .row) {
            set truck.promise = ##class(AdventDesk.API.Promises).PromiseObject(row, todayH, truck.supplierName, .products)
            do truck.promise.%Remove("lines")
        } else {
            do truck.%Set("promise", "", "null")
        }
        set run = ##class(AdventDesk.Data.Scenario).%OpenId(##class(AdventDesk.Data.Scenario).OpenTaskFor(id))
        if $isobject(run) && (run.taskId '= "") {
            set truck.task = ##class(AdventDesk.API.Scenario).TaskObject(run)
        } else {
            do truck.%Set("task", "", "null")
        }
        set truck.target = "suppliers", truck.params = {"supplier": (supplier), "shipment": (id)}
        do truck.%Set("departed", departed, "boolean")
        set truck.arrived = {}
        do truck.arrived.%Set("planned", herePlan, "boolean")
        do truck.arrived.%Set("expected", hereForecast, "boolean")
        if 'departed set notLeft = notLeft + 1
        if herePlan set herePlanned = herePlanned + 1
        if hereForecast set hereForecasted = hereForecasted + 1
        if herePlan && 'hereForecast set lateThen = lateThen + 1
        if risky && 'hereForecast set riskThen = riskThen + 1
        do body.trucks.%Push(truck)
    }
    do body.counts.%Set("onTheRoad", count, "number")
    do body.counts.%Set("atRisk", atRisk, "number")
    do body.counts.%Set("pastDue", pastDue, "number")
    do body.counts.%Set("withoutPlace", withoutPlace, "number")
    // Who draws the map, with which key, and where the ways come from
    set body.map = ##class(AdventDesk.Maps.Google).Provider(roads, arcs, noRoad)
    if roads > 0 set body.notes.route = $select(arcs = 0: "", 1: "Where route.source is google-routes: ")_"The road between the two places from the Google Maps Platform Routes API, without traffic. It is content of Google: draw it on a Google map only."_$select(arcs = 0: "", 1: " Where it is arc: illustrative, the great-circle arc, not a road.")
    if roads > 0 set body.notes.position = "Illustrative: where a truck moving evenly along its way from its ship time would be at 'at', by its committed arrival (planned) and by the forecast (expected). SCO has no tracking for these shipments."

    // The moment of the map against the moment of its facts
    set body.asOf = ##class(AdventDesk.Core.Route).Stamp(base)
    do body.%Set("forecast", ahead, "boolean")
    set then = {"at": (body.at), "asOf": (body.asOf)}
    do then.%Set("forecast", ahead, "boolean")
    do then.%Set("trucks", count, "number")
    do then.%Set("notLeft", notLeft, "number")
    set then.arrived = {}, then.onTheRoad = {}
    do then.arrived.%Set("planned", herePlanned, "number")
    do then.arrived.%Set("expected", hereForecasted, "number")
    do then.onTheRoad.%Set("planned", count - notLeft - herePlanned, "number")
    do then.onTheRoad.%Set("expected", count - notLeft - hereForecasted, "number")
    do then.%Set("lateByThen", lateThen, "number")
    do then.%Set("atRisk", riskThen, "number")
    set label = ##class(AdventDesk.Core.Dates).ShortLabel(now \ 86400)_", "_$extract($ztime(now # 86400, 1), 1, 5)_" UTC"
    if ahead {
        set then.summary = "By "_label_", of the "_count_" truck"_$select(count = 1: "", 1: "s")_" on the road now: "_herePlanned_" due by their plan, "_hereForecasted_" here by the forecast, "_(count - notLeft - hereForecasted)_" still on the road, "_riskThen_" of them at risk."
        set body.notes.moment = "A forecast, not a fact: 'at' is ahead of asOf, the moment the facts are of. The trucks are those on the road at asOf; the data has none that are yet to leave, and the nightly feed brings new ones. By the plan a truck is at the dock from its committed arrival. By the forecast it is there from expectedArrival: the committed arrival, plus the chance of a late arrival from the late-delivery model times the average lateness of the late deliveries of the supplier. That is an average of what happened before, not the hour a truck will come."
    } else {
        set then.summary = "On "_$piece(label, ",")_" at"_$piece(label, ",", 2)_": "_count_" truck"_$select(count = 1: "", 1: "s")_" on the road, "_herePlanned_" of them due by now by their plan, "_riskThen_" at risk."
        set body.notes.moment = "The map of 'at', with the facts of that moment. Ask for a moment ahead, as at=2026-12-15T12:00:00Z, up to the horizon, for a forecast of where the trucks will be."
    }
    set body.moment = then
    quit body
}

/// The way between two places as the map gets it: {"kind", "distanceKm",
/// "points", "source", "durationHours"} for a truck, and with whole = 1, for the
/// place the trucks leave from, the whole line of a road as an encoded polyline
/// in place of the points (null for an arc, which has no more points than the
/// trucks carry).
ClassMethod Way(ByRef way, from As %String, to As %String, lat1 As %Numeric, lon1 As %Numeric, lat2 As %Numeric, lon2 As %Numeric, whole As %Boolean) As %DynamicObject
{
    set road = way(from, to)
    set route = {"kind": ($select(road: "road", 1: "great-circle"))}
    do route.%Set("distanceKm", $select(road: way(from, to, "road", "km"), 1: ##class(AdventDesk.Core.Route).DistanceKm(lat1, lon1, lat2, lon2)), "number")
    if 'whole set route.points = way(from, to, "points")
    set route.source = $select(road: way(from, to, "road", "source"), 1: "arc")
    if road {
        do route.%Set("durationHours", $normalize(way(from, to, "road", "seconds") / 3600, 1), "number")
    } else {
        do route.%Set("durationHours", "", "null")
    }
    if whole {
        do ..SetOrNull(route, "encodedPolyline", $select(road: way(from, to, "road", "polyline"), 1: ""))
        do ..SetOrNull(route, "fetchedAt", $select(road: ##class(AdventDesk.Core.Route).Stamp(##class(AdventDesk.Core.Route).Seconds(way(from, to, "road", "fetchedAt"))), 1: ""))
    }
    quit route
}

/// The same as GeoJSON (RFC 7946): a point for the warehouse and for every place a
/// truck left from, and for every truck its way as a line and its expected
/// position as a point. Coordinates are [longitude, latitude] there.
ClassMethod GeoJson(body As %DynamicObject) As %DynamicObject
{
    set collection = {"type": "FeatureCollection", "today": (body.today), "at": (body.at), "notes": (body.notes), "map": (body.map), "features": []}
    set collection.asOf = body.asOf
    do collection.%Set("forecast", body.forecast, "boolean")
    set collection.moment = body.moment
    if $isobject(body.warehouse) do collection.features.%Push(..Feature("warehouse", ..LonLat(body.warehouse.lat, body.warehouse.lon), {"locationId": (body.warehouse.locationId), "name": (body.warehouse.name), "city": (body.warehouse.city)}))
    set iterator = body.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .origin) {
        set properties = {"locationId": (origin.locationId), "supplierId": (origin.supplierId), "supplierName": (origin.supplierName), "city": (origin.city)}
        do properties.%Set("trucks", origin.trucks, "number")
        do collection.features.%Push(..Feature("supplier", ..LonLat(origin.lat, origin.lon), properties))
    }
    set iterator = body.trucks.%GetIterator()
    while iterator.%GetNext(.index, .truck) {
        continue:'$isobject(truck.route)
        set line = [], points = truck.route.points.%GetIterator()
        while points.%GetNext(.n, .pair) {
            do line.%Push(..LonLat(pair.%Get(0), pair.%Get(1)))
        }
        set properties = {"shipmentId": (truck.id), "supplierId": (truck.supplierId), "supplierName": (truck.supplierName), "display": (truck.notHere.display)}
        do properties.%Set("atRisk", truck.atRisk, "boolean")
        do ##class(AdventDesk.API.Shipments).SetOrNull(properties, "risk", truck.risk)
        do ##class(AdventDesk.API.Shipments).SetOrNull(properties, "plannedArrival", truck.plannedArrival)
        do ##class(AdventDesk.API.Shipments).SetOrNull(properties, "expectedArrival", truck.expectedArrival)
        do properties.%Set("distanceKm", truck.route.distanceKm, "number")
        set properties.source = truck.route.source
        do properties.%Set("forecast", body.forecast, "boolean")
        do properties.%Set("departed", truck.departed, "boolean")
        do properties.%Set("arrivedPlanned", truck.arrived.planned, "boolean")
        do properties.%Set("arrivedExpected", truck.arrived.expected, "boolean")
        set feature = {"type": "Feature", "id": ("route:"_truck.id), "geometry": {"type": "LineString", "coordinates": (line)}, "properties": (properties)}
        set feature.properties.kind = "route"
        do collection.features.%Push(feature)
        set position = truck.position.expected
        if '$isobject(position) set position = truck.position.planned
        continue:'$isobject(position)
        set properties = {}.%FromJSON(properties.%ToJSON())
        do properties.%Set("progress", $select(truck.progress.%GetTypeOf("expected") = "number": truck.progress.expected, 1: truck.progress.planned), "number")
        set feature = ..Feature("truck", ..LonLat(position.%Get(0), position.%Get(1)), properties)
        set feature.id = "truck:"_truck.id
        do collection.features.%Push(feature)
    }
    quit collection
}

ClassMethod Feature(kind As %String, point As %DynamicArray, properties As %DynamicObject) As %DynamicObject
{
    set properties.kind = kind
    quit {"type": "Feature", "geometry": {"type": "Point", "coordinates": (point)}, "properties": (properties)}
}

/// [lon, lat], the order of GeoJSON
ClassMethod LonLat(lat As %Numeric, lon As %Numeric) As %DynamicArray
{
    quit ##class(AdventDesk.Core.Route).Pair(lon, lat)
}

/// place(UPPER(location id)) = $listbuild(lat, lon, id, name, city, region, country)
/// for every location of SCO that has coordinates
ClassMethod Places(Output place)
{
    kill place
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name, city, stateProvince, country, coordinates FROM SC_Data.Location")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        continue:'##class(AdventDesk.Core.Route).Parse(rs.%Get("coordinates"), .lat, .lon)
        set place($zconvert(rs.%Get("uid"), "U")) = $listbuild(lat, lon, rs.%Get("uid"), rs.%Get("name"), rs.%Get("city"), rs.%Get("stateProvince"), rs.%Get("country"))
    }
}

ClassMethod Place(ByRef place, id As %String) As %DynamicObject
{
    set row = place(id)
    set object = {"locationId": ($list(row, 3)), "name": ($list(row, 4)), "city": ($list(row, 5)), "region": ($list(row, 6)), "country": ($list(row, 7))}
    do object.%Set("lat", $list(row, 1), "number")
    do object.%Set("lon", $list(row, 2), "number")
    quit object
}

/// lateness(UPPER(supplier id)) = how many days late the late deliveries of the
/// supplier were on average, over every delivery the data has
ClassMethod Lateness(Output lateness)
{
    kill lateness
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId, AVG(DATEDIFF('dd', committedTimeOfArrival, actualTimeOfArrival)) AS days FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival > committedTimeOfArrival GROUP BY supplierId")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set lateness($zconvert(rs.%Get("supplierId"), "U")) = $normalize(rs.%Get("days"), 2)
    }
}

ClassMethod SetOrNull(object As %DynamicObject, key As %String, value As %String)
{
    do ##class(AdventDesk.API.Shipments).SetOrNull(object, key, value)
}

}
