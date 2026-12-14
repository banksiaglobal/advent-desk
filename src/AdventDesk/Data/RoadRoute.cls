/// The road between two places as a routing service gave it: kept so that the
/// service is asked once for a pair of places, not once for a map. One row per
/// pair. The terms of Google Maps Platform let coordinates of the Routes API be
/// kept for 30 days at most, so a row is deleted before it is that old
/// (AdventDesk.Maps.Google.Purge) and the road is asked for again.
Class AdventDesk.Data.RoadRoute Extends %Persistent [ SqlTableName = RoadRoute ]
{

/// The two places and their coordinates: "SUP-0005|LOC-WARE-001|41.25654,-95.9345|40.26407,-76.79541"
Property pair As %String(MAXLEN = 400) [ Required ];

/// Who gave the road: google-routes
Property source As %String(MAXLEN = 32) [ Required ];

/// When it was fetched, UTC
Property fetchedAt As %TimeStamp [ Required ];

Property distanceMeters As %Integer;

/// Driving time without traffic, seconds
Property durationSeconds As %Integer;

/// The line of the road, as an encoded polyline
Property polyline As %String(MAXLEN = "");

Index PairIndex On pair [ Unique ];

/// The row of a pair, 0 when there is none
ClassMethod ByPair(pair As %String) As %Integer
{
    set id = 0
    &sql(SELECT %ID INTO :id FROM AdventDesk_Data.RoadRoute WHERE pair = :pair)
    quit +id
}

/// Deletes the rows fetched before a moment (UTC). Returns how many.
ClassMethod DeleteBefore(stamp As %String) As %Integer
{
    &sql(DELETE FROM AdventDesk_Data.RoadRoute WHERE fetchedAt < :stamp)
    quit $select(SQLCODE = 0: +%ROWCOUNT, 1: 0)
}

/// How many rows there are, and when the oldest was fetched
ClassMethod Kept(Output oldest As %String) As %Integer
{
    set count = 0, oldest = ""
    &sql(SELECT COUNT(*), MIN(fetchedAt) INTO :count, :oldest FROM AdventDesk_Data.RoadRoute)
    quit +count
}

}
