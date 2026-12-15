/// A Business Service that reads the weather forecast for the warehouse from
/// Open-Meteo once per call interval (an hour, as the forecast is renewed) and sends
/// it to the operation that stores it in the SCO data model. On the same beat it
/// has the forecast over the map of the trucks renewed when that is due.
/// Without a network there is nothing to send: the service logs a warning and
/// tries again at the next interval.
Class AdventDesk.Weather.ForecastService Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// The StoreOperation that keeps the forecast
Property TargetConfigName As %String(MAXLEN = 200);

Parameter SETTINGS = "TargetConfigName:Weather:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    // The forecast over the map of the trucks is renewed here too, a few times a
    // day and kept outside SCO (AdventDesk.Weather.Grid). It fails nothing.
    try {
        set grid = ##class(AdventDesk.Weather.Grid).Renew()
        if grid '= "" $$$LOGWARNING("No humidity forecast for the map: "_grid)
    } catch ex {
        $$$LOGWARNING("No humidity forecast for the map: "_ex.DisplayString())
    }
    if ..TargetConfigName = "" quit $$$OK
    set sc = ##class(AdventDesk.Weather.Forecast).Fetch(.hours)
    if $$$ISERR(sc) {
        $$$LOGWARNING("No humidity forecast: "_$system.Status.GetOneErrorText(sc))
        quit $$$OK
    }
    set request = ##class(AdventDesk.Weather.ForecastRequest).%New()
    set request.LocationId = ##class(AdventDesk.Config).WarehouseId()
    set request.FetchedTime = ##class(AdventDesk.Weather.Forecast).Now()
    for i = 1:1:hours {
        do request.Hours.Insert($listtostring(hours(i), ","))
    }
    quit ..SendRequestAsync(..TargetConfigName, request)
}

/// The line from the service to its target in the production diagram
ClassMethod OnGetConnections(Output pArray As %String, pItem As Ens.Config.Item)
{
    do ##super(.pArray, pItem)
    if pItem.GetModifiedSetting("TargetConfigName", .value) && (value '= "") set pArray(value) = ""
}

}
