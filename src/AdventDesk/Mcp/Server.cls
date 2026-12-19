/// The desk for AI assistants: the Model Context Protocol (MCP,
/// https://modelcontextprotocol.io) over the calculations of the desk. An
/// assistant such as Claude connects to one address, POST /mcp of the API
/// (AdventDesk.API.Mcp), learns the tools of the desk and calls them: the to-do
/// list, the call sheet of a supplier, the price of a late truck, the baskets, the
/// lots, the issues of SCO, and a few that write into SCO Issue Management
/// (AdventDesk.Mcp.Tools).
///
/// This class is the protocol and nothing else: it takes the text of one JSON-RPC
/// message with the three headers the protocol mirrors, and returns the answer and
/// its HTTP status. It knows no %request, so the tests call it as it is.
///
/// Two generations of clients are served at the same address:
///   - Revision 2026-07-28 has no handshake and no session. Every request names
///     its protocol version, its client and its capabilities in params._meta, the
///     headers MCP-Protocol-Version, Mcp-Method and Mcp-Name say the same as the
///     body, and server/discover tells what the server is.
///   - Revisions 2025-03-26 to 2025-11-25 open with "initialize" and then send
///     "notifications/initialized". The desk answers the handshake and keeps
///     nothing of it: it gives no session id, and every later request is answered
///     by itself, as in the new revision.
/// Which one a request speaks is read from the request alone.
///
/// Every message is its own POST and gets one JSON object back: the desk answers
/// at once, so it opens no event stream, sends no notifications and asks the
/// client for nothing.
Class AdventDesk.Mcp.Server
{

/// The name a client lists the server under
Parameter NAME = "advent-desk";

Parameter TITLE = "Advent Desk";

/// The revision without a handshake
Parameter MODERN = "2026-07-28";

/// The revisions that open with "initialize", the newest first
Parameter LEGACY = "2025-11-25,2025-06-18,2025-03-26";

/// What a request without a version speaks: the first revision of this transport,
/// which had no version header yet
Parameter UNNAMED = "2025-03-26";

/// Milliseconds a client may keep the list of tools and the answer of
/// server/discover before it asks again
Parameter TTL = 300000;

/// The keys of params._meta that carry what the handshake used to
Parameter VERSIONKEY = "io.modelcontextprotocol/protocolVersion";

Parameter CAPABILITIESKEY = "io.modelcontextprotocol/clientCapabilities";

Parameter SERVERKEY = "io.modelcontextprotocol/serverInfo";

/// Where the answer of a tool says which operations of the API it read
Parameter SOURCESKEY = "global.banksia.advent-desk/sources";

/// JSON-RPC and MCP error codes
Parameter PARSEERROR = -32700;

Parameter INVALIDREQUEST = -32600;

Parameter METHODNOTFOUND = -32601;

Parameter INVALIDPARAMS = -32602;

Parameter HEADERMISMATCH = -32020;

Parameter UNSUPPORTEDVERSION = -32022;

/// Answers one message. body is the text of the POST. headers has the headers
/// the protocol mirrors, under their names in lower case, when the request had
/// them: "mcp-protocol-version", "mcp-method", "mcp-name". Returns the JSON-RPC
/// answer, or "" when there is nothing to answer with (a notification); httpStatus
/// is the status to send either way.
ClassMethod Handle(body As %String, ByRef headers, Output httpStatus As %String) As %DynamicObject
{
    set httpStatus = "200 OK", message = ""
    try {
        set message = ##class(%DynamicAbstractObject).%FromJSON(body)
    } catch ex {
        set message = ""
    }
    if '$isobject(message) quit ..Refuse(.httpStatus, "400 Bad Request", "", ..#PARSEERROR, "Parse error: the body is one JSON-RPC message.")
    if 'message.%IsA("%DynamicObject") quit ..Refuse(.httpStatus, "400 Bad Request", "", ..#INVALIDREQUEST, "Invalid request: one message in a POST, batches are not taken.")
    if (message.%GetTypeOf("jsonrpc") '= "string") || (message.jsonrpc '= "2.0") quit ..Refuse(.httpStatus, "400 Bad Request", "", ..#INVALIDREQUEST, "Invalid request: not a JSON-RPC 2.0 message.")

    set idType = message.%GetTypeOf("id")
    if message.%GetTypeOf("method") '= "string" {
        // An answer of the client. The desk asks clients nothing, so nothing waits for it.
        if message.%IsDefined("result") || message.%IsDefined("error") {
            set httpStatus = "202 Accepted"
            quit ""
        }
        quit ..Refuse(.httpStatus, "400 Bad Request", "", ..#INVALIDREQUEST, "Invalid request: a request names its method.")
    }
    set method = message.method
    // A notification (notifications/initialized, notifications/cancelled) gets no answer
    if idType = "unassigned" {
        set httpStatus = "202 Accepted"
        quit ""
    }
    if (idType '= "string") && (idType '= "number") quit ..Refuse(.httpStatus, "400 Bad Request", "", ..#INVALIDREQUEST, "Invalid request: the id of a request is a string or a number.")

    set params = {}
    if message.%GetTypeOf("params") = "object" {
        set params = message.params
    } elseif (message.%GetTypeOf("params") '= "unassigned") && (message.%GetTypeOf("params") '= "null") {
        quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#INVALIDPARAMS, "Invalid params: params is an object.")
    }
    set meta = $select(params.%GetTypeOf("_meta") = "object": params.%Get("_meta"), 1: {})
    set bodyVersion = $select(meta.%GetTypeOf(..#VERSIONKEY) = "string": meta.%Get(..#VERSIONKEY), 1: "")
    set headerVersion = $zstrip($get(headers("mcp-protocol-version")), "<>W")

    // The handshake of the earlier revisions: the version is agreed in its answer
    if method = "initialize" quit ..Result(message, ..Initialize(params), 0)

    if (headerVersion '= "") && (bodyVersion '= "") && (headerVersion '= bodyVersion) {
        quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#HEADERMISMATCH, "Header mismatch: MCP-Protocol-Version header value '"_headerVersion_"' does not match body value '"_bodyVersion_"'")
    }
    set version = $select(bodyVersion '= "": bodyVersion, headerVersion '= "": headerVersion, 1: ..#UNNAMED)
    if version = ..#MODERN quit ..Modern(message, method, params, meta, headerVersion, bodyVersion, .headers, .httpStatus)
    if $listfind($listfromstring(..#LEGACY), version) quit ..Legacy(message, method, params)

    set data = {"supported": (..Versions()), "requested": (version)}
    quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#UNSUPPORTEDVERSION, "Unsupported protocol version", data)
}

/// A request of revision 2026-07-28: it carries everything about itself, and its
/// headers have to say what its body says
ClassMethod Modern(message As %DynamicObject, method As %String, params As %DynamicObject, meta As %DynamicObject, headerVersion As %String, bodyVersion As %String, ByRef headers, ByRef httpStatus As %String) As %DynamicObject [ Private ]
{
    if headerVersion = "" quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#HEADERMISMATCH, "Header mismatch: the MCP-Protocol-Version header is missing")
    if bodyVersion = "" quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#INVALIDPARAMS, "Invalid params: params._meta has no "_..#VERSIONKEY)
    if meta.%GetTypeOf(..#CAPABILITIESKEY) '= "object" quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#INVALIDPARAMS, "Invalid params: params._meta has no "_..#CAPABILITIESKEY)

    set named = $zstrip($get(headers("mcp-method")), "<>W")
    if named = "" quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#HEADERMISMATCH, "Header mismatch: the Mcp-Method header is missing")
    if named '= method quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#HEADERMISMATCH, "Header mismatch: Mcp-Method header value '"_named_"' does not match body value '"_method_"'")

    if method = "server/discover" quit ..Result(message, ..Discover(), 1)
    if method = "ping" quit ..Result(message, {}, 1)
    if method = "tools/list" {
        if '..FirstPage(params) quit ..Refuse(.httpStatus, "200 OK", message, ..#INVALIDPARAMS, "Invalid params: the list of tools is one page and has no such cursor.")
        set result = {"tools": (##class(AdventDesk.Mcp.Tools).List())}
        do result.%Set("ttlMs", ..#TTL, "number")
        set result.cacheScope = "public"
        quit ..Result(message, result, 1)
    }
    if method = "tools/call" {
        if params.%GetTypeOf("name") '= "string" quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#INVALIDPARAMS, "Invalid params: name is the name of a tool.")
        if $zstrip($get(headers("mcp-name")), "<>W") = "" quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#HEADERMISMATCH, "Header mismatch: the Mcp-Name header is missing")
        set named = ..HeaderValue(headers("mcp-name"))
        if named '= params.name quit ..Refuse(.httpStatus, "400 Bad Request", message, ..#HEADERMISMATCH, "Header mismatch: Mcp-Name header value '"_named_"' does not match body value '"_params.name_"'")
        quit ..CallTool(message, params, 1)
    }
    quit ..Refuse(.httpStatus, "404 Not Found", message, ..#METHODNOTFOUND, "Method not found: "_method)
}

/// A request of a client that has opened with "initialize"
ClassMethod Legacy(message As %DynamicObject, method As %String, params As %DynamicObject) As %DynamicObject [ Private ]
{
    if method = "ping" quit ..Result(message, {}, 0)
    if method = "tools/list" {
        if '..FirstPage(params) quit ..Error(message, ..#INVALIDPARAMS, "Invalid params: the list of tools is one page and has no such cursor.")
        quit ..Result(message, {"tools": (##class(AdventDesk.Mcp.Tools).List())}, 0)
    }
    if method = "tools/call" {
        if params.%GetTypeOf("name") '= "string" quit ..Error(message, ..#INVALIDPARAMS, "Invalid params: name is the name of a tool.")
        quit ..CallTool(message, params, 0)
    }
    quit ..Error(message, ..#METHODNOTFOUND, "Method not found: "_method)
}

/// The answer of "initialize": the revision the client asked for when the desk
/// speaks it, the newest it speaks with a handshake otherwise (the client then
/// decides whether it can go on)
ClassMethod Initialize(params As %DynamicObject) As %DynamicObject [ Private ]
{
    set asked = $select(params.%GetTypeOf("protocolVersion") = "string": params.protocolVersion, 1: "")
    set legacy = $listfromstring(..#LEGACY)
    set result = {"protocolVersion": ($select($listfind(legacy, asked): asked, 1: $list(legacy, 1)))}
    set result.capabilities = ..Capabilities()
    set result.serverInfo = ..ServerInfo()
    set result.instructions = ..Instructions()
    quit result
}

/// The answer of server/discover
ClassMethod Discover() As %DynamicObject [ Private ]
{
    set result = {"supportedVersions": (..Versions()), "capabilities": (..Capabilities()), "instructions": (..Instructions())}
    do result.%Set("ttlMs", ..#TTL, "number")
    set result.cacheScope = "public"
    quit result
}

/// Every revision the desk speaks, the newest first
ClassMethod Versions() As %DynamicArray
{
    set versions = [(..#MODERN)]
    set legacy = $listfromstring(..#LEGACY)
    for i = 1:1:$listlength(legacy) {
        do versions.%Push($list(legacy, i))
    }
    quit versions
}

/// Tools, and a list of them that does not change while the server runs
ClassMethod Capabilities() As %DynamicObject [ Private ]
{
    set tools = {}
    do tools.%Set("listChanged", 0, "boolean")
    quit {"tools": (tools)}
}

ClassMethod ServerInfo() As %DynamicObject
{
    quit {"name": (..#NAME), "title": (..#TITLE), "version": (##class(AdventDesk.Config).#VERSION)}
}

/// What the assistant is told about the desk before it calls anything
ClassMethod Instructions() As %String
{
    set text = "Advent Desk is the morning desk of Sam, the warehouse manager of CrunchCo Distribution, built on InterSystems Supply Chain Orchestrator (SCO): which lot to pack next, which supplier to call, which days are too damp for the loading dock, which gift baskets cannot be built by Christmas Eve, and the issues SCO has raised."
    set text = text_" Start with the tool today: it has the numbers of the morning and the to-do list, ordered by what each line is worth in gift baskets and revenue."
    set text = text_" Suppliers, baskets and parts are named by their id or by a part of their name; the ids of shipments and issues come from the answers of the other tools."
    set text = text_" Every figure is counted by the desk from the data of SCO. Quote figures as the tools return them and do not compute or estimate any yourself; when no tool gives a figure, say so."
    if '##class(AdventDesk.Mcp.Tools).ReadOnly() set text = text_" The tools log_issue, resolve_issue and record_supplier_promise write into SCO Issue Management for good: call them only when the user asks for exactly that."
    quit text
}

/// tools/call: the answer of a tool as text and as structured content. A tool
/// that cannot answer (no such supplier, a date in the past) says why in a result
/// marked isError, which the assistant reads and corrects itself by; only a call
/// that is wrong as a call (no such tool, arguments that are no object) is an
/// error of the protocol.
ClassMethod CallTool(message As %DynamicObject, params As %DynamicObject, modern As %Boolean) As %DynamicObject [ Private ]
{
    set name = params.name
    set type = params.%GetTypeOf("arguments")
    if (type '= "object") && (type '= "unassigned") && (type '= "null") quit ..Error(message, ..#INVALIDPARAMS, "Invalid params: arguments is an object.")
    if '##class(AdventDesk.Mcp.Tools).Known(name) quit ..Error(message, ..#INVALIDPARAMS, "Unknown tool: "_name)
    set arguments = $select(type = "object": params.arguments, 1: {})

    set answer = ##class(AdventDesk.Mcp.Tools).Call(name, arguments, .error, .sources)
    set result = {}
    if error = "" {
        set result.content = [{"type": "text", "text": (answer.%ToJSON())}]
        set result.structuredContent = answer
        do result.%Set("isError", 0, "boolean")
        if $isobject(sources) && (sources.%Size() > 0) {
            set noted = {}
            do noted.%Set(..#SOURCESKEY, sources)
            do result.%Set("_meta", noted)
        }
    } else {
        set result.content = [{"type": "text", "text": (error)}]
        do result.%Set("isError", 1, "boolean")
    }
    quit ..Result(message, result, modern)
}

/// The list of tools is one page: a request for the page after a cursor has no page
ClassMethod FirstPage(params As %DynamicObject) As %Boolean [ Private ]
{
    set type = params.%GetTypeOf("cursor")
    quit (type = "unassigned") || (type = "null")
}

/// The value of a mirrored header: as it is, or the text of "=?base64?...?=",
/// which a client writes for a value that is not plain ASCII
ClassMethod HeaderValue(value As %String) As %String
{
    set value = $zstrip(value, "<>W")
    if ($extract(value, 1, 9) = "=?base64?") && ($extract(value, *-1, *) = "?=") && ($length(value) > 11) {
        try {
            set value = $zconvert($system.Encryption.Base64Decode($extract(value, 10, *-2)), "I", "UTF8")
        } catch ex {
        }
    }
    quit value
}

/// A result with the id of its request. A result of revision 2026-07-28 also
/// says that it is complete and who answered.
ClassMethod Result(message As %DynamicObject, result As %DynamicObject, modern As %Boolean) As %DynamicObject [ Private ]
{
    if modern {
        set result.resultType = "complete"
        set meta = $select(result.%GetTypeOf("_meta") = "object": result.%Get("_meta"), 1: {})
        do meta.%Set(..#SERVERKEY, ..ServerInfo())
        do result.%Set("_meta", meta)
    }
    set response = {"jsonrpc": "2.0"}
    do response.%Set("id", message.%Get("id"), message.%GetTypeOf("id"))
    set response.result = result
    quit response
}

/// An error with the id of its request; message is "" when the request could
/// not be read far enough to know its id
ClassMethod Error(message As %DynamicObject, code As %Integer, text As %String, data As %DynamicObject = "") As %DynamicObject
{
    set response = {"jsonrpc": "2.0"}
    set type = $select($isobject(message): message.%GetTypeOf("id"), 1: "")
    if (type = "string") || (type = "number") {
        do response.%Set("id", message.%Get("id"), type)
    } else {
        do response.%Set("id", "", "null")
    }
    set response.error = {}
    do response.error.%Set("code", code, "number")
    set response.error.message = text
    if $isobject(data) set response.error.data = data
    quit response
}

/// An error that is also an HTTP status
ClassMethod Refuse(ByRef httpStatus As %String, status As %String, message As %DynamicObject, code As %Integer, text As %String, data As %DynamicObject = "") As %DynamicObject [ Private ]
{
    set httpStatus = status
    quit ..Error(message, code, text, data)
}

/// May a page of this origin call the endpoint? The protocol asks a server to
/// refuse an Origin it does not know, so that a web page somewhere cannot reach
/// an MCP server through the browser of somebody who can (DNS rebinding).
/// A request without an Origin is no browser and is not held up here. Known are:
/// this machine (localhost: the pages of a desk on this machine and the tools of
/// a developer), and the origins of allowed, a list of addresses with commas
/// between them: where the desk is for the world, and whatever else was named.
/// The Host header of the request is no witness. Under DNS rebinding the page of
/// an attacker has a name of its own that leads to this server, so its Origin
/// and the Host of its request are the same.
ClassMethod OriginAllowed(origin As %String, allowed As %String = "") As %Boolean
{
    set origin = $zconvert($zstrip(origin, "<>W"), "L")
    if origin = "" quit 1
    set site = ..Site(origin)
    if site = "" quit 0
    set address = $piece(site, "://", 2)
    // Without the port. An IPv6 address is written in brackets.
    set name = $select($extract(address) = "[": $piece(address, "]", 1)_"]", 1: $piece(address, ":", 1))
    if $listfind($listbuild("localhost", "127.0.0.1", "[::1]"), name) quit 1
    set found = 0
    for i = 1:1:$length(allowed, ",") {
        set known = ..Site($zconvert($zstrip($piece(allowed, ",", i), "<>W"), "L"))
        if (known '= "") && (known = site) set found = 1
    }
    quit found
}

/// "https://desk.example:8443" of "https://desk.example:8443/advent-desk/", ""
/// for what is no address of the web
ClassMethod Site(url As %String) As %String [ Private ]
{
    set scheme = $piece(url, "://", 1), rest = $piece($piece($piece($piece(url, "://", 2), "/", 1), "?", 1), "#", 1)
    if '$listfind($listbuild("http", "https"), scheme) || (rest = "") || (rest [ "@") quit ""
    quit scheme_"://"_rest
}

}
