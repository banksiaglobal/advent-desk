/// What Sam should know before he opens the desk, and while it is closed: a truck
/// that is likely late, a lot that can no longer ship, damp days in the forecast, a
/// broken promise. One row per alert. The rules of AdventDesk.Alerts.Rules add the
/// rows, GET /alerts lists them, AdventDesk.Alerts.Channels sends them out.
///
/// "about" names what an alert is about, the kind included ("late-chance|<shipment>",
/// "too-close|<lot>", "humidity|<day>", "promise|<id>"). It is unique: the same
/// cause never becomes a second alert, whoever looks and however often.
/// Of a row only the read mark and the delivery change, and one thing more: an
/// alert the desk finds no longer true (damp days that a later forecast takes
/// back) says so, when and why, and gives its "about" up, so that the same cause
/// can become an alert again ("humidity|<day>|alert <id>"). Such an alert stays in
/// the list and no longer counts as unread. No row is ever deleted. The read mark
/// is one for the desk: the application has one account and no users of its own.
///
/// All SQL here is embedded, so the caller needs no SQL privilege on the table.
Class AdventDesk.Data.Alert Extends %Persistent [ SqlTableName = Alert ]
{

/// Server time, UTC
Property raisedAt As %TimeStamp [ Required ];

/// Application date the alert was raised on, YYYY-MM-DD
Property raisedOn As %String(MAXLEN = 10);

/// shipment.likelyLate, lot.tooClose, humidity.high or promise.broken
Property kind As %String(MAXLEN = 40) [ Required ];

/// high, medium or low
Property severity As %String(MAXLEN = 10) [ Required ];

/// The severity as a number, for the order: 3 high, 2 medium, 1 low
Property weight As %Integer [ InitialExpression = 1 ];

/// One line for the person at the desk
Property title As %String(MAXLEN = 300) [ Required ];

/// Two or three sentences: what happened and what it means
Property body As %String(MAXLEN = 2000);

/// The screen the alert belongs to, and what to preselect there: a JSON object
Property target As %String(MAXLEN = 20);

Property params As %String(MAXLEN = 1000);

/// The Impact of the contract as JSON, "" when there is no honest figure
Property impact As %String(MAXLEN = "");

/// The revenue of the impact, for the order; 0 without a figure
Property revenue As %Numeric(SCALE = 2) [ InitialExpression = 0 ];

Property about As %String(MAXLEN = 250) [ Required ];

Index AboutIndex On about [ Unique ];

/// Server time the alert was marked as read, UTC; empty while it is unread
Property readAt As %TimeStamp;

/// How the alert left over each channel: "" not tried yet, sent, failed, or off
/// when the channel was off at the time
Property email As %String(MAXLEN = 10);

Property telegram As %String(MAXLEN = 10);

/// 1 until the channels have had their turn
Property pending As %Boolean [ InitialExpression = 1 ];

Index PendingIndex On pending;

/// Server time the desk found the alert no longer true, UTC; empty while it holds
Property noLongerTrueAt As %TimeStamp;

/// Why, in a sentence: "The forecast of Dec 16, 18:48 UTC has 80% for Tuesday,
/// not above the 80% threshold."
Property noLongerTrueWhy As %String(MAXLEN = 500);

/// Adds an alert and returns its id. 0 when there is one about the same already,
/// or when it could not be saved.
ClassMethod Add(kind As %String, severity As %String, title As %String, body As %String, target As %String, params As %String = "{}", impact As %String = "", revenue As %Numeric = 0, about As %String, raisedOn As %String = "") As %Integer
{
    if (about = "") || ..Has(about) quit 0
    set raisedAt = $zdatetime($ztimestamp, 3, 1), weight = $case(severity, "high": 3, "medium": 2, : 1)
    set title = $extract(title, 1, 300), body = $extract(body, 1, 2000), revenue = +revenue
    &sql(INSERT INTO AdventDesk_Data.Alert (raisedAt, raisedOn, kind, severity, weight, title, body, target, params, impact, revenue, about, pending)
         VALUES (:raisedAt, :raisedOn, :kind, :severity, :weight, :title, :body, :target, :params, :impact, :revenue, :about, 1))
    quit $select(SQLCODE = 0: +%ROWID, 1: 0)
}

/// Is there an alert about this already?
ClassMethod Has(about As %String) As %Boolean
{
    set alerts = 0
    &sql(SELECT COUNT(*) INTO :alerts FROM AdventDesk_Data.Alert WHERE about = :about)
    quit (SQLCODE = 0) && (alerts > 0)
}

/// The id of the alert about something, 0 when there is none
ClassMethod IdOf(about As %String) As %Integer
{
    set id = 0
    &sql(SELECT %ID INTO :id FROM AdventDesk_Data.Alert WHERE about = :about)
    quit $select(SQLCODE = 0: +id, 1: 0)
}

/// One alert: row = $listbuild(id, raisedAt, raisedOn, kind, severity, title, body,
/// target, params, impact, readAt, email, telegram, pending, about, revenue,
/// noLongerTrueAt, noLongerTrueWhy). 0 when there is no such alert.
ClassMethod Row(id As %Integer, Output row As %List) As %Boolean
{
    set row = ""
    &sql(SELECT raisedAt, raisedOn, kind, severity, title, body, target, params, impact, readAt, email, telegram, pending, about, revenue, noLongerTrueAt, noLongerTrueWhy
           INTO :raisedAt, :raisedOn, :kind, :severity, :title, :body, :target, :params, :impact, :readAt, :email, :telegram, :pending, :about, :revenue, :goneAt, :goneWhy
           FROM AdventDesk_Data.Alert WHERE %ID = :id)
    if SQLCODE '= 0 quit 0
    set row = $listbuild(+id, raisedAt, raisedOn, kind, severity, title, body, target, params, impact, readAt, email, telegram, pending, about, +revenue, goneAt, goneWhy)
    quit 1
}

/// The alerts as the desk lists them: the unread first, the most severe on top,
/// then the one with the most revenue behind it, then the newest; the read ones
/// after them, the newest first. An alert that is no longer true stands with the
/// read ones, read or not. rows = the number, rows(n) = a row of Row().
/// unread = 1: only the unread. since: only those raised at or after this moment
/// (YYYY-MM-DD HH:MM:SS, UTC).
ClassMethod Rows(Output rows, unread As %Boolean = 0, since As %String = "", limit As %Integer = 500) As %Status
{
    kill rows
    set rows = 0, unread = +unread
    &sql(DECLARE AlertCursor CURSOR FOR
         SELECT TOP :limit %ID
           FROM AdventDesk_Data.Alert
          WHERE (:unread = 0 OR (readAt IS NULL AND noLongerTrueAt IS NULL)) AND (:since IS NULL OR raisedAt >= :since)
          ORDER BY CASE WHEN readAt IS NULL AND noLongerTrueAt IS NULL THEN 0 ELSE 1 END,
                   CASE WHEN readAt IS NULL AND noLongerTrueAt IS NULL THEN weight ELSE 0 END DESC,
                   CASE WHEN readAt IS NULL AND noLongerTrueAt IS NULL THEN revenue ELSE 0 END DESC,
                   %ID DESC)
    &sql(OPEN AlertCursor)
    if SQLCODE < 0 quit $$$ERROR($$$SQLError, SQLCODE, $get(%msg))
    for {
        &sql(FETCH AlertCursor INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    set sc = $select(SQLCODE < 0: $$$ERROR($$$SQLError, SQLCODE, $get(%msg)), 1: $$$OK)
    &sql(CLOSE AlertCursor)
    for n = 1:1:+$get(ids) {
        if ..Row(ids(n), .row) set rows($increment(rows)) = row
    }
    quit sc
}

/// How many alerts are unread, and how many there are. An alert that is no longer
/// true asks for no look: it is not counted as unread.
ClassMethod Counts(Output unread As %Integer, Output total As %Integer)
{
    set (unread, total) = 0
    &sql(SELECT COUNT(*), SUM(CASE WHEN readAt IS NULL AND noLongerTrueAt IS NULL THEN 1 ELSE 0 END) INTO :total, :unread FROM AdventDesk_Data.Alert)
    set unread = +unread, total = +total
}

/// Marks an unread alert as read. 1 when the mark was set now.
ClassMethod MarkRead(id As %Integer) As %Boolean
{
    set readAt = $zdatetime($ztimestamp, 3, 1)
    &sql(UPDATE AdventDesk_Data.Alert SET readAt = :readAt WHERE %ID = :id AND readAt IS NULL AND noLongerTrueAt IS NULL)
    quit (SQLCODE = 0) && (%ROWCOUNT > 0)
}

/// Marks every unread alert as read and returns how many there were
ClassMethod MarkAllRead() As %Integer
{
    set readAt = $zdatetime($ztimestamp, 3, 1)
    &sql(UPDATE AdventDesk_Data.Alert SET readAt = :readAt WHERE readAt IS NULL AND noLongerTrueAt IS NULL)
    quit $select(SQLCODE = 0: +%ROWCOUNT, 1: 0)
}

/// The alerts of a kind that still hold, oldest first: rows = the number,
/// rows(n) = a row of Row()
ClassMethod Standing(kind As %String, Output rows) As %Status
{
    kill rows
    set rows = 0
    &sql(DECLARE StandingCursor CURSOR FOR
         SELECT %ID FROM AdventDesk_Data.Alert WHERE kind = :kind AND noLongerTrueAt IS NULL ORDER BY %ID)
    &sql(OPEN StandingCursor)
    if SQLCODE < 0 quit $$$ERROR($$$SQLError, SQLCODE, $get(%msg))
    for {
        &sql(FETCH StandingCursor INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    set sc = $select(SQLCODE < 0: $$$ERROR($$$SQLError, SQLCODE, $get(%msg)), 1: $$$OK)
    &sql(CLOSE StandingCursor)
    for n = 1:1:+$get(ids) {
        if ..Row(ids(n), .row) set rows($increment(rows)) = row
    }
    quit sc
}

/// The desk found an alert no longer true: when and why are written down. The
/// alert gives its "about" up (its own id is added to it, which no other row
/// has), so the same cause can be an alert again, and it is not sent out any more
/// when the channels have not had their turn with it. 1 when it was marked now.
ClassMethod NoLongerTrue(id As %Integer, why As %String) As %Boolean
{
    set at = $zdatetime($ztimestamp, 3, 1), why = $extract(why, 1, 500)
    &sql(UPDATE AdventDesk_Data.Alert
            SET noLongerTrueAt = :at, noLongerTrueWhy = :why, about = about || '|alert ' || :id, pending = 0,
                email = CASE WHEN pending = 1 AND email IS NULL THEN 'off' ELSE email END,
                telegram = CASE WHEN pending = 1 AND telegram IS NULL THEN 'off' ELSE telegram END
          WHERE %ID = :id AND noLongerTrueAt IS NULL)
    quit (SQLCODE = 0) && (%ROWCOUNT > 0)
}

ClassMethod Exists(id As %Integer) As %Boolean
{
    set alerts = 0
    &sql(SELECT COUNT(*) INTO :alerts FROM AdventDesk_Data.Alert WHERE %ID = :id)
    quit (SQLCODE = 0) && (alerts > 0)
}

/// The alerts the channels have not had their turn with, oldest first:
/// rows = the number, rows(n) = a row of Row()
ClassMethod Pending(Output rows) As %Status
{
    kill rows
    set rows = 0
    &sql(DECLARE PendingCursor CURSOR FOR
         SELECT %ID FROM AdventDesk_Data.Alert WHERE pending = 1 ORDER BY %ID)
    &sql(OPEN PendingCursor)
    if SQLCODE < 0 quit $$$ERROR($$$SQLError, SQLCODE, $get(%msg))
    for {
        &sql(FETCH PendingCursor INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    set sc = $select(SQLCODE < 0: $$$ERROR($$$SQLError, SQLCODE, $get(%msg)), 1: $$$OK)
    &sql(CLOSE PendingCursor)
    for n = 1:1:+$get(ids) {
        if ..Row(ids(n), .row) set rows($increment(rows)) = row
    }
    quit sc
}

/// The channels have had their turn with an alert: how it left over each
ClassMethod Delivered(id As %Integer, email As %String, telegram As %String) As %Status
{
    &sql(UPDATE AdventDesk_Data.Alert SET email = :email, telegram = :telegram, pending = 0 WHERE %ID = :id)
    quit $select(SQLCODE < 0: $$$ERROR($$$SQLError, SQLCODE, $get(%msg)), 1: $$$OK)
}

/// Takes the alert about something away, for a test: the desk deletes none
ClassMethod Forget(about As %String) As %Integer
{
    &sql(DELETE FROM AdventDesk_Data.Alert WHERE about = :about)
    quit $select(SQLCODE = 0: +%ROWCOUNT, 1: 0)
}

/// Takes one alert away by its id, for a test
ClassMethod ForgetId(id As %Integer) As %Integer
{
    &sql(DELETE FROM AdventDesk_Data.Alert WHERE %ID = :id)
    quit $select(SQLCODE = 0: +%ROWCOUNT, 1: 0)
}

}
