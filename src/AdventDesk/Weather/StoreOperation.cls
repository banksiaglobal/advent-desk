/// A Business Operation that keeps a weather forecast in the SCO data model: the
/// hours as HumidityReading, their days as HumidityDay. It then has the days judged
/// again, so the SCO Business KPI WarehouseHumidityHigh answers with the new forecast
/// and the damp days have their SCO issues.
Class AdventDesk.Weather.StoreOperation Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

Method Store(request As AdventDesk.Weather.ForecastRequest, Output response As Ens.Response) As %Status
{
    set hours = request.Hours.Count()
    for i = 1:1:hours {
        set hours(i) = $listfromstring(request.Hours.GetAt(i), ",")
    }
    set sc = ##class(AdventDesk.Weather.Forecast).Store(request.LocationId, .hours, request.FetchedTime, .days)
    if $$$ISOK(sc) $$$TRACE(days_" day(s) of forecast stored for "_request.LocationId)
    // Also when storing failed: the date may have changed since the cube was built
    set sc = $system.Status.AppendStatus(sc, ##class(AdventDesk.Weather.Forecast).Roll())
    // A day that became damp gets its SCO issue now, a day that dried up loses it
    set sc = $system.Status.AppendStatus(sc, ##class(AdventDesk.Issues.Sco).Raise())
    // and Sam hears of damp days when the forecast brings them, not the next morning.
    // An alert that cannot be raised or sent is no reason to fail the forecast.
    try {
        set alerts = ##class(AdventDesk.Alerts.Rules).Run("humidity")
        if $$$ISERR(alerts) $$$LOGWARNING("Alerts: "_$system.Status.GetOneErrorText(alerts))
    } catch ex {
        $$$LOGWARNING("Alerts: "_ex.DisplayString())
    }
    quit sc
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="AdventDesk.Weather.ForecastRequest">
    <Method>Store</Method>
  </MapItem>
</MapItems>
}

}
