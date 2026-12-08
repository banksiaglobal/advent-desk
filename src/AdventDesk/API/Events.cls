/// GET /events: what happened on the desk since an event. The same events go out
/// over the WebSocket of AdventDesk.Events.Socket; this is where a screen starts
/// (the newest id) and what it falls back to when the socket cannot be opened.
Class AdventDesk.API.Events Extends AdventDesk.API.Base
{

ClassMethod List() As %Status
{
    set after = $get(%request.Data("after", 1)), limit = $get(%request.Data("limit", 1), 50)
    if (after '= "") && (after '? 1.15N) quit ..BadRequest("'after' is the id of an event: a whole number, 0 or more.")
    if (limit '? 1.3N) || (limit < 1) || (limit > 200) quit ..BadRequest("'limit' is a whole number from 1 to 200.")
    // SCO raises and closes issues by itself: look before answering
    do ##class(AdventDesk.Events.Watch).Collect()
    quit ..Send(##class(AdventDesk.Events.Log).Body(after, +limit))
}

}
