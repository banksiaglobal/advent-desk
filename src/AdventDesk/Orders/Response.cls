/// What came of a request about a purchase order: the orders as SCO now holds
/// them, or what went wrong
Class AdventDesk.Orders.Response Extends Ens.Response
{

Property Done As %Boolean [ InitialExpression = 0 ];

/// A JSON object: {"orders": [...]} with every order as the SCO Data API gives it
Property Body As %String(MAXLEN = "");

/// Why it was not done, in the words of SCO where SCO said it
Property Problem As %String(MAXLEN = 2000);

}
