/// What a supplier answered. The operation that asked defers its response, and
/// this is the response the waiting process gets when the answer arrives. No
/// answer in time: the process gets none and reads that as silence.
Class AdventDesk.Supplier.Answer Extends Ens.Response
{

Property RequestId As %Integer;

/// on-time, new-date, not-coming or dont-know
Property Answer As %String(MAXLEN = 16);

/// The day the supplier named, YYYY-MM-DD
Property Date As %String(MAXLEN = 10);

Property Note As %String(MAXLEN = 500);

/// link, telegram, simulator or desk
Property Via As %String(MAXLEN = 16);

}
