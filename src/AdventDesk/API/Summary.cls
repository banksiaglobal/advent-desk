/// GET /summary: the morning brief, three sentences on what the Today screen shows.
/// Written by a language model when an API key is set, by a template otherwise.
/// See AdventDesk.Summary.Brief.
Class AdventDesk.API.Summary Extends AdventDesk.API.Base
{

ClassMethod Get() As %Status
{
    quit ..Send(##class(AdventDesk.Summary.Brief).Body())
}

}
