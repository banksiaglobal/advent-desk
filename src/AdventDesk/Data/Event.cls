/// The events of the desk: an issue was opened or closed, lots were written off,
/// deliveries arrived late, a supplier kept or broke a promise. GET /events lists them and the WebSocket of
/// AdventDesk.Events.Socket pushes them. The id of an event is the id of its row:
/// it only grows.
///
/// All SQL here is embedded, so the caller needs no SQL privilege on the table.
Class AdventDesk.Data.Event Extends %Persistent [ SqlTableName = DeskEvent ]
{

/// Server time, UTC
Property at As %TimeStamp [ Required ];

/// issue.opened, issue.closed, lots.writtenOff, delivery.late, promise.kept,
/// promise.broken, alert.raised, alert.noLongerTrue and the others of the contract
Property type As %String(MAXLEN = 40) [ Required ];

/// One line for the person at the desk
Property title As %String(MAXLEN = 700) [ Required ];

/// The screen the event belongs to
Property target As %String(MAXLEN = 20);

/// What to preselect on that screen: a JSON object
Property params As %String(MAXLEN = 1000);

/// What the event is about: "issue|<uid>", "late|<supplier>|<day>", "promise|<id>", "" when
/// nothing has to find the event again
Property about As %String(MAXLEN = 250);

Index AboutIndex On about;

/// Adds an event and returns its id, 0 when it could not be added
ClassMethod Add(type As %String, title As %String, target As %String, params As %String = "{}", about As %String = "") As %Integer
{
    set at = $zdatetime($ztimestamp, 3, 1), title = $extract(title, 1, 700)
    &sql(INSERT INTO AdventDesk_Data.DeskEvent ("at", type, title, target, params, about)
         VALUES (:at, :type, :title, :target, :params, :about))
    quit $select(SQLCODE = 0: +%ROWID, 1: 0)
}

/// The id of the newest event, 0 when there is none
ClassMethod LastId() As %Integer
{
    set last = 0
    &sql(SELECT MAX(%ID) INTO :last FROM AdventDesk_Data.DeskEvent)
    quit $select(SQLCODE = 0: +last, 1: 0)
}

/// The events after an id, oldest first:
///   found(n) = $listbuild(id, at, type, title, target, params)
ClassMethod After(after As %Integer, limit As %Integer = 50, Output found) As %Status
{
    kill found
    set n = 0, after = +after
    &sql(DECLARE AfterCursor CURSOR FOR
         SELECT TOP :limit %ID, "at", type, title, target, params
           FROM AdventDesk_Data.DeskEvent
          WHERE %ID > :after
          ORDER BY %ID)
    &sql(OPEN AfterCursor)
    if SQLCODE < 0 quit $$$ERROR($$$SQLError, SQLCODE, $get(%msg))
    for {
        &sql(FETCH AfterCursor INTO :id, :at, :type, :title, :target, :params)
        quit:SQLCODE'=0
        set found($increment(n)) = $listbuild(id, at, type, title, target, params)
    }
    set sc = $select(SQLCODE < 0: $$$ERROR($$$SQLError, SQLCODE, $get(%msg)), 1: $$$OK)
    &sql(CLOSE AfterCursor)
    quit sc
}

/// Is there an event about this already?
ClassMethod Has(about As %String) As %Boolean
{
    set events = 0
    &sql(SELECT COUNT(*) INTO :events FROM AdventDesk_Data.DeskEvent WHERE about = :about)
    quit (SQLCODE = 0) && (events > 0)
}

/// Takes away the events about something: of an issue SCO no longer has, of a test
ClassMethod Forget(about As %String) As %Integer
{
    &sql(DELETE FROM AdventDesk_Data.DeskEvent WHERE about = :about)
    quit $select(SQLCODE = 0: +%ROWCOUNT, 1: 0)
}

}
