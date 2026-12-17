/// What the desk asks the production to do with a purchase order in SCO
/// (AdventDesk.Orders.Service, AdventDesk.Orders.Operation)
Class AdventDesk.Orders.Request Extends Ens.Request
{

/// place: create the purchase orders of the body, all of them or none.
/// cancel: give the purchase order of the body the status Cancelled.
/// remove: delete the purchase orders of the body, for a placement that failed half way.
Property Action As %String(MAXLEN = 16);

/// A JSON object: {"orders": [...]} for place, {"orderId": "..."} for cancel,
/// {"orderIds": [...]} for remove
Property Body As %String(MAXLEN = "");

/// Who pressed the button: for the message trace
Property By As %String(MAXLEN = 160);

}
