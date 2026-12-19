/// POST /mcp: the desk for AI assistants. The address an MCP client is given
/// (Claude, an IDE, an agent of one's own): the Streamable HTTP transport of the
/// Model Context Protocol, every JSON-RPC message its own POST, every answer one
/// JSON object. The protocol is AdventDesk.Mcp.Server, the tools are
/// AdventDesk.Mcp.Tools; this class is the HTTP around them.
///
/// The account is the one of the API, sent as HTTP Basic with every POST: a tool
/// that writes does so in the name of whoever is signed in. The endpoint keeps no
/// session and opens no stream, so GET and DELETE have nothing to answer with
/// (405, from %CSP.REST: the address has a route for POST only).
Class AdventDesk.API.Mcp Extends AdventDesk.API.Base
{

/// The longest message, in characters
Parameter MAXBODY = 1000000;

ClassMethod Post() As %Status
{
    // A page of an origin the desk does not know may not call it (see OriginAllowed)
    if '##class(AdventDesk.Mcp.Server).OriginAllowed(%request.GetCgiEnv("HTTP_ORIGIN"), ..Origins()) {
        quit ..Send(##class(AdventDesk.Mcp.Server).Error("", ##class(AdventDesk.Mcp.Server).#INVALIDREQUEST, "This origin may not call the MCP endpoint of the desk."), "403 Forbidden")
    }

    set content = %request.Content
    if $isobject(content) set content = content.Read(..#MAXBODY)
    // The body arrives as the bytes of UTF-8
    try {
        if '$locate(content, "[^\x00-\xFF]") set content = $zconvert(content, "I", "UTF8")
    } catch ex {
    }
    for name = "MCP-Protocol-Version", "Mcp-Method", "Mcp-Name" {
        set value = %request.GetCgiEnv("HTTP_"_$translate($zconvert(name, "U"), "-", "_"))
        if value '= "" set headers($zconvert(name, "L")) = value
    }

    set answer = ##class(AdventDesk.Mcp.Server).Handle(content, .headers, .status)
    if $isobject(answer) quit ..Send(answer, status)
    // A notification: taken, and nothing to say
    set %response.Status = status
    quit $$$OK
}

/// The origins a browser may call from, next to this machine: where the web
/// interface is (ADVENT_DESK_PUBLIC_URL, the setting of the alerts), and any
/// others named in ADVENT_DESK_MCP_ORIGINS or the application setting
/// mcpOrigins, with commas between them. The address a request came to (its
/// Host header) is none of them: a desk that is opened under another address
/// than ADVENT_DESK_PUBLIC_URL names that address in one of the two.
ClassMethod Origins() As %String
{
    set public = ##class(AdventDesk.Summary.Llm).Setting("ADVENT_DESK_PUBLIC_URL", "publicUrl")
    set more = ##class(AdventDesk.Summary.Llm).Setting("ADVENT_DESK_MCP_ORIGINS", "mcpOrigins")
    quit public_$select((public '= "") && (more '= ""): ",", 1: "")_more
}

}
