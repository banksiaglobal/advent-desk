/// The events of the desk over a WebSocket:
///   /advent-desk/AdventDesk.Events.Socket.cls?after=<id of the last event seen>
/// Every message is one Event of the contract as JSON (AdventDesk.Events.Log), sent
/// a moment after it happened. Without "after" the socket starts from now.
/// The socket is opened in the session AdventDesk.Events.Session signed in to.
///
/// An open socket holds one of the few places the Community Edition has for
/// signed-in browsers (see AdventDesk.Events.Session). So there are at most SOCKETS
/// of them at a time: the one too many is closed as soon as it is opened. And the
/// server closes a socket after SECONDS, so that a screen left open does not keep
/// its place for ever. The client signs in and opens the socket again with the last
/// id it has seen, or asks GET /events instead.
Class AdventDesk.Events.Socket Extends %CSP.WebSocket
{

/// Sockets open at the same time
Parameter SOCKETS = 4;

/// The longest a socket stays open, seconds
Parameter SECONDS = 300;

/// Seconds between two looks for new events
Parameter TICK = 2;

/// The id of the last event the client has seen
Property After As %String;

Method OnPreServer() As %Status
{
    set ..After = $get(%request.Data("after", 1))
    quit $$$OK
}

Method Server() As %Status
{
    // Other requests of the same session (a second tab) do not wait for this one
    do %session.Unlock()
    do ##class(AdventDesk.Events.Session).Arrived(%session.SessionId)
    set slot = ..Enter()
    if slot {
        try {
            do ##class(AdventDesk.Events.Watch).Collect()
            set after = $select(..After ? 1.15N: +..After, 1: ##class(AdventDesk.Data.Event).LastId())
            set started = $zhorolog
            for {
                do ##class(AdventDesk.Events.Watch).Collect()
                quit:'..Send(.after)
                quit:($zhorolog-started)>..#SECONDS
                // Nothing is expected from the client: this waits, and notices when it has gone
                set data = ..Read(.length, .sc, ..#TICK)
                if $$$ISERR(sc) && ($system.Status.GetErrorCodes(sc) '= $$$CSPWebSocketTimeout) quit
            }
        } catch ex {
        }
        do ..Leave(slot)
    }
    do ..EndServer()
    quit $$$OK
}

/// Sends the events after an id and moves the id on. 0 when the client has gone.
Method Send(ByRef after As %Integer) As %Boolean [ Private ]
{
    set sc = ##class(AdventDesk.Data.Event).After(after, 50, .found)
    if $$$ISERR(sc) quit 0
    set alive = 1
    for n = 1:1:+$order(found(""), -1) {
        if $$$ISERR(..Write(##class(AdventDesk.Events.Log).Event(found(n)).%ToJSON())) {
            set alive = 0
            quit
        }
        set after = $list(found(n), 1)
    }
    quit alive
}

/// Takes one of the places for open sockets: its number, 0 when all are taken.
/// A place is a lock, so the place of a process that died is free again.
ClassMethod Enter() As %Integer
{
    set slot = 0
    for n = 1:1:..#SOCKETS {
        lock +^AdventDesk.Events("socket", n):0
        if $test {
            set slot = n
            quit
        }
    }
    quit slot
}

ClassMethod Leave(slot As %Integer)
{
    lock -^AdventDesk.Events("socket", slot)
}

/// The number of sockets open now: the places another process holds
ClassMethod Open() As %Integer
{
    set open = 0
    for n = 1:1:..#SOCKETS {
        lock +^AdventDesk.Events("socket", n):0
        if $test {
            lock -^AdventDesk.Events("socket", n)
        } else {
            set open = open + 1
        }
    }
    quit open
}

}
