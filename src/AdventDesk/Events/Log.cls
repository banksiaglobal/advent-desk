/// The log of what happens on the desk, as GET /events and the WebSocket give it:
/// the events of AdventDesk.Data.Event in the shape of the contract. Some events
/// are told to the log when they happen (a write-off), the others the desk notices
/// by looking (AdventDesk.Events.Watch).
Class AdventDesk.Events.Log
{

/// Adds an event. params is the object of what to preselect on the target screen.
/// Returns the id of the event, 0 when it could not be added.
ClassMethod Publish(type As %String, title As %String, target As %String, params As %DynamicObject = "", about As %String = "") As %Integer
{
    quit ##class(AdventDesk.Data.Event).Add(type, title, target, $select($isobject(params): params.%ToJSON(), 1: "{}"), about)
}

/// The EventList of the contract: the newest id, and the events after an id when
/// one is given
ClassMethod Body(after As %String = "", limit As %Integer = 50) As %DynamicObject
{
    set body = {}, events = []
    do body.%Set("lastId", ##class(AdventDesk.Data.Event).LastId(), "number")
    if after '= "" {
        $$$ThrowOnError(##class(AdventDesk.Data.Event).After(after, limit, .found))
        for n = 1:1:+$order(found(""), -1) {
            do events.%Push(..Event(found(n)))
        }
    }
    set body.events = events
    quit body
}

/// The Event of the contract from a row of After()
ClassMethod Event(row As %List) As %DynamicObject
{
    set event = {}
    do event.%Set("id", +$list(row, 1), "number")
    set event.at = $translate($piece($list(row, 2), ".", 1), " ", "T")_"Z"
    set event.type = $list(row, 3), event.title = $list(row, 4), event.target = $list(row, 5)
    set params = ""
    try {
        set params = {}.%FromJSON($list(row, 6))
    } catch ex {
    }
    set event.params = $select($isobject(params): params, 1: {})
    quit event
}

/// Sam wrote lots off: one event for the press of the button.
/// done is what Core.Lots.WriteOff() says it did.
ClassMethod WrittenOff(done As %DynamicArray) As %Integer
{
    if done.%Size() = 0 quit 0
    quit ..Publish("lots.writtenOff", ..WrittenOffTitle(done), "writeoff")
}

/// "8 expired lots written off: 5,091 units", and of what when all of it was one item
ClassMethod WrittenOffTitle(done As %DynamicArray) As %String
{
    set lots = done.%Size(), units = 0, name = "", one = 1
    set iterator = done.%GetIterator()
    while iterator.%GetNext(.index, .lot) {
        set units = units + lot.quantity
        if index = 0 { set name = lot.itemName } elseif lot.itemName '= name { set one = 0 }
    }
    set title = lots_" expired lot"_$select(lots = 1: "", 1: "s")_" written off: "_$fnumber(units, ",")_" unit"_$select(units = 1: "", 1: "s")
    if one && (name '= "") set title = title_" of "_name
    quit title
}

}
