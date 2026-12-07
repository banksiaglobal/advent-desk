/// The hourly forecast for a location, on its way from the weather service to the
/// operation that stores it in the SCO data model.
Class AdventDesk.Weather.ForecastRequest Extends Ens.Request
{

/// Location the forecast is for, a uid of the SCO object Location
Property LocationId As %String(MAXLEN = 128) [ Required ];

/// When the forecast was read, UTC, YYYY-MM-DD HH:MM:SS
Property FetchedTime As %String(MAXLEN = 32);

/// One entry per hour: time (UTC, YYYY-MM-DD HH:MM:SS), relative humidity,
/// temperature, dew point and precipitation, separated by commas
Property Hours As list Of %String(MAXLEN = 200);

}
