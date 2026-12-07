/// Asks the production to have SCO look at the issue KPIs now
Class AdventDesk.Issues.UpdateRequest Extends Ens.Request
{

/// What changed: for the message trace
Property Reason As %String(MAXLEN = 200);

}
