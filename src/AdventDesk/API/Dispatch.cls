/// REST API of Advent Desk, web application /api/advent-desk/v1.
/// The contract is api/openapi.yaml. Routes that are in the contract but not
/// built yet answer 501, so the frontend can tell "not yet" from a wrong URL.
Class AdventDesk.API.Dispatch Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter HandleCorsRequest = 1;

Parameter UseSession = 0;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/meta" Method="GET" Call="AdventDesk.API.Meta:Get"/>

  <!-- Stage 1, by Dec 9 -->
  <Route Url="/today" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/items" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/lots/next" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/lots" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/writeoff" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>

  <!-- Stage 2, by Dec 12 -->
  <Route Url="/suppliers" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/suppliers/:id" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/shipments/inbound" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/stores" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>

  <!-- Stage 3, by Dec 15 -->
  <Route Url="/humidity" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/humidity/threshold" Method="PUT" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/issues" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/issues" Method="POST" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/issues/:id/resolve" Method="POST" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/issues/:id/similar" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/advent" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>

  <!-- Stage 4, by Dec 17 -->
  <Route Url="/baskets" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/baskets/:id" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
</Routes>
}

/// Unhandled errors answer in the same JSON shape as every other error
ClassMethod Http500(ex As %Exception.AbstractException) As %Status
{
    set message = $system.Status.GetOneErrorText(ex.AsStatus())
    quit ##class(AdventDesk.API.Base).SendError("500 Internal Server Error", "internal", message)
}

}
