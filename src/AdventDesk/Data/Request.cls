/// A question the desk sent a supplier about a truck on the road: "is it coming,
/// and when?". One row per question. The supplier answers by a link that carries
/// the token of the row, by a message with its code, or not at all; the process
/// of the production that waits for the answer (AdventDesk.Supplier.Process)
/// writes down what came of it. Rows are only ever added.
///
/// All SQL here is embedded, so the caller needs no SQL privilege on the table:
/// the answer of a supplier arrives without an account of the desk.
Class AdventDesk.Data.Request Extends %Persistent [ SqlTableName = Request ]
{

/// uid of the shipment in SC_Data.SupplyShipment
Property shipmentId As %String(MAXLEN = 256) [ Required ];

/// uid of the supplier in SC_Data.Supplier
Property supplierId As %String(MAXLEN = 64);

/// What the link of the supplier carries: 40 random hex digits
Property token As %String(MAXLEN = 64) [ Required ];

/// What an answer in a chat starts with: 6 characters
Property code As %String(MAXLEN = 8);

/// waiting for the answer, answered (nothing left to do), escalated (the
/// warehouse manager has to call), closed (the call is made, or none was
/// needed: noCall), failed
Property status As %String(MAXLEN = 12) [ InitialExpression = "waiting", Required ];

/// 1 when somebody holds the link to answer as the supplier himself: the
/// simulator leaves such a request alone
Property held As %Boolean [ InitialExpression = 0 ];

/// Application date of the question, YYYY-MM-DD
Property askedOn As %String(MAXLEN = 10);

/// Server time of the question, UTC
Property askedAt As %TimeStamp;

Property askedBy As %String(MAXLEN = 160);

/// Seconds the desk waits for the answer before the warehouse manager is asked to call
Property waitSeconds As %Integer;

/// The link works until then, UTC
Property expiresAt As %TimeStamp;

/// How the question left: {"email": "sent", "telegram": "off", ...}
Property channels As %String(MAXLEN = 1000);

/// What the page of the answer shows, JSON: kept with the row, so that the
/// answer of a supplier reads nothing else
Property card As %String(MAXLEN = 8000);

/// The token of the deferred response the process waits for
Property deferToken As %String(MAXLEN = 128);

/// The session of the production: the whole way of the question in Visual Trace
Property sessionId As %String(MAXLEN = 32);

/// What the supplier said: on-time, new-date, not-coming or dont-know; "" for no answer
Property answer As %String(MAXLEN = 16);

/// The day the supplier named, YYYY-MM-DD
Property promisedDate As %String(MAXLEN = 10);

Property note As %String(MAXLEN = 500);

/// How the answer came: link, telegram, simulator, or desk when the warehouse
/// manager wrote a promise down himself while the question was open
Property via As %String(MAXLEN = 16);

Property answeredAt As %TimeStamp;

/// 1 when the answer came after the desk had stopped waiting
Property late As %Boolean [ InitialExpression = 0 ];

/// Why the answer settled nothing: silent, dont-know, not-coming, past-horizon
/// or not-sent; "" when it did. The warehouse manager has to call then, unless
/// no basket waits for the truck (noCall)
Property reason As %String(MAXLEN = 16);

/// The delay the answer stands for, in days as GET /shipments/{id}/delay counts
/// them; "" when the answer names no day
Property delayDays As %String(MAXLEN = 8);

/// What the answer costs by the count of the desk: baskets and revenue
Property baskets As %Integer [ InitialExpression = 0 ];

Property revenue As %Numeric(SCALE = 2) [ InitialExpression = 0 ];

/// The same in a sentence
Property price As %String(MAXLEN = 500);

/// The promise the answer became (AdventDesk.Data.Promise), 0 when none
Property promiseId As %Integer [ InitialExpression = 0 ];

/// The scenario analysis SCO was asked for with the new date (AdventDesk.Data.Scenario), 0 when none
Property scenarioId As %Integer [ InitialExpression = 0 ];

/// The task to call (AdventDesk.Data.Scenario), 0 when none
Property taskRunId As %Integer [ InitialExpression = 0 ];

/// The alert about it (AdventDesk.Data.Alert), 0 when none
Property alertId As %Integer [ InitialExpression = 0 ];

/// 1 while the desk waits for the answer or for the call: no second question
/// about the truck
Property active As %Boolean [ InitialExpression = 1 ];

Property closedAt As %TimeStamp;

/// 1 when the answer settled nothing (reason) and still nobody was asked to
/// call: by the count of the desk no basket waits for the truck
Property noCall As %Boolean [ InitialExpression = 0 ];

Index TokenIndex On token [ Unique ];

Index CodeIndex On code;

Index ShipmentIndex On shipmentId;

Index SupplierIndex On supplierId;

Index ActiveIndex On active;

/// The row a token belongs to, 0 when none
ClassMethod ByToken(token As %String) As %Integer
{
    set id = 0
    if token = "" quit 0
    &sql(SELECT %ID INTO :id FROM AdventDesk_Data.Request WHERE token = :token)
    quit $select(SQLCODE = 0: +id, 1: 0)
}

/// The newest row that waits under a code, 0 when none
ClassMethod ByCode(code As %String) As %Integer
{
    set id = 0
    if code = "" quit 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Request WHERE code = :code AND active = 1)
    quit $select(SQLCODE = 0: +id, 1: 0)
}

