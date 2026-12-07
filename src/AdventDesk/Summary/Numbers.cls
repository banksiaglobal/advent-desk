/// The check a brief written by a language model has to pass: every number in its
/// text is one of the numbers in the data the model was given. A model that rounds
/// 59.6% to 60%, adds two counts up or invents a figure fails it, and the brief
/// falls back to the template.
/// The check says that a number exists in the data, not that the sentence around
/// it is right: "8 late suppliers" passes when 8 is the count of expired lots.
Class AdventDesk.Summary.Numbers
{

/// The numbers in a text as a set: found("5091") for "5,091", found("59.6") for
/// "59.6%", found("003") and found("006") for "LOT-003-006".
/// Thousands separators are dropped, everything else is kept as written.
ClassMethod Find(text As %String, Output found)
{
    kill found
    set matcher = ##class(%Regex.Matcher).%New("[0-9]+(,[0-9]{3})*(\.[0-9]+)?", text)
    while matcher.Locate() {
        set found($translate(matcher.Group, ",")) = ""
    }
}

/// The numbers of text that are not in data, as a comma-separated list. Empty when all are.
ClassMethod Missing(text As %String, data As %String) As %String
{
    do ..Find(text, .inText)
    do ..Find(data, .inData)
    set missing = "", number = ""
    for {
        set number = $order(inText(number))
        quit:number=""
        if '$data(inData(number)) set missing = missing_$select(missing = "": "", 1: ", ")_number
    }
    quit missing
}

/// How many different numbers a text holds
ClassMethod Count(text As %String) As %Integer
{
    do ..Find(text, .found)
    set count = 0, number = ""
    for {
        set number = $order(found(number))
        quit:number=""
        set count = count + 1
    }
    quit count
}

}
