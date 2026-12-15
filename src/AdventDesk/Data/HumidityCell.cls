/// The humidity forecast of one point of the grid that lies over the map of the
/// trucks (AdventDesk.Weather.Grid): kept so that the weather service is asked a
/// few times a day, not once for a map. One row per point, with every hour of the
/// forecast in it; a new forecast writes over the row.
Class AdventDesk.Data.HumidityCell Extends %Persistent [ SqlTableName = HumidityCell ]
{

/// The point as "latitude,longitude": "40,-77.5"
Property cell As %String(MAXLEN = 64) [ Required ];

Property latitude As %Numeric(SCALE = 4) [ Required ];

Property longitude As %Numeric(SCALE = 4) [ Required ];

/// The start of the first hour of the forecast, UTC
Property firstHour As %TimeStamp [ Required ];

/// How many hours follow each other from there
Property hours As %Integer [ Required ];

/// Relative humidity of every hour, percent, separated by commas; nothing
/// between two commas for an hour the service had no value for
Property humidity As %String(MAXLEN = "");

/// Who gave the forecast: open-meteo
Property source As %String(MAXLEN = 32) [ Required ];

/// When it was fetched, UTC
Property fetchedAt As %TimeStamp [ Required ];

Index CellIndex On cell [ Unique ];

/// The row of a point, 0 when there is none
ClassMethod ByCell(cell As %String) As %Integer
{
    set id = 0
    &sql(SELECT %ID INTO :id FROM AdventDesk_Data.HumidityCell WHERE cell = :cell)
    quit +id
}

/// id(n) = the row of the n-th point, from south to north and in a row from west
/// to east; id is their number
ClassMethod Ids(Output id)
{
    kill id
    set id = 0
    &sql(DECLARE CELLS CURSOR FOR SELECT %ID FROM AdventDesk_Data.HumidityCell ORDER BY latitude, longitude)
    &sql(OPEN CELLS)
    for {
        &sql(FETCH CELLS INTO :row)
        quit:SQLCODE'=0
        set id($increment(id)) = row
    }
    &sql(CLOSE CELLS)
}

/// Deletes every row. Returns how many.
ClassMethod DeleteAll() As %Integer
{
    &sql(DELETE FROM AdventDesk_Data.HumidityCell)
    quit $select(SQLCODE = 0: +%ROWCOUNT, 1: 0)
}

/// How many rows there are
ClassMethod Kept() As %Integer
{
    set count = 0
    &sql(SELECT COUNT(*) INTO :count FROM AdventDesk_Data.HumidityCell)
    quit +count
}

}
