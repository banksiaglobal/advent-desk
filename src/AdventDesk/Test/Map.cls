/// Tests of the trucks on a map: the arithmetic of the way (AdventDesk.Core.Route)
/// and the answer of GET /shipments/map on the data. They only read.
Class AdventDesk.Test.Map Extends %UnitTest.TestCase
{

/// Harrisburg and Fresno, the two ends of the longest way in the dataset
Parameter HARRISBURG = "40.264070, -76.795410";

Parameter FRESNO = "36.737798, -119.787125";

/// These tests are about the arcs: no key of a routing service, whatever the
/// server has. The roads have their own tests, AdventDesk.Test.Roads.
Method OnBeforeOneTest(testname As %String) As %Status
{
    kill %AdventDeskMapsSetting
    set %AdventDeskMapsSetting("googleMapsServerKey") = "", %AdventDeskMapsSetting("googleMapsBrowserKey") = ""
    quit $$$OK
}

Method OnAfterOneTest(testname As %String) As %Status
{
    kill %AdventDeskMapsSetting
    quit $$$OK
}

Method TestCoordinates()
{
    do $$$AssertTrue(##class(AdventDesk.Core.Route).Parse(..#HARRISBURG, .lat, .lon), "the coordinates of SC_Data.Location are a latitude and a longitude")
    do $$$AssertEquals(lat_" "_lon, "40.26407 -76.79541", "as numbers: "_lat_" "_lon)
    for bad = "", "40.26", "north, west", "95, 10", "10, 190", "1, 2, 3" {
        do $$$AssertEquals(##class(AdventDesk.Core.Route).Parse(bad, .lat, .lon)_"|"_lat_"|"_lon, "0||", "'"_bad_"' is no place")
    }
}

Method TestArc()
{
    do ##class(AdventDesk.Core.Route).Parse(..#HARRISBURG, .lat2, .lon2)
    do ##class(AdventDesk.Core.Route).Parse(..#FRESNO, .lat1, .lon1)
    set km = ##class(AdventDesk.Core.Route).DistanceKm(lat1, lon1, lat2, lon2)
    do $$$AssertEquals(km, 3725, "Fresno to Harrisburg over the globe: "_km_" km")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).DistanceKm(lat2, lon2, lat1, lon1), km, "and as far back")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).DistanceKm(lat1, lon1, lat1, lon1), 0, "no way from a place to itself")

    do ##class(AdventDesk.Core.Route).Point(lat1, lon1, lat2, lon2, 0, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "36.7378 -119.78713", "the way starts where the truck left")
    do ##class(AdventDesk.Core.Route).Point(lat1, lon1, lat2, lon2, 1, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "40.26407 -76.79541", "and ends at the warehouse")
    do ##class(AdventDesk.Core.Route).Point(lat1, lon1, lat2, lon2, 0.5, .lat, .lon)
    set first = ##class(AdventDesk.Core.Route).DistanceKm(lat1, lon1, lat, lon), second = ##class(AdventDesk.Core.Route).DistanceKm(lat, lon, lat2, lon2)
    do $$$AssertTrue($zabs(first - second) < 0.2, "half way is as far from both ends: "_first_" and "_second_" km")
    do $$$AssertTrue(lat > lat2, "the arc bends north of both ends: "_lat)
    do ##class(AdventDesk.Core.Route).Point(lat1, lon1, lat2, lon2, 0.25, .lat, .lon)
    do $$$AssertTrue($zabs(##class(AdventDesk.Core.Route).DistanceKm(lat1, lon1, lat, lon) - (km / 4)) < 0.2, "a quarter of the way is a quarter of the distance")
    do ##class(AdventDesk.Core.Route).Point(lat1, lon1, lat2, lon2, 7, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "40.26407 -76.79541", "past the end is the end")
    do ##class(AdventDesk.Core.Route).Point(lat1, lon1, lat2, lon2, -1, .lat, .lon)
    do $$$AssertEquals(lat_" "_lon, "36.7378 -119.78713", "before the start is the start")

    set line = ##class(AdventDesk.Core.Route).Line(lat1, lon1, lat2, lon2)
    do $$$AssertEquals(line.%Size(), 26, "a point about every 150 km: "_line.%Size())
    do $$$AssertEquals(line.%Get(0).%ToJSON()_" "_line.%Get(line.%Size() - 1).%ToJSON(), "[36.7378,-119.78713] [40.26407,-76.79541]", "from one end to the other")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Line(lat1, lon1, lat1, lon1).%Size(), 2, "the shortest line has its two ends")
}

