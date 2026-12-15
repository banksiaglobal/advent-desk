/// GET /summary: the morning brief, three sentences on what the Today screen shows.
/// Written by a language model when an API key is set, by a template otherwise.
/// See AdventDesk.Summary.Brief.
Class AdventDesk.API.Summary Extends AdventDesk.API.Base
{

ClassMethod Get() As %Status
{
    set body = ##class(AdventDesk.Summary.Brief).Body()
    // One line on the night shift, apart from the sentences: their numbers are
    // checked against the Today screen, and this line is not from it
    do ##class(AdventDesk.API.Shipments).SetOrNull(body, "night", ##class(AdventDesk.Night.Shift).Line())
    quit ..Send(body)
}

}
