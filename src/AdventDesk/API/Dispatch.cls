/// REST API of Advent Desk, web application /api/advent-desk/v1.
/// The contract is api/openapi.yaml. A route that is in the contract before it is
/// built answers 501 (Base:NotImplemented), so the frontend can tell "not yet"
/// from a wrong URL.
/// 
/// The class documents itself: GET /docs is an interactive page built from the
/// UrlMap below and enriched from the contract, GET /openapi.json and
/// /openapi.yaml are the description behind it (see AdventDesk.API.Docs).
Class AdventDesk.API.Dispatch Extends AdventDesk.API.Docs
{

Parameter DOCSTITLE = "Advent Desk API";


Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

/// No page of another origin is answered: the web interface is served from the
/// address of the API (and the Vite dev server passes /api on), so no call to it
/// crosses origins. 0 and not empty: whatever the CORS allow-list of the web
/// application says, and whatever the default handler of the IRIS version does
/// with an Origin, no Access-Control header leaves here.
Parameter HandleCorsRequest = 0;

Parameter UseSession = 0;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/meta" Method="GET" Call="AdventDesk.API.Meta:Get"/>

  <!-- Stage 1: data API -->
  <Route Url="/today" Method="GET" Call="AdventDesk.API.Today:Get"/>
  <Route Url="/today/todos/:key/done" Method="PUT" Call="AdventDesk.API.Today:SetDone"/>
  <Route Url="/today/todos/:key/done" Method="DELETE" Call="AdventDesk.API.Today:ClearDone"/>
  <Route Url="/summary" Method="GET" Call="AdventDesk.API.Summary:Get"/>

  <!-- The night shift: what the desk did and prepared while nobody was there -->
  <Route Url="/night" Method="GET" Call="AdventDesk.API.Night:Get"/>
  <Route Url="/night/run" Method="POST" Call="AdventDesk.API.Night:Run"/>
  <Route Url="/night/policy" Method="GET" Call="AdventDesk.API.Night:Policy"/>
  <Route Url="/night/policy" Method="PUT" Call="AdventDesk.API.Night:SetPolicy"/>
  <Route Url="/night/actions/:id/approve" Method="POST" Call="AdventDesk.API.Night:Approve"/>
  <Route Url="/night/actions/:id/reject" Method="POST" Call="AdventDesk.API.Night:Reject"/>
  <Route Url="/night/actions/:id/cancel" Method="POST" Call="AdventDesk.API.Night:Cancel"/>

  <Route Url="/items" Method="GET" Call="AdventDesk.API.Lots:Items"/>
  <Route Url="/lots/next" Method="GET" Call="AdventDesk.API.Lots:Next"/>
  <Route Url="/lots" Method="GET" Call="AdventDesk.API.Lots:List"/>
  <Route Url="/writeoff" Method="GET" Call="AdventDesk.API.Lots:Writeoff"/>
  <Route Url="/writeoff" Method="POST" Call="AdventDesk.API.Lots:WriteoffPost"/>
  <Route Url="/suppliers" Method="GET" Call="AdventDesk.API.Suppliers:List"/>
  <Route Url="/suppliers/word" Method="GET" Call="AdventDesk.API.Requests:Word"/>
  <Route Url="/suppliers/:id" Method="GET" Call="AdventDesk.API.Suppliers:Get"/>
  <Route Url="/stores" Method="GET" Call="AdventDesk.API.Stores:List"/>

  <!-- Following a call through: the call sheet of a supplier and what it promised -->
  <Route Url="/suppliers/:id/call-sheet" Method="GET" Call="AdventDesk.API.Promises:CallSheet"/>
  <Route Url="/suppliers/:id/promises" Method="GET" Call="AdventDesk.API.Promises:List"/>
  <Route Url="/suppliers/:id/promises" Method="POST" Call="AdventDesk.API.Promises:Create"/>

  <Route Url="/shipments/inbound" Method="GET" Call="AdventDesk.API.Shipments:Inbound"/>
  <Route Url="/shipments/map" Method="GET" Call="AdventDesk.API.Map:Get"/>
  <Route Url="/shipments/:id/request" Method="POST" Call="AdventDesk.API.Requests:Ask"/>
  <Route Url="/supplier-requests" Method="GET" Call="AdventDesk.API.Requests:List"/>
  <Route Url="/supplier-requests/demo" Method="POST" Call="AdventDesk.API.Requests:Demo"/>
  <Route Url="/shipments/:id/delay" Method="GET" Call="AdventDesk.API.Shipments:Delay"/>
  <Route Url="/shipments/:id/scenario" Method="POST" Call="AdventDesk.API.Scenario:Ask"/>
  <Route Url="/tasks" Method="GET" Call="AdventDesk.API.Scenario:Tasks"/>
  <Route Url="/tasks/:id/complete" Method="POST" Call="AdventDesk.API.Scenario:Complete"/>

  <!-- The humidity history of the own dataset, the forecast and its threshold -->
  <Route Url="/humidity/history" Method="GET" Call="AdventDesk.API.Humidity:History"/>
  <Route Url="/humidity" Method="GET" Call="AdventDesk.API.Humidity:Forecast"/>
  <Route Url="/humidity/threshold" Method="PUT" Call="AdventDesk.API.Humidity:SetThreshold"/>
  <!-- The humidity over the map of the trucks at a moment: a layer for that map -->
  <Route Url="/humidity/grid" Method="GET" Call="AdventDesk.API.Humidity:Grid"/>

  <!-- Stage 3, by Dec 15 -->
  <Route Url="/issues" Method="GET" Call="AdventDesk.API.Issues:List"/>
  <Route Url="/issues" Method="POST" Call="AdventDesk.API.Issues:Create"/>
  <Route Url="/issues/:id/resolve" Method="POST" Call="AdventDesk.API.Issues:Resolve"/>
  <Route Url="/issues/:id/similar" Method="GET" Call="AdventDesk.API.Issues:Similar"/>
  <Route Url="/advent" Method="GET" Call="AdventDesk.API.Advent:Get"/>

  <!-- Stage 4, by Dec 17 -->
  <Route Url="/baskets" Method="GET" Call="AdventDesk.API.Baskets:List"/>
  <Route Url="/baskets/:id" Method="GET" Call="AdventDesk.API.Baskets:Get"/>

  <!-- Order now: the decision of the Baskets screen as a purchase order in SCO -->
  <Route Url="/baskets/:id/order" Method="GET" Call="AdventDesk.API.Orders:Proposal"/>
  <Route Url="/baskets/:id/order" Method="POST" Call="AdventDesk.API.Orders:Place"/>
  <Route Url="/orders" Method="GET" Call="AdventDesk.API.Orders:List"/>
  <Route Url="/orders/:id/cancel" Method="POST" Call="AdventDesk.API.Orders:Cancel"/>

  <!-- Alerts: what the desk tells before it is opened, and how it sends it out -->
  <Route Url="/alerts" Method="GET" Call="AdventDesk.API.Alerts:List"/>
  <Route Url="/alerts/read" Method="POST" Call="AdventDesk.API.Alerts:Read"/>
  <Route Url="/alerts/settings" Method="GET" Call="AdventDesk.API.Alerts:Settings"/>
  <Route Url="/alerts/settings" Method="PUT" Call="AdventDesk.API.Alerts:SetSettings"/>
  <Route Url="/alerts/test" Method="POST" Call="AdventDesk.API.Alerts:Test"/>

  <!-- A question in plain words, answered from the calculations of the desk -->
  <Route Url="/ask" Method="POST" Call="AdventDesk.API.Ask:Post"/>
  <Route Url="/ask/examples" Method="GET" Call="AdventDesk.API.Ask:Examples"/>

  <!-- The desk for AI assistants: the Model Context Protocol, every message a POST -->
  <Route Url="/mcp" Method="POST" Call="AdventDesk.API.Mcp:Post"/>

  <!-- The late-delivery model against what happened -->
  <Route Url="/model/late-delivery/accuracy" Method="GET" Call="AdventDesk.API.Model:LateDeliveryAccuracy"/>

  <!-- The four tasks of the contest with a figure of the day each -->
  <Route Url="/contest" Method="GET" Call="AdventDesk.API.Contest:Get"/>

  <!-- The portfolio of decisions: what to pay for tonight under a budget -->
  <Route Url="/portfolio" Method="GET" Call="AdventDesk.API.Portfolio:Get"/>
  <Route Url="/portfolio/curve" Method="GET" Call="AdventDesk.API.Portfolio:Curve"/>
  <Route Url="/portfolio/run" Method="POST" Call="AdventDesk.API.Portfolio:Run"/>

  <!-- Extras -->
  <Route Url="/report.pdf" Method="GET" Call="AdventDesk.API.Report:Pdf"/>
  <Route Url="/events" Method="GET" Call="AdventDesk.API.Events:List"/>
</Routes>
}

