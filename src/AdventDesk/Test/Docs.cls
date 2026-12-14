/// The documentation an API gets by extending AdventDesk.API.Docs: it follows the
/// routes of the class, takes what the contract says about them, and marks where
/// the two differ. For Advent Desk itself they must not differ at all.
Class AdventDesk.Test.Docs Extends %UnitTest.TestCase
{

/// The UrlMap of the Advent Desk API and its contract, api/openapi.yaml, name the
/// same operations: every route is described and every described operation is built
Method TestDeskRoutesAndContractAgree()
{
    if ##class(AdventDesk.Config).Get("contract") = "" {
        do $$$AssertSkipped("This server has no api/openapi.yaml (installed without the repository folder)")
        quit
    }
    set spec = ##class(AdventDesk.API.Dispatch).DocsSpec("/api/advent-desk/v1")
    set facts = spec.%Get("x-docs")
    do $$$AssertEquals(facts.contract, "openapi.yaml", "The contract was read: "_facts.contract)
    do $$$AssertEquals(facts.notInContract.%ToJSON(), "[]", "Every route of the UrlMap is in the contract: "_facts.notInContract.%ToJSON())
    do $$$AssertEquals(facts.notImplemented.%ToJSON(), "[]", "Every operation of the contract has a route: "_facts.notImplemented.%ToJSON())
    do $$$AssertTrue(facts.routes > 30, facts.routes_" routes")
    do $$$AssertEquals(facts.described, facts.routes, "All of them described")
    do $$$AssertEquals(spec.info.title, "Advent Desk API", "The title of the contract")
    do $$$AssertEquals(spec.servers.%Get(0).url, "/api/advent-desk/v1", "The server is the address the API answers at")
    // What the contract says about an operation is shown as it is
    set delay = spec.paths.%Get("/shipments/{id}/delay").get
    do $$$AssertEquals(delay.operationId, "getShipmentDelay", "The operation of the contract")
    do $$$AssertEquals(delay.%Get("x-docs").route, "AdventDesk.API.Shipments:Delay", "With the method that answers it")
    do $$$AssertTrue($isobject(spec.components.schemas.Meta), "The schemas of the contract")
    do $$$AssertTrue($isobject(spec.paths.%Get("/docs").get), "The documentation describes its own addresses")
}

