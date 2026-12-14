/// Looks every few seconds whether SCO has answered the scenario analyses the
/// desk asked for, and takes each one on from there: AdventDesk.Scenario.Desk.Follow().
/// SCO runs a scenario analysis in its production and tells nobody when it is
/// done, so somebody has to look; in the production the look runs with the rights
/// of the production, which the user of the API does not have.
Class AdventDesk.Scenario.WatchService Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    set sc = ##class(AdventDesk.Scenario.Desk).Follow(.report)
    if $isobject(report) && ((report.completed + report.failed + report.tasks) > 0) $$$LOGINFO("Scenario analyses: "_report.%ToJSON())
    quit sc
}

}
