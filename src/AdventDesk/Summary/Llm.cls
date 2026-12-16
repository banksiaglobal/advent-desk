/// Asks a Claude model to write the morning brief, through the Messages API of
/// Anthropic. The request is sent from Embedded Python with the requests package
/// that ships in the SCO image, so nothing has to be installed.
/// Settings come from the environment of the container, or from the application
/// settings (AdventDesk.Config) when the environment has none:
///   ANTHROPIC_API_KEY      / llmApiKey   the key. Without it no model is asked.
///   ADVENT_DESK_LLM_MODEL  / llmModel    the model, claude-opus-5-5 unless set
///   ADVENT_DESK_LLM_URL    / llmUrl      where the API is, https://api.anthropic.com unless set
/// The key is never written to a log or sent to the browser.
Class AdventDesk.Summary.Llm
{

Parameter DEFAULTMODEL = "claude-opus-5-5";

Parameter DEFAULTURL = "https://api.anthropic.com";

Parameter APIVERSION = "2026-10-21";

/// Lets the API hand a request its safety classifiers decline to another model.
/// Sent with the models that have such a fallback.
Parameter FALLBACKBETA = "server-side-fallback-2026-07-01";

Parameter FALLBACKMODELS = "claude-opus-5-5,claude-opus-5,claude-fable-5-2,claude-fable-5-1,claude-sonnet-5-5";

/// Room for the thinking of the model and three sentences
Parameter MAXTOKENS = 8000;

/// Seconds to wait for the API before the template is used instead
Parameter TIMEOUT = 45;

/// How many times the model is asked for one brief: once, and once more when
/// the first draft used a number that is not in the data
Parameter ATTEMPTS = 2;

ClassMethod Setting(variable As %String, name As %String, default As %String = "") As %String
{
    set value = $system.Util.GetEnviron(variable)
    if value = "" set value = ##class(AdventDesk.Config).Get(name)
    quit $select(value = "": default, 1: value)
}

ClassMethod ApiKey() As %String
{
    quit ..Setting("ANTHROPIC_API_KEY", "llmApiKey")
}

ClassMethod Model() As %String
{
    quit ..Setting("ADVENT_DESK_LLM_MODEL", "llmModel", ..#DEFAULTMODEL)
}

ClassMethod Url() As %String
{
    quit ..Setting("ADVENT_DESK_LLM_URL", "llmUrl", ..#DEFAULTURL)
}

ClassMethod Configured() As %Boolean
{
    quit ..ApiKey() '= ""
}

/// Writes the brief from the facts (JSON, see AdventDesk.Summary.Brief). Returns ""
/// and the three sentences, or the reason there are none:
///   llm_unavailable      no answer from the API (network, key, HTTP error)
///   refused              the model declined
///   bad_answer           the answer is not three sentences
///   numbers_not_in_data  the answer used a number that is not in the facts, twice
/// info("model") is the model that answered, info("error") the detail of a failure.
/// url, key and model default to the settings. Tests pass their own.
ClassMethod Write(factsJson As %String, Output sentences As %DynamicArray, Output info, url As %String = "", key As %String = "", model As %String = "") As %String
{
    kill info
    set sentences = ""
    if url = "" set url = ..Url()
    if key = "" set key = ..ApiKey()
    if model = "" set model = ..Model()
    set info("model") = model
    set beta = $select((","_..#FALLBACKMODELS_",") [ (","_model_","): ..#FALLBACKBETA, 1: "")

    set reason = "", discarded = ""
    for attempt = 1:1:..#ATTEMPTS {
        set info("attempts") = attempt
        set request = ..Request(model, factsJson, discarded)
        set answer = ##class(%DynamicAbstractObject).%FromJSON(..Post($zstrip(url, ">", "/")_"/v1/messages", key, beta, request.%ToJSON(), ..#TIMEOUT))
        set reason = ..Read(answer, factsJson, .sentences, .detail)
        if answer.model '= "" set info("model") = answer.model
        set info("error") = detail
        // Only a draft with a wrong number is worth a second try
        quit:reason'="numbers_not_in_data"
        set discarded = detail
    }
    quit reason
}

/// The body of the request to POST /v1/messages. discarded lists the numbers a
/// first draft used that are not in the facts.
ClassMethod Request(model As %String, factsJson As %String, discarded As %String = "") As %DynamicObject
{
    set content = factsJson
    if discarded '= "" {
        set content = content_$char(10, 10)_"A first draft was discarded because these numbers are not in the JSON above: "_discarded_". Write the brief again and use only figures that appear in the JSON, as they are written there."
    }
    set request = {"model": (model), "system": (..Instructions())}
    do request.%Set("max_tokens", ..#MAXTOKENS, "number")
    set request.messages = [{"role": "user", "content": (content)}]
    // Three short sentences from a page of numbers: little to think over
    set request."output_config" = {"effort": "low", "format": {"type": "json_schema", "schema": {"type": "object", "properties": {"sentences": {"type": "array", "items": {"type": "string"}}}, "required": ["sentences"], "additionalProperties": false}}}
    if (","_..#FALLBACKMODELS_",") [ (","_model_",") set request.fallbacks = "default"
    quit request
}

/// What the model is told about the job
ClassMethod Instructions() As %String
{
    set text = "You write the morning brief for Sam, the warehouse manager at CrunchCo Distribution, a warehouse that packs holiday gift baskets and ships them to stores before Christmas Eve. "
    set text = text_"Sam reads the brief once, with his first coffee, before he opens the screens of his desk application. It has to tell him where the trouble is today and what to do first, so that he opens the right screen."
    set text = text_$char(10, 10)_"The user message is today's numbers and to-do list as JSON, exactly as the application shows them: `numbers` are the figures on the main screen with their status (ok, watching, warning), `numbersOnTheDesk` says how many of them there are and `numbersThatNeedALook` how many are not ok, `todo` is the to-do list in order of priority, and `worth` on a line is the gift baskets and the revenue that depend on doing it. A line with `done: true` was marked done today: do not tell Sam to do it, say that it is done or leave it out."
    set text = text_$char(10, 10)_"Write three sentences in plain English. The first says how the day looks overall. The second names the one or two numbers that matter most today and what they mean for the warehouse. The third says what Sam should do first: the to-do list is already in the order he should work in, so keep that order."
    set text = text_$char(10, 10)_"The brief sits on the screen right under today's date, so do not repeat the date. The days left to Christmas Eve are worth a mention when they add to the urgency."
    set text = text_$char(10, 10)_"The application checks every number in your text against the JSON and discards the whole brief if one is not there. So copy each figure as it is written in the JSON: no rounding, no sums, differences or percentages of your own, no numbers from general knowledge. Leave a number out sooner than restate it loosely."
    set text = text_$char(10, 10)_"Sam is busy and knows his warehouse. No greeting, no sign-off, no advice he did not ask for, no exclamation marks. Each sentence stays under 35 words. Return the three sentences in the `sentences` array, one per element."
    quit text
}

/// Turns what Post() returned into three sentences, or into the reason there are
/// none (see Write). detail is the error text, or the numbers that are not in the facts.
ClassMethod Read(answer As %DynamicObject, factsJson As %String, Output sentences As %DynamicArray, Output detail As %String) As %String
{
    set sentences = "", detail = ""
    if 'answer.ok {
        set detail = answer.error
        quit "llm_unavailable"
    }
    if answer.stopReason = "refusal" {
        set detail = "stop_reason refusal"
        quit "refused"
    }
    // A cut-off answer (max_tokens) is not valid JSON and ends up here as well
    try {
        set parsed = ##class(%DynamicAbstractObject).%FromJSON(answer.text)
        set list = parsed.sentences
    } catch ex {
        set list = ""
    }
    if '$isobject(list) || (list.%ClassName(1) '= "%Library.DynamicArray") || (list.%Size() '= 3) {
        set detail = "stop_reason "_answer.stopReason_", text: "_$extract(answer.text, 1, 500)
        quit "bad_answer"
    }
    set clean = [], text = ""
    for i = 0:1:2 {
        set sentence = $zstrip($translate(list.%Get(i), $char(13, 10, 9), "   "), "<>W")
        if (list.%GetTypeOf(i) '= "string") || (sentence = "") {
            set detail = "sentence "_(i + 1)_" is empty"
            return "bad_answer"
        }
        do clean.%Push(sentence)
        set text = text_" "_sentence
    }
    set detail = ##class(AdventDesk.Summary.Numbers).Missing(text, factsJson)
    if detail '= "" quit "numbers_not_in_data"
    set sentences = clean
    quit ""
}

/// Sends the request and returns JSON: {"ok": true, "text": the text of the answer,
/// "stopReason": ..., "model": the model that answered} or {"ok": false, "error": ...}.
/// beta is the value of the anthropic-beta header, empty for none.
ClassMethod Post(url As %String, key As %String, beta As %String, body As %String, timeout As %Integer) As %String [ Language = python ]
{
    import json
    import requests

    headers = {
        "content-type": "application/json",
        "x-api-key": key,
        "anthropic-version": "2026-10-21",
    }
    if beta:
        headers["anthropic-beta"] = beta
    try:
        response = requests.post(url, headers=headers, data=body.encode("utf-8"), timeout=float(timeout))
    except requests.exceptions.RequestException as error:
        # The message of a requests error holds the address, never the key
        return json.dumps({"ok": False, "error": type(error).__name__ + ": " + str(error)[:500]})

    try:
        data = response.json()
    except ValueError:
        data = None
    if response.status_code != 200 or not isinstance(data, dict):
        message = ""
        if isinstance(data, dict) and isinstance(data.get("error"), dict):
            message = str(data["error"].get("type", "")) + ": " + str(data["error"].get("message", ""))
        return json.dumps({"ok": False, "error": "HTTP " + str(response.status_code) + " " + (message or response.text[:300])})

    content = data.get("content") or []
    text = "".join(block.get("text", "") for block in content if isinstance(block, dict) and block.get("type") == "text")
    return json.dumps({
        "ok": True,
        "text": text,
        "stopReason": data.get("stop_reason") or "",
        "model": data.get("model") or "",
    })
}

}
