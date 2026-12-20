/// Installs Advent Desk into an InterSystems Supply Chain Orchestrator instance.
/// Every step is idempotent, so Run() is called on each container start.
/// It never deletes or reloads data that is already there.
Class AdventDesk.Setup.Installer
{

/// URL of the REST API
Parameter APIURL = "/api/advent-desk/v1";

/// URL of the web interface (static files built by the frontend)
Parameter UIURL = "/advent-desk";

/// URL of the page that opens the documentation of the API in a browser (api/docs)
Parameter DOCSURL = "/advent-desk/docs";

/// The role of the one application that asks for no account, the answer page of
/// a supplier (AdventDesk.Supplier.PublicApi): the data of the namespace, and
/// nothing else
Parameter REPLYROLE = "AdventDesk_SupplierReply";

/// The role of the other application that asks for no account, what the sign-in
/// screen asks before a sign-in (AdventDesk.API.Public): it reads the database of
/// the namespace, where the code is, and writes nowhere
Parameter WELCOMEROLE = "AdventDesk_Welcome";

/// Default name of the application user
Parameter APPUSER = "sam";

/// Roles of the application user: the SCO business user role that ships with the product
Parameter APPROLES = "SC_SC_Business_User";

/// appDir: where the repository is on the IRIS server (holds frontend/dist).
/// datasetDir: folder with the contest CSV files, empty to skip the data load.
/// today: YYYY-MM-DD to freeze the application date, empty to let it follow the server clock.
/// ui: 0 when there is no built web interface in appDir, so no web application is made for it.
ClassMethod Run(appDir As %String = "", datasetDir As %String = "", today As %String = "", ui As %Boolean = 1) As %Status
{
    set sc = $$$OK
    try {
        write !, "[installer] namespace ", $namespace
        write !, "[installer] web applications"
        $$$ThrowOnError(..CreateWebApps(appDir, ui))
        write !, "[installer] application user"
        $$$ThrowOnError(..EnsureAppUser())
        do ..AllowVersionCheck()
        write !, "[installer] settings"
        $$$ThrowOnError(..InitConfig(today))
        write !, "[installer] dataset"
        $$$ThrowOnError(##class(AdventDesk.Setup.Dataset).LoadIfEmpty(datasetDir))
        write !, "[installer] own dataset"
        do ..LoadOwnDataset(appDir)
        write !, "[installer] application date ", ##class(AdventDesk.Config).Today(), " (", ##class(AdventDesk.Config).Clock(), ")"
        write !, "[installer] humidity forecast"
        do ..SetUpHumidity()
        write !, "[installer] daily feed"
        $$$ThrowOnError(##class(AdventDesk.Feed.Daily).CatchUp(.days))
        write !, "[installer] ", days, " day(s) generated, data ends on ", $zdate(##class(AdventDesk.Feed.Daily).LastDay(), 3)
        $$$ThrowOnError(##class(AdventDesk.Tasks.DailyFeed).Schedule())
        write !, "[installer] production"
        do ..AddToProduction()
        write !, "[installer] scenario analysis"
        do ..SetUpScenarios()
        write !, "[installer] late-delivery model"
        do ..RefreshModel(days > 0)
        write !, "[installer] cubes and Business KPIs"
        do ..SetUpAnalytics()
        write !, "[installer] views for BI tools"
        do ..SetUpViews()
        write !, "[installer] alerts"
        do ..RaiseAlerts()
        do ..RemoveDuplicateIssues()
        write !, "[installer] done"
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// What IPM calls once it has loaded the package (see module.xml). appDir is where
/// the package put its files: own-dataset/ and, when the package was made from a
/// folder with a built web interface, frontend/dist/.
/// There is no shell script around this installation, so the contest dataset is
/// downloaded here when SC_Data has none.
ClassMethod RunPackage(appDir As %String = "") As %Status
{
    // IPM calls this inside its own transaction. Changing the production ends that
    // transaction anyway, and loading the data, training the model and building the
    // cubes should not sit in one. So it is closed here and opened again for IPM.
    set level = $tlevel
    while $tlevel > 0 { tcommit }

    set datasetDir = ""
    if (appDir '= "") && '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        set datasetDir = ##class(%File).NormalizeDirectory("dataset", appDir)
        write !, "[installer] downloading the contest dataset to ", datasetDir
        set sc = ##class(AdventDesk.Setup.Dataset).Fetch(datasetDir, .downloaded)
        if $$$ISERR(sc) {
            write !, "[installer] WARNING: dataset: ", $system.Status.GetOneErrorText(sc)
            write !, "[installer] Advent Desk is installed without data. Check the network and install again."
            set datasetDir = ""
        } else {
            write !, "[installer] ", downloaded, " file(s) downloaded"
        }
    }
    set ui = (appDir '= "") && ##class(%File).Exists(##class(%File).NormalizeDirectory("frontend/dist", appDir)_"index.html")
    set sc = ..Run(appDir, datasetDir, "", ui)

    while $tlevel < level { tstart }
    quit sc
}

/// Has the rules of the alerts look at the desk as it stands now, the model trained
/// and the trucks scored, and sends what they raise over the channels that are on.
/// The nightly task does the same for every new day. A failure is reported but
/// does not stop the installation.
ClassMethod RaiseAlerts()
{
    set sc = ##class(AdventDesk.Alerts.Rules).Run(, .report)
    if $$$ISERR(sc) write !, "[installer] WARNING: alerts: ", $system.Status.GetOneErrorText(sc)
    if $isobject($get(report)) write !, "[installer] ", report.%ToJSON()
}

/// Adds the scoring service and operation to the SCO production. A failure is
/// reported but does not stop the installation: shipments are then scored
/// directly, on installation and by the nightly task.
ClassMethod AddToProduction()
{
    set sc = ##class(AdventDesk.Setup.Production).Install()
    if $$$ISERR(sc) write !, "[installer] WARNING: production: ", $system.Status.GetOneErrorText(sc)
}

/// Puts the template "ShipmentDelay" into the scenario analysis module of SCO and
/// makes the Workflow role its tasks go to, with the application user in it. A
/// failure is reported but does not stop the installation: GET /shipments/{id}/delay
/// then keeps answering from the count of the desk itself.
ClassMethod SetUpScenarios(username As %String = "")
{
    set sc = ##class(AdventDesk.Scenario.Template).Install()
    if $$$ISERR(sc) {
        write !, "[installer] WARNING: scenario analysis template: ", $system.Status.GetOneErrorText(sc)
    } else {
        write !, "[installer] template ", ##class(AdventDesk.Scenario.Template).#NAME, " is in the SCO scenario analysis module"
    }
    if username = "" set username = $system.Util.GetEnviron("ADVENT_DESK_USER")
    if username = "" set username = ..#APPUSER
    set role = ##class(AdventDesk.Scenario.Desk).#ROLE
    try {
        if '##class(EnsLib.Workflow.RoleDefinition).%ExistsId(role) $$$ThrowOnError(##class(EnsLib.Workflow.RoleDefinition).CreateRole(role))
        if '##class(EnsLib.Workflow.UserDefinition).%ExistsId(username) $$$ThrowOnError(##class(EnsLib.Workflow.UserDefinition).CreateUser(username, "Sam, CrunchCo warehouse manager"))
        $$$ThrowOnError(##class(EnsLib.Workflow.RoleDefinition).AddUserToRole(role, username))
        write !, "[installer] Workflow role ", role, " with user ", username
    } catch ex {
        write !, "[installer] WARNING: Workflow role: ", $system.Status.GetOneErrorText(ex.AsStatus())
    }
}

/// Adds the humidity object to the SCO data model and loads the humidity history
/// of the own dataset. A failure is reported but does not stop the installation.
ClassMethod LoadOwnDataset(appDir As %String = "")
{
    set sc = ##class(AdventDesk.Setup.OwnDataset).Load(appDir)
    if $$$ISERR(sc) write !, "[installer] WARNING: own dataset: ", $system.Status.GetOneErrorText(sc)
}

/// Adds the two humidity objects to the SCO data model (the own dataset adds the
/// first one only when its folder is there) and reads the forecast for the first
/// time. A failure is reported but does not stop the installation: without a
/// network the forecast arrives when the production reaches the weather service.
ClassMethod SetUpHumidity()
{
    set sc = ##class(AdventDesk.Setup.OwnDataset).EnsureObject()
    if $$$ISOK(sc) set sc = ##class(AdventDesk.Weather.Forecast).EnsureObject(.created)
    if $$$ISERR(sc) {
        write !, "[installer] WARNING: humidity objects: ", $system.Status.GetOneErrorText(sc)
        quit
    }
    if created write !, "[installer] object ", ##class(AdventDesk.Weather.Forecast).#OBJECT, " added to the SCO data model"
    set sc = ##class(AdventDesk.Weather.Forecast).Refresh(.report)
    write !, "[installer] ", $select($$$ISERR(sc): "WARNING: ", 1: ""), report
}

/// Builds the Advent Desk cubes and creates the SCO Business KPIs that are missing.
/// A failure is reported but does not stop the installation: the Today screen then
/// computes its numbers by SQL and says so (source: sql).
ClassMethod SetUpAnalytics()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        write !, "[installer] no data, cubes and KPIs skipped"
        quit
    }
    set sc = ##class(AdventDesk.Analytics.Kpi).Build()
    if $$$ISERR(sc) write !, "[installer] WARNING: cubes: ", $system.Status.GetOneErrorText(sc)
    set sc = ##class(AdventDesk.Analytics.Kpi).Install(.created)
    if $$$ISERR(sc) write !, "[installer] WARNING: Business KPIs: ", $system.Status.GetOneErrorText(sc)
    write !, "[installer] cubes built, ", created, " Business KPI(s) created"
    // An SCO that got a KPI when the desk counted it another way gets the conditions of today
    set sc = ##class(AdventDesk.Analytics.Kpi).EnsureConditions(.changed)
    if $$$ISERR(sc) write !, "[installer] WARNING: conditions of the Business KPIs: ", $system.Status.GetOneErrorText(sc)
    if changed write !, "[installer] ", changed, " Business KPI(s) count by the conditions of this version now"
    for name = "SupplierOnTimeDelivery", ##class(AdventDesk.Analytics.Kpi).#WINDOWKPI, ##class(AdventDesk.Analytics.Kpi).#ORDERKPI, "InventoryExpiringSoon", "InventoryExpired", "SalesOrdersLate", ##class(AdventDesk.Analytics.Kpi).#HUMIDITYKPI, "HumidityDampDays", "SuppliersOnNaughtyList", "BasketsShort", ##class(AdventDesk.Analytics.Kpi).#REVENUEKPI {
        if ##class(AdventDesk.Analytics.Kpi).Value(name, .value, .raw, .base) {
            write !, "[installer]   ", name, " = ", value, $select(base = "": "", 1: "% ("_raw_" of "_base_")")
        } else {
            write !, "[installer]   WARNING: ", name, " has no value"
        }
    }
    do ..SetUpIssues()
}

/// Makes the read-only views of the schema AdventDesk_BI (AdventDesk.BI.Views).
/// Nobody may read them until an account is made for a BI tool, and that is not
/// done here. A failure is reported and does not stop the installation.
ClassMethod SetUpViews()
{
    set sc = ##class(AdventDesk.BI.Views).Create()
    if $$$ISERR(sc) {
        write !, "[installer] WARNING: views: ", $system.Status.GetOneErrorText(sc)
    } else {
        write !, "[installer] ", $length(##class(AdventDesk.BI.Views).#VIEWS, ","), " views in AdventDesk_BI"
    }
}

/// Has the issue KPIs raise SCO issues: the ones an older installation created
/// without the issue flag get it, and SCO looks at them now instead of a minute
/// later. The analysis process of the production then writes the recommendations.
/// SCO looks by itself every minute too: when that falls on this very moment a
/// record gets two issues, and the second goes here or in RemoveDuplicateIssues.
ClassMethod SetUpIssues()
{
    set sc = ##class(AdventDesk.Analytics.Kpi).EnsureIssues(.changed)
    if $$$ISERR(sc) write !, "[installer] WARNING: issue KPIs: ", $system.Status.GetOneErrorText(sc)
    if changed write !, "[installer] ", changed, " Business KPI(s) now raise issues"
    set sc = ##class(AdventDesk.Issues.Sco).Raise(.report)
    if $$$ISERR(sc) write !, "[installer] WARNING: issues: ", $system.Status.GetOneErrorText(sc)
    set (new, existing, closed, reopened, duplicates) = 0
    set iterator = report.%GetIterator()
    while iterator.%GetNext(.name, .entry) {
        set new = new + entry.new, existing = existing + entry.existing, closed = closed + entry.closed, reopened = reopened + entry.reopened, duplicates = duplicates + entry.duplicates
    }
    write !, "[installer] SCO issues: ", new, " raised, ", existing, " already there, ", closed, " closed, ", reopened, " opened again"
    if duplicates write ", ", duplicates, " duplicate(s) removed"
}

/// The last step: the issues SCO raised by itself in the moment the installer
/// had it look at the issue KPIs are all there by now, and a record that got two
/// issues of one KPI keeps one (AdventDesk.Issues.Sco.RemoveDuplicates).
/// A failure is reported and does not stop the installation.
ClassMethod RemoveDuplicateIssues()
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() quit
    set sc = ##class(AdventDesk.Issues.Sco).RemoveAllDuplicates(.removed)
    if $$$ISERR(sc) write !, "[installer] WARNING: duplicate issues: ", $system.Status.GetOneErrorText(sc)
    if removed write !, "[installer] SCO issues: ", removed, " duplicate(s) removed, raised by SCO at the same moment as by the installer"
}

/// Trains the late-delivery model when there is none and has the shipments on the
/// road scored. A failure here is reported but does not stop the installation: the
/// API answers without the chance of being late until the model is there.
ClassMethod RefreshModel(retrain As %Boolean = 0)
{
    if '##class(AdventDesk.Setup.Dataset).IsLoaded() {
        write !, "[installer] no data, model skipped"
        quit
    }
    set sc = ##class(AdventDesk.ML.LateDelivery).Refresh(retrain, 60, .byProduction, .direct)
    if $$$ISERR(sc) {
        write !, "[installer] WARNING: late-delivery model: ", $system.Status.GetOneErrorText(sc)
        quit
    }
    set model = ##class(AdventDesk.ML.LateDelivery).Model()
    write !, "[installer] model trained on ", model.trainedOn, " deliveries, holdout accuracy ", model.holdout.accuracyPct, "%"
    if model.integratedML {
        write !, "[installer] IntegratedML model ", model.sqlModel, " (", model.trainedModel, ") imported from PMML"
    } else {
        write !, "[installer] WARNING: PMML import failed, scoring in ObjectScript: ", model.importError
    }
    write !, "[installer] shipments scored: ", byProduction, " by the production, ", direct, " directly"
}

ClassMethod InitConfig(today As %String = "") As %Status
{
    quit ##class(AdventDesk.Config).SetToday(today)
}

ClassMethod CreateWebApps(appDir As %String = "", ui As %Boolean = 1) As %Status
{
    set ns = $namespace

    // REST API, password authentication like the SCO APIs
    kill props
    set props("NameSpace") = ns
    set props("DispatchClass") = "AdventDesk.API.Dispatch"
    set props("AutheEnabled") = 32
    set props("Enabled") = 1
    set props("Description") = "Advent Desk REST API"
    set sc = ..CreateWebApp(..#APIURL, .props)
    quit:$$$ISERR(sc) sc

    // Where a supplier answers a question of the desk: no account, the token of
    // the question opens it (AdventDesk.Supplier.PublicApi). Whoever comes in is
    // nobody to IRIS; the application lends him one role, and that role holds the
    // database of this namespace and nothing else: no portal, no SQL, no SCO API.
    set sc = ..EnsureDoorRole(..#REPLYROLE, "Advent Desk: the answer page of a supplier, which has no account", "RW")
    quit:$$$ISERR(sc) sc
    kill props
    set props("NameSpace") = ns
    set props("DispatchClass") = "AdventDesk.Supplier.PublicApi"
    set props("AutheEnabled") = 64
    set props("MatchRoles") = ":"_..#REPLYROLE
    set props("Enabled") = 1
    set props("Description") = "Advent Desk: where a supplier answers a question of the desk, by the token of the question"
    set sc = ..CreateWebApp(##class(AdventDesk.Supplier.PublicApi).#URL, .props)
    quit:$$$ISERR(sc) sc

    // What the sign-in screen asks before anybody has signed in: whether the
    // account of this server is a public one (AdventDesk.API.Public, one route).
    // No account here either, and a role of its own: it reads the database of
    // this namespace, which it needs to run the class, and can write nothing.
    set sc = ..EnsureDoorRole(..#WELCOMEROLE, "Advent Desk: what the sign-in screen asks before a sign-in, read only", "R")
    quit:$$$ISERR(sc) sc
    kill props
    set props("NameSpace") = ns
    set props("DispatchClass") = "AdventDesk.API.Public"
    set props("AutheEnabled") = 64
    set props("MatchRoles") = ":"_..#WELCOMEROLE
    set props("Enabled") = 1
    set props("Description") = "Advent Desk: what the sign-in screen asks before a sign-in, with no account"
    set sc = ..CreateWebApp(##class(AdventDesk.API.Public).#URL, .props)
    quit:$$$ISERR(sc) sc

    // Static files of the web interface, only when the location is known
    if (appDir '= "") && ui {
        kill props
        set props("NameSpace") = ns
        set props("Path") = ##class(%File).NormalizeDirectory("frontend/dist", appDir)
        set props("ServeFiles") = 1
        // IRIS lets a browser keep every answer of such an application for an hour by
        // default, the 404 for a page that is not there yet included. -1 is what
        // %CSP.Response.Expires calls "expire immediately": files and 404s go out with
        // Cache-Control: no-cache, so the browser asks on every visit and gets a short
        // 304 while a file has not changed. A new build is seen at once.
        set props("ServeFilesTimeout") = -1
        set props("Recurse") = 1
        set props("AutheEnabled") = 32
        // The files of the web interface, and of classes only the two behind the
        // WebSocket of the events (AdventDesk.Events.Session, AdventDesk.Events.Socket).
        // Without this any page class of the namespace could be asked for here, and
        // each such request starts a session that holds one of the few places the
        // Community Edition has for signed-in browsers for a quarter of an hour.
        set props("PermittedClasses") = "1""AdventDesk.Events.""1(1""Session"",1""Socket"")"
        set props("Enabled") = 1
        set props("Description") = "Advent Desk web interface"
        set sc = ..CreateWebApp(..#UIURL, .props)
        quit:$$$ISERR(sc) sc
    }

    // The API documents itself at /docs (AdventDesk.API.Docs) and enriches what its
    // routes say from the hand-written contract, when the server has the file
    set contract = $select(appDir = "": "", 1: ##class(%File).NormalizeDirectory("api", appDir)_"openapi.yaml")
    do ##class(AdventDesk.Config).Set("contract", $select((contract '= "") && ##class(%File).Exists(contract): contract, 1: ""))

    // The door to that documentation for a browser: one static page that asks for
    // the account, because the API answers 401 without a challenge (api/docs).
    // No class of the namespace is served from here.
    set door = $select(appDir = "": "", 1: ##class(%File).NormalizeDirectory("api/docs", appDir))
    if (door '= "") && ##class(%File).Exists(door_"index.html") {
        kill props
        set props("NameSpace") = ns
        set props("Path") = door
        set props("ServeFiles") = 1
        set props("ServeFilesTimeout") = -1
        set props("Recurse") = 0
        set props("AutheEnabled") = 32
        set props("PermittedClasses") = "1""-"""
        set props("Enabled") = 1
        set props("Description") = "Advent Desk API documentation, the page that opens it"
        set sc = ..CreateWebApp(..#DOCSURL, .props)
    }
    quit sc
}

/// Creates the account the web interface and the API are used with.
/// The default SCO accounts (SuperUser and others) must change their password in the
/// Management Portal before they can call any REST API, so a fresh instance has no
/// account that works out of the box. This one is a plain SCO business user.
/// Name and password come from the environment (ADVENT_DESK_USER, ADVENT_DESK_PASSWORD).
/// Without a password in the environment nothing is created or changed.
ClassMethod EnsureAppUser(username As %String = "", password As %String = "") As %Status
{
    if username = "" set username = $system.Util.GetEnviron("ADVENT_DESK_USER")
    if password = "" set password = $system.Util.GetEnviron("ADVENT_DESK_PASSWORD")
    if username = "" set username = ..#APPUSER
    if password = "" {
        write !, "[installer] ADVENT_DESK_PASSWORD is not set, no application user created"
        quit $$$OK
    }

    new $namespace
    set $namespace = "%SYS"
    if ##class(Security.Users).Exists(username) {
        set props("Password") = password
        set props("ChangePassword") = 0
        set props("Enabled") = 1
        set props("Roles") = ..#APPROLES
        set sc = ##class(Security.Users).Modify(username, .props)
        write !, "[installer] user ", username, " updated"
    } else {
        set sc = ##class(Security.Users).Create(username, ..#APPROLES, password, "Sam, CrunchCo warehouse manager (Advent Desk)", "SC", , , 0, 1, "Created by AdventDesk.Setup.Installer", , , , , 1, 1)
        write !, "[installer] user ", username, " created with roles ", ..#APPROLES
    }
    quit sc
}

/// Lets the application user read the SCO table of package versions.
/// SCO Workbench asks SCO for its version (GET /api/SC/scdata/v1/backend-version)
/// before it shows anything. The SCO business user role may call that API but not
/// read the table behind it, so the call fails with SQLCODE -99 and Workbench stays
/// on its setup page. This one read privilege is all the application user gets on
/// top of the role. A failure is reported and does not stop the installation.
ClassMethod AllowVersionCheck(username As %String = "")
{
    if username = "" set username = $system.Util.GetEnviron("ADVENT_DESK_USER")
    if username = "" set username = ..#APPUSER
    if $system.Util.GetEnviron("ADVENT_DESK_PASSWORD") = "" quit
    // The name goes into the statement text, so only a plain user name is let through
    if username '? 1A.(1AN,1"_",1".") {
        write !, "[installer] WARNING: user name '", username, "' is not a plain name, version check not allowed"
        quit
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "GRANT SELECT ON SC_Core.Version TO "_username)
    if rs.%SQLCODE < 0 {
        write !, "[installer] WARNING: version check for SCO Workbench: SQLCODE ", rs.%SQLCODE, " ", rs.%Message
    } else {
        write !, "[installer] user ", username, " may read the SCO version (for SCO Workbench)"
    }
}

/// A role an application without an account runs with: the database of this
/// namespace and nothing else. permission is RW for the answer page of a
/// supplier, which writes the answer where the questions and the queues of the
/// production are, and R for what the sign-in screen asks, which only has to
/// run its class. Created once; a role that is there is left as it is.
ClassMethod EnsureDoorRole(role As %String, description As %String, permission As %String) As %Status
{
    set database = ##class(%SYS.Namespace).GetGlobalDest($namespace, "^AdventDesk.Supplier")
    new $namespace
    set $namespace = "%SYS"
    if ##class(Security.Roles).Exists(role) quit $$$OK
    set resource = ##class(SYS.Database).%OpenId($piece(database, "^", 2)).ResourceName
    quit ##class(Security.Roles).Create(role, description, resource_":"_permission)
}

/// Creates the web application or updates it when it already exists
ClassMethod CreateWebApp(name As %String, ByRef props) As %Status
{
    new $namespace
    set $namespace = "%SYS"
    if ##class(Security.Applications).Exists(name) {
        quit ##class(Security.Applications).Modify(name, .props)
    }
    quit ##class(Security.Applications).Create(name, .props)
}

}
