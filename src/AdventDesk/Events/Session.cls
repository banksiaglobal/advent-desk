/// GET /advent-desk/AdventDesk.Events.Session.cls: signs a browser in for the
/// WebSocket of the events. A browser cannot send the Authorization header with a
/// WebSocket, so it asks for this page first, with the header of every other call.
/// IRIS starts a session and sets its cookie (HttpOnly, SameSite=Strict, only for
/// /advent-desk/), and the WebSocket that follows is opened in that session.
/// The answer says who is signed in and the id of the newest event.
///
/// A session holds one of the few places the Community Edition has for signed-in
/// browsers (seven on SCO Community 1.7.3, the Management Portal included). So a
/// session lives for SECONDS, long enough to open the socket, and there are never
/// more sign-ins waiting and sockets open than AdventDesk.Events.Socket has
/// places: the sign-in that would be one too many is answered 503 and its session
/// ends at once. The screen then asks GET /events instead.
Class AdventDesk.Events.Session Extends %CSP.Page
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

/// Seconds a session lives: the socket is opened right after the sign-in, and an
/// open socket does not need its session
Parameter SECONDS = 15;

ClassMethod OnPreHTTP() As %Boolean
{
    // Never from a cache: the answer is the sign-in
    set %response.Expires = -1
    if ..Take(%session.SessionId) {
        set %session.AppTimeout = ..#SECONDS
    } else {
        set %response.Status = "503 Service Unavailable"
        do %response.SetHeader("Retry-After", 60)
        set %session.EndSession = 1
    }
    quit 1
}

ClassMethod OnPage() As %Status
{
    if %response.Status [ "503" {
        write {"error": {"code": "busy", "message": "Every place for a live connection is taken. Ask GET /events instead, and try again in a minute."}}.%ToJSON()
        quit $$$OK
    }
    do ##class(AdventDesk.Events.Watch).Collect()
    set body = {"user": ($username), "socket": "AdventDesk.Events.Socket.cls"}
    do body.%Set("lastId", ##class(AdventDesk.Data.Event).LastId(), "number")
    write body.%ToJSON()
    quit $$$OK
}

/// Keeps a place for the socket a session is about to open. 0 when the sockets
/// that are open and the sign-ins that wait for theirs take every place.
/// ^AdventDesk.Events("signin", <session>) = when it signed in.
/// The places are counted under a lock, so that two sign-ins never take the last
/// one together. 0 as well when another sign-in holds that lock for timeout
/// seconds: nothing is counted or written then, and the screen asks GET /events
/// as when every place is taken.
ClassMethod Take(session As %String, timeout As %Integer = 5) As %Boolean
{
    set now = ##class(AdventDesk.Events.Watch).Seconds(), taken = 0
    lock +^AdventDesk.Events("signin"):timeout
    if '$test quit 0
    set id = ""
    for {
        set id = $order(^AdventDesk.Events("signin", id), 1, since)
        quit:id=""
        // Its session is over, or the clock jumped
        if $zabs(now - since) > ..#SECONDS {
            kill ^AdventDesk.Events("signin", id)
            continue
        }
        if id '= session set taken = taken + 1
    }
    set free = (taken + ##class(AdventDesk.Events.Socket).Open()) < ##class(AdventDesk.Events.Socket).#SOCKETS
    if free set ^AdventDesk.Events("signin", session) = now
    lock -^AdventDesk.Events("signin")
    quit free
}

/// The socket of a session is open: its sign-in waits no longer
ClassMethod Arrived(session As %String)
{
    kill ^AdventDesk.Events("signin", session)
}

}
