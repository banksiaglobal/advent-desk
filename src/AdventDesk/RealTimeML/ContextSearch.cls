/// Fills the dropdown lists of the utility's settings in the production configuration page
Class AdventDesk.RealTimeML.ContextSearch Extends %ZEN.Portal.ContextSearch
{

/// The IntegratedML models of the namespace
ClassMethod Models(Output pCaption As %String, Output pTopResults, Output pResults, ByRef pParms As %String, pSearchKey As %String = "") As %Status
{
    kill pResults, pTopResults
    set pCaption = "IntegratedML models"
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT MODEL_NAME FROM INFORMATION_SCHEMA.ML_MODELS ORDER BY MODEL_NAME")
    if rs.%SQLCODE < 0 quit $$$OK
    while rs.%Next() {
        set pResults($increment(count)) = rs.%Get("MODEL_NAME")
    }
    quit $$$OK
}

}
