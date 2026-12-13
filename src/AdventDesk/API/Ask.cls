/// A question to the desk in plain words (AdventDesk.Ask.Desk):
///   POST /ask           {"question": "..."}: the answer, with links and sources
///   GET  /ask/examples  questions that have an answer on today's data, and the limits
Class AdventDesk.API.Ask Extends AdventDesk.API.Base
{

ClassMethod Post() As %Status
{
    set given = ..JsonBody(.sent)
    if '$isobject(given) quit ..BadRequest("The body is a JSON object with the question: {""question"": ""Who should I call first?""}.")
    if given.%GetTypeOf("question") '= "string" quit ..BadRequest("'question' is required and is a string.")
    // One line of text: a line break or a tab is a space
    set question = $zstrip($zstrip($translate(given.question, $char(9, 10, 13), "   "), "*C"), "<>W")
    if question = "" quit ..BadRequest("'question' is empty.")
    set max = ##class(AdventDesk.Ask.Desk).#MAXLENGTH
    if $length(question) > max quit ..BadRequest("'question' is "_$length(question)_" characters long. The longest question is "_max_".")

    set body = ##class(AdventDesk.Ask.Desk).Answer(question, .refusal)
    if $isobject(body) quit ..Send(body)

    do %response.SetHeader("Retry-After", refusal.retryAfter)
    set error = {"error": {"code": "rate_limited", "message": (refusal.message)}, "limited": (refusal.limit)}
    do error.%Set("retryAfter", refusal.retryAfter, "number")
    set error.limit = ##class(AdventDesk.Ask.Desk).Limit()
    quit ..Send(error, "429 Too Many Requests")
}

ClassMethod Examples() As %Status
{
    quit ..Send(##class(AdventDesk.Ask.Desk).Examples())
}

}
