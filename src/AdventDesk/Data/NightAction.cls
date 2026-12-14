/// The journal of the night shift: what the desk did by itself and what it
/// prepared for a signature while nobody sat at it (AdventDesk.Night.Shift).
/// One row per action. A cause has one row: the desk does not do, or propose, the
/// same thing about the same truck, lots or store twice. Rows are only ever added.
Class AdventDesk.Data.NightAction Extends %Persistent [ SqlTableName = NightAction ]
{

/// What kind of action it is: one of AdventDesk.Night.Policy.#KINDS
Property kind As %String(MAXLEN = 32) [ Required ];

/// What the action is about, which makes it one: kind, subject and what would
/// make it another action (the lots of a write-off, the day of a question)
Property cause As %String(MAXLEN = 400) [ Required ];

/// The authority the desk had for it when it was made: auto (the desk does it
/// itself) or sign (the desk prepares it and a person signs)
Property level As %String(MAXLEN = 8) [ Required ];

/// done (the desk did it itself), awaiting (prepared, waits for a signature),
/// approved (signed and done), rejected (signed off as not to be done),
/// cancelled (done and taken back), failed (the desk could not do it)
Property status As %String(MAXLEN = 12) [ Required ];

/// The application date of the night, YYYY-MM-DD
Property nightOf As %String(MAXLEN = 10) [ Required ];

/// Server time the row was made, UTC
Property createdAt As %TimeStamp;

/// Who started the run that made it: desk for the nightly feed, else the account
Property createdBy As %String(MAXLEN = 160);

/// What: one line
Property what As %String(MAXLEN = 400);

/// Why: the facts and the figure behind it
Property why As %String(MAXLEN = 1500);

/// The figure, as the desk counts everywhere: baskets and revenue at stake; ""
/// when the action has no honest basket figure
Property baskets As %String(MAXLEN = 16);

Property revenue As %String(MAXLEN = 24);

/// "67 baskets, $3,814", or the line of an action without a figure
Property display As %String(MAXLEN = 120);

/// The screen that shows what the action is about, and what to preselect on it (JSON)
Property target As %String(MAXLEN = 32);

Property params As %String(MAXLEN = 1000);

Property shipmentId As %String(MAXLEN = 256);

Property supplierId As %String(MAXLEN = 64);

Property storeId As %String(MAXLEN = 64);

/// The lots of a write-off, a JSON array of lot ids
Property lots As %String(MAXLEN = 8000);

/// The SCO issue the action logged or belongs to
Property issueId As %String(MAXLEN = 64);

/// The question to a supplier the action started (AdventDesk.Data.Request), 0 when none
Property requestId As %Integer [ InitialExpression = 0 ];

/// A letter: {"to", "toName", "subject", "text"} as JSON
Property draft As %String(MAXLEN = 8000);

/// 1 when the letter left by e-mail
Property sent As %Boolean [ InitialExpression = 0 ];

/// What came of it, in a sentence
Property result As %String(MAXLEN = 1000);

/// Who signed (approved or rejected) and when
Property decidedBy As %String(MAXLEN = 160);

Property decidedAt As %TimeStamp;

/// Who took a done action back and when
Property cancelledBy As %String(MAXLEN = 160);

Property cancelledAt As %TimeStamp;

Index CauseIndex On cause [ Unique ];

Index NightIndex On nightOf;

Index StatusIndex On status;

/// The row of a cause, 0 when the desk has none
ClassMethod ByCause(cause As %String) As %Integer
{
    set id = 0
    &sql(SELECT %ID INTO :id FROM AdventDesk_Data.NightAction WHERE cause = :cause)
    quit +id
}

/// The actions of a night, and with them everything that still waits for a
/// signature from a night before: ids(n) = id, in the order they were made
ClassMethod ForNight(date As %String, Output ids)
{
    kill ids
    &sql(DECLARE night CURSOR FOR SELECT %ID FROM AdventDesk_Data.NightAction WHERE nightOf = :date OR (status = 'awaiting' AND nightOf < :date) ORDER BY %ID)
    &sql(OPEN night)
    for {
        &sql(FETCH night INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    &sql(CLOSE night)
}

/// How many actions of a kind were made on a night
ClassMethod CountOf(kind As %String, date As %String) As %Integer
{
    set count = 0
    &sql(SELECT COUNT(*) INTO :count FROM AdventDesk_Data.NightAction WHERE kind = :kind AND nightOf = :date)
    quit +count
}

/// The newest night that has an action, "" when none has
ClassMethod LastNight() As %String
{
    set date = ""
    &sql(SELECT MAX(nightOf) INTO :date FROM AdventDesk_Data.NightAction)
    quit date
}

/// Takes an action away. For the tests, which clean up after themselves: the
/// desk itself never deletes one.
ClassMethod Forget(id As %Integer) As %Status
{
    quit ..%DeleteId(id)
}

}
