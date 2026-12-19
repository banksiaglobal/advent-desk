/// Tests of the desk for AI assistants (AdventDesk.Mcp.Server, AdventDesk.Mcp.Tools):
/// the two generations of the Model Context Protocol at one address, what is
/// refused and with which code, the list of tools, what the tools answer on the
/// data of the day, and the tools that write. The protocol is called as the
/// endpoint calls it, without HTTP. What a test writes (two issues and the events
/// about them) it takes out again.
Class AdventDesk.Test.Mcp Extends %UnitTest.TestCase
{

/// What a client of revision 2026-07-28 says about itself in every request
Parameter META = "{""io.modelcontextprotocol/protocolVersion"":""2026-07-28"",""io.modelcontextprotocol/clientInfo"":{""name"":""unit-test"",""version"":""1""},""io.modelcontextprotocol/clientCapabilities"":{}}";

Method OnBeforeOneTest(testname As %String) As %Status
{
    kill %AdventDeskMcpReadOnly
    quit $$$OK
}

Method OnAfterOneTest(testname As %String) As %Status
{
    kill %AdventDeskMcpReadOnly
    quit $$$OK
}

/// A message of a client that has opened with "initialize": the answer, and its
/// HTTP status in status. version is its MCP-Protocol-Version header, "" for none.
Method Legacy(message As %DynamicObject, Output status As %String, version As %String = "2025-11-25") As %DynamicObject
{
    if version '= "" set headers("mcp-protocol-version") = version
    quit ##class(AdventDesk.Mcp.Server).Handle(message.%ToJSON(), .headers, .status)
}

/// A request of revision 2026-07-28 with what it has to carry: _meta in the body
/// and the headers that say the same. skip names a header to leave out.
Method Modern(id As %String, method As %String, params As %DynamicObject = "", Output status As %String, skip As %String = "") As %DynamicObject
{
    if '$isobject(params) set params = {}
    do params.%Set("_meta", {}.%FromJSON(..#META))
    set message = {"jsonrpc": "2.0", "id": (id), "method": (method), "params": (params)}
    set headers("mcp-protocol-version") = "2026-07-28", headers("mcp-method") = method
    if params.%GetTypeOf("name") = "string" set headers("mcp-name") = params.name
    if skip '= "" kill headers(skip)
    quit ##class(AdventDesk.Mcp.Server).Handle(message.%ToJSON(), .headers, .status)
}

/// tools/call as a client with a handshake sends it: the result
Method Call(name As %String, arguments As %DynamicObject = "") As %DynamicObject
{
    set params = {"name": (name)}
    if $isobject(arguments) set params.arguments = arguments
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": (params)})
    quit $select($isobject(answer.result): answer.result, 1: {"protocolError": (answer.error.message)})
}

/// How many tools only read: those of a question to the desk and five of the
/// desk for assistants
Method Reading() As %Integer
{
    quit ##class(AdventDesk.Ask.Tools).Definitions().%Size() + 5
}

/// How many tools there are: three more, which write
Method All() As %Integer
{
    quit ..Reading() + 3
}

/// The text of a result that is an error, "" for a result that is none
Method Refusal(result As %DynamicObject) As %String
{
    if 'result.isError quit ""
    quit result.content.%Get(0).text
}

/// A client that opens with "initialize" is answered and nothing is kept of it
Method TestHandshake()
{
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "unit-test", "version": "1"}}}, .status, "")
    do $$$AssertEquals(status_"|"_answer.jsonrpc_"|"_answer.id, "200 OK|2.0|1", "initialize is answered")
    do $$$AssertEquals(answer.result.protocolVersion, "2025-06-18", "in the revision the client asked for")
    do $$$AssertEquals(answer.result.capabilities.%ToJSON(), "{""tools"":{""listChanged"":false}}", "the desk has tools, and a list of them that does not change")
    do $$$AssertEquals(answer.result.serverInfo.name_"|"_answer.result.serverInfo.title_"|"_answer.result.serverInfo.version, "advent-desk|Advent Desk|"_##class(AdventDesk.Config).#VERSION, "who answers")
    do $$$AssertTrue((answer.result.instructions [ "Start with the tool today") && (answer.result.instructions [ "do not compute or estimate"), "with what the assistant should know first")
    do $$$AssertTrue(answer.result.instructions [ "record_supplier_promise", "and which tools write")

    set answer = ..Legacy({"jsonrpc": "2.0", "id": "a", "method": "initialize", "params": {"protocolVersion": "2030-01-01"}}, .status, "")
    do $$$AssertEquals(answer.id_"|"_answer.result.protocolVersion, "a|2025-11-25", "a revision the desk does not speak is answered with the newest it speaks with a handshake")

    set answer = ..Legacy({"jsonrpc": "2.0", "method": "notifications/initialized"}, .status)
    do $$$AssertEquals(status_"|"_answer, "202 Accepted|", "a notification is taken and not answered")
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 7, "result": {}}, .status)
    do $$$AssertEquals(status_"|"_answer, "202 Accepted|", "so is an answer of the client, which nothing waits for")

    set answer = ..Legacy({"jsonrpc": "2.0", "id": "p", "method": "ping"}, .status)
    do $$$AssertEquals(status_"|"_answer.%ToJSON(), "200 OK|{""jsonrpc"":""2.0"",""id"":""p"",""result"":{}}", "ping")
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}, .status, "")
    do $$$AssertEquals(status_"|"_answer.result.tools.%Size(), "200 OK|"_..All(), "the tools, for a client that names no revision in a header")
    do $$$AssertEquals(answer.result.%IsDefined("resultType")_"|"_answer.result.%IsDefined("ttlMs"), "0|0", "in the shape of its revision")
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {"cursor": "next"}}, .status)
    do $$$AssertEquals(answer.error.code, -32602, "the list is one page: there is no next one")
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 3, "method": "resources/list"}, .status)
    do $$$AssertEquals(status_"|"_answer.id_"|"_answer.error.code_"|"_answer.error.message, "200 OK|3|-32601|Method not found: resources/list", "what the desk does not have")
}

