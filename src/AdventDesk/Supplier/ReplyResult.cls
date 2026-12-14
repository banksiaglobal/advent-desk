/// How an answer was taken in: ok, unknown, invalid, conflict or error, and a
/// sentence for whoever answered.
Class AdventDesk.Supplier.ReplyResult Extends Ens.Response
{

Property Code As %String(MAXLEN = 16);

Property Message As %String(MAXLEN = 500);

Property RequestId As %Integer;

}
