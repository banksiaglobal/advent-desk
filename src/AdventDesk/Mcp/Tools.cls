/// The tools of the desk as the Model Context Protocol lists them (tools/list) and
/// calls them (tools/call), see AdventDesk.Mcp.Server.
///
/// The first twelve are the tools a question to the desk reads with
/// (AdventDesk.Ask.Tools, POST /ask): the same names, the same descriptions, the
/// same answers, so an assistant outside the desk sees what the model inside it
/// sees. The rest are of this class: more to read (the issues of SCO, the past
/// cases like an issue, the portfolio of decisions, the night shift, the stores),
/// and three that write into SCO Issue Management (log an issue, close one, write
/// down what a supplier promised).
///
/// Every tool answers with the body of an operation of the API, taken inside the
/// process, and a tool that writes does what the operation does, checks included.
/// ADVENT_DESK_MCP_READONLY=1 (or the application setting mcpReadOnly) leaves the
/// tools that write out: they are not listed and not called.
Class AdventDesk.Mcp.Tools
{

/// The longest answer of a tool, in characters. A longer one is an error that
/// asks for less: nothing is cut off.
Parameter MAXRESULT = 200000;

/// The tools of this class that write
Parameter WRITING = "log_issue,resolve_issue,record_supplier_promise";

/// 1: the desk only reads over MCP
ClassMethod ReadOnly() As %Boolean
{
    set value = $get(%AdventDeskMcpReadOnly, ##class(AdventDesk.Summary.Llm).Setting("ADVENT_DESK_MCP_READONLY", "mcpReadOnly"))
    quit ''$listfind($listbuild("1", "true", "yes", "on"), $zconvert($zstrip(value, "<>W"), "L"))
}

/// The tools as tools/list gives them: name, title, description, inputSchema,
/// annotations. Always in the same order.
ClassMethod List() As %DynamicArray
{
    set tools = []
    // What a question to the desk reads with
    set iterator = ##class(AdventDesk.Ask.Tools).Definitions().%GetIterator()
    while iterator.%GetNext(, .given) {
        do tools.%Push(..Shaped(given.name, ..Title(given.name), given.description, given.%Get("input_schema"), 0))
    }
    // More to read
    do tools.%Push(..Tool("issues", "The issues of SCO Issue Management as the Issues screen shows them, newest first: what each is about, its severity, where it came from (an issue KPI of SCO, a screen of the desk, a promise of a supplier), the record of SCO it belongs to and the recommendation of the analysis. Call it for questions about what is open or what SCO has raised.", {"status": {"type": "string", "enum": ["open", "closed", "all"], "description": "Which issues: open unless given"}}))
    do tools.%Push(..Tool("similar_cases", "Seen this before? The past cases most like one issue, found by IRIS Vector Search in the casebook of the warehouse and in the issues people closed: what happened, what was done and how it ended. An empty list when nothing is similar enough.", {"issue": {"type": "string", "description": "The id of the issue, as the tool issues gives it"}}, ["issue"]))
    do tools.%Push(..Tool("portfolio", "What to pay for tonight: which trucks are worth bringing in on time and which parts are worth a rush order, as one set under a budget. The set, what it costs, the revenue and the baskets it saves on average over the scenarios, what is left out and why, and the next step up. Without a budget: the set that leaves the most after its own cost.", {"budget": {"type": "number", "minimum": 0, "description": "Money to spend, in the currency of the answer. Leave it out for the best set whatever it costs"}}))
    do tools.%Push(..Tool("night_shift", "What the desk did by itself and what it prepared for a signature while nobody was there: the journal of a night with every action, its level (done by the desk, or waiting for a person) and what came of it.", {"night": {"type": "string", "description": "The night as YYYY-MM-DD. The night of today unless given"}}))
    do tools.%Push(..Tool("stores", "The deliveries to the stores: how many each store got and how many of them came after the committed date."))
    if ..ReadOnly() quit tools
    // What writes into SCO Issue Management
    do tools.%Push(..Tool("log_issue", "Logs an issue in SCO Issue Management, where the Issues screen, SCO Workbench and the SCO APIs show it. It writes for good: call it only when the user asks to log an issue. Answers with the issue as SCO keeps it; the recommendation of the analysis follows a moment later (see the tool issues).", {"title": {"type": "string", "description": "What the issue is about, in a sentence"}, "severity": {"type": "string", "enum": ["high", "medium", "low"]}, "source": {"type": "string", "enum": ["supplier", "expiry", "humidity", "basket", "manual"], "description": "What kind of issue it is. manual (a note of a person, no analysis) unless given"}, "impactedObjectType": {"type": "string", "description": "The kind of SCO record the issue is about, as Supplier, Product or SupplyShipment. Only together with impactedObjectId"}, "impactedObjectId": {"type": "string", "description": "The id of that record, as SUP-0001"}}, ["title", "severity"], 1))
    do tools.%Push(..Tool("resolve_issue", "Closes an issue in SCO Issue Management, with a comment on how it ended. It writes for good: call it only when the user asks to close that issue. Closing a closed issue changes nothing. Answers with the issue as it stands.", {"issue": {"type": "string", "description": "The id of the issue, as the tool issues gives it"}, "comment": {"type": "string", "description": "How it was resolved, in a sentence"}}, ["issue"], 1, 1))
    do tools.%Push(..Tool("record_supplier_promise", "Writes down what a supplier promised on the phone about one of its trucks on the road: the day the truck will be here. The promise goes into an issue of SCO Issue Management, and the desk checks the next day whether the truck came and counts the promise as kept or broken. It writes for good: call it only when the user says what was promised. A truck has one open promise at a time.", {"supplier": {"type": "string", "description": "The supplier: its id as SUP-0001, or its name or part of it as North Pole"}, "shipment": {"type": "string", "description": "The id of the truck, as supplier_call_sheet or inbound_shipments gives it"}, "promisedDate": {"type": "string", "description": "The day the supplier named, as YYYY-MM-DD: today or later"}, "note": {"type": "string", "description": "What was said, in a sentence or two"}}, ["supplier", "shipment", "promisedDate"], 1))
    quit tools
}

/// Is there such a tool now?
ClassMethod Known(name As %String) As %Boolean
{
    set found = 0, iterator = ..List().%GetIterator()
    while iterator.%GetNext(, .tool) {
        if tool.name = name set found = 1
    }
    quit found
}

/// Calls a tool. Returns its answer, or "" with error: what is wrong, in words
/// for the assistant. sources are the operations of the API the answer stands
/// for, as POST /ask shows them. Never throws.
ClassMethod Call(name As %String, arguments As %DynamicObject, Output error As %String, Output sources As %DynamicArray) As %DynamicObject
{
    set error = "", sources = [], result = ""
    try {
        do ##class(AdventDesk.Ask.Tools).Begin()
        if ..Own(name) {
            set result = ..Run(name, arguments, .error)
        } else {
            set result = ##class(AdventDesk.Ask.Tools).Read(name, arguments, .error)
        }
        if (error = "") && '$isobject(result) set error = "The desk has no answer for "_name_"."
        if (error = "") && ($length(result.%ToJSON()) > ..#MAXRESULT) set error = "The answer of "_name_" is too long to read at once. Ask for less: one supplier, one part, one basket or the open issues."
        if error = "" set sources = ##class(AdventDesk.Ask.Tools).Sources()
    } catch ex {
        set error = "The desk could not do that: "_$system.Status.GetOneErrorText(ex.AsStatus())
    }
    // What the tools noted is of this call and of no question that comes after it
    do ##class(AdventDesk.Ask.Tools).Begin()
    if error '= "" set result = ""
    quit result
}

/// Is it a tool of this class, and not one of AdventDesk.Ask.Tools?
ClassMethod Own(name As %String) As %Boolean [ Private ]
{
    quit ''$listfind($listbuild("issues", "similar_cases", "portfolio", "night_shift", "stores")_$listfromstring(..#WRITING), name)
}

/// A tool of this class
ClassMethod Run(name As %String, input As %DynamicObject, Output error As %String) As %DynamicObject [ Private ]
{
    set error = ""
    if name = "issues" {
        set status = $zconvert(..Text(input, "status"), "L")
        if status = "" set status = "open"
        if '$listfind($listbuild("open", "closed", "all"), status) set error = "status is open, closed or all."  quit ""
        do ##class(AdventDesk.Ask.Tools).Source("GET /issues", {"status": (status)})
        quit ##class(AdventDesk.API.Issues).ListBody(status)
    }
    if name = "similar_cases" {
        set id = ..Text(input, "issue")
        if id = "" set error = "similar_cases needs the id of an issue, as the tool issues gives it."  quit ""
        if '##class(AdventDesk.Issues.Similar).For(id, .cases) set error = "SCO has no issue '"_id_"'. Take the id of an issue from the tool issues."  quit ""
        do ##class(AdventDesk.Ask.Tools).Source("GET /issues/{id}/similar", {"id": (id)})
        quit {"cases": (cases)}
    }
    if name = "portfolio" {
        set budget = "", type = input.%GetTypeOf("budget"), most = ##class(AdventDesk.API.Portfolio).#MAXBUDGET
        if (type '= "unassigned") && (type '= "null") {
            if (type '= "number") || (input.budget < 0) || (input.budget > most) set error = "budget is an amount of money from 0 to "_$fnumber(most, ",")_"."  quit ""
            set budget = +$fnumber(input.budget, "", 2)
        }
        set sc = ##class(AdventDesk.Portfolio.Plan).Kept(.doc, .stale)
        if $$$ISERR(sc) set error = "The portfolio could not be counted: "_$system.Status.GetOneErrorText(sc)  quit ""
        set params = {}
        if budget '= "" do params.%Set("budget", budget, "number")
        do ##class(AdventDesk.Ask.Tools).Source("GET /portfolio", params)
        quit ##class(AdventDesk.API.Portfolio).Choice(doc, budget, stale)
    }
    if name = "night_shift" {
        set night = ..Text(input, "night")
        if (night '= "") && ((night '? 4N1"-"2N1"-"2N) || (##class(AdventDesk.Core.Dates).ToH(night) = "")) set error = "night is a date, YYYY-MM-DD."  quit ""
        set params = {}
        if night '= "" set params.night = night
        do ##class(AdventDesk.Ask.Tools).Source("GET /night", params)
        quit ##class(AdventDesk.Night.Shift).Body(night)
    }
    if name = "stores" {
        do ##class(AdventDesk.Ask.Tools).Source("GET /stores")
        quit ##class(AdventDesk.API.Stores).ListBody()
    }

    if ..ReadOnly() set error = "This desk only reads over MCP: "_name_" is switched off."  quit ""
    if name = "log_issue" {
        // An issue an assistant logs is a note of a person unless it says otherwise
        set request = {"title": (..Text(input, "title", ##class(AdventDesk.API.Issues).#TITLELENGTH + 1)), "severity": ($zconvert(..Text(input, "severity"), "L")), "source": ($zconvert(..Text(input, "source"), "L"))}
        if request.source = "" set request.source = "manual"
        if ..Text(input, "impactedObjectType") '= "" set request.impactedObjectType = ..Text(input, "impactedObjectType")
        if ..Text(input, "impactedObjectId") '= "" set request.impactedObjectId = ..Text(input, "impactedObjectId")
        set issue = ##class(AdventDesk.API.Issues).Log(request, .refusal)
        if '$isobject(issue) set error = $listget(refusal, 2)  quit ""
        do ##class(AdventDesk.Ask.Tools).Source("POST /issues")
        quit issue
    }
    if name = "resolve_issue" {
        set id = ..Text(input, "issue")
        if id = "" set error = "resolve_issue needs the id of an issue, as the tool issues gives it."  quit ""
        set issue = ##class(AdventDesk.API.Issues).Close(id, ..Text(input, "comment", 2000), .refusal)
        if '$isobject(issue) set error = $listget(refusal, 2)  quit ""
        do ##class(AdventDesk.Ask.Tools).Source("POST /issues/{id}/resolve", {"id": (id)})
        quit issue
    }
    if name = "record_supplier_promise" {
        if '##class(AdventDesk.Ask.Tools).Supplier(..Text(input, "supplier"), .supplier, .label, .error) quit ""
        set request = {"shipmentId": (..Text(input, "shipment")), "promisedDate": (..Text(input, "promisedDate"))}
        if ..Text(input, "note") '= "" set request.note = ..Text(input, "note", ##class(AdventDesk.API.Promises).#NOTELENGTH + 1)
        set promise = ##class(AdventDesk.API.Promises).Record(supplier, request, .refusal)
        if '$isobject(promise) set error = $listget(refusal, 2)  quit ""
        do ##class(AdventDesk.Ask.Tools).Source("POST /suppliers/{id}/promises", {"id": (supplier)})
        quit promise
    }
    set error = "No tool '"_name_"'."
    quit ""
}

/// A string argument of a tool, trimmed; "" when it is missing or not a string
ClassMethod Text(input As %DynamicObject, name As %String, longest As %Integer = 200) As %String [ Private ]
{
    if input.%GetTypeOf(name) '= "string" quit ""
    quit $extract($zstrip(input.%Get(name), "<>W"), 1, longest)
}

/// A tool of this class in the shape of the protocol
ClassMethod Tool(name As %String, description As %String, properties As %DynamicObject = "", required As %DynamicArray = "", writes As %Boolean = 0, again As %Boolean = 0) As %DynamicObject [ Private ]
{
    set schema = {"type": "object", "properties": ($select($isobject(properties): properties, 1: {})), "additionalProperties": false}
    if $isobject(required) set schema.required = required
    quit ..Shaped(name, ..Title(name), description, schema, writes, again)
}

/// name, title, description, inputSchema and what the protocol calls
/// annotations: whether the tool only reads, and for one that writes, that it
/// adds and does not destroy, and whether a second call with the same arguments
/// changes anything more (again = 1: it does not). No tool reaches outside the desk.
ClassMethod Shaped(name As %String, title As %String, description As %String, schema As %DynamicObject, writes As %Boolean, again As %Boolean = 0) As %DynamicObject [ Private ]
{
    set tool = {"name": (name), "title": (title), "description": (description), "inputSchema": (schema)}
    set notes = {"title": (title)}
    do notes.%Set("readOnlyHint", 'writes, "boolean")
    if writes {
        do notes.%Set("destructiveHint", 0, "boolean")
        do notes.%Set("idempotentHint", again, "boolean")
    }
    do notes.%Set("openWorldHint", 0, "boolean")
    set tool.annotations = notes
    quit tool
}

/// The name of a tool for a person
ClassMethod Title(name As %String) As %String [ Private ]
{
    set titles = {
        "today": "Today: the numbers of the morning and the to-do list",
        "suppliers": "Suppliers and their on-time record",
        "supplier_call_sheet": "The call sheet of a supplier",
        "shipment_delay": "What a late truck costs",
        "inbound_shipments": "Trucks on the road",
        "baskets": "Gift baskets at risk",
        "basket": "One gift basket",
        "items": "Parts in the warehouse",
        "lots": "Lots of a part and the lot to pack next",
        "alerts": "Alerts of the desk",
        "supplier_promises": "What a supplier promised",
        "humidity_forecast": "Humidity forecast for the dock",
        "issues": "Issues in SCO",
        "similar_cases": "Seen this before? Similar past cases",
        "portfolio": "What to pay for tonight",
        "night_shift": "The night shift of the desk",
        "stores": "Deliveries to the stores",
        "log_issue": "Log an issue in SCO",
        "resolve_issue": "Close an issue in SCO",
        "record_supplier_promise": "Write down a promise of a supplier"
    }
    quit $select(titles.%IsDefined(name): titles.%Get(name), 1: name)
}

}
