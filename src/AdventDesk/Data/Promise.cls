/// What a supplier promised Sam on the phone: this truck will be there by that day.
/// One row per promise. The desk checks an open promise with the daily feed
/// (AdventDesk.Core.Promises) and writes down whether it was kept or broken; the
/// row stays as the record of the supplier. Rows are only ever added, and of a row
/// only status, checkedOn, awaiting and the issue change.
///
/// All SQL here is embedded, so the caller needs no SQL privilege on the table.
Class AdventDesk.Data.Promise Extends %Persistent [ SqlTableName = Promise ]
{

/// uid of the supplier in SC_Data.Supplier
Property supplierId As %String(MAXLEN = 64) [ Required ];

/// uid of the shipment in SC_Data.SupplyShipment
Property shipmentId As %String(MAXLEN = 256) [ Required ];

/// The day the supplier named, YYYY-MM-DD
Property promisedDate As %String(MAXLEN = 10) [ Required ];

/// The committed delivery date the shipment had when the promise was made, YYYY-MM-DD
Property committedDate As %String(MAXLEN = 10);

/// What else was said
Property note As %String(MAXLEN = 500);

/// Application date of the call, YYYY-MM-DD
Property madeOn As %String(MAXLEN = 10);

/// Server time of the call, UTC
Property madeAt As %TimeStamp;

/// Account that wrote the promise down
Property madeBy As %String(MAXLEN = 160);

/// open until the desk has checked it, then kept or broken
Property status As %String(MAXLEN = 10) [ InitialExpression = "open", Required ];

/// Application date of the check that decided it, YYYY-MM-DD
Property checkedOn As %String(MAXLEN = 10);

/// 1 while the truck of a broken promise is still not here
Property awaiting As %Boolean [ InitialExpression = 0 ];

/// uid of the issue of SCO Issue Management the promise is written into
Property issueId As %String(MAXLEN = 256);

/// 1 when that issue was opened for this promise, 0 when it was open already
Property issueOpened As %Boolean [ InitialExpression = 0 ];

/// Who said it: desk when the warehouse manager wrote down what he heard on the
/// phone, supplier when the supplier answered a question of the desk himself
/// (AdventDesk.Supplier.Desk)
/// (A new property goes after the others, as this one does: the storage of the
/// class is generated from their order, and the rows of an installation that is
/// upgraded keep their places only then.)
Property source As %String(MAXLEN = 10) [ InitialExpression = "desk" ];

Index SupplierIndex On supplierId;

Index ShipmentIndex On shipmentId;

Index StatusIndex On status;

/// Writes a promise down and returns its id, 0 when it could not be saved
ClassMethod Add(supplierId As %String, shipmentId As %String, promisedDate As %String, committedDate As %String = "", note As %String = "", madeOn As %String = "", madeBy As %String = "", Output sc As %Status) As %Integer
{
    set promise = ..%New()
    set promise.supplierId = supplierId, promise.shipmentId = shipmentId
    set promise.promisedDate = promisedDate, promise.committedDate = committedDate
    set promise.note = $extract(note, 1, 500), promise.madeOn = madeOn, promise.madeBy = madeBy
    set promise.madeAt = $zdatetime($ztimestamp, 3, 1)
    set sc = promise.%Save()
    quit $select($$$ISOK(sc): +promise.%Id(), 1: 0)
}

/// One promise: row = $listbuild(id, supplierId, shipmentId, promisedDate,
/// committedDate, note, madeOn, madeAt, madeBy, status, checkedOn, issueId,
/// issueOpened, awaiting, source). 0 when there is no such promise.
ClassMethod Row(id As %Integer, Output row As %List) As %Boolean
{
    set row = ""
    &sql(SELECT supplierId, shipmentId, promisedDate, committedDate, note, madeOn, madeAt, madeBy, status, checkedOn, issueId, issueOpened, awaiting, source
           INTO :supplier, :shipment, :promised, :committed, :note, :madeOn, :madeAt, :madeBy, :status, :checkedOn, :issue, :opened, :awaiting, :source
           FROM AdventDesk_Data.Promise WHERE %ID = :id)
    if SQLCODE '= 0 quit 0
    set row = $listbuild(+id, supplier, shipment, promised, committed, note, madeOn, madeAt, madeBy, status, checkedOn, issue, +opened, +awaiting, $select(source = "": "desk", 1: source))
    quit 1
}

/// The promises of a supplier, or of every supplier when none is named, newest
/// first: rows(n) = the row of Row()
ClassMethod Rows(supplierId As %String = "", Output rows) As %Status
{
    kill rows
    set n = 0
    &sql(DECLARE PromiseCursor CURSOR FOR
         SELECT %ID FROM AdventDesk_Data.Promise
          WHERE (:supplierId IS NULL OR supplierId = :supplierId)
          ORDER BY %ID DESC)
    &sql(OPEN PromiseCursor)
    if SQLCODE < 0 quit $$$ERROR($$$SQLError, SQLCODE, $get(%msg))
    for {
        &sql(FETCH PromiseCursor INTO :id)
        quit:SQLCODE'=0
        set ids($increment(n)) = id
    }
    set sc = $select(SQLCODE < 0: $$$ERROR($$$SQLError, SQLCODE, $get(%msg)), 1: $$$OK)
    &sql(CLOSE PromiseCursor)
    for i = 1:1:n {
        if ..Row(ids(i), .row) set rows($increment(rows)) = row
    }
    quit sc
}

/// The id of the open promise about a shipment, 0 when there is none
ClassMethod OpenFor(shipmentId As %String) As %Integer
{
    set id = 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Promise WHERE shipmentId = :shipmentId AND status = 'open')
    quit $select(SQLCODE = 0: +id, 1: 0)
}

