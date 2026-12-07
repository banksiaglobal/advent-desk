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

/// A value of an array of the answer, "" when it is missing or null
ClassMethod Number(array As %DynamicArray, i As %Integer) As %String [ Private ]
{
    if '$isobject(array) || (array.%GetTypeOf(i) '= "number") quit ""
    quit array.%Get(i)
}

}
