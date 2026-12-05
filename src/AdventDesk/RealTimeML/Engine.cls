/// The core of the real-time IntegratedML utility: asks a model about one record
/// and keeps the answer. Everything else in the package is a way to call it:
/// 
/// - AdventDesk.RealTimeML.Functions: functions for Business Rules and Data Transformations
/// - AdventDesk.RealTimeML.ScoreOperation: a Business Operation, configured by settings
/// - AdventDesk.RealTimeML.NewRecordService: a Business Service that sends every
///   record that has no answer yet to the operation
/// 
/// Nothing here knows about shipments. A model, a table, the column that holds the
/// record key and, for a probability, the target value are all it needs.
/// Implements the InterSystems Ideas entry DP-I-110, "Real-Time IntegratedML Utility".
Class AdventDesk.RealTimeML.Engine
{

/// Table the answers are kept in unless another one is given
Parameter RESULTTABLE = "AdventDesk_RealTimeML.Score";

/// What IRIS knows about a model: info("model"), info("predicting") (the target
/// column), info("trainedModel") (the trained version in use, "" when the model
/// has never been trained) and info("table") (the table it was created on).
ClassMethod Describe(model As %String, Output info) As %Status
{
    kill info
    if '..IsName(model) quit $$$ERROR($$$GeneralError, "Invalid model name '"_model_"'")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT MODEL_NAME, PREDICTING_COLUMN_NAME, DEFAULT_TRAINED_MODEL_NAME, DEFAULT_TRAINING_QUERY FROM INFORMATION_SCHEMA.ML_MODELS WHERE UPPER(MODEL_NAME) = UPPER(?)", model)
    if rs.%SQLCODE < 0 quit $$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message)
    if 'rs.%Next() quit $$$ERROR($$$GeneralError, "IntegratedML model '"_model_"' does not exist")
    set info("model") = rs.%Get("MODEL_NAME")
    set info("predicting") = rs.%Get("PREDICTING_COLUMN_NAME")
    set info("trainedModel") = rs.%Get("DEFAULT_TRAINED_MODEL_NAME")
    set info("table") = ..TableOf(rs.%Get("DEFAULT_TRAINING_QUERY"))
    quit $$$OK
}

/// The table of a model's training query: "SELECT * FROM  Sales . Orders" gives "Sales.Orders".
/// "" when the query reads from anything else than one table or view.
ClassMethod TableOf(query As %String) As %String
{
    set from = $piece($zconvert(query, "U"), " FROM ", 2)
    if from = "" quit ""
    // The same piece of the original text, to keep the case of the name
    set table = $extract(query, $length(query) - $length(from) + 1, *)
    set table = $translate(table, " "_$char(9, 10, 13))
    quit $select(..IsName(table): table, 1: "")
}

/// Asks the model about the record whose keyColumn equals key:
/// result("found"), result("predicted") = PREDICT(model),
/// result("probability") = PROBABILITY(model FOR value) when a value is given,
/// result("trainedModel") = the trained version that answered,
/// result("model") = the name of the model as IRIS has it.
ClassMethod Ask(model As %String, key As %String, keyColumn As %String, value As %String = "", table As %String = "", Output result) As %Status
{
    kill result
    set result("found") = 0, result("predicted") = "", result("probability") = ""
    set sc = ..Describe(model, .info)
    if $$$ISERR(sc) quit sc
    if info("trainedModel") = "" quit $$$ERROR($$$GeneralError, "IntegratedML model '"_model_"' is not trained")
    if table = "" set table = info("table")
    if '..IsName(table) quit $$$ERROR($$$GeneralError, "Invalid table name '"_table_"' for model '"_model_"'")
    if '..IsName(keyColumn) quit $$$ERROR($$$GeneralError, "Invalid key column '"_keyColumn_"'")
    set result("trainedModel") = info("trainedModel"), result("model") = info("model")

    set sql = "SELECT PREDICT("_info("model")_") AS predicted"
    if value '= "" set sql = sql_", PROBABILITY("_info("model")_" FOR "_..Literal(value)_") AS probability"
    set sql = sql_" FROM "_table_" WHERE "_keyColumn_" = ?"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, key)
    if rs.%SQLCODE < 0 quit $$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message)
    if rs.%Next() {
        set result("found") = 1, result("predicted") = rs.%Get("predicted")
        if value '= "" set result("probability") = rs.%Get("probability")
    }
    quit $$$OK
}

/// Asks the model about a record and keeps the answer in the result table.
/// A record that does not exist is not an error: result("found") is 0 and nothing is kept.
ClassMethod Score(model As %String, key As %String, keyColumn As %String, value As %String = "", table As %String = "", resultTable As %String = "", Output result) As %Status
{
    set sc = ..Ask(model, key, keyColumn, value, table, .result)
    if $$$ISERR(sc) || 'result("found") quit sc
    // Under the name IRIS knows the model by, however the caller spelled it
    quit ..Keep(resultTable, result("model"), key, result("trainedModel"), result("predicted"), result("probability"))
}

