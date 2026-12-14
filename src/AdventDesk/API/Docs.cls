/// Interactive API documentation for a %CSP.REST dispatch class, with nothing to set up.
///
/// A dispatch class that extends this class instead of %CSP.REST answers three more
/// addresses, next to its own routes:
///
///   GET {base}/docs           the interactive page (Swagger UI) with "Try it out"
///   GET {base}/openapi.json   the OpenAPI description the page shows
///   GET {base}/openapi.yaml   the same in YAML
///
/// The description is built on every request from the routes of the class itself
/// (its UrlMap, with the maps it forwards to) and the signatures and comments of the
/// methods they call. A new route is in the documentation as soon as the class is
/// compiled. This is InterSystems Ideas DPI-I-767, "Automatically Expose Interactive
/// API Documentation" (https://ideas.intersystems.com/ideas/DPI-I-767).
///
/// A hand-written contract makes it richer. Where an operation of the contract has
/// the method and the path of a route, its summary, parameters, schemas and examples
/// are shown; a route the contract does not have is shown from its signature and
/// marked; an operation of the contract with no route is marked as not implemented.
/// The contract is OpenAPI 3 in JSON or YAML: the XData block OpenAPI of a class (as
/// in the .spec class of a spec-first REST application; the class next to this one
/// named "spec" is found by itself) or a file. See DOCSCONTRACT.
///
/// The three addresses are answered where the class would answer 404, so a route of
/// the class with the same address wins, OnPreDispatch has run, and the request is
/// authorized like every other request of the application. Nothing else changes.
///
/// YAML is read with Embedded Python (PyYAML); JSON needs nothing.
Class AdventDesk.API.Docs Extends %CSP.REST [ Abstract ]
{

/// 0 switches the three addresses off
Parameter DOCS As BOOLEAN = 1;

/// Title of the page when the contract has none. Empty: the name of the class.
Parameter DOCSTITLE;

/// Version of the API when the contract has none
Parameter DOCSVERSION = "1.0.0";

/// The hand-written contract: the name of a class with an XData block OpenAPI, or the
/// path of a .json, .yaml or .yml file. Empty: the class "spec" in the package of
/// the dispatch class when it has such a block, otherwise no contract. A class that
/// finds its contract at run time overrides DocsContractSource().
Parameter DOCSCONTRACT;

/// Where the page takes Swagger UI from (Apache License 2.0, not kept in this
/// repository): a folder with swagger-ui.css and swagger-ui-bundle.js. A site without
/// a way out to the internet names its own copy here and empties the two parameters
/// below. When the files cannot be loaded the page says so and lists the operations
/// as plain text.
Parameter DOCSUI = "https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.36.0";

/// Subresource integrity of the two files of DOCSUI: the browser refuses a file that
/// is not the one of this version
Parameter DOCSUICSS = "sha384-z/AtSaOHGn5MJ5auAHXUypohywlIWLBZo1jeGmhdpVIbCnFhxAH92cwdV41oyINc";

Parameter DOCSUIJS = "sha384-fUpRgC19yPykTqzdrUbdAg8NTiu16NEKf9U12J+IJWCg8/1mEI8f2+PEIz60Wyd+";

/// Where %CSP.REST would answer 404 because no route matched, the documentation
/// answers for its three addresses
ClassMethod ReportHttpStatusCode(pHttpStatus, pSC As %Status = {$$$OK}) As %Status
{
    if (+pHttpStatus = 404) && ..#DOCS && $isobject($get(%request)) && (%request.Method = "GET") {
        set kind = ..DocsAsked(.base, .class)
        if kind '= "" quit $classmethod(class, "DocsSend", kind, base)
    }
    quit ##super(pHttpStatus, pSC)
}