/// The open question about a truck, 0 when there is none
ClassMethod ActiveFor(shipmentId As %String) As %Integer
{
    set id = 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Request WHERE shipmentId = :shipmentId AND active = 1)
    quit $select(SQLCODE = 0: +id, 1: 0)
}

/// The newest question about a truck, 0 when there was none
ClassMethod LatestFor(shipmentId As %String) As %Integer
{
    set id = 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Request WHERE shipmentId = :shipmentId)
    quit $select(SQLCODE = 0: +id, 1: 0)
}

/// How many questions about a truck were asked on an application date
ClassMethod AskedOn(shipmentId As %String, date As %String) As %Integer
{
    set count = 0
    &sql(SELECT COUNT(*) INTO :count FROM AdventDesk_Data.Request WHERE shipmentId = :shipmentId AND askedOn = :date)
    quit +count
}

/// How many questions were asked since a time (YYYY-MM-DD HH:MM:SS, UTC), by one
/// account or by everybody
ClassMethod AskedSince(stamp As %String, by As %String = "") As %Integer
{
    set count = 0
    &sql(SELECT COUNT(*) INTO :count FROM AdventDesk_Data.Request WHERE askedAt >= :stamp AND (:by IS NULL OR askedBy = :by))
    quit +count
}

/// The questions that wait for an answer, oldest first: ids(n) = id
ClassMethod Waiting(Output ids)
{
    kill ids
    &sql(DECLARE waiting CURSOR FOR SELECT %ID FROM AdventDesk_Data.Request WHERE active = 1 AND status = 'waiting' ORDER BY %ID)
    &sql(OPEN waiting)
    for {
        &sql(FETCH waiting INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    &sql(CLOSE waiting)
}

/// The questions of a supplier, or of every supplier when none is named, newest
/// first, at most limit of them: ids(n) = id
ClassMethod Rows(supplierId As %String = "", limit As %Integer = 500, Output ids)
{
    kill ids
    &sql(DECLARE requests CURSOR FOR SELECT %ID FROM AdventDesk_Data.Request WHERE (:supplierId IS NULL OR supplierId = :supplierId) ORDER BY %ID DESC)
    &sql(OPEN requests)
    for {
        &sql(FETCH requests INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
        quit:ids>=limit
    }
    &sql(CLOSE requests)
}

/// Takes a question away. For the tests, which clean up after themselves: the
/// desk itself never deletes one.
ClassMethod Forget(id As %Integer) As %Status
{
    quit ..%DeleteId(id)
}

}
