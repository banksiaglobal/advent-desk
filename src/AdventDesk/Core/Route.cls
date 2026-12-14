/// The way of a truck on a map: the great-circle arc between two places, how long
/// it is, and where on it a truck is at a given moment. Arithmetic only: the same
/// places and the same moment give the same point, to the last digit.
///
/// The arc is the shortest line over the globe, not a road: the desk has no routes
/// and asks no routing service. The position is where a truck would be if it moved
/// evenly from the time it left to the time it is due; nothing here is tracked.
Class AdventDesk.Core.Route
{

/// Mean radius of the Earth, km
Parameter RADIUSKM = 6371.0088;

/// Digits after the point of a coordinate: about a metre
Parameter DIGITS = 5;

/// "40.264070, -76.795410", the coordinates of SC_Data.Location, as numbers.
/// 0 when the text is no pair of a latitude and a longitude.
ClassMethod Parse(coordinates As %String, Output lat As %Numeric, Output lon As %Numeric) As %Boolean
{
    set (lat, lon) = ""
    set a = $zstrip($piece(coordinates, ",", 1), "<>W"), b = $zstrip($piece(coordinates, ",", 2), "<>W")
    if ($length(coordinates, ",") '= 2) || '$isvalidnum(a) || '$isvalidnum(b) quit 0
    if (a < -90) || (a > 90) || (b < -180) || (b > 180) quit 0
    set lat = +a, lon = +b
    quit 1
}

/// The length of the arc between two places, km (haversine)
ClassMethod DistanceKm(lat1 As %Numeric, lon1 As %Numeric, lat2 As %Numeric, lon2 As %Numeric) As %Numeric
{
    quit $normalize(..Angle(lat1, lon1, lat2, lon2) * ..#RADIUSKM, 1)
}

/// The angle between two places seen from the centre of the Earth, radians
ClassMethod Angle(lat1 As %Numeric, lon1 As %Numeric, lat2 As %Numeric, lon2 As %Numeric) As %Numeric
{
    set rad = $zpi / 180
    set dLat = (lat2 - lat1) * rad, dLon = (lon2 - lon1) * rad
    set h = ($zsin(dLat / 2) ** 2) + ($zcos(lat1 * rad) * $zcos(lat2 * rad) * ($zsin(dLon / 2) ** 2))
    if h > 1 set h = 1
    quit 2 * $zarcsin($zsqr(h))
}

/// The point at a fraction of the arc from the first place to the second:
/// 0 is the first place, 1 the second. A fraction outside 0 to 1 is taken as the
/// nearer end.
ClassMethod Point(lat1 As %Numeric, lon1 As %Numeric, lat2 As %Numeric, lon2 As %Numeric, fraction As %Numeric, Output lat As %Numeric, Output lon As %Numeric)
{
    if fraction < 0 set fraction = 0
    if fraction > 1 set fraction = 1
    set angle = ..Angle(lat1, lon1, lat2, lon2)
    // The ends themselves, and two places too near to tell apart
    if (fraction = 0) || (angle < 1E-9) {
        set lat = $normalize(lat1, ..#DIGITS), lon = $normalize(lon1, ..#DIGITS)
        quit
    }
    if fraction = 1 {
        set lat = $normalize(lat2, ..#DIGITS), lon = $normalize(lon2, ..#DIGITS)
        quit
    }
    set rad = $zpi / 180
    set a = $zsin((1 - fraction) * angle) / $zsin(angle), b = $zsin(fraction * angle) / $zsin(angle)
    set x = (a * $zcos(lat1 * rad) * $zcos(lon1 * rad)) + (b * $zcos(lat2 * rad) * $zcos(lon2 * rad))
    set y = (a * $zcos(lat1 * rad) * $zsin(lon1 * rad)) + (b * $zcos(lat2 * rad) * $zsin(lon2 * rad))
    set z = (a * $zsin(lat1 * rad)) + (b * $zsin(lat2 * rad))
    set lat = $normalize(..Atan2(z, $zsqr((x * x) + (y * y))) / rad, ..#DIGITS)
    set lon = $normalize(..Atan2(y, x) / rad, ..#DIGITS)
}

/// The arc as a line of points, both ends included: [[lat, lon], ...].
/// A point about every stepKm, at least 2 and at most 64 of them.
ClassMethod Line(lat1 As %Numeric, lon1 As %Numeric, lat2 As %Numeric, lon2 As %Numeric, stepKm As %Numeric = 150) As %DynamicArray
{
    set steps = (..DistanceKm(lat1, lon1, lat2, lon2) + stepKm - 1) \ stepKm
    if steps < 1 set steps = 1
    if steps > 63 set steps = 63
    set line = []
    for i = 0:1:steps {
        do ..Point(lat1, lon1, lat2, lon2, i / steps, .lat, .lon)
        do line.%Push(..Pair(lat, lon))
    }
    quit line
}

/// [lat, lon] with both as JSON numbers
ClassMethod Pair(lat As %Numeric, lon As %Numeric) As %DynamicArray
{
    set pair = []
    do pair.%Push(+lat, "number")
    do pair.%Push(+lon, "number")
    quit pair
}

/// How much of the way is done at a moment, 0 to 1 with four digits: the share of
/// the time between leaving and arriving that has passed. All three in seconds.
ClassMethod Fraction(left As %Numeric, arrives As %Numeric, at As %Numeric) As %Numeric
{
    if at <= left quit 0
    if (arrives <= left) || (at >= arrives) quit 1
    quit $normalize((at - left) / (arrives - left), 4)
}

/// A timestamp of SCO, "2026-12-14 09:00:00", as seconds since the day 0 of
/// $horolog; "" for no timestamp
ClassMethod Seconds(timestamp As %String) As %String
{
    if timestamp = "" quit ""
    set h = $zdatetimeh($extract(timestamp, 1, 19), 3, 1, , , , , , , "")
    if h = "" quit ""
    quit (+h * 86400) + $piece(h, ",", 2)
}

/// Seconds as "2026-12-14T09:00:00Z"
ClassMethod Stamp(seconds As %Numeric) As %String
{
    if seconds = "" quit ""
    quit $zdate(seconds \ 86400, 3)_"T"_$ztime(seconds # 86400, 1)_"Z"
}

/// The angle of the point (x, y), -pi to pi
ClassMethod Atan2(y As %Numeric, x As %Numeric) As %Numeric
{
    if x > 0 quit $zarctan(y / x)
    if x < 0 quit $select(y >= 0: $zarctan(y / x) + $zpi, 1: $zarctan(y / x) - $zpi)
    quit $select(y > 0: $zpi / 2, y < 0: -$zpi / 2, 1: 0)
}

/// The points of an encoded polyline (the algorithm Google publishes for its
/// maps): point(n) = $listbuild(lat, lon), in the order of the line. A text that
/// is no polyline gives the points it had up to where it broke.
ClassMethod Decode(encoded As %String, Output point)
{
    kill point
    set (lat, lon, n) = 0, index = 1, length = $length(encoded)
    while index <= length {
        for axis = 1, 2 {
            set (result, shift) = 0
            for {
                quit:index>length
                set byte = $ascii(encoded, index) - 63, index = index + 1
                quit:byte<0
                set result = result + ((byte # 32) * (2 ** shift)), shift = shift + 5
                quit:byte<32
            }
            // The lowest bit is the sign
            set delta = $select(result # 2: -((result + 1) \ 2), 1: result \ 2)
            if axis = 1 { set lat = lat + delta } else { set lon = lon + delta }
        }
        set point($increment(n)) = $listbuild(lat / 100000, lon / 100000)
    }
    set point = n
}

/// A line of points with its length: point(n, "km") = the way from the first
/// point to this one. Returns the whole length, km.
ClassMethod Measure(ByRef point) As %Numeric
{
    set km = 0
    for n = 1:1:+$get(point) {
        // Not rounded: a road is thousands of short steps
        if n > 1 set km = km + (..Angle($list(point(n - 1), 1), $list(point(n - 1), 2), $list(point(n), 1), $list(point(n), 2)) * ..#RADIUSKM)
        set point(n, "km") = km
    }
    quit km
}

/// The point a fraction of the way along a measured line (Measure): 0 is its
/// first point, 1 its last. A fraction outside 0 to 1 is taken as the nearer end.
ClassMethod Along(ByRef point, fraction As %Numeric, Output lat As %Numeric, Output lon As %Numeric)
{
    set count = +$get(point), (lat, lon) = ""
    if count = 0 quit
    set fraction = $select(fraction < 0: 0, fraction > 1: 1, 1: fraction)
    set target = fraction * $get(point(count, "km"))
    // The first point that is at least that far: found by halving
    set low = 1, high = count
    while low < high {
        set middle = (low + high) \ 2
        if point(middle, "km") < target { set low = middle + 1 } else { set high = middle }
    }
    if low = 1 set lat = $list(point(1), 1), lon = $list(point(1), 2) quit
    set before = point(low - 1, "km"), step = point(low, "km") - before
    set share = $select(step > 0: (target - before) / step, 1: 0)
    set lat = $normalize($list(point(low - 1), 1) + (($list(point(low), 1) - $list(point(low - 1), 1)) * share), ..#DIGITS)
    set lon = $normalize($list(point(low - 1), 2) + (($list(point(low), 2) - $list(point(low - 1), 2)) * share), ..#DIGITS)
}

/// A measured line as at most so many points, evenly along its length, both ends
/// included: [[lat, lon], ...]
ClassMethod Thin(ByRef point, most As %Integer = 48) As %DynamicArray
{
    set line = [], count = +$get(point)
    if count <= most {
        for n = 1:1:count {
            do line.%Push(..Pair($list(point(n), 1), $list(point(n), 2)))
        }
        quit line
    }
    for n = 0:1:(most - 1) {
        do ..Along(.point, n / (most - 1), .lat, .lon)
        do line.%Push(..Pair(lat, lon))
    }
    quit line
}

/// A line of points as an encoded polyline: the reverse of Decode
ClassMethod Encode(ByRef point) As %String
{
    set text = "", (lastLat, lastLon) = 0
    for n = 1:1:+$get(point) {
        set lat = $normalize($list(point(n), 1) * 100000, 0), lon = $normalize($list(point(n), 2) * 100000, 0)
        for delta = lat - lastLat, lon - lastLon {
            set value = $select(delta < 0: (-delta * 2) - 1, 1: delta * 2)
            while value >= 32 {
                set text = text_$char((value # 32) + 32 + 63), value = value \ 32
            }
            set text = text_$char(value + 63)
        }
        set lastLat = lat, lastLon = lon
    }
    quit text
}

}
