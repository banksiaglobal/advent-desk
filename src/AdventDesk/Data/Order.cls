/// The journal of the purchase orders placed from the desk: one row for every
/// purchase order the "order now" button of a basket at risk created in SCO
/// (AdventDesk.Orders.Desk). The order itself is a row of SC_Data.PurchaseOrder
/// with its lines, and where it stands (open, shipped, delivered) is always read
/// from SCO; this table remembers what SCO has no place for: who pressed the
/// button, for which basket, why this supplier, what the order was to save, the
/// issue it closed, and who took it back. Rows are only ever added.
///
/// All SQL here is embedded, so the caller needs no SQL privilege on the table.
Class AdventDesk.Data.Order Extends %Persistent [ SqlTableName = DeskOrder ]
{

/// uid of the purchase order in SC_Data.PurchaseOrder: ADV-PO-1001
Property orderId As %String(MAXLEN = 64) [ Required ];

/// placed, or cancelled once somebody took it back. Shipped and delivered are
/// not kept here: SCO knows.
Property status As %String(MAXLEN = 12) [ InitialExpression = "placed", Required ];

/// The basket whose button was pressed
Property basketId As %String(MAXLEN = 100);

Property basketName As %String(MAXLEN = 250);

Property supplierId As %String(MAXLEN = 100);

Property supplierName As %String(MAXLEN = 250);

/// Why this supplier, with the figures
Property why As %String(MAXLEN = 1000);

/// The lines: a JSON array of {item, itemName, units, unitPrice, value}
Property lines As %String(MAXLEN = 8000);

/// Units over all lines
Property units As %Numeric(SCALE = 0);

Property orderValue As %Numeric(SCALE = 2);

Property currency As %String(MAXLEN = 8);

/// YYYY-MM-DD
Property requestedShipDate As %String(MAXLEN = 10);

/// YYYY-MM-DD
Property requestedDeliveryDate As %String(MAXLEN = 10);

/// 1 when the requested delivery day is not after the horizon of the board
Property arrivesByHorizon As %Boolean;

/// YYYY-MM-DD: the horizon of the board when the order was placed
Property horizon As %String(MAXLEN = 10);

/// What the whole placement (every order of one press of the button) was to
/// save, as the board counts: baskets, revenue and the two in a few words
Property baskets As %Numeric(SCALE = 0);

Property revenue As %Numeric(SCALE = 2);

Property display As %String(MAXLEN = 120);

/// What the person wrote with the order
Property note As %String(MAXLEN = 500);

/// Application date of the order, YYYY-MM-DD
Property placedOn As %String(MAXLEN = 10);

/// Server time of the order, UTC
Property placedAt As %TimeStamp;

/// Account that pressed the button
Property placedBy As %String(MAXLEN = 160);

/// The SCO issue about the basket that the order answered, "" when there was none
Property issueId As %String(MAXLEN = 64);

/// closed: the order closed the issue. pending: SCO was analysing the issue and
/// closed none meanwhile, the desk closes it later. reopened: the order was
/// taken back and the issue is open again. "": nothing to say.
Property issueState As %String(MAXLEN = 12);

/// The resolution note of the issue
Property issueNote As %String(MAXLEN = 600);

Property cancelledBy As %String(MAXLEN = 160);

Property cancelledAt As %TimeStamp;

Index OrderIndex On orderId [ Unique ];

Index StatusIndex On status;

/// Does an order of the desk answer this issue?
ClassMethod HasIssue(issueId As %String) As %Boolean
{
    if issueId = "" quit 0
    set found = 0
    &sql(SELECT COUNT(*) INTO :found FROM AdventDesk_Data.DeskOrder WHERE issueId = :issueId)
    quit (SQLCODE = 0) && (found > 0)
}

/// The row of a purchase order, 0 when the desk did not place it
ClassMethod ByOrder(orderId As %String) As %Integer
{
    set id = 0
    &sql(SELECT %ID INTO :id FROM AdventDesk_Data.DeskOrder WHERE orderId = :orderId)
    quit $select(SQLCODE = 0: +id, 1: 0)
}

/// Every row, newest first: ids(n) = id
ClassMethod All(Output ids)
{
    kill ids
    &sql(DECLARE AllOrders CURSOR FOR SELECT %ID FROM AdventDesk_Data.DeskOrder ORDER BY %ID DESC)
    &sql(OPEN AllOrders)
    for {
        &sql(FETCH AllOrders INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    &sql(CLOSE AllOrders)
}

/// The rows nobody took back, oldest first: ids(n) = id. Which of them SCO still
/// has open is for the caller to ask SCO.
ClassMethod Placed(Output ids)
{
    kill ids
    &sql(DECLARE PlacedOrders CURSOR FOR SELECT %ID FROM AdventDesk_Data.DeskOrder WHERE status = 'placed' ORDER BY %ID)
    &sql(OPEN PlacedOrders)
    for {
        &sql(FETCH PlacedOrders INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    &sql(CLOSE PlacedOrders)
}

/// The rows whose issue still waits to be closed: ids(n) = id
ClassMethod Pending(Output ids)
{
    kill ids
    &sql(DECLARE PendingOrders CURSOR FOR SELECT %ID FROM AdventDesk_Data.DeskOrder WHERE issueState = 'pending' ORDER BY %ID)
    &sql(OPEN PendingOrders)
    for {
        &sql(FETCH PendingOrders INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    &sql(CLOSE PendingOrders)
}

/// How many orders were placed since a moment (server time, UTC), taken back or not
ClassMethod PlacedSince(stamp As %String) As %Integer
{
    set count = 0
    &sql(SELECT COUNT(*) INTO :count FROM AdventDesk_Data.DeskOrder WHERE placedAt >= :stamp)
    quit +count
}

/// Takes a row away. For the tests, which clean up after themselves: the desk
/// itself never deletes one.
ClassMethod Forget(id As %Integer) As %Status
{
    quit ..%DeleteId(id)
}

}