Method TestMoment()
{
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Fraction(100, 200, 50), 0, "before it leaves a truck is at the start")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Fraction(100, 200, 100), 0, "as it leaves too")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Fraction(100, 200, 125), 0.25, "a quarter of the time is a quarter of the way")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Fraction(100, 400, 200), 0.3333, "four digits")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Fraction(100, 200, 200), 1, "at its time it is there")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Fraction(100, 200, 999), 1, "and afterwards")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Fraction(200, 100, 150)_" "_##class(AdventDesk.Core.Route).Fraction(200, 100, 250), "0 1", "a truck due before it left is there once it has left")
    set seconds = ##class(AdventDesk.Core.Route).Seconds("2026-12-14 09:00:00")
    do $$$AssertEquals(seconds, ($zdateh("2026-12-14", 3) * 86400) + 32400, "a timestamp of SCO in seconds")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Stamp(seconds), "2026-12-14T09:00:00Z", "and back, as the API writes it")
    do $$$AssertEquals(##class(AdventDesk.Core.Route).Seconds("")_"|"_##class(AdventDesk.Core.Route).Stamp(""), "|", "no time stays no time")
}

/// The same moment gives the same map, and a later moment moves every truck forward
Method TestSameMomentSameMap()
{
    set first = ##class(AdventDesk.API.Map).Body(15 * 3600 + 1800)
    set again = ##class(AdventDesk.API.Map).Body(15 * 3600 + 1800)
    do $$$AssertEquals(first.at, first.today_"T15:30:00Z", "the map of 15:30")
    do $$$AssertTrue(first.%ToJSON() = again.%ToJSON(), "asked twice it is the same, to the last digit")
    set later = ##class(AdventDesk.API.Map).Body(21 * 3600)
    set (moved, back) = 0
    for i = 0:1:first.trucks.%Size() - 1 {
        set a = first.trucks.%Get(i), b = later.trucks.%Get(i)
        continue:'$isobject(a.progress)
        for way = "planned", "expected" {
            continue:a.progress.%GetTypeOf(way)'="number"
            if b.progress.%Get(way) > a.progress.%Get(way) set moved = moved + 1
            if b.progress.%Get(way) < a.progress.%Get(way) set back = back + 1
        }
    }
    do $$$AssertEquals(back, 0, "by 21:00 no truck has gone back")
    if first.trucks.%Size() > 0 do $$$AssertTrue(moved > 0, "and "_moved_" positions are further on")
}

