/// REST API of Advent Desk, web application /api/advent-desk/v1.
/// The contract is api/openapi.yaml. A route that is in the contract before it is
/// built answers 501 (Base:NotImplemented), so the frontend can tell "not yet"
/// from a wrong URL.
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

  <!-- Stage 1: data API -->
  <Route Url="/today" Method="GET" Call="AdventDesk.API.Today:Get"/>
  <Route Url="/summary" Method="GET" Call="AdventDesk.API.Summary:Get"/>
  <Route Url="/items" Method="GET" Call="AdventDesk.API.Lots:Items"/>
  <Route Url="/lots/next" Method="GET" Call="AdventDesk.API.Lots:Next"/>
  <Route Url="/lots" Method="GET" Call="AdventDesk.API.Lots:List"/>
  <Route Url="/writeoff" Method="GET" Call="AdventDesk.API.Lots:Writeoff"/>
  <Route Url="/writeoff" Method="POST" Call="AdventDesk.API.Lots:WriteoffPost"/>
  <Route Url="/suppliers" Method="GET" Call="AdventDesk.API.Suppliers:List"/>
  <Route Url="/suppliers/:id" Method="GET" Call="AdventDesk.API.Suppliers:Get"/>
  <Route Url="/stores" Method="GET" Call="AdventDesk.API.Stores:List"/>

  <Route Url="/shipments/inbound" Method="GET" Call="AdventDesk.API.Shipments:Inbound"/>

  <!-- The humidity history of the own dataset, the forecast and its threshold -->
  <Route Url="/humidity/history" Method="GET" Call="AdventDesk.API.Humidity:History"/>
  <Route Url="/humidity" Method="GET" Call="AdventDesk.API.Humidity:Forecast"/>
  <Route Url="/humidity/threshold" Method="PUT" Call="AdventDesk.API.Humidity:SetThreshold"/>

  <!-- Stage 3, by Dec 15 -->
  <Route Url="/issues" Method="GET" Call="AdventDesk.API.Issues:List"/>
  <Route Url="/issues" Method="POST" Call="AdventDesk.API.Issues:Create"/>
  <Route Url="/issues/:id/resolve" Method="POST" Call="AdventDesk.API.Issues:Resolve"/>
  <Route Url="/issues/:id/similar" Method="GET" Call="AdventDesk.API.Issues:Similar"/>
  <Route Url="/advent" Method="GET" Call="AdventDesk.API.Advent:Get"/>

  <!-- Stage 4, by Dec 17 -->
  <Route Url="/baskets" Method="GET" Call="AdventDesk.API.Baskets:List"/>
  <Route Url="/baskets/:id" Method="GET" Call="AdventDesk.API.Baskets:Get"/>

  <!-- Extras -->
  <Route Url="/report.pdf" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
  <Route Url="/events" Method="GET" Call="AdventDesk.API.Base:NotImplemented"/>
</Routes>
}

/// Unhandled errors answer in the same JSON shape as every other error
ClassMethod Http500(ex As %Exception.AbstractException) As %Status
{
    set message = $system.Status.GetOneErrorText(ex.AsStatus())
    quit ##class(AdventDesk.API.Base).SendError("500 Internal Server Error", "internal", message)
}

}
