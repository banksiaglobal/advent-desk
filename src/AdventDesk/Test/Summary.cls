/// Tests of the morning brief (GET /summary). They use a made-up Today screen and
/// never call a real model: where the path through the API is tested, a small HTTP
/// server inside this process answers in the shape of the Anthropic Messages API.
Class AdventDesk.Test.Summary Extends %UnitTest.TestCase
{

/// A Today screen with the numbers of the contest dataset
ClassMethod Today() As %DynamicObject
{
    set today = {"today": "2026-12-11", "daysToChristmasEve": 13}
    set today.coupons = [
        {"code": "SUP", "label": "Suppliers on time", "display": "34.6%", "note": ("in Dec 5"_$char(8211)_"11; 59.6% of all deliveries since Nov 20"), "status": "warning"},
        {"code": "LOT", "label": "Lots expiring in 3 weeks", "display": "51 / 119", "note": "61,189 units can't ship", "status": "watching"},
        {"code": "EXP", "label": "Expired, still on shelves", "display": "8 lots", "note": "5,091 units to write off", "status": "warning"},
        {"code": "STR", "label": "Late store deliveries", "display": "1,054", "note": "26.8% of 3,934 delivered since Nov 20", "status": "ok"},
        {"code": "ISS", "label": "Open issues", "display": "0", "note": "in Supply Chain Orchestrator", "status": "ok"}
    ]
    set today.todos = [
        {"title": "Pack Butter Sugar Cookies from LOT-003-006", "why": "Good until Jan 11, 2027. 5 older lots (18,894 units) expire before they could reach a store.", "status": "watching"},
        {"title": "Pull 8 expired lots off the shelves", "why": "5,091 units, oldest is Chocolate Covered Pretzels from Nov 21.", "status": "warning"},
        {"title": "Call North Pole Confections", "why": "15 of 56 deliveries on time in the last 7 days. 13 shipments on the road, 3 already past the committed date.", "status": "watching"}
    ]
    quit today
}

Method TestNumbers()
{
    do ##class(AdventDesk.Summary.Numbers).Find("5,091 units in 8 lots, 59.6% on time, LOT-003-006, Dec 7"_$char(8211)_"11, 2026", .found)
    set list = "", number = ""
    for {
        set number = $order(found(number))
        quit:number=""
        set list = list_number_" "
    }
    do $$$AssertEquals(list, "7 8 11 59.6 2026 5091 003 006 ", "thousands separators dropped, the rest as written")

    set data = "{""value"":""59.6%"",""note"":""5,091 units, 8 lots, 1,054 of 3,934""}"
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Missing("8 lots hold 5,091 units.", data), "", "numbers of the data pass")
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Missing("8 lots hold 5091 units.", data), "", "with or without the thousands separator")
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Missing("About 60% on time.", data), "60", "a rounded number does not")
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Missing("2,880 of 3,934 arrived on time, 9 lots.", data), "9, 2880", "a difference worked out by the model does not")
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Missing("Thirteen days to go.", data), "", "words are not numbers")
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Count("8 lots, 8 trucks, 5,091 units"), 2, "different numbers are counted once")
}

Method TestFacts()
{
    set facts = ##class(AdventDesk.Summary.Brief).Facts(..Today())
    do $$$AssertEquals(facts.today, "2026-12-11", "the application date")
    do $$$AssertEquals(facts.date, "Friday, Dec 11, 2026", "and the way a person says it")
    do $$$AssertEquals(facts.%GetTypeOf("daysToChristmasEve")_" "_facts.daysToChristmasEve, "number 13", "days to Christmas Eve")
    do $$$AssertEquals(facts.numbers.%Size()_" "_facts.todo.%Size(), "5 3", "every coupon and every to-do")
    set first = facts.numbers.%Get(0)
    do $$$AssertEquals(first.label_"|"_first.value_"|"_first.status, "Suppliers on time|34.6%|warning", "a coupon as the screen shows it")
    do $$$AssertEquals(facts.todo.%Get(2).title, "Call North Pole Confections", "a to-do")
}