/// What the map says about every truck, held against the data and the other answers
Method TestTrucks()
{
    set second = 15 * 3600 + 1800
    set body = ##class(AdventDesk.API.Map).Body(second)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.SupplyShipment WHERE status = 'Shipped'")
    do rs.%Next()
    do $$$AssertEquals(body.trucks.%Size(), rs.%Get("n"), "every truck on the road is on the map: "_rs.%Get("n"))
    do $$$AssertEquals(body.counts.onTheRoad, rs.%Get("n"), "and counted")
    do $$$AssertEquals(body.warehouse.locationId_" "_body.warehouse.lat_" "_body.warehouse.lon, "LOC-WARE-001 40.26407 -76.79541", "the warehouse is where SC_Data.Location has it")
    do $$$AssertEquals(body.counts.withoutPlace, 0, "every truck has a place it left from")

    set now = ##class(AdventDesk.Core.Route).Seconds($translate($extract(body.at, 1, 19), "T", " "))
    set (wrong, atRisk, pastDue, checked, fromSupplier) = 0, why = ""
    set iterator = body.trucks.%GetIterator()
    while iterator.%GetNext(.index, .truck) {
        set bad = ""
        if truck.atRisk set atRisk = atRisk + 1
        if truck.pastDue set pastDue = pastDue + 1
        if truck.atRisk '= (truck.pastDue || (truck.likelyLate = 1)) set bad = bad_" atRisk"
        if truck.atRisk '= (truck.%GetTypeOf("risk") = "string") set bad = bad_" risk"
        if $isobject(truck.route) {
            set points = truck.route.points
            if points.%Get(0).%ToJSON() '= ##class(AdventDesk.Core.Route).Pair($normalize(truck.origin.lat, 5), $normalize(truck.origin.lon, 5)).%ToJSON() set bad = bad_" start"
            if points.%Get(points.%Size() - 1).%ToJSON() '= ##class(AdventDesk.Core.Route).Pair($normalize(truck.destination.lat, 5), $normalize(truck.destination.lon, 5)).%ToJSON() set bad = bad_" end"
            if truck.destination.locationId '= body.warehouse.locationId set bad = bad_" destination"
            // The position is the fraction of the way, and the fraction the share of the time
            set left = ##class(AdventDesk.Core.Route).Seconds($translate($extract(truck.departedAt, 1, 19), "T", " "))
            for way = "planned", "expected" {
                continue:truck.progress.%GetTypeOf(way)'="number"
                set arrives = ##class(AdventDesk.Core.Route).Seconds($translate($extract(truck.%Get(way_"Arrival"), 1, 19), "T", " "))
                set fraction = ##class(AdventDesk.Core.Route).Fraction(left, arrives, now)
                // By the forecast a truck stops short of the dock, and an overdue one waits there
                if way = "expected" set fraction = $select(truck.overdue || (fraction > 0.97): 0.97, 1: fraction)
                if truck.progress.%Get(way) '= fraction set bad = bad_" "_way_" progress"
                do ##class(AdventDesk.Core.Route).Point(truck.origin.lat, truck.origin.lon, truck.destination.lat, truck.destination.lon, truck.progress.%Get(way), .lat, .lon)
                if truck.position.%Get(way).%ToJSON() '= ##class(AdventDesk.Core.Route).Pair(lat, lon).%ToJSON() set bad = bad_" "_way_" position"
            }
            if truck.origin.locationId = truck.supplierId set fromSupplier = fromSupplier + 1
        }
        // A truck on the road is not here: the forecast never puts its arrival into the past
        if (truck.%GetTypeOf("expectedArrival") = "string") && (##class(AdventDesk.Core.Route).Seconds($translate($extract(truck.expectedArrival, 1, 19), "T", " ")) <= now) set bad = bad_" expected in the past"
        if (truck.%GetTypeOf("expectedArrival") = "string") && (truck.expectedArrival < truck.plannedArrival) set bad = bad_" expected before planned"
        if truck.target_" "_truck.params.supplier_" "_truck.params.shipment '= ("suppliers "_truck.supplierId_" "_truck.id) set bad = bad_" link"
        // The price is the one of GET /shipments/{id}/delay: checked for the first trucks and every truck at risk
        if (index < 5) || truck.atRisk {
            set delay = ##class(AdventDesk.API.Shipments).DelayBody(truck.id)
            set last = delay.options.%Get(delay.options.%Size() - 1).impact
            if (truck.notHere.baskets '= last.baskets) || (truck.notHere.revenue '= last.revenue) || (truck.notHere.display '= last.display) set bad = bad_" price"
            if truck.slackDays '= delay.slackDays set bad = bad_" slack"
            if truck.cargo.%ToJSON() '= delay.shipment.lines.%ToJSON() set bad = bad_" cargo"
            set checked = checked + 1
        }
        if bad '= "" set wrong = wrong + 1, why = why_truck.id_":"_bad_"; "
    }
    do $$$AssertEquals(wrong, 0, "every truck is right: its way, its position, its risk, its price"_$select(why = "": "", 1: " ("_$extract(why, 1, 600)_")"))
    do $$$AssertEquals(body.counts.atRisk_" "_body.counts.pastDue, atRisk_" "_pastDue, atRisk_" at risk, "_pastDue_" past due, as counted")
    do $$$AssertEquals(fromSupplier, body.trucks.%Size(), "every truck left from the place of its supplier")
    do $$$AssertTrue(checked > 0, checked_" prices held against GET /shipments/{id}/delay")

    set trucks = 0, iterator = body.suppliers.%GetIterator()
    while iterator.%GetNext(.index, .origin) {
        set trucks = trucks + origin.trucks
    }
    do $$$AssertEquals(trucks, body.trucks.%Size(), "the places the trucks left from hold all of them: "_body.suppliers.%Size()_" places")
}

/// The same as GeoJSON
Method TestGeoJson()
{
    set body = ##class(AdventDesk.API.Map).Body(12 * 3600)
    set geo = ##class(AdventDesk.API.Map).GeoJson(body)
    do $$$AssertEquals(geo.type, "FeatureCollection", "a feature collection")
    do $$$AssertEquals(geo.features.%Size(), 1 + body.suppliers.%Size() + (2 * body.trucks.%Size()), "the warehouse, "_body.suppliers.%Size()_" places, and a way and a point for each of "_body.trucks.%Size()_" trucks")
    set first = geo.features.%Get(0)
    do $$$AssertEquals(first.properties.kind_" "_first.geometry.type_" "_first.geometry.coordinates.%ToJSON(), "warehouse Point [-76.79541,40.26407]", "the warehouse, longitude first as GeoJSON has it")
    set (routes, points) = 0, iterator = geo.features.%GetIterator()
    while iterator.%GetNext(.index, .feature) {
        if (feature.properties.kind = "route") && (feature.geometry.type = "LineString") && (feature.geometry.coordinates.%Size() >= 2) set routes = routes + 1
        if (feature.properties.kind = "truck") && (feature.geometry.type = "Point") && (feature.geometry.coordinates.%Size() = 2) set points = points + 1
    }
    do $$$AssertEquals(routes_" "_points, body.trucks.%Size()_" "_body.trucks.%Size(), "every truck has its line and its point")
}

}