/// Writes down how a promise ended. awaiting is 1 for a broken promise whose
/// truck is still not here.
ClassMethod Decide(id As %Integer, status As %String, checkedOn As %String, awaiting As %Boolean = 0) As %Status
{
    set promise = ..%OpenId(id)
    if '$isobject(promise) quit $$$ERROR($$$GeneralError, "No promise "_id)
    set promise.status = status, promise.checkedOn = checkedOn, promise.awaiting = ''awaiting
    quit promise.%Save()
}

/// The truck of a broken promise is here at last
ClassMethod Arrived(id As %Integer) As %Status
{
    set promise = ..%OpenId(id)
    if '$isobject(promise) quit $$$ERROR($$$GeneralError, "No promise "_id)
    set promise.awaiting = 0
    quit promise.%Save()
}

/// Writes down the issue a promise is written into

ClassMethod SetIssue(id As %Integer, issueId As %String, opened As %Boolean) As %Status
{
    set promise = ..%OpenId(id)
    if '$isobject(promise) quit $$$ERROR($$$GeneralError, "No promise "_id)
    set promise.issueId = issueId, promise.issueOpened = ''opened
    quit promise.%Save()
}

/// Is a promise written into this issue?
ClassMethod HasIssue(issueId As %String) As %Boolean
{
    if issueId = "" quit 0
    set found = 0
    &sql(SELECT COUNT(*) INTO :found FROM AdventDesk_Data.Promise WHERE issueId = :issueId)
    quit (SQLCODE = 0) && (found > 0)
}

/// Was an issue opened for a promise? 0 for an issue that was open before a
/// promise was written into it, and for one no promise knows
ClassMethod Opened(issueId As %String) As %Boolean
{
    if issueId = "" quit 0
    set found = 0
    &sql(SELECT COUNT(*) INTO :found FROM AdventDesk_Data.Promise WHERE issueId = :issueId AND issueOpened = 1)
    quit (SQLCODE = 0) && (found > 0)
}

/// Writes down who said it: desk or supplier
ClassMethod SetSource(id As %Integer, source As %String) As %Status
{
    set promise = ..%OpenId(id)
    if '$isobject(promise) quit $$$ERROR($$$GeneralError, "No promise "_id)
    set promise.source = source
    quit promise.%Save()
}

/// Takes a promise away. For the tests, which clean up after themselves: the desk
/// itself never deletes one.
ClassMethod Forget(id As %Integer) As %Status
{
    quit ..%DeleteId(id)
}

}
