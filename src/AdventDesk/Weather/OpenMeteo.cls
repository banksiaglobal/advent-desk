/// The hourly weather forecast of Open-Meteo (https://open-meteo.com, CC BY 4.0, no
/// key needed) for a point on the map. One call returns up to 16 days from the day
/// of the server clock; with pastDays it also returns the days before that, which is
/// what a frozen application date in the past needs.
/// The call itself is made in Embedded Python (requests); the answer is taken apart
/// in ObjectScript.
Class AdventDesk.Weather.OpenMeteo
{

Parameter SERVER = "api.open-meteo.com";

/// The variables asked for, in the order of the columns of own-dataset/humidity-history.csv
Parameter VARIABLES = "relative_humidity_2m,temperature_2m,dew_point_2m,precipitation";

/// Days ahead the forecast API gives, the day of the call included
Parameter FORECASTDAYS = 16;

/// Days back the forecast API gives at most
Parameter MAXPASTDAYS = 92;

/// Seconds to wait for the answer
Parameter TIMEOUT = 20;

/// Asks for the forecast: hours(n) = $listbuild(time, humidity, temperature, dewPoint, precipitation),
/// time is the start of the hour in UTC as YYYY-MM-DD HH:MM:SS, hours is their number.
ClassMethod Fetch(latitude As %Numeric, longitude As %Numeric, pastDays As %Integer = 0, Output hours) As %Status
{
    kill hours
    set hours = 0
    set sc = $$$OK
    try {
        set answer = {}.%FromJSON(..Get("https://"_..#SERVER_..Path(latitude, longitude, pastDays), ..#TIMEOUT))
        // Open-Meteo reports its own errors in the same form as Get() does
        if answer.error $$$ThrowStatus($$$ERROR($$$GeneralError, ..#SERVER_": "_answer.reason))
        do ..Parse(answer, .hours)
        if hours = 0 $$$ThrowStatus($$$ERROR($$$GeneralError, ..#SERVER_" answered without hourly humidity"))
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Asks the URL and returns the body of the answer, or {"error": true, "reason": ...}
/// when there is no answer or it is not a 200
ClassMethod Get(url As %String, timeout As %Integer) As %String [ Language = python ]
{
    import json
    import requests

    try:
        response = requests.get(url, timeout=float(timeout))
    except requests.exceptions.RequestException as error:
        return json.dumps({"error": True, "reason": type(error).__name__ + ": " + str(error)[:300]})
    if response.status_code != 200:
        return json.dumps({"error": True, "reason": "HTTP " + str(response.status_code) + " " + response.text[:300]})
    return response.text
}

/// The request, without the server name
ClassMethod Path(latitude As %Numeric, longitude As %Numeric, pastDays As %Integer = 0) As %String
{
    set path = "/v1/forecast?latitude="_(+latitude)_"&longitude="_(+longitude)_"&hourly="_..#VARIABLES
    set path = path_"&forecast_days="_..#FORECASTDAYS_"&timezone=UTC"
    if pastDays > 0 set path = path_"&past_days="_$select(pastDays > ..#MAXPASTDAYS: ..#MAXPASTDAYS, 1: pastDays \ 1)
    quit path
}

/// Turns the answer of the API (one array per variable) into one entry per hour.
/// An hour without a humidity value is left out.
ClassMethod Parse(answer As %DynamicObject, Output hours)
{
    kill hours
    set hours = 0
    set hourly = answer.hourly
    if '$isobject(hourly) || '$isobject(hourly.time) quit
    set humidity = hourly."relative_humidity_2m", temperature = hourly."temperature_2m"
    set dewPoint = hourly."dew_point_2m", precipitation = hourly.precipitation
    if '$isobject(humidity) quit
    for i = 0:1:hourly.time.%Size() - 1 {
        continue:humidity.%GetTypeOf(i)'="number"
        // "2026-12-07T05:00" becomes "2026-12-07 05:00:00"
        set time = $translate(hourly.time.%Get(i), "T", " ")
        if $length(time) = 16 set time = time_":00"
        continue:##class(AdventDesk.Core.Dates).ToH(time)=""
        set hours = hours + 1
        set hours(hours) = $listbuild(time, humidity.%Get(i), ..Number(temperature, i), ..Number(dewPoint, i), ..Number(precipitation, i))
    }
}

/// The request for one variable at several points and for whole days, without the
/// server name. latitudes and longitudes are lists separated by commas, of the
/// same length; the days are YYYY-MM-DD, both included, and the API has them from
/// MAXPASTDAYS days back to FORECASTDAYS days ahead, the day of the clock included.
ClassMethod PathMany(latitudes As %String, longitudes As %String, variable As %String, fromDate As %String, toDate As %String) As %String
{
    quit "/v1/forecast?latitude="_latitudes_"&longitude="_longitudes_"&hourly="_variable_"&start_date="_fromDate_"&end_date="_toDate_"&timezone=UTC"
}

/// Takes apart the answer for several points, which is a list of the answers for
/// one point in the order the points were asked in (and for a single point just
/// its answer): series(n) = $listbuild(first hour as YYYY-MM-DD HH:MM:SS, number
/// of hours, their values separated by commas, with nothing for an hour without
/// one); series is their number. Returns "", or what is wrong with the answer.
ClassMethod ParseMany(answer As %String, variable As %String, Output series) As %String
{
    kill series
    set series = 0
    try {
        set data = {}.%FromJSON(answer)
    } catch ex {
        return ..#SERVER_": an answer that is no JSON"
    }
    if '$isobject(data) quit ..#SERVER_": an answer that is no JSON"
    if data.%IsA("%DynamicObject") {
        if data.error quit ..#SERVER_": "_$extract(data.reason, 1, 300)
        set data = [(data)]
    }
    set reason = ""
    for n = 0:1:data.%Size() - 1 {
        set place = data.%Get(n)
        set hourly = $select($isobject(place): place.hourly, 1: "")
        if '$isobject(hourly) || '$isobject(hourly.time) || '$isobject(hourly.%Get(variable)) set reason = ..#SERVER_": no hourly "_variable_" for point "_(n + 1) quit
        set values = hourly.%Get(variable), hours = hourly.time.%Size()
        if (hours = 0) || (values.%Size() '= hours) set reason = ..#SERVER_": the hours of point "_(n + 1)_" do not match their values" quit
        set first = $translate(hourly.time.%Get(0), "T", " ")
        if $length(first) = 16 set first = first_":00"
        set last = $translate(hourly.time.%Get(hours - 1), "T", " ")
        if $length(last) = 16 set last = last_":00"
        // An hour after an hour: the n-th value is of the n-th hour from the first
        set from = ##class(AdventDesk.Core.Route).Seconds(first), to = ##class(AdventDesk.Core.Route).Seconds(last)
        if (from = "") || (to = "") || ((to - from) '= ((hours - 1) * 3600)) set reason = ..#SERVER_": the hours of point "_(n + 1)_" do not follow each other" quit
        set text = ""
        for i = 0:1:hours - 1 {
            set text = text_$select(i = 0: "", 1: ",")_..Number(values, i)
        }
        set series = series + 1
        set series(series) = $listbuild(first, hours, text)
    }
    if reason '= "" kill series set series = 0
    quit reason
}

/// A value of an array of the answer, "" when it is missing or null
ClassMethod Number(array As %DynamicArray, i As %Integer) As %String [ Private ]
{
    if '$isobject(array) || (array.%GetTypeOf(i) '= "number") quit ""
    quit array.%Get(i)
}

}