/// A route is in the documentation because it is in the UrlMap: described by the
/// contract, or from its signature when the contract does not have it
Method TestRoutesFollowTheUrlMap()
{
    set spec = ##class(AdventDesk.Test.DocsSample).DocsSpec("/api/sample")
    set facts = spec.%Get("x-docs")
    do $$$AssertEquals(facts.routes, 5, "Five routes, two of them of the class it forwards to")
    do $$$AssertEquals(facts.described, 2, "Two in the contract")
    do $$$AssertEquals(facts.notInContract.%ToJSON(), "[""POST /things/{id}/notes"",""GET /sub/ping/{word}"",""PUT /sub/""]", "The routes the contract does not have")
    do $$$AssertEquals(facts.notImplemented.%ToJSON(), "[""DELETE /things/{thingId}""]", "The operation without a route")
    do $$$AssertEquals(spec.info.version, "2.1.0", "Title and version of the contract")

    set list = spec.paths.%Get("/things").get
    do $$$AssertEquals(list.summary, "Every thing", "Described: the summary of the contract")
    do $$$AssertEquals(list.responses.%Get("200").content.%Get("application/json").example.%Get(0).name, "sleigh", "and its example")
    do $$$AssertEquals(list.%Get("x-docs").route, "AdventDesk.Test.DocsSample:List", "and the method of the route")

    // /things/:id of the UrlMap is /things/{thingId} of the contract
    set item = spec.paths.%Get("/things/{thingId}")
    do $$$AssertTrue($isobject(item), "One address, whatever the parameter is called")
    do $$$AssertEquals(item.get.summary, "One thing", "Described under the path of the contract")
    do $$$AssertEquals(item.parameters.%Get(0).name, "thingId", "with the parameters the contract gives the path")
    do $$$AssertEquals(spec.paths.%Get("/things/{id}"), "", "and not twice")

    set note = spec.paths.%Get("/things/{id}/notes").post
    do $$$AssertEquals(note.tags.%Get(0), "Not in the contract", "Not described: marked")
    do $$$AssertEquals(note.summary, "Adds a note to a thing", "The summary is the first sentence of the method's comment")
    do $$$AssertTrue(note.description [ "Not described in the API contract", "and the description says so")
    do $$$AssertEquals(note.parameters.%Get(0).name, "id", "The parameter of the address")
    do $$$AssertEquals(note.parameters.%Get(0).schema.type, "integer", "with the type of the method's argument")
    do $$$AssertTrue($isobject(note.requestBody), "A POST takes a body")
    do $$$AssertEquals(note.%Get("x-docs").contract, 0, "x-docs.contract is false")

    set gone = item.delete
    do $$$AssertEquals(gone.summary, "Not implemented: Throw a thing away", "In the contract without a route: marked")
    do $$$AssertEquals(gone.tags.%Get(1), "In the contract, not implemented", "and listed apart")
    do $$$AssertEquals(gone.%Get("x-docs").%GetTypeOf("route"), "null", "No method answers it")

    do $$$AssertEquals(spec.paths.%Get("/sub/ping/{word}").get.summary, "Answers with the word it was sent", "A forwarded route, under its prefix")
    do $$$AssertEquals(spec.paths.%Get("/sub/").put.%Get("x-docs").route, "AdventDesk.Test.DocsSample:List", "A route may call another class")
    set names = ""
    set it = spec.tags.%GetIterator()
    while it.%GetNext(, .tag) { set names = names_$listbuild(tag.name) }
    do $$$AssertEquals($listtostring(names), "Things,Not in the contract,In the contract, not implemented,API documentation", "The tags")
}

/// Without a contract the documentation is still there, from the class alone
Method TestNoContractNeeded()
{
    set spec = ##class(AdventDesk.Test.DocsSampleSub).DocsSpec("/api/sample/sub")
    set facts = spec.%Get("x-docs")
    do $$$AssertEquals(facts.%GetTypeOf("contract"), "null", "No contract")
    do $$$AssertEquals(facts.routes, 2, "Two routes")
    do $$$AssertEquals(facts.notInContract.%Size(), 0, "Nothing is missing from a contract that is not there")
    do $$$AssertEquals(spec.info.title, "AdventDesk.Test.DocsSampleSub", "The title is the class")
    do $$$AssertEquals(spec.info.version, "0.3.0", "The version is DOCSVERSION")
    do $$$AssertTrue(spec.info.description [ "forwards /sub", "The description is the comment of the class")
    set ping = spec.paths.%Get("/ping/{word}").get
    do $$$AssertEquals(ping.tags.%Get(0), "ping", "The tag is the first part of the address")
    do $$$AssertEquals(ping.parameters.%Get(0).schema.type, "string", "A %String argument")
    do $$$AssertTrue(ping.description [ "Nothing is kept", "The comment of the method")
    do $$$AssertTrue(ping.description '[ "contract", "and no word about a contract")
    do $$$AssertEquals(##class(AdventDesk.Test.DocsSample).DocsForwarded("AdventDesk.Test.DocsSample", "/sub"), "AdventDesk.Test.DocsSampleSub", "A class that is forwarded to answers with its own documentation under its prefix")
    do $$$AssertEquals(##class(AdventDesk.Test.DocsSample).DocsForwarded("AdventDesk.Test.DocsSample", "/things"), "", "and no other address does")
}

/// openapi.yaml says what openapi.json says
Method TestYamlSaysTheSame()
{
    for class = "AdventDesk.Test.DocsSample", "AdventDesk.API.Dispatch" {
        set spec = $classmethod(class, "DocsSpec", "/api/x")
        set yaml = ##class(%Stream.TmpCharacter).%New()
        do ##class(AdventDesk.API.Docs).DocsYaml(spec, yaml)
        do yaml.Rewind()
        set text = yaml.Read(3000000)
        do $$$AssertTrue($extract(text, 1, 8) = "openapi:", class_": "_$length(text)_" characters of YAML")
        set back = {}.%FromJSON(##class(AdventDesk.API.Docs).DocsYamlToJson(text))
        do $$$AssertTrue(back.%ToJSON() = spec.%ToJSON(), class_": read back, the YAML is the description")
    }
    set odd = {"text": "two lines\nand: a colon", "ends": "with a line\n", "yes": "no", "number": 0.5, "minus": -0.25, "date": "2026-12-11", "time": "07:30", "quote": "say \"hi\" # not a comment", "list": [[1, "a"], {}, [], {"deep": null}], "200": true, "space ": " lead"}
    set yaml = ##class(%Stream.TmpCharacter).%New()
    do ##class(AdventDesk.API.Docs).DocsYaml(odd, yaml)
    do yaml.Rewind()
    set back = {}.%FromJSON(##class(AdventDesk.API.Docs).DocsYamlToJson(yaml.Read(100000)))
    do $$$AssertEquals(back.%ToJSON(), odd.%ToJSON(), "Awkward values survive")
}

/// A YAML contract is read as the tools of the frontend read it (YAML 1.2): a date,
/// a time and the word "no" are text
Method TestYamlContractIsReadAsYaml12()
{
    set text = "day: 2026-12-11"_$char(10)_"at: 07:30"_$char(10)_"answer: no"_$char(10)_"switch: on"_$char(10)_"count: 12"_$char(10)_"share: 59.6"_$char(10)_"done: true"_$char(10)_"nothing: ~"_$char(10)_"code: ""200"""_$char(10)_"list: [1, two, 3.5]"_$char(10)
    set read = {}.%FromJSON(##class(AdventDesk.API.Docs).DocsYamlToJson(text))
    do $$$AssertEquals(read.%ToJSON(), "{""day"":""2026-12-11"",""at"":""07:30"",""answer"":""no"",""switch"":""on"",""count"":12,""share"":59.6,""done"":true,""nothing"":null,""code"":""200"",""list"":[1,""two"",3.5]}", read.%ToJSON())
}

/// The page asks the API it came from and takes Swagger UI by version and checksum
Method TestPage()
{
    set page = ##class(AdventDesk.Test.DocsSample).DocsPage("/api/sample")
    do $$$AssertTrue(page [ ("var base = '"_$zconvert("/api/sample", "O", "JS")_"';"), "The address of the API")
    do $$$AssertTrue(page [ "<code>AdventDesk.Test.DocsSample</code>", "The class")
    do $$$AssertTrue(page [ "swagger-ui-dist@5.36.0/swagger-ui-bundle.js"" integrity=""sha384-", "Swagger UI of one version, with its checksum")
    do $$$AssertTrue(page '[ "{{", "Nothing left to fill in")
    do $$$AssertTrue(##class(AdventDesk.API.Dispatch).DocsPage("/api/advent-desk/v1") [ "<title>Advent Desk API</title>", "The title is DOCSTITLE")
}

}