Method TestTemplate()
{
    set sentences = ##class(AdventDesk.Summary.Brief).Template(##class(AdventDesk.Summary.Brief).Facts(..Today()))
    do $$$AssertEquals(sentences.%Size(), 3, "three sentences")
    do $$$AssertEquals(sentences.%Get(0), "13 days to Christmas Eve, and 3 of the 5 numbers on the desk need a look.", "how the day looks")
    do $$$AssertEquals(sentences.%Get(1), "Suppliers on time: 34.6% (in Dec 5"_$char(8211)_"11; 59.6% of all deliveries since Nov 20); Expired, still on shelves: 8 lots (5,091 units to write off); Lots expiring in 3 weeks: 51 / 119 (61,189 units can't ship).", "warnings first, then what is worth watching")
    do $$$AssertEquals(sentences.%Get(2), "Start with: pack Butter Sugar Cookies from LOT-003-006; then pull 8 expired lots off the shelves; then call North Pole Confections.", "the to-do list in its order")

    // The template passes the check a model has to pass
    set facts = ##class(AdventDesk.Summary.Brief).Facts(..Today())
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Missing(##class(AdventDesk.Summary.Brief).Text(sentences), facts.%ToJSON()), "", "every number of the template is in the facts")

    // A line that baskets depend on says what it is worth
    set today = ..Today()
    set today.todos.%Get(2).impact = {"kind": "revenue", "baskets": 96, "revenue": 5489.04, "display": "96 baskets, $5,489"}
    set today.todos.%Get(0).impact = {"kind": "revenue", "baskets": 0, "revenue": 0, "display": "No baskets at stake"}
    set today.todos.%Get(1).impact = {"kind": "safety", "baskets": null, "revenue": null, "display": "Safety first"}
    set facts = ##class(AdventDesk.Summary.Brief).Facts(today)
    do $$$AssertEquals(facts.todo.%Get(2).worth_"|"_facts.todo.%Get(0).%GetTypeOf("worth")_"|"_facts.todo.%Get(1).%GetTypeOf("worth"), "96 baskets, $5,489|unassigned|unassigned", "the facts carry the value of a line that has one")
    set sentences = ##class(AdventDesk.Summary.Brief).Template(facts)
    do $$$AssertEquals(sentences.%Get(2), "Start with: pack Butter Sugar Cookies from LOT-003-006; then pull 8 expired lots off the shelves; then call North Pole Confections (96 baskets, $5,489).", "and the template names it")
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Missing(##class(AdventDesk.Summary.Brief).Text(sentences), facts.%ToJSON()), "", "with numbers that are in the facts")
}

Method TestTemplateOnAQuietDay()
{
    set today = {"today": "2026-12-23", "daysToChristmasEve": 1, "todos": []}
    set today.coupons = [{"code": "EXP", "label": "Expired, still on shelves", "display": "0 lots", "note": "0 units to write off", "status": "ok"}]
    set sentences = ##class(AdventDesk.Summary.Brief).Template(##class(AdventDesk.Summary.Brief).Facts(today))
    do $$$AssertEquals(sentences.%Get(0), "1 day to Christmas Eve, and every number on the desk is fine.", "nothing to look at")
    do $$$AssertEquals(sentences.%Get(1), "Nothing is past its threshold today.", "no number named")
    do $$$AssertEquals(sentences.%Get(2), "The to-do list is empty.", "nothing to do")
}

Method TestAnswer()
{
    set facts = ##class(AdventDesk.Summary.Brief).Facts(..Today())
    set body = ##class(AdventDesk.Summary.Brief).Answer(facts, "template", ["One.", "Two.", "Three."], "no_key")
    do $$$AssertEquals(body.today_" "_body.source_" "_body.reason, "2026-12-11 template no_key", "who wrote it and why")
    do $$$AssertEquals(body.text, "One. Two. Three.", "the sentences as one text")
    do $$$AssertEquals(body.%GetTypeOf("model"), "unassigned", "no model named for a template")
    do $$$AssertTrue(body.generatedAt ? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N1"Z", "a timestamp in UTC: "_body.generatedAt)
    do $$$AssertEquals(body.%GetTypeOf("cached")_" "_body.cached, "boolean 0", "written now")

    set body = ##class(AdventDesk.Summary.Brief).Answer(facts, "llm", ["One.", "Two.", "Three."], "", "claude-opus-5-5")
    do $$$AssertEquals(body.source_" "_body.model, "llm claude-opus-5-5", "the model that wrote it")
    do $$$AssertEquals(body.%GetTypeOf("reason"), "unassigned", "and no reason")
}

Method TestRequest()
{
    set request = ##class(AdventDesk.Summary.Llm).Request("claude-opus-5-5", "{""today"":""2026-12-11""}")
    do $$$AssertEquals(request.model, "claude-opus-5-5", "the model")
    do $$$AssertEquals(request.%GetTypeOf("max_tokens")_" "_request."max_tokens", "number 8000", "room for the answer")
    do $$$AssertEquals(request.messages.%Size()_" "_request.messages.%Get(0).role, "1 user", "one user message")
    do $$$AssertEquals(request.messages.%Get(0).content, "{""today"":""2026-12-11""}", "which is the facts and nothing else")
    do $$$AssertTrue(request.system [ "discards the whole brief", "the model is told about the check")
    do $$$AssertEquals(request."output_config".effort, "low", "little to think over")
    do $$$AssertEquals(request."output_config".format.type, "json_schema", "the answer comes as JSON")
    do $$$AssertEquals(request."output_config".format.schema.required.%Get(0), "sentences", "with the sentences")
    do $$$AssertEquals(request."output_config".format.schema.%GetTypeOf("additionalProperties")_" "_request."output_config".format.schema.additionalProperties, "boolean 0", "and nothing else")
    do $$$AssertEquals(request.fallbacks, "default", "a declined request may go to another model")
    do $$$AssertEquals(request.%GetTypeOf("temperature")_" "_request.%GetTypeOf("thinking"), "unassigned unassigned", "nothing the current models refuse")

    set request = ##class(AdventDesk.Summary.Llm).Request("claude-haiku-5-5", "{}", "60, 5000")
    do $$$AssertEquals(request.%GetTypeOf("fallbacks"), "unassigned", "no fallback for a model that has none")
    do $$$AssertTrue(request.messages.%Get(0).content [ "these numbers are not in the JSON above: 60, 5000.", "the second try names the numbers")
}

Method TestRead()
{
    set factsJson = ##class(AdventDesk.Summary.Brief).Facts(..Today()).%ToJSON()
    set good = {"sentences": ["Thirteen days out, the shelves are the problem.", (" 8 expired lots hold 5,091 units,"_$char(10)_"and suppliers are on time 59.6% of the time. "), "Pull the expired lots first, then call North Pole Confections."]}

    set reason = ##class(AdventDesk.Summary.Llm).Read({"ok": true, "stopReason": "end_turn", "text": (good.%ToJSON())}, factsJson, .sentences, .detail)
    do $$$AssertEquals(reason, "", "three sentences with numbers of the data")
    do $$$AssertEquals(sentences.%Size(), 3, "are the brief")
    do $$$AssertEquals(sentences.%Get(1), "8 expired lots hold 5,091 units, and suppliers are on time 59.6% of the time.", "without line breaks and spaces around")

    set rounded = {"sentences": ["Thirteen days out.", "Suppliers are on time about 60% of the time and 5,000 units are expired.", "Call North Pole Confections."]}
    set reason = ##class(AdventDesk.Summary.Llm).Read({"ok": true, "stopReason": "end_turn", "text": (rounded.%ToJSON())}, factsJson, .sentences, .detail)
    do $$$AssertEquals(reason_": "_detail, "numbers_not_in_data: 60, 5000", "rounded numbers are named")
    do $$$AssertEquals(sentences, "", "and the sentences are not handed over")

    set reason = ##class(AdventDesk.Summary.Llm).Read({"ok": true, "stopReason": "end_turn", "text": ("{""sentences"":[""One."",""Two.""]}")}, factsJson, .sentences, .detail)
    do $$$AssertEquals(reason, "bad_answer", "two sentences are not a brief")
    set reason = ##class(AdventDesk.Summary.Llm).Read({"ok": true, "stopReason": "end_turn", "text": ("{""sentences"":[""One."","""",""Three.""]}")}, factsJson, .sentences, .detail)
    do $$$AssertEquals(reason, "bad_answer", "nor is an empty sentence")
    set reason = ##class(AdventDesk.Summary.Llm).Read({"ok": true, "stopReason": "max_tokens", "text": ("{""sentences"":[""One."",""Tw")}, factsJson, .sentences, .detail)
    do $$$AssertEquals(reason, "bad_answer", "nor is an answer that was cut off")
    do $$$AssertTrue(detail [ "max_tokens", "the detail says why: "_detail)
    set reason = ##class(AdventDesk.Summary.Llm).Read({"ok": true, "stopReason": "refusal", "text": ""}, factsJson, .sentences, .detail)
    do $$$AssertEquals(reason, "refused", "the model declined")
    set reason = ##class(AdventDesk.Summary.Llm).Read({"ok": false, "error": "HTTP 401 authentication_error: invalid x-api-key"}, factsJson, .sentences, .detail)
    do $$$AssertEquals(reason_": "_detail, "llm_unavailable: HTTP 401 authentication_error: invalid x-api-key", "the API did not answer")
}

/// The whole path: request out of Embedded Python, answer back, check, second try
Method TestWriteThroughTheApi()
{
    set factsJson = ##class(AdventDesk.Summary.Brief).Facts(..Today()).%ToJSON()
    set port = ..StartStub()
    if 'port {
        do $$$AssertSkipped("no HTTP server could be started inside this process")
        quit
    }
    set url = "http://127.0.0.1:"_port_"/"
    try {
        set reason = ##class(AdventDesk.Summary.Llm).Write(factsJson, .sentences, .info, url, "stub-good", "claude-opus-5-5")
        do $$$AssertEquals(reason, "", "a good answer")
        do $$$AssertEquals(sentences.%Get(1), "8 expired lots hold 5,091 units, and suppliers are on time 59.6% of the time.", "is read out of the text block, past the thinking block")
        do $$$AssertEquals(info("attempts")_" "_info("model"), "1 claude-opus-5-5", "in one request, by the model that answered")
        set seen = ..Seen()
        do $$$AssertEquals(seen.%Size(), 1, "one request reached the API")
        set request = seen.%Get(0)
        do $$$AssertEquals(request.path, "/v1/messages", "the Messages API")
        do $$$AssertEquals(request.key_" "_request.version, "stub-good 2026-10-21", "with the key and the API version")
        do $$$AssertEquals(request.beta, "server-side-fallback-2026-07-01", "and the fallback of the model allowed")
        do $$$AssertEquals(request.body.model_" "_request.body.fallbacks, "claude-opus-5-5 default", "the body is the one of Request()")
        do $$$AssertEquals(request.body.messages.%Get(0).content, factsJson, "the facts arrive as they were, the dash in Dec 7"_$char(8211)_"11 included")

        set reason = ##class(AdventDesk.Summary.Llm).Write(factsJson, .sentences, .info, url, "stub-rounds-once", "claude-haiku-5-5")
        do $$$AssertEquals(reason, "", "a draft with a rounded number gets a second try")
        do $$$AssertEquals(info("attempts"), 2, "two requests")
        do $$$AssertEquals(sentences.%Size(), 3, "and the second draft is the brief")
        set seen = ..Seen()
        do $$$AssertEquals(seen.%Get(0).beta, "", "no fallback header for a model without one")
        do $$$AssertTrue(seen.%Get(1).body.messages.%Get(0).content [ "not in the JSON above: 60.", "the second request names the number")

        set reason = ##class(AdventDesk.Summary.Llm).Write(factsJson, .sentences, .info, url, "stub-rounds", "claude-opus-5-5")
        do $$$AssertEquals(reason_" "_info("attempts")_" "_info("error"), "numbers_not_in_data 2 60", "a model that keeps rounding is given up on after two tries")
        do $$$AssertEquals(sentences, "", "no sentences")

        set reason = ##class(AdventDesk.Summary.Llm).Write(factsJson, .sentences, .info, url, "stub-wrong-key", "claude-opus-5-5")
        do $$$AssertEquals(reason_" "_info("attempts"), "llm_unavailable 1", "a refused key is not tried twice")
        do $$$AssertEquals(info("error"), "HTTP 401 authentication_error: invalid x-api-key", "the error of the API is kept")

        set reason = ##class(AdventDesk.Summary.Llm).Write(factsJson, .sentences, .info, url, "stub-refuses", "claude-opus-5-5")
        do $$$AssertEquals(reason, "refused", "a declined request")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "the path through the API")
    }
    do ..StopStub()

    set reason = ##class(AdventDesk.Summary.Llm).Write(factsJson, .sentences, .info, url, "stub-good", "claude-opus-5-5")
    do $$$AssertEquals(reason, "llm_unavailable", "nobody at the address")
    do $$$AssertTrue(info("error") [ "ConnectionError", "the error says so: "_info("error"))
}

/// The brief the model wrote is kept for the numbers it was written from
Method TestKeptUntilTheNumbersChange()
{
    merge saved = ^AdventDesk.Summary
    try {
        do ##class(AdventDesk.Summary.Brief).Forget()
        set facts = ##class(AdventDesk.Summary.Brief).Facts(..Today())
        set signature = ##class(AdventDesk.Summary.Brief).Signature(facts.%ToJSON())
        do $$$AssertTrue('##class(AdventDesk.Summary.Brief).Kept(signature, .body), "nothing kept at first")

        do ##class(AdventDesk.Summary.Brief).Keep(signature, ##class(AdventDesk.Summary.Brief).Answer(facts, "llm", ["One.", "Two.", "Three."], "", "claude-opus-5-5"))
        do $$$AssertTrue(##class(AdventDesk.Summary.Brief).Kept(signature, .body), "kept for the same numbers")
        do $$$AssertEquals(body.source_" "_body.text_" "_body.cached, "llm One. Two. Three. 1", "and marked as kept")

        set facts.daysToChristmasEve = 12
        set other = ##class(AdventDesk.Summary.Brief).Signature(facts.%ToJSON())
        do $$$AssertTrue('##class(AdventDesk.Summary.Brief).Kept(other, .body), "not for other numbers")

        do $$$AssertTrue('##class(AdventDesk.Summary.Brief).Failed(other, .reason), "no failure remembered")
        do ##class(AdventDesk.Summary.Brief).KeepFailure(other, "refused", "stop_reason refusal")
        do $$$AssertTrue(##class(AdventDesk.Summary.Brief).Failed(other, .reason), "a failure is remembered")
        do $$$AssertEquals(reason, "refused", "with its reason")
        do $$$AssertTrue('##class(AdventDesk.Summary.Brief).Failed(signature, .reason), "for its numbers only")
        set ^AdventDesk.Summary("failed", "until") = ##class(AdventDesk.Summary.Brief).Seconds() - 1
        do $$$AssertTrue('##class(AdventDesk.Summary.Brief).Failed(other, .reason), "and for ten minutes only")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "keeping the brief")
    }
    kill ^AdventDesk.Summary
    merge ^AdventDesk.Summary = saved
}

/// GET /summary on this instance. Without a key it is the template over the real
/// numbers. With a key the test stops here: it must not spend the owner's money.
Method TestBody()
{
    if ##class(AdventDesk.Summary.Llm).Configured() {
        do $$$AssertSkipped("an API key is set: the template path is not what this instance serves")
        quit
    }
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        do $$$AssertSkipped("no data")
        quit
    }
    set body = ##class(AdventDesk.Summary.Brief).Body()
    do $$$AssertEquals(body.today, ##class(AdventDesk.Config).Today(), "the application date")
    do $$$AssertEquals(body.source_" "_body.reason, "template no_key", "written by the template, and why")
    do $$$AssertEquals(body.sentences.%Size(), 3, "three sentences")
    do $$$AssertTrue(body.sentences.%Get(0) [ " to Christmas Eve, and ", "the first counts the days: "_body.sentences.%Get(0))
    do $$$AssertTrue(body.sentences.%Get(2) [ "Start with: ", "the last says what to do: "_body.sentences.%Get(2))
    set facts = ##class(AdventDesk.Summary.Brief).Facts()
    do $$$AssertEquals(##class(AdventDesk.Summary.Numbers).Missing(body.text, facts.%ToJSON()), "", "every number is one of the Today screen")
}

/// Starts an HTTP server on a free local port, in a thread of this process, that
/// answers POST requests in the shape of the Anthropic Messages API. What it
/// answers depends on the API key of the request. Returns the port, 0 on failure.
ClassMethod StartStub() As %Integer [ Language = python ]
{
    import builtins
    import json
    import threading
    from http.server import BaseHTTPRequestHandler, HTTPServer

    good = ["Thirteen days out, the shelves are the problem.",
            "8 expired lots hold 5,091 units, and suppliers are on time 59.6% of the time.",
            "Pull the expired lots first, then call North Pole Confections."]
    rounded = [good[0], "8 expired lots hold 5,091 units, and suppliers are on time about 60% of the time.", good[2]]

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def reply(self, status, body):
            data = json.dumps(body).encode("utf-8")
            self.send_response(status)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_POST(self):
            request = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))).decode("utf-8"))
            key = self.headers.get("x-api-key", "")
            self.server.seen.append({
                "path": self.path,
                "key": key,
                "version": self.headers.get("anthropic-version", ""),
                "beta": self.headers.get("anthropic-beta", ""),
                "body": request,
            })
            if key == "stub-wrong-key":
                self.reply(401, {"type": "error", "error": {"type": "authentication_error", "message": "invalid x-api-key"}})
                return
            message = {"id": "msg_stub", "type": "message", "role": "assistant", "model": request.get("model", ""),
                       "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1}}
            if key == "stub-refuses":
                message["stop_reason"] = "refusal"
                message["content"] = []
                self.reply(200, message)
                return
            second = "A first draft was discarded" in request["messages"][0]["content"]
            sentences = good
            if key == "stub-rounds" or (key == "stub-rounds-once" and not second):
                sentences = rounded
            message["content"] = [{"type": "thinking", "thinking": "", "signature": "stub"},
                                  {"type": "text", "text": json.dumps({"sentences": sentences})}]
            self.reply(200, message)

    try:
        server = HTTPServer(("127.0.0.1", 0), Handler)
    except OSError:
        return 0
    server.seen = []
    threading.Thread(target=server.serve_forever, daemon=True).start()
    builtins.advent_desk_stub = server
    return server.server_address[1]
}

/// The requests the stub has received since it was last asked, as a JSON array
ClassMethod SeenJson() As %String [ Language = python ]
{
    import builtins
    import json

    server = builtins.advent_desk_stub
    seen, server.seen = server.seen, []
    return json.dumps(seen)
}

ClassMethod Seen() As %DynamicArray
{
    quit ##class(%DynamicAbstractObject).%FromJSON(..SeenJson())
}

ClassMethod StopStub() [ Language = python ]
{
    import builtins

    server = getattr(builtins, "advent_desk_stub", None)
    if server is not None:
        server.shutdown()
        server.server_close()
        builtins.advent_desk_stub = None
}

}