/// Writes an answer to the result table, replacing an earlier answer about the same record.
/// The table needs the columns of AdventDesk_RealTimeML.Score with a unique key on (model, recordKey).
ClassMethod Keep(resultTable As %String = "", model As %String, key As %String, trainedModel As %String, predicted As %String, probability As %String) As %Status
{
    if resultTable = "" set resultTable = ..#RESULTTABLE
    if '..IsName(resultTable) quit $$$ERROR($$$GeneralError, "Invalid result table '"_resultTable_"'")
    set rs = ##class(%SQL.Statement).%ExecDirect(, "INSERT OR UPDATE INTO "_resultTable_" (model, recordKey, trainedModel, predictedValue, probability, scoredAt) VALUES (?,?,?,?,?,?)", model, key, trainedModel, predicted, probability, $zdatetime($ztimestamp, 3, 1))
    if rs.%SQLCODE < 0 quit $$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message)
    quit $$$OK
}

/// Keys of the records that match the filter and have no answer from the trained
/// version of the model that is in use now, at most max of them:
/// keys(n) = key. The filter is a SQL condition over the columns of the table.
ClassMethod Waiting(model As %String, keyColumn As %String, filter As %String = "", table As %String = "", resultTable As %String = "", max As %Integer = 0, Output keys) As %Status
{
    kill keys
    set sc = ..Describe(model, .info)
    if $$$ISERR(sc) quit sc
    if info("trainedModel") = "" quit $$$ERROR($$$GeneralError, "IntegratedML model '"_model_"' is not trained")
    if table = "" set table = info("table")
    if resultTable = "" set resultTable = ..#RESULTTABLE
    if '..IsName(table) || '..IsName(keyColumn) || '..IsName(resultTable) quit $$$ERROR($$$GeneralError, "Invalid table or column name")

    set sql = "SELECT "_$select(max > 0: "TOP "_(+max)_" ", 1: "")_"src."_keyColumn_" AS recordKey FROM "_table_" src"
    set sql = sql_" WHERE src."_keyColumn_" IS NOT NULL"
    if filter '= "" set sql = sql_" AND ("_filter_")"
    set sql = sql_" AND NOT EXISTS (SELECT 1 FROM "_resultTable_" res WHERE res.model = ? AND res.recordKey = src."_keyColumn_" AND res.trainedModel = ?)"
    set sql = sql_" ORDER BY src."_keyColumn
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, info("model"), info("trainedModel"))
    if rs.%SQLCODE < 0 quit $$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set keys($increment(keys)) = rs.%Get("recordKey")
    }
    quit $$$OK
}

/// Scores every waiting record now, without the production. Returns how many were scored.
ClassMethod ScoreWaiting(model As %String, keyColumn As %String, value As %String = "", filter As %String = "", table As %String = "", resultTable As %String = "", Output scored As %Integer) As %Status
{
    set scored = 0
    set sc = ..Waiting(model, keyColumn, filter, table, resultTable, 0, .keys)
    if $$$ISERR(sc) quit sc
    for i = 1:1:+$get(keys) {
        set sc = ..Score(model, keys(i), keyColumn, value, table, resultTable, .result)
        quit:$$$ISERR(sc)
        if result("found") set scored = scored + 1
    }
    quit sc
}

/// The answer kept for a record: answer("predicted"), answer("probability"),
/// answer("trainedModel"), answer("scoredAt"). Returns 0 when there is none.
ClassMethod Kept(model As %String, key As %String, Output answer, resultTable As %String = "") As %Boolean
{
    kill answer
    if (resultTable = "") || ($zconvert(resultTable, "U") = $zconvert(..#RESULTTABLE, "U")) {
        // The utility's own table is read as an object, so a caller needs no SQL privilege on it
        set score = ##class(AdventDesk.RealTimeML.Score).RecordIndexOpen(model, key)
        if '$isobject(score) quit 0
        set answer("predicted") = score.predictedValue, answer("probability") = score.probability
        set answer("trainedModel") = score.trainedModel, answer("scoredAt") = score.scoredAt
        quit 1
    }
    if '..IsName(resultTable) quit 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT predictedValue, probability, trainedModel, scoredAt FROM "_resultTable_" WHERE model = ? AND recordKey = ?", model, key)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit 0
    set answer("predicted") = rs.%Get("predictedValue"), answer("probability") = rs.%Get("probability")
    set answer("trainedModel") = rs.%Get("trainedModel"), answer("scoredAt") = rs.%Get("scoredAt")
    quit 1
}

/// True for a plain SQL name, with or without a schema: letters, digits, "_" and
/// "." only. Names from settings go into the SQL text, so nothing else is let through.
ClassMethod IsName(name As %String) As %Boolean
{
    quit name?1(1A,1"_",1"%").(1AN,1"_",1".")
}

/// A value as a SQL string literal
ClassMethod Literal(value As %String) As %String
{
    quit "'"_$replace(value, "'", "''")_"'"
}

}
