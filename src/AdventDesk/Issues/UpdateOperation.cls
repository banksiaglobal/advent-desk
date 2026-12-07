/// A Business Operation that has SCO look at the issue KPIs now: SCO raises an
/// issue for every record that newly meets the conditions of a KPI and closes the
/// issue of a record that no longer does (AdventDesk.Issues.Sco).
Class AdventDesk.Issues.UpdateOperation Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

Method Update(request As AdventDesk.Issues.UpdateRequest, Output response As Ens.Response) As %Status
{
    set sc = ##class(AdventDesk.Issues.Sco).Raise(.report)
    $$$TRACE($select(request.Reason = "": "", 1: request.Reason_": ")_report.%ToJSON())
    quit sc
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="AdventDesk.Issues.UpdateRequest">
    <Method>Update</Method>
  </MapItem>
</MapItems>
}

}