/// A request that looks ahead (?today=YYYY-MM-DD, see AdventDesk.Config) or plays
/// a humidity scenario (?scenario=storm, see AdventDesk.Weather.Forecast) does so
/// from here to its answer and no longer: a process serves many requests.
ClassMethod Page(skipheader As %Boolean = 1) As %Status
{
    do ..EndWhatIf()
    set sc = ##super(skipheader)
    do ..EndWhatIf()
    quit sc
}

ClassMethod EndWhatIf() [ Private ]
{
    do ##class(AdventDesk.Config).EndPreview()
    do ##class(AdventDesk.Weather.Forecast).EndPlay()
}

/// ?today=YYYY-MM-DD on a GET: the answer is the one of that day, with the data as
/// it is now. ?scenario=storm on a GET: the answer is the one of the storm week of
/// the own dataset, whatever the weather is. Only reading: nothing is written off,
/// logged or closed on a day that has not come or in a week that is only played.
ClassMethod OnPreDispatch(pUrl As %String, pMethod As %String, ByRef pContinue As %Boolean) As %Status
{
    set date = $get(%request.Data("today", 1)), scenario = $get(%request.Data("scenario", 1))
    if (date = "") && (scenario = "") quit $$$OK
    if '$listfind($listbuild("GET", "HEAD", "OPTIONS"), $zconvert(pMethod, "U")) {
        set pContinue = 0
        if date '= "" quit ##class(AdventDesk.API.Base).BadRequest("'today' looks at a later day and changes nothing: it goes with GET only.")
        quit ##class(AdventDesk.API.Base).BadRequest("'scenario' plays a week and changes nothing: it goes with GET only.")
    }
    if date '= "" {
        set sc = ##class(AdventDesk.Config).StartPreview(date)
        if $$$ISERR(sc) {
            set pContinue = 0
            set text = $system.Status.GetOneErrorText(sc)
            quit ##class(AdventDesk.API.Base).BadRequest("'today': "_$select(text [ ": ": $piece(text, ": ", 2, *), 1: text))
        }
    }
    if scenario '= "" {
        set sc = ##class(AdventDesk.Weather.Forecast).Play(scenario)
        if $$$ISERR(sc) {
            set pContinue = 0
            do ##class(AdventDesk.Config).EndPreview()
            set text = $system.Status.GetOneErrorText(sc)
            quit ##class(AdventDesk.API.Base).BadRequest("'scenario': "_$select(text [ ": ": $piece(text, ": ", 2, *), 1: text))
        }
    }
    quit $$$OK
}

/// The hand-written contract, api/openapi.yaml of the repository, where the
/// installer found it on this server
ClassMethod DocsContractSource() As %String
{
    quit ##class(AdventDesk.Config).Get("contract")
}

/// Unhandled errors answer in the same JSON shape as every other error
ClassMethod Http500(ex As %Exception.AbstractException) As %Status
{
    set message = $system.Status.GetOneErrorText(ex.AsStatus())
    quit ##class(AdventDesk.API.Base).SendError("500 Internal Server Error", "internal", message)
}

}