/// Which of the three the request asks for ("page", "json", "yaml"), "" for none.
/// base is the address of the API as the client wrote it, without the last slash.
/// class is the class whose documentation it is: this one, or a class this one
/// forwards to (Map Prefix="/sub" Forward=...), which answers at /sub/docs when it
/// extends AdventDesk.API.Docs as well.
ClassMethod DocsAsked(Output base As %String, Output class As %String) As %String
{
    set base = "", class = ""
    set app = %request.Application
    set url = $extract(%request.URL, $length(app), *)
    if (url '= "/") && ($extract(url, *) = "/") set url = $extract(url, 1, *-1)
    set kind = $case($piece(url, "/", *), "docs": "page", "openapi.json": "json", "openapi.yaml": "yaml", "openapi.yml": "yaml", : "")
    if kind = "" quit ""
    set prefix = $piece(url, "/", 1, *-1)
    set class = $select(prefix = "": $classname(), 1: ..DocsForwarded($classname(), prefix))
    if class = "" quit ""
    // A handler of the class may report its own 404: only an address without a route
    if ..DispatchMap(url, "GET") '= "" quit ""
    set base = $extract(app, 1, *-1)_prefix
    quit kind
}

/// The class that answers under a prefix of a dispatch class, through its maps and
/// theirs, when that class documents itself too; "" when there is none
ClassMethod DocsForwarded(class As %String, prefix As %String, depth As %Integer = 0) As %String
{
    if depth > 8 quit ""
    set found = ""
    do ..DocsUrlMap(class, .entries)
    for i = 1:1:+$get(entries) {
        set to = $get(entries(i, "Forward")), under = $get(entries(i, "Prefix"))
        if (entries(i, "kind") '= "Map") || (to = "") || (under = "") continue
        if under = prefix {
            try { set documented = $classmethod(to, "%Extends", "AdventDesk.API.Docs") && $parameter(to, "DOCS") } catch ex { set documented = 0 }
            if documented set found = to quit
        } elseif $extract(prefix, 1, $length(under) + 1) = (under_"/") {
            set found = ..DocsForwarded(to, $extract(prefix, $length(under) + 1, *), depth + 1)
            if found '= "" quit
        }
    }
    quit found
}

ClassMethod DocsSend(kind As %String, base As %String) As %Status
{
    set %response.CharSet = "utf-8"
    if kind = "page" {
        set %response.ContentType = "text/html"
        write ..DocsPage(base)
        quit $$$OK
    }
    set spec = ..DocsSpec(base)
    if kind = "json" {
        set %response.ContentType = "application/json"
        do spec.%ToJSON()
        quit $$$OK
    }
    set %response.ContentType = "application/yaml"
    set yaml = ##class(%Stream.TmpCharacter).%New()
    do ..DocsYaml(spec, yaml)
    do yaml.Rewind()
    do yaml.OutputToDevice()
    quit $$$OK
}

/// The page: the XData block DocsPage of the class (a subclass may bring its own)
/// with the address of the API and of Swagger UI filled in
ClassMethod DocsPage(base As %String = "") As %String
{
    set xdata = ##class(%Dictionary.CompiledXData).%OpenId($classname()_"||DocsPage")
    set html = xdata.Data.Read(1000000)
    set title = ..#DOCSTITLE
    if title = "" set title = $classname()
    set values("title") = $zconvert(title, "O", "HTML")
    set values("class") = $zconvert($classname(), "O", "HTML")
    set values("base") = $zconvert(base, "O", "JS")
    set values("ui") = $zconvert(..#DOCSUI, "O", "HTML")
    set values("css-sri") = $select(..#DOCSUICSS = "": "", 1: " integrity="""_..#DOCSUICSS_""" crossorigin=""anonymous""")
    set values("js-sri") = $select(..#DOCSUIJS = "": "", 1: " integrity="""_..#DOCSUIJS_""" crossorigin=""anonymous""")
    set name = ""
    for {
        set name = $order(values(name), 1, value)
        quit:name=""
        set html = $replace(html, "{{"_name_"}}", value)
    }
    quit html
}

/// The OpenAPI description of the class: its routes, with what the contract says
/// about each. base is the address the API answers at ("/api/myapp/v1").
ClassMethod DocsSpec(base As %String = "") As %DynamicObject
{
    set class = $classname()
    set contract = ..DocsContract(.label)
    set described = $isobject(contract)
    if 'described set contract = {}
    set verbs = $listbuild("get", "put", "post", "delete", "patch", "head", "options", "trace")

    set spec = {}
    set spec.openapi = $select(contract.openapi '= "": contract.openapi, 1: "3.0.3")
    set info = contract.info
    if '$isobject(info) {
        set info = {"title": ($select(..#DOCSTITLE '= "": ..#DOCSTITLE, 1: class)), "version": (..#DOCSVERSION)}
        set definition = ##class(%Dictionary.CompiledClass).%OpenId(class)
        if $isobject(definition) && (definition.Description '= "") set info.description = $replace(definition.Description, $char(13), "")
    }
    set spec.info = info
    set spec.servers = [{"url": ($select(base = "": "/", 1: base)), "description": "The server this page came from"}]
    if $isobject(contract.security) set spec.security = contract.security
    set tags = $select($isobject(contract.tags): contract.tags, 1: [])
    set spec.tags = tags

    // The operations of the contract by method and shape of the path: /lots/{id}
    // and /lots/{lot} are one address
    set contractPaths = $select($isobject(contract.paths): contract.paths, 1: {})
    set it = contractPaths.%GetIterator()
    while it.%GetNext(.path, .item) {
        if '$isobject(item) continue
        for i = 1:1:$listlength(verbs) {
            if $isobject(item.%Get($list(verbs, i))) set known($list(verbs, i), ..DocsShape(path)) = path
        }
    }

    set paths = {}
    set spec.paths = paths
    set (documented, routeCount) = 0
    set missing = [], unbuilt = []
    do ..DocsRoutes(class, "", .routes)
    for i = 1:1:+$get(routes) {
        set verb = routes(i, "verb"), path = routes(i, "path"), shape = ..DocsShape(path)
        if $data(done(verb, shape)) continue
        set done(verb, shape) = 1, routeCount = routeCount + 1
        set call = routes(i, "class")_":"_routes(i, "method")
        if $data(known(verb, shape), contractPath) {
            // Described: what the contract says, under the path as the contract writes it
            set path = contractPath, documented = documented + 1
            set operation = contractPaths.%Get(path).%Get(verb)
            do operation.%Set("x-docs", {"route": (call), "contract": true})
        } else {
            set operation = ..DocsOperation(verb, path, routes(i, "class"), routes(i, "method"), routes(i, "params"), described)
            do operation.%Set("x-docs", {"route": (call), "contract": false})
            if described do missing.%Push($zconvert(verb, "U")_" "_path)
        }
        do ..DocsPathItem(paths, path, contractPaths.%Get(path), verbs).%Set(verb, operation)
    }

    // In the contract and not in the UrlMap: shown, and marked as not implemented
    set it = contractPaths.%GetIterator()
    while it.%GetNext(.path, .item) {
        if '$isobject(item) continue
        // A path with servers of its own is answered by another application: it is
        // shown as the contract has it, at the address of that application on this
        // server, and no route of this class is looked for
        if $isobject(item.servers) && (item.servers.%Size() > 0) {
            set servers = item.servers.%GetIterator()
            while servers.%GetNext(, .server) {
                if $isobject(server) && (server.url [ "://") set server.url = "/"_$piece(server.url, "/", 4, *), server.description = "The server this page came from"
            }
            for i = 1:1:$listlength(verbs) {
                set operation = item.%Get($list(verbs, i))
                if $isobject(operation) do operation.%Set("x-docs", {"route": null, "contract": true, "elsewhere": true})
            }
            do paths.%Set(path, item)
            continue
        }
        for i = 1:1:$listlength(verbs) {
            set verb = $list(verbs, i), operation = item.%Get(verb)
            if '$isobject(operation) || $data(done(verb, ..DocsShape(path))) continue
            set operation.summary = "Not implemented: "_operation.summary
            set operation.description = "**In the contract, but the class has no route for it.** A request gets 404."_$select(operation.description = "": "", 1: $char(10, 10)_operation.description)
            if '$isobject(operation.tags) set operation.tags = []
            do operation.tags.%Push("In the contract, not implemented")
            do operation.%Set("x-docs", {"route": null, "contract": true})
            do unbuilt.%Push($zconvert(verb, "U")_" "_path)
            do ..DocsPathItem(paths, path, item, verbs).%Set(verb, operation)
        }
    }

    // The three addresses of the documentation itself
    do ..DocsOwn(paths)
    if missing.%Size() do tags.%Push({"name": "Not in the contract", "description": "Routes of the class that the contract does not describe. They are shown from the UrlMap and the signature of the method alone."})
    if unbuilt.%Size() do tags.%Push({"name": "In the contract, not implemented", "description": "Operations the contract describes and the class has no route for."})
    do tags.%Push({"name": "API documentation", "description": "This page and the description behind it, built from the routes of the class on every request."})

    set components = $select($isobject(contract.components): contract.components, 1: {})
    // Without a contract the description names the sign-in the request itself came with
    if '$isobject(spec.security) && '$isobject(components.securitySchemes) && $isobject($get(%request)) {
        set scheme = $zconvert($piece(%request.GetCgiEnv("HTTP_AUTHORIZATION"), " "), "L")
        if (scheme = "basic") || (scheme = "bearer") {
            set components.securitySchemes = {}
            do components.securitySchemes.%Set(scheme_"Auth", {"type": "http", "scheme": (scheme)})
            set spec.security = [{}]
            do spec.security.%Get(0).%Set(scheme_"Auth", [])
        }
    }
    if components.%Size() set spec.components = components

    set facts = {"class": (class), "generatedAt": ($translate($zdatetime($ztimestamp, 3, 1), " ", "T")_"Z")}
    do facts.%Set("contract", $select(described: label, 1: ""), $select(described: "string", 1: "null"))
    set facts.routes = routeCount, facts.described = documented
    set facts.notInContract = missing, facts.notImplemented = unbuilt
    do spec.%Set("x-docs", facts)
    quit spec
}

/// The path item of the description for a path, made on first use with the fields
/// the contract has for the path as a whole (its parameters, its description)
ClassMethod DocsPathItem(paths As %DynamicObject, path As %String, source As %DynamicObject, verbs As %List) As %DynamicObject
{
    set item = paths.%Get(path)
    if $isobject(item) quit item
    set item = {}
    do paths.%Set(path, item)
    if $isobject(source) {
        set it = source.%GetIterator()
        while it.%GetNext(.key, .value, .type) {
            if $listfind(verbs, key) continue
            if $isobject(value) { do item.%Set(key, value) } else { do item.%Set(key, value, type) }
        }
    }
    quit item
}

/// An operation the contract does not describe, from what the class says about it:
/// the parameters in the address with the types of the method's arguments, and the
/// comment of the method
ClassMethod DocsOperation(verb As %String, path As %String, class As %String, method As %String, params As %List, described As %Boolean) As %DynamicObject
{
    set operation = {}
    set comment = "", formal = ""
    set definition = ##class(%Dictionary.CompiledMethod).%OpenId(class_"||"_method)
    if $isobject(definition) set comment = $zstrip($replace(definition.Description, $char(13), ""), "<>W"), formal = definition.FormalSpecParsed
    set segment = $piece(path, "/", 2)
    if described {
        set operation.tags = ["Not in the contract"]
    } elseif (segment '= "") && ($extract(segment) '= "{") {
        set operation.tags = [(segment)]
    }
    // The first sentence of the comment is the summary
    set first = $piece($piece(comment, $char(10)), ". ")
    set operation.summary = $select(first '= "": $zstrip(first, ">", "."), 1: $zconvert(verb, "U")_" "_path)
    set text = $select(described: "**Not described in the API contract.** ", 1: "")_"Shown from the route in the UrlMap and the signature of `"_class_":"_method_"`."
    if comment '= "" set text = text_$char(10, 10)_comment
    set operation.description = text
    set operation.operationId = $translate(class_"."_method, ".%", "__")_$select(verb = "get": "", 1: "_"_verb)
    if $listlength(params) {
        set operation.parameters = []
        for i = 1:1:$listlength(params) {
            set type = $listget($listget(formal, i), 2)
            set schema = {"type": ($case(type, "%Integer": "integer", "%Library.Integer": "integer", "%BigInt": "integer", "%Library.BigInt": "integer", "%Boolean": "boolean", "%Library.Boolean": "boolean", "%Numeric": "number", "%Library.Numeric": "number", "%Double": "number", "%Library.Double": "number", "%Decimal": "number", "%Library.Decimal": "number", : "string"))}
            do operation.parameters.%Push({"name": ($list(params, i)), "in": "path", "required": true, "schema": (schema)})
        }
    }
    if $listfind($listbuild("post", "put", "patch"), verb) {
        set operation.requestBody = {"content": {"application/json": {"schema": {"type": "object"}}}}
    }
    set operation.responses = {"default": {"description": ($select(described: "Not described in the contract", 1: "The answer of the method"))}}
    quit operation
}

/// The three addresses of the documentation, unless the class describes them itself
ClassMethod DocsOwn(paths As %DynamicObject)
{
    for kind = "docs", "openapi.json", "openapi.yaml" {
        if $isobject(paths.%Get("/"_kind)) continue
        set type = $case(kind, "docs": "text/html", "openapi.json": "application/json", : "application/yaml")
        set summary = $case(kind, "docs": "This page: the interactive documentation of the API", "openapi.json": "The OpenAPI description of the API, as JSON", : "The OpenAPI description of the API, as YAML")
        set operation = {
            "tags": ["API documentation"],
            "summary": (summary),
            "description": ("Built on every request from the routes of `"_$classname()_"` (its UrlMap) and, where the hand-written contract has the operation, from the contract. A new route is here as soon as the class is compiled."),
            "operationId": ($case(kind, "docs": "getDocs", "openapi.json": "getOpenApiJson", : "getOpenApiYaml")),
            "responses": {"200": {"description": ($case(kind, "docs": "The page", : "OpenAPI 3")), "content": {}}}
        }
        do operation.responses.%Get("200").content.%Set(type, {"schema": {"type": ($select(kind = "openapi.json": "object", 1: "string"))}})
        do operation.%Set("x-docs", {"route": ($classname()_":DocsSend"), "contract": false, "builtIn": true})
        do paths.%Set("/"_kind, {"get": (operation)})
    }
}

/// /lots/{id} and /lots/{lot} are the same address: the names of the parameters
/// are left out
ClassMethod DocsShape(path As %String) As %String
{
    set shape = ""
    for i = 1:1:$length(path, "/") {
        set segment = $piece(path, "/", i)
        if ($extract(segment) = "{") && ($extract(segment, *) = "}") set segment = "{}"
        set shape = shape_$select(i > 1: "/", 1: "")_segment
    }
    quit shape
}

/// The routes of a dispatch class in the order of its UrlMap, with those of the
/// classes it forwards to: routes(n, "verb" | "path" | "class" | "method" | "params").
/// The path is written as OpenAPI writes it: /lots/:id is /lots/{id}.
ClassMethod DocsRoutes(class As %String, prefix As %String = "", ByRef routes, depth As %Integer = 0)
{
    set routes = +$get(routes)
    if depth > 8 quit
    do ..DocsUrlMap(class, .entries)
    for i = 1:1:+$get(entries) {
        if entries(i, "kind") = "Map" {
            if $get(entries(i, "Forward")) '= "" do ..DocsRoutes(entries(i, "Forward"), prefix_$get(entries(i, "Prefix")), .routes, depth + 1)
            continue
        }
        set url = $get(entries(i, "Url")), call = $get(entries(i, "Call"))
        if (url = "") || (call = "") continue
        set path = "", params = ""
        for j = 2:1:$length(url, "/") {
            set segment = $piece(url, "/", j)
            if $extract(segment) = ":" {
                set params = params_$listbuild($extract(segment, 2, *))
                set segment = "{"_$extract(segment, 2, *)_"}"
            }
            set path = path_"/"_segment
        }
        if path = "" set path = "/"
        set methods = $translate($get(entries(i, "Method"), "GET"), " ")
        for j = 1:1:$length(methods, ",") {
            set verb = $zconvert($piece(methods, ",", j), "L")
            if verb = "" continue
            set routes = routes + 1
            set routes(routes, "verb") = verb
            set routes(routes, "path") = prefix_path
            set routes(routes, "class") = $select(call [ ":": $piece(call, ":"), 1: class)
            set routes(routes, "method") = $select(call [ ":": $piece(call, ":", 2), 1: call)
            set routes(routes, "params") = params
        }
    }
}

/// The Route and Map elements of the UrlMap of a class, in order, with their attributes
ClassMethod DocsUrlMap(class As %String, ByRef entries)
{
    kill entries
    set entries = 0
    set xdata = ##class(%Dictionary.CompiledXData).%OpenId(class_"||UrlMap")
    if '$isobject(xdata) quit
    set sc = ##class(%XML.TextReader).ParseStream(xdata.Data, .reader)
    if $$$ISERR(sc) quit
    while reader.Read() {
        if (reader.NodeType '= "element") || '$listfind($listbuild("Route", "Map"), reader.Name) continue
        set entries = entries + 1, entries(entries, "kind") = reader.Name
        for name = "Url", "Method", "Call", "Prefix", "Forward" {
            if reader.MoveToAttributeName(name) set entries(entries, name) = reader.Value
        }
        do reader.MoveToElement()
    }
}

/// Where the contract is: see DOCSCONTRACT
ClassMethod DocsContractSource() As %String
{
    if ..#DOCSCONTRACT '= "" quit ..#DOCSCONTRACT
    set spec = $piece($classname(), ".", 1, *-1)_".spec"
    quit $select(##class(%Dictionary.CompiledXData).%ExistsId(spec_"||OpenAPI"): spec, 1: "")
}

/// The contract as an object, "" when there is none or it cannot be read.
/// label says where it came from, or why it could not be read.
ClassMethod DocsContract(Output label As %String) As %DynamicObject
{
    set label = "", contract = ""
    set source = ..DocsContractSource()
    if source = "" quit ""
    try {
        if ##class(%File).Exists(source) && '##class(%File).DirectoryExists(source) {
            set label = ##class(%File).GetFilename(source)
            set signature = ##class(%File).GetFileDateModified(source)_"/"_##class(%File).GetFileSize(source)
            set contract = ..DocsCached(source, signature)
            if '$isobject(contract) {
                set file = ##class(%Stream.FileCharacter).%New()
                set file.TranslateTable = "UTF8"
                $$$ThrowOnError(file.LinkToFile(source))
                set contract = ..DocsParse(file, source, signature)
            }
        } elseif ##class(%Dictionary.CompiledXData).%ExistsId(source_"||OpenAPI") {
            set label = source
            set xdata = ##class(%Dictionary.CompiledXData).%OpenId(source_"||OpenAPI")
            set signature = "xdata/"_xdata.Data.Size_"/"_$zcrc(xdata.Data.Read(3000000), 7)
            do xdata.Data.Rewind()
            set contract = ..DocsCached(source, signature)
            if '$isobject(contract) set contract = ..DocsParse(xdata.Data, source, signature)
        } else {
            set label = source_" (not found)"
        }
    } catch ex {
        set contract = "", label = label_" (not readable: "_$system.Status.GetOneErrorText(ex.AsStatus())_")"
    }
    quit $select($isobject(contract) && contract.%IsA("%DynamicObject"): contract, 1: "")
}

/// JSON as it is, YAML through Embedded Python. A contract that was YAML is kept as
/// JSON until its source changes, because reading a long YAML file takes a second.
ClassMethod DocsParse(text As %Stream.Object, source As %String, signature As %String) As %DynamicObject
{
    set start = $zstrip(text.Read(200), "<W")
    do text.Rewind()
    if $extract(start) = "{" quit {}.%FromJSON(text)
    set json = ..DocsYamlToJson(text.Read(3000000))
    set contract = {}.%FromJSON(json)
    do json.Rewind()
    lock +^IRIS.Temp.AdventDesk.Docs(source):2
    if $test {
        kill ^IRIS.Temp.AdventDesk.Docs(source)
        while 'json.AtEnd {
            set ^IRIS.Temp.AdventDesk.Docs(source, $increment(n)) = json.Read(30000)
        }
        set ^IRIS.Temp.AdventDesk.Docs(source) = signature
        lock -^IRIS.Temp.AdventDesk.Docs(source)
    }
    quit contract
}

ClassMethod DocsCached(source As %String, signature As %String) As %DynamicObject
{
    if $get(^IRIS.Temp.AdventDesk.Docs(source)) '= signature quit ""
    set json = ##class(%Stream.TmpCharacter).%New()
    set n = ""
    for {
        set n = $order(^IRIS.Temp.AdventDesk.Docs(source, n), 1, part)
        quit:n=""
        do json.Write(part)
    }
    // Another process may be writing the contract anew at this moment
    try { set contract = {}.%FromJSON(json) } catch ex { set contract = "" }
    quit contract
}

/// YAML to JSON, read as YAML 1.2 reads it (the "core schema", which is how the
/// tools of the JavaScript world read a contract): a date stays text, and so do
/// "no", "on" and "07:30", which the default of PyYAML would turn into something else
ClassMethod DocsYamlToJson(text As %String) As %Stream.Object [ Language = python ]
{
    import json
    import re
    import iris
    import yaml

    class Core(yaml.SafeLoader):
        pass

    Core.yaml_implicit_resolvers = {}
    Core.add_implicit_resolver('tag:yaml.org,2002:null', re.compile(r'^(?:~|null|Null|NULL|)$'), ['~', 'n', 'N', ''])
    Core.add_implicit_resolver('tag:yaml.org,2002:bool', re.compile(r'^(?:true|True|TRUE|false|False|FALSE)$'), list('tTfF'))
    Core.add_implicit_resolver('tag:yaml.org,2002:int', re.compile(r'^(?:[-+]?[0-9]+|0o[0-7]+|0x[0-9a-fA-F]+)$'), list('-+0123456789'))
    Core.add_implicit_resolver('tag:yaml.org,2002:float', re.compile(r'^[-+]?(?:\.[0-9]+|[0-9]+(?:\.[0-9]*)?)(?:[eE][-+]?[0-9]+)?$'), list('-+0123456789.'))
    Core.add_implicit_resolver('tag:yaml.org,2002:merge', re.compile(r'^(?:<<)$'), ['<'])

    def whole(loader, node):
        value = loader.construct_scalar(node)
        if value.startswith('0o'):
            return int(value[2:], 8)
        if value.startswith('0x'):
            return int(value[2:], 16)
        return int(value)

    Core.add_constructor('tag:yaml.org,2002:int', whole)
    Core.add_constructor('tag:yaml.org,2002:float', lambda loader, node: float(loader.construct_scalar(node)))

    result = json.dumps(yaml.load(text, Loader=Core), ensure_ascii=False)
    stream = iris.cls('%Stream.TmpCharacter')._New()
    for start in range(0, len(result), 30000):
        stream.Write(result[start:start + 30000])
    stream.Rewind()
    return stream
}

/// A description as YAML, written to a stream. Needs no Python.
ClassMethod DocsYaml(node As %DynamicAbstractObject, out As %Stream.Object, indent As %Integer = 0, lead As %String = "")
{
    set out.LineTerminator = $char(10)
    set list = node.%IsA("%DynamicArray"), first = 1
    set it = node.%GetIterator()
    while it.%GetNext(.key, .value, .type) {
        // The first line of a mapping that is an item of a list starts with its dash
        set start = $select(first && (lead '= ""): lead, 1: $justify("", indent))
        set first = 0
        set start = start_$select(list: "-", 1: ..DocsYamlText(key)_":")
        if (type = "object") || (type = "array") {
            if value.%Size() = 0 {
                do out.WriteLine(start_" "_$select(type = "object": "{}", 1: "[]"))
            } elseif list {
                do ..DocsYaml(value, out, indent + 2, start_" ")
            } else {
                do out.WriteLine(start)
                do ..DocsYaml(value, out, indent + 2)
            }
        } elseif type = "null" {
            do out.WriteLine(start_" null")
        } elseif type = "boolean" {
            do out.WriteLine(start_" "_$select(value: "true", 1: "false"))
        } elseif type = "number" {
            // ObjectScript writes 0.5 as .5
            if $extract(value) = "." set value = "0"_value
            if $extract(value, 1, 2) = "-." set value = "-0"_$extract(value, 2, *)
            do out.WriteLine(start_" "_value)
        } else {
            do out.WriteLine(start_" "_..DocsYamlText(value, indent + 2))
        }
    }
}

/// A string as YAML writes it: as it is when nothing in it can be misread, as a
/// block (when blockIndent is given) when it has lines, otherwise in double quotes
/// with the escapes of JSON, which YAML reads the same way
ClassMethod DocsYamlText(text As %String, blockIndent As %Integer = "") As %String
{
    if text = "" quit """"""
    if (text [ $char(10)) && (blockIndent '= "") && '$locate(text, "[\x00-\x09\x0B-\x1F\x7F]") && ($extract(text) '= " ") && ($extract(text) '= $char(10)) && ($extract(text, *-1, *) '= $char(10, 10)) {
        set keep = $extract(text, *) = $char(10)
        if keep set text = $extract(text, 1, *-1)
        set block = "|"_$select(keep: "", 1: "-")
        for i = 1:1:$length(text, $char(10)) {
            set line = $piece(text, $char(10), i)
            set block = block_$char(10)_$select(line = "": "", 1: $justify("", blockIndent)_line)
        }
        quit block
    }
    set plain = $match(text, "[A-Za-z_/$][A-Za-z0-9_./$(){} -]*") && ($extract(text, *) '= " ") && (text '[ " -") && (text '[ "- ")
    if plain && $listfind($listbuild("true", "false", "null", "yes", "no", "on", "off", "y", "n"), $zconvert(text, "L")) set plain = 0
    quit $select(plain: text, 1: """"_$zconvert(text, "O", "JSON")_"""")
}

/// The page. It takes the description from openapi.json and hands it to Swagger UI.
/// "Try it out" calls the API the page came from, with the account the page itself
/// was asked with: the one of the browser, or the one typed into the form of the
/// page when the API answers 401 (kept for the browser tab only).
XData DocsPage [ MimeType = text/html ]
{
  <!doctype html>
  <html lang="en">
  <head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{{title}}</title>
  <link rel="stylesheet" href="{{ui}}/swagger-ui.css"{{css-sri}}>
  <style>
    body { margin: 0; background: #fafafa; font-family: system-ui, -apple-system, "Segoe UI", sans-serif; color: #1f2933; }
    #docs-bar { position: sticky; top: 0; z-index: 10; background: #14323f; color: #e8f0f2; padding: 10px 20px; font-size: 14px; line-height: 1.5; display: flex; flex-wrap: wrap; gap: 6px 18px; align-items: baseline; }
    #docs-bar code { color: #fff; background: rgba(255,255,255,.12); padding: 1px 5px; border-radius: 3px; }
    #docs-bar .spacer { flex: 1; }
    #docs-bar button { font: inherit; color: #14323f; background: #e8f0f2; border: 0; border-radius: 3px; padding: 3px 10px; cursor: pointer; }
    #docs-bar .warn { color: #ffd479; }
    #docs-note, #docs-signin { max-width: 640px; margin: 28px auto; padding: 18px 22px; background: #fff; border: 1px solid #d5dde1; border-radius: 6px; font-size: 15px; line-height: 1.5; }
    #docs-signin label { display: block; margin: 10px 0 4px; }
    #docs-signin input { font: inherit; padding: 6px 8px; width: 100%; box-sizing: border-box; border: 1px solid #9fb0b8; border-radius: 3px; }
    #docs-signin button { font: inherit; margin-top: 14px; padding: 7px 16px; color: #fff; background: #14323f; border: 0; border-radius: 3px; cursor: pointer; }
    #docs-signin .wrong { color: #b3261e; }
    #docs-plain { max-width: 960px; margin: 0 auto 40px; padding: 0 22px; font-size: 15px; }
    #docs-plain h2 { font-size: 17px; margin: 26px 0 8px; }
    #docs-plain li { margin: 4px 0; list-style: none; }
    #docs-plain .verb { display: inline-block; min-width: 54px; font-weight: 700; font-size: 12px; }
    #docs-plain .mark { color: #9a5b00; font-size: 13px; }
  </style>
  </head>
  <body>
  <div id="docs-bar"><span>Reading the routes of <code>{{class}}</code> ...</span></div>
  <div id="docs-note" hidden></div>
  <form id="docs-signin" hidden>
    <strong>The API asks for an account</strong>
    <div id="docs-signin-why">The documentation is part of the API and is read with the same account.</div>
    <label for="docs-user">User</label><input id="docs-user" autocomplete="username" required>
    <label for="docs-password">Password</label><input id="docs-password" type="password" autocomplete="current-password" required>
    <button type="submit">Sign in</button>
  </form>
  <div id="swagger-ui"></div>
  <div id="docs-plain" hidden></div>
  <script src="{{ui}}/swagger-ui-bundle.js"{{js-sri}}></script>
  <script>
  (function () {
    var base = '{{base}}';
    var uiSource = '{{ui}}';
    var KEY = 'api-docs:auth:' + base;
    var token = sessionStorage.getItem(KEY) || '';
    var $ = function (id) { return document.getElementById(id); };

    function headers() { return token ? { Authorization: 'Basic ' + token } : {}; }

    function text(tag, value, className) {
      var node = document.createElement(tag);
      node.textContent = value;
      if (className) node.className = className;
      return node;
    }

    function load() {
      fetch(base + '/openapi.json', { headers: headers(), credentials: 'same-origin' }).then(function (answer) {
        if (answer.status === 401 || answer.status === 403) { signIn(token !== ''); return; }
        if (!answer.ok) throw new Error('openapi.json answered ' + answer.status);
        return answer.json().then(show);
      }).catch(function (error) { note('The description of the API could not be read: ' + error.message); });
    }

    function signIn(wrong) {
      token = '';
      sessionStorage.removeItem(KEY);
      $('docs-signin').hidden = false;
      if (wrong) {
        $('docs-signin-why').textContent = 'That account was not accepted.';
        $('docs-signin-why').className = 'wrong';
      }
      $('docs-user').focus();
    }

    $('docs-signin').addEventListener('submit', function (event) {
      event.preventDefault();
      var bytes = new TextEncoder().encode($('docs-user').value + ':' + $('docs-password').value);
      token = btoa(String.fromCharCode.apply(null, bytes));
      sessionStorage.setItem(KEY, token);
      $('docs-signin').hidden = true;
      $('docs-password').value = '';
      load();
    });

    function note(message) {
      $('docs-note').textContent = message;
      $('docs-note').hidden = false;
    }

    function download(name) {
      fetch(base + '/' + name, { headers: headers(), credentials: 'same-origin' }).then(function (answer) {
        return answer.blob();
      }).then(function (blob) {
        var link = document.createElement('a');
        link.href = URL.createObjectURL(blob);
        link.download = name;
        link.click();
      });
    }

    function bar(spec) {
      var facts = spec['x-docs'] || {};
      var box = $('docs-bar');
      box.textContent = '';
      var line = document.createElement('span');
      line.append('Built just now from the routes of ', text('code', facts.class || ''), ': ' + facts.routes + ' routes');
      if (facts.contract) {
        line.append(', ' + facts.described + ' described by the contract ', text('code', facts.contract));
      }
      box.append(line);
      var missing = (facts.notInContract || []).length, unbuilt = (facts.notImplemented || []).length;
      if (missing) box.append(text('span', missing + ' not in the contract', 'warn'));
      if (unbuilt) box.append(text('span', unbuilt + ' in the contract and not implemented', 'warn'));
      box.append(text('span', '', 'spacer'));
      ['openapi.json', 'openapi.yaml'].forEach(function (name) {
        var button = text('button', name);
        button.type = 'button';
        button.addEventListener('click', function () { download(name); });
        box.append(button);
      });
    }

    function account() {
      try {
        var bytes = Uint8Array.from(atob(token), function (c) { return c.charCodeAt(0); });
        var pair = new TextDecoder().decode(bytes);
        var at = pair.indexOf(':');
        return at < 0 ? null : [pair.slice(0, at), pair.slice(at + 1)];
      } catch (error) { return null; }
    }

    function show(spec) {
      bar(spec);
      if (!window.SwaggerUIBundle) {
        note('The interactive page needs Swagger UI, and it could not be loaded from ' + uiSource +
          ' (no way out to the internet?). The operations are listed below as plain text, ' +
          'and the full description is in openapi.json and openapi.yaml.');
        plain(spec);
        return;
      }
      var ui = window.SwaggerUIBundle({
        spec: spec,
        dom_id: '#swagger-ui',
        deepLinking: true,
        displayRequestDuration: true,
        defaultModelsExpandDepth: 0,
        // A request to this API carries the account the page was read with
        requestInterceptor: function (request) {
          var same = new URL(request.url, location.href).origin === location.origin;
          if (token && same && !request.headers.Authorization) request.headers.Authorization = 'Basic ' + token;
          return request;
        },
        onComplete: function () {
          var schemes = (spec.components || {}).securitySchemes || {};
          var pair = token ? account() : null;
          if (!pair) return;
          Object.keys(schemes).forEach(function (name) {
            if (schemes[name].type === 'http' && String(schemes[name].scheme).toLowerCase() === 'basic') {
              ui.preauthorizeBasic(name, pair[0], pair[1]);
            }
          });
        }
      });
    }

    function plain(spec) {
      var groups = {}, order = [];
      Object.keys(spec.paths || {}).forEach(function (path) {
        Object.keys(spec.paths[path]).forEach(function (verb) {
          var operation = spec.paths[path][verb];
          if (!operation || typeof operation !== 'object' || !operation.responses) return;
          (operation.tags && operation.tags.length ? operation.tags : ['Other']).forEach(function (tag) {
            if (!groups[tag]) { groups[tag] = []; order.push(tag); }
            groups[tag].push([verb.toUpperCase(), path, operation.summary || '']);
          });
        });
      });
      var box = $('docs-plain');
      order.forEach(function (tag) {
        box.append(text('h2', tag));
        var list = document.createElement('ul');
        groups[tag].forEach(function (row) {
          var item = document.createElement('li');
          item.append(text('span', row[0], 'verb'), text('code', row[1]), ' ' + row[2]);
          list.append(item);
        });
        box.append(list);
      });
      box.hidden = false;
    }

    load();
  })();
  </script>
  </body>
  </html>
}

}