/// A client of revision 2026-07-28 has no handshake: every request says what it speaks
Method TestWithoutHandshake()
{
    set answer = ..Modern("d1", "server/discover", , .status)
    do $$$AssertEquals(status_"|"_answer.id_"|"_answer.result.resultType, "200 OK|d1|complete", "server/discover is answered")
    do $$$AssertEquals(answer.result.supportedVersions.%ToJSON(), "[""2026-07-28"",""2025-11-25"",""2025-06-18"",""2025-03-26""]", "with every revision the desk speaks")
    do $$$AssertEquals(answer.result.capabilities.%ToJSON(), "{""tools"":{""listChanged"":false}}", "what it has")
    do $$$AssertEquals(answer.result.%Get("_meta").%Get("io.modelcontextprotocol/serverInfo").name, "advent-desk", "who it is")
    do $$$AssertEquals(answer.result.ttlMs_"|"_answer.result.cacheScope, "300000|public", "and how long that may be kept")
    do $$$AssertTrue(answer.result.instructions [ "Start with the tool today", "with the same instructions")

    set answer = ..Modern(2, "tools/list", , .status)
    do $$$AssertEquals(status_"|"_answer.result.tools.%Size()_"|"_answer.result.resultType_"|"_answer.result.ttlMs_"|"_answer.result.cacheScope, "200 OK|"_..All()_"|complete|300000|public", "the tools, complete and to keep for five minutes")
    do $$$AssertEquals(answer.result.%Get("_meta").%Get("io.modelcontextprotocol/serverInfo").version, ##class(AdventDesk.Config).#VERSION, "every result says who answered")
    set answer = ..Modern("p", "ping", , .status)
    do $$$AssertEquals(status_"|"_answer.result.resultType, "200 OK|complete", "ping")

    // The headers say what the body says, or the request is refused
    set answer = ..Modern(3, "tools/list", , .status, "mcp-protocol-version")
    do $$$AssertEquals(status_"|"_answer.id_"|"_answer.error.code, "400 Bad Request|3|-32020", "no MCP-Protocol-Version header: "_answer.error.message)
    set answer = ..Modern(3, "tools/list", , .status, "mcp-method")
    do $$$AssertEquals(status_"|"_answer.error.code, "400 Bad Request|-32020", "no Mcp-Method header: "_answer.error.message)
    set answer = ..Modern(3, "tools/call", {"name": "stores"}, .status, "mcp-name")
    do $$$AssertEquals(status_"|"_answer.error.code, "400 Bad Request|-32020", "no Mcp-Name header on tools/call: "_answer.error.message)
    kill headers
    set headers("mcp-protocol-version") = "2026-07-28", headers("mcp-method") = "tools/call", headers("mcp-name") = "today"
    set message = {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "stores", "_meta": ({}.%FromJSON(..#META))}}
    set answer = ##class(AdventDesk.Mcp.Server).Handle(message.%ToJSON(), .headers, .status)
    do $$$AssertEquals(status_"|"_answer.error.code_"|"_answer.error.message, "400 Bad Request|-32020|Header mismatch: Mcp-Name header value 'today' does not match body value 'stores'", "a header that names another tool")
    set headers("mcp-name") = "stores", headers("mcp-method") = "tools/list"
    set answer = ##class(AdventDesk.Mcp.Server).Handle(message.%ToJSON(), .headers, .status)
    do $$$AssertEquals(status_"|"_answer.error.code, "400 Bad Request|-32020", "a header that names another method: "_answer.error.message)
    set headers("mcp-method") = "tools/call", headers("mcp-protocol-version") = "2025-11-25"
    set answer = ##class(AdventDesk.Mcp.Server).Handle(message.%ToJSON(), .headers, .status)
    do $$$AssertEquals(status_"|"_answer.error.code, "400 Bad Request|-32020", "a header that names another revision: "_answer.error.message)

    // What a request has to carry in _meta
    kill headers
    set headers("mcp-protocol-version") = "2026-07-28", headers("mcp-method") = "tools/list"
    set answer = ##class(AdventDesk.Mcp.Server).Handle({"jsonrpc": "2.0", "id": 5, "method": "tools/list"}.%ToJSON(), .headers, .status)
    do $$$AssertEquals(status_"|"_answer.error.code, "400 Bad Request|-32602", "no revision in _meta: "_answer.error.message)
    set answer = ##class(AdventDesk.Mcp.Server).Handle({"jsonrpc": "2.0", "id": 5, "method": "tools/list", "params": {"_meta": {"io.modelcontextprotocol/protocolVersion": "2026-07-28"}}}.%ToJSON(), .headers, .status)
    do $$$AssertEquals(status_"|"_answer.error.code, "400 Bad Request|-32602", "no capabilities of the client in _meta: "_answer.error.message)

    // A revision the desk does not speak, and a method it does not have
    kill headers
    set headers("mcp-protocol-version") = "1900-01-01", headers("mcp-method") = "tools/list"
    set answer = ##class(AdventDesk.Mcp.Server).Handle({"jsonrpc": "2.0", "id": 6, "method": "tools/list", "params": {"_meta": {"io.modelcontextprotocol/protocolVersion": "1900-01-01", "io.modelcontextprotocol/clientCapabilities": {}}}}.%ToJSON(), .headers, .status)
    do $$$AssertEquals(status_"|"_answer.error.code_"|"_answer.error.message_"|"_answer.error.data.requested, "400 Bad Request|-32022|Unsupported protocol version|1900-01-01", "a revision the desk does not speak")
    do $$$AssertEquals(answer.error.data.supported.%ToJSON(), ##class(AdventDesk.Mcp.Server).Versions().%ToJSON(), "is answered with the ones it does")
    set answer = ..Modern(7, "prompts/list", , .status)
    do $$$AssertEquals(status_"|"_answer.error.code, "404 Not Found|-32601", "a method the desk does not have is a 404 in this revision")

    do $$$AssertEquals(##class(AdventDesk.Mcp.Server).HeaderValue("stores"), "stores", "a header value as it is")
    do $$$AssertEquals(##class(AdventDesk.Mcp.Server).HeaderValue("=?base64?c3RvcmVz?="), "stores", "and one a client had to encode")
    do $$$AssertEquals(##class(AdventDesk.Mcp.Server).HeaderValue("=?base64?SGVsbG8sIOS4lueVjA==?="), "Hello, "_$char(19990, 30028), "outside ASCII too")
}

/// What is no message is refused, and never with an error of the server
Method TestMessages()
{
    for case = $listbuild("{oops", -32700, "what is no JSON"), $listbuild("", -32700, "an empty body"), $listbuild("[{""jsonrpc"":""2.0"",""id"":1,""method"":""ping""}]", -32600, "a batch"), $listbuild("{""id"":1,""method"":""ping""}", -32600, "a message that is not JSON-RPC 2.0"), $listbuild("{""jsonrpc"":""2.0"",""id"":1}", -32600, "a request without a method"), $listbuild("{""jsonrpc"":""2.0"",""id"":null,""method"":""ping""}", -32600, "an id that is null"), $listbuild("{""jsonrpc"":""2.0"",""id"":{},""method"":""ping""}", -32600, "an id that is an object"), $listbuild("{""jsonrpc"":""2.0"",""id"":1,""method"":""tools/list"",""params"":[]}", -32602, "params that are a list") {
        kill headers
        set answer = ##class(AdventDesk.Mcp.Server).Handle($list(case, 1), .headers, .status)
        do $$$AssertEquals(status_"|"_answer.error.code, "400 Bad Request|"_$list(case, 2), $list(case, 3)_": "_answer.error.message)
    }
    set answer = ##class(AdventDesk.Mcp.Server).Handle("{oops", .headers, .status)
    do $$$AssertEquals(answer.%ToJSON(), "{""jsonrpc"":""2.0"",""id"":null,""error"":{""code"":-32700,""message"":""Parse error: the body is one JSON-RPC message.""}}", "an error without the id of a request has id null")
    set answer = ..Legacy({"jsonrpc": "2.0", "id": "one", "method": "ping"})
    do $$$AssertEquals(answer.%GetTypeOf("id")_" "_answer.id, "string one", "the id of a request comes back as it was: a string")
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 17, "method": "ping"})
    do $$$AssertEquals(answer.%GetTypeOf("id")_" "_answer.id, "number 17", "or a number")
}

/// Which pages may call the endpoint from a browser
Method TestOrigins()
{
    set public = "https://desk.example/advent-desk/"
    for case = $listbuild("", "", 1, "no Origin: not a browser"), $listbuild("", public, 1, "no Origin on a desk with a public address"), $listbuild("https://desk.example", public, 1, "the public address of the desk"), $listbuild("https://DESK.example", public, 1, "the same in capitals"), $listbuild("https://desk.example", "", 0, "the same address on a desk that was not told it is its own"), $listbuild("http://localhost:52773", "", 1, "the desk on this machine"), $listbuild("http://localhost:6274", public, 1, "a tool of a developer on this machine"), $listbuild("http://127.0.0.1:5173", public, 1, "the same by its number"), $listbuild("http://[::1]:5173", public, 1, "and by IPv6"), $listbuild("https://evil.example", public, 0, "a page from elsewhere"), $listbuild("http://evil.example:52773", public, 0, "a page whose name leads to this server (DNS rebinding): its Origin equals the Host of its request"), $listbuild("http://evil.example:52773", "", 0, "the same on a desk with no public address"), $listbuild("https://desk.example.evil.example", public, 0, "a name that only begins like the desk"), $listbuild("http://localhost.evil.example", public, 0, "a name that only begins like this machine"), $listbuild("http://desk.example", public, 0, "the desk over another scheme"), $listbuild("https://desk.example:8443", public, 0, "and on another port"), $listbuild("null", public, 0, "a page without an origin"), $listbuild("https://advent-desk.sandbox.banksia.global", "https://advent-desk.sandbox.banksia.global/advent-desk/", 1, "the public address of the desk behind a proxy"), $listbuild("https://tools.example", public_", https://tools.example", 1, "an origin that was named"), $listbuild("http://tools.example", "https://tools.example", 0, "the named one over another scheme") {
        do $$$AssertEquals(##class(AdventDesk.Mcp.Server).OriginAllowed($list(case, 1), $list(case, 2)), $list(case, 3), $list(case, 4)_": "_$list(case, 1))
    }
}

/// The list of tools: those of a question to the desk first, then more to read,
/// then the ones that write, each in the shape of the protocol
Method TestList()
{
    set tools = ##class(AdventDesk.Mcp.Tools).List()
    set reading = ..Reading()
    do $$$AssertEquals(tools.%Size(), reading + 3, "the tools of a question to the desk, five more that read and three that write")
    do $$$AssertEquals(##class(AdventDesk.Mcp.Tools).List().%ToJSON(), tools.%ToJSON(), "the same list, in the same order, every time")

    set asked = ##class(AdventDesk.Ask.Tools).Definitions()
    set (shaped, same, reads, writes) = 1, names = ""
    set iterator = tools.%GetIterator()
    while iterator.%GetNext(.n, .tool) {
        if (tool.name '? 1.(1L,1"_")) || ($length(tool.name) > 64) || ($length(tool.description) < 40) || (tool.title = "") || (tool.title = tool.name) set shaped = 0
        if (tool.inputSchema.type '= "object") || (tool.inputSchema.%GetTypeOf("properties") '= "object") || (tool.inputSchema.%GetTypeOf("additionalProperties") '= "boolean") set shaped = 0
        if $listfind(names, tool.name) set shaped = 0
        set names = names_$listbuild(tool.name)
        if n < asked.%Size() {
            set given = asked.%Get(n)
            if (given.name '= tool.name) || (given.description '= tool.description) || (given."input_schema".%ToJSON() '= tool.inputSchema.%ToJSON()) set same = 0
        }
        if n < reading {
            if (tool.annotations.%GetTypeOf("readOnlyHint") '= "boolean") || 'tool.annotations.readOnlyHint || tool.annotations.openWorldHint set reads = 0
        } else {
            if tool.annotations.readOnlyHint || (tool.annotations.%GetTypeOf("destructiveHint") '= "boolean") || tool.annotations.destructiveHint || (tool.description '[ "writes for good") set writes = 0
        }
    }
    do $$$AssertTrue(shaped, "each with a name of its own, a title, a description and the schema of its input")
    do $$$AssertTrue(same, "the first are the tools of a question to the desk, word for word")
    do $$$AssertEquals($listtostring($list(names, asked.%Size() + 1, reading)), "issues,similar_cases,portfolio,night_shift,stores", "then five more that read")
    do $$$AssertTrue(reads, "all of these only read, and say so")
    do $$$AssertEquals($listtostring($list(names, reading + 1, reading + 3)), "log_issue,resolve_issue,record_supplier_promise", "three write")
    do $$$AssertTrue(writes, "and say that they write and destroy nothing")
    do $$$AssertEquals(tools.%Get(reading + 1).annotations.idempotentHint_"|"_tools.%Get(reading).annotations.idempotentHint, "1|0", "closing an issue twice changes nothing more, logging one twice does")
    do $$$AssertEquals(tools.%Get(reading).inputSchema.required.%ToJSON(), "[""title"",""severity""]", "what a tool cannot do without")

    // A desk that only reads over MCP
    set %AdventDeskMcpReadOnly = 1
    do $$$AssertEquals(##class(AdventDesk.Mcp.Tools).List().%Size(), reading, "ADVENT_DESK_MCP_READONLY leaves the three out")
    do $$$AssertEquals(##class(AdventDesk.Mcp.Tools).Known("log_issue")_"|"_##class(AdventDesk.Mcp.Tools).Known("issues"), "0|1", "they are no tools then")
    do $$$AssertEquals(..Call("log_issue", {"title": "Unit test: must not be written", "severity": "low"}).protocolError, "Unknown tool: log_issue", "and a call is refused")
    do $$$AssertTrue(##class(AdventDesk.Mcp.Server).Instructions() '[ "log_issue", "the instructions do not speak of them")
    set %AdventDeskMcpReadOnly = 0
    do $$$AssertEquals(##class(AdventDesk.Mcp.Tools).List().%Size(), reading + 3, "and without it they are back")
}

/// Every tool that reads answers on the data of the day, as text and as
/// structured content, says what it read and changes nothing
Method TestCalls()
{
    set events = ##class(AdventDesk.Data.Event).LastId()
    set written = ..Count("AdventDesk_Data.Alert")_"|"_..Count("AdventDesk_Data.Promise")_"|"_..Count("SC_Data.ProductInventory")_"|"_..Count("SC_Data.Issue")

    set supplier = ##class(AdventDesk.Ask.Tools).SupplierNames().%Get(0), basket = ##class(AdventDesk.Ask.Tools).BasketNames().%Get(0), part = ##class(AdventDesk.Ask.Tools).ItemNames().%Get(0)
    set shipments = ##class(AdventDesk.API.Shipments).InboundBody().shipments
    set truck = $select(shipments.%Size() > 0: shipments.%Get(0).id, 1: "")
    set issues = ##class(AdventDesk.API.Issues).ListBody("all").issues
    set issue = $select(issues.%Size() > 0: issues.%Get(0).id, 1: "")

    set iterator = ##class(AdventDesk.Mcp.Tools).List().%GetIterator()
    while iterator.%GetNext(.n, .tool) {
        quit:n>=..Reading()
        set name = tool.name
        if ((name = "shipment_delay") && (truck = "")) || ((name = "similar_cases") && (issue = "")) continue
        set input = $case(name, "supplier_call_sheet": {"supplier": (supplier.name)}, "supplier_promises": {"supplier": (supplier.id)}, "basket": {"basket": (basket.id)}, "lots": {"item": (part.name)}, "shipment_delay": {"shipment": (truck)}, "similar_cases": {"issue": (issue)}, "issues": {"status": "all"}, : {})
        set result = ..Call(name, input)
        set fine = (result.%GetTypeOf("isError") = "boolean") && 'result.isError && (result.%GetTypeOf("structuredContent") = "object")
        do $$$AssertTrue(fine, name_" answers: "_$select(fine: "", result.%IsDefined("protocolError"): result.protocolError, 1: ..Refusal(result)))
        continue:'fine
        if (result.content.%Size() '= 1) || (result.content.%Get(0).type '= "text") || (result.content.%Get(0).text '= result.structuredContent.%ToJSON()) do $$$AssertFailure(name_": the text is not the structured content as JSON")
        set sources = result.%Get("_meta").%Get("global.banksia.advent-desk/sources")
        if '$isobject(sources) || (sources.%Size() < 1) || (sources.%Get(0).operation '? 1(1"GET",1"POST")1" /".E) do $$$AssertFailure(name_": no operation of the API named as its source")
    }

    set sheet = ..Call("supplier_call_sheet", {"supplier": (supplier.id)})
    do $$$AssertEquals(sheet.structuredContent.supplier.id, supplier.id, "a supplier by its id")
    do $$$AssertEquals(sheet.%Get("_meta").%Get("global.banksia.advent-desk/sources").%ToJSON(), "[{""operation"":""GET /suppliers/{id}/call-sheet"",""params"":{""id"":"""_supplier.id_"""}}]", "the answer stands for one operation of the API")
    do $$$AssertEquals(sheet.structuredContent.%ToJSON(), ##class(AdventDesk.Ask.Tools).CallSheet(supplier.id).%ToJSON(), "and is what a question to the desk reads")
    do ##class(AdventDesk.Ask.Tools).Begin()
    set open = ..Call("issues").structuredContent
    do $$$AssertEquals(open.%ToJSON(), ##class(AdventDesk.API.Issues).ListBody("open").%ToJSON(), "issues without a status are the open ones, as GET /issues?status=open gives them")
    set best = ..Call("portfolio").structuredContent
    do $$$AssertTrue((best.%GetTypeOf("budget") = "null") && $isobject(best.recommended) && (best.rule [ "No budget was given"), "the portfolio without a budget is the best set")
    set none = ..Call("portfolio", {"budget": 0}).structuredContent
    do $$$AssertEquals(none.budget_"|"_none.recommended.cost, "0|0", "and with a budget of nothing it pays for nothing")
    set night = ..Call("night_shift", {"night": (##class(AdventDesk.Config).Today())}).structuredContent
    do $$$AssertEquals(night.night, ##class(AdventDesk.Config).Today(), "the night of a date")

    // What a tool cannot answer is a result the assistant reads and corrects itself by
    do $$$AssertTrue(..Refusal(..Call("basket", {"basket": "no such basket"})) [ basket.name, "an unknown name is an error that lists the names")
    do $$$AssertTrue(..Refusal(..Call("supplier_call_sheet")) [ "Name the supplier", "an argument that is missing")
    do $$$AssertEquals(..Refusal(..Call("issues", {"status": "later"})), "status is open, closed or all.", "a status there is none of")
    do $$$AssertTrue(..Refusal(..Call("similar_cases", {"issue": "ISS-NO-SUCH"})) [ "SCO has no issue 'ISS-NO-SUCH'", "an issue SCO does not have")
    do $$$AssertTrue(..Refusal(..Call("portfolio", {"budget": "a lot"})) [ "budget is an amount of money", "a budget that is no number")
    do $$$AssertTrue(..Refusal(..Call("portfolio", {"budget": -5})) [ "budget is an amount of money", "or less than nothing")
    do $$$AssertEquals(..Refusal(..Call("night_shift", {"night": "last night"})), "night is a date, YYYY-MM-DD.", "a night that is no date")
    do $$$AssertEquals(..Refusal(..Call("night_shift", {"night": "2026-13-45"})), "night is a date, YYYY-MM-DD.", "or no day of the calendar")
    // What is wrong as a call is an error of the protocol
    do $$$AssertEquals(..Call("write_off_lots").protocolError, "Unknown tool: write_off_lots", "a tool that does not exist")
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "today", "arguments": "now"}})
    do $$$AssertEquals(answer.error.code, -32602, "arguments that are no object: "_answer.error.message)
    set answer = ..Legacy({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"arguments": {}}})
    do $$$AssertEquals(answer.error.code, -32602, "a call that names no tool: "_answer.error.message)

    // The same call without a handshake
    set answer = ..Modern("c1", "tools/call", {"name": "stores", "arguments": {}}, .status)
    do $$$AssertEquals(status_"|"_answer.result.resultType_"|"_answer.result.isError, "200 OK|complete|0", "a call of revision 2026-07-28")
    do $$$AssertEquals(answer.result.structuredContent.%ToJSON(), ##class(AdventDesk.API.Stores).ListBody().%ToJSON(), "answers with the stores of GET /stores")
    set meta = answer.result.%Get("_meta")
    do $$$AssertEquals(meta.%Get("io.modelcontextprotocol/serverInfo").name_"|"_meta.%Get("global.banksia.advent-desk/sources").%Get(0).operation, "advent-desk|GET /stores", "and says who answered and from which operation")

    do $$$AssertEquals(##class(AdventDesk.Data.Event).LastId(), events, "no event was written")
    do $$$AssertEquals(..Count("AdventDesk_Data.Alert")_"|"_..Count("AdventDesk_Data.Promise")_"|"_..Count("SC_Data.ProductInventory")_"|"_..Count("SC_Data.Issue"), written, "no alert, no promise, no lot, no issue")
    do $$$AssertEquals($data(%AdventDeskAsk), 0, "and nothing is left for a question to the desk that comes after")
}

/// The tools that write do what the operations of the API do, checks included
Method TestWriting()
{
    set (uid, second) = ""
    try {
        set before = ..Count("SC_Data.Issue")
        // What SCO would not take is not written
        do $$$AssertEquals(..Refusal(..Call("log_issue", {"title": "Unit test: no severity"})), "'severity' is high, medium or low.", "an issue without a severity")
        do $$$AssertEquals(..Refusal(..Call("log_issue", {"title": "   ", "severity": "low"})), "'title' says what the issue is about: it cannot be empty.", "an issue about nothing")
        do $$$AssertTrue(..Refusal(..Call("log_issue", {"title": "Unit test: what kind", "severity": "low", "source": "weather"})) [ "'source' is one of: supplier, expiry, humidity, basket, manual.", "a kind the desk does not know")
        do $$$AssertTrue(..Refusal(..Call("log_issue", {"title": "Unit test: nobody", "severity": "low", "impactedObjectType": "Supplier", "impactedObjectId": "SUP-NO-SUCH"})) [ "SCO did not take the issue", "an issue about a supplier SCO does not have")
        do $$$AssertEquals(..Count("SC_Data.Issue"), before, "nothing was written so far")

        set result = ..Call("log_issue", {"title": "Unit test: the dock door sticks, says the assistant", "severity": "Low"})
        do $$$AssertEquals(..Refusal(result), "", "an issue is logged")
        set issue = result.structuredContent, uid = issue.id
        do $$$AssertTrue(uid ? 1"ISS-"1.N, "and gets its number in SCO: "_uid)
        do $$$AssertEquals(issue.title_"|"_issue.source_"|"_issue.severity_"|"_issue.status, "Unit test: the dock door sticks, says the assistant|manual|low|open", "a note of a person unless it says otherwise, open")
        do $$$AssertEquals(result.content.%Get(0).text, issue.%ToJSON(), "the text is the issue as JSON")
        do $$$AssertEquals(result.%Get("_meta").%Get("global.banksia.advent-desk/sources").%Get(0).operation, "POST /issues", "and stands for POST /issues")
        do $$$AssertEquals(##class(AdventDesk.Issues.Sco).Status(uid), "open", "SCO has it")
        do $$$AssertEquals(..Call("issues").structuredContent.issues.%Get(0).id, uid, "and the tool issues shows it first")

        set result = ..Call("resolve_issue", {"issue": (uid), "comment": "Oiled the hinges."})
        do $$$AssertEquals(..Refusal(result)_"|"_result.structuredContent.id_"|"_result.structuredContent.status, "|"_uid_"|closed", "the issue is closed")
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT resolutionNote, resolutionUser FROM SC_Data.Issue WHERE uid = ?", uid)
        do rs.%Next()
        do $$$AssertEquals(rs.%Get("resolutionNote")_"|"_rs.%Get("resolutionUser"), "Oiled the hinges.|"_$username, "SCO has what was done and by whom")
        set closed = result.structuredContent.closedAt
        set result = ..Call("resolve_issue", {"issue": (uid), "comment": "Once more."})
        do $$$AssertEquals(..Refusal(result)_"|"_result.structuredContent.closedAt, "|"_closed, "closing it again changes nothing")
        do $$$AssertEquals(..Refusal(..Call("resolve_issue", {"issue": "ISS-NO-SUCH"})), "SCO has no issue ISS-NO-SUCH.", "an issue SCO does not have")
        do $$$AssertTrue(..Refusal(..Call("resolve_issue")) [ "needs the id of an issue", "and no issue at all")

        // An issue about a record of SCO, as the screens log it
        set supplier = ##class(AdventDesk.Ask.Tools).SupplierNames().%Get(0)
        set result = ..Call("log_issue", {"title": "Unit test: the assistant has a word about a supplier", "severity": "high", "source": "manual", "impactedObjectType": "Supplier", "impactedObjectId": (supplier.id)})
        set second = result.structuredContent.id
        do $$$AssertEquals(..Refusal(result)_"|"_result.structuredContent.severity_"|"_result.structuredContent.impactedObjectType_"|"_result.structuredContent.impactedObjectId, "|high|Supplier|"_supplier.id, "an issue about a supplier")

        // A promise that cannot be written down
        set promises = ..Count("AdventDesk_Data.Promise")
        do $$$AssertTrue(..Refusal(..Call("record_supplier_promise", {"supplier": "nobody at all", "shipment": "x", "promisedDate": "2026-12-20"})) [ supplier.name, "a promise of a supplier there is none of lists the suppliers")
        do $$$AssertEquals(..Refusal(..Call("record_supplier_promise", {"supplier": (supplier.id), "promisedDate": "2026-12-20"})), "'shipmentId' names the truck the promise is about: the id of a shipment on the road.", "a promise about no truck")
        do $$$AssertEquals(..Refusal(..Call("record_supplier_promise", {"supplier": (supplier.id), "shipment": "SHP-NO-SUCH", "promisedDate": "2026-12-20"})), "Shipment 'SHP-NO-SUCH' does not exist.", "about a truck there is none of")
        set shipments = ##class(AdventDesk.API.Shipments).InboundBody(supplier.id).shipments
        if shipments.%Size() > 0 {
            set truck = shipments.%Get(0).id
            do $$$AssertEquals(..Refusal(..Call("record_supplier_promise", {"supplier": (supplier.name), "shipment": (truck), "promisedDate": "soon"})), "'promisedDate' is the day the supplier named, as YYYY-MM-DD.", "a promise for no day")
            do $$$AssertTrue(..Refusal(..Call("record_supplier_promise", {"supplier": (supplier.name), "shipment": (truck), "promisedDate": "2026-01-01"})) [ "a promise is for today or a later day", "a promise for a day that has passed")
        }
        do $$$AssertEquals(..Count("AdventDesk_Data.Promise"), promises, "no promise was written")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for each = uid, second {
        if each '= "" {
            do ##class(AdventDesk.Data.Event).Forget("issue|"_each)
            do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(each), "the test issue "_each_" is deleted")
        }
    }
}

Method Count(table As %String) As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM "_table)
    quit $select(rs.%Next(): rs.%Get("n"), 1: -1)
}

}
