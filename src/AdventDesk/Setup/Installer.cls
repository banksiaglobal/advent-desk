/// Installs Advent Desk into an InterSystems Supply Chain Orchestrator instance.
/// Every step is idempotent, so Run() is called on each container start.
/// It never deletes or reloads data that is already there.
Class AdventDesk.Setup.Installer
{

/// URL of the REST API
Parameter APIURL = "/api/advent-desk/v1";

/// URL of the web interface (static files built by the frontend)
Parameter UIURL = "/advent-desk";

/// Default name of the application user
Parameter APPUSER = "sam";

/// Roles of the application user: the SCO business user role that ships with the product
Parameter APPROLES = "SC_SC_Business_User";

/// appDir: where the repository is on the IRIS server (holds frontend/dist).
/// datasetDir: folder with the contest CSV files, empty to skip the data load.
/// today: YYYY-MM-DD to freeze the application date, empty to let it follow the server clock.
ClassMethod Run(appDir As %String = "", datasetDir As %String = "", today As %String = "") As %Status
{
    set sc = $$$OK
    try {
        write !, "[installer] namespace ", $namespace
        write !, "[installer] web applications"
        $$$ThrowOnError(..CreateWebApps(appDir))
        write !, "[installer] application user"
        $$$ThrowOnError(..EnsureAppUser())
        write !, "[installer] settings"
        $$$ThrowOnError(..InitConfig(today))
        write !, "[installer] dataset"
        $$$ThrowOnError(##class(AdventDesk.Setup.Dataset).LoadIfEmpty(datasetDir))
        write !, "[installer] application date ", ##class(AdventDesk.Config).Today(), " (", ##class(AdventDesk.Config).Clock(), ")"
        write !, "[installer] daily feed"
        $$$ThrowOnError(##class(AdventDesk.Feed.Daily).CatchUp(.days))
        write !, "[installer] ", days, " day(s) generated, data ends on ", $zdate(##class(AdventDesk.Feed.Daily).LastDay(), 3)
        $$$ThrowOnError(##class(AdventDesk.Tasks.DailyFeed).Schedule())
        write !, "[installer] production"
        do ..AddToProduction()
        write !, "[installer] late-delivery model"
        do ..RefreshModel(days > 0)
        write !, "[installer] cubes and Business KPIs"
        do ..SetUpAnalytics()
        write !, "[installer] done"
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Adds the scoring service and operation to the SCO production. A failure is
/// reported but does not stop the installation: shipments are then scored
/// directly, on installation and by the nightly task.
ClassMethod AddToProduction()
{
    set sc = ##class(AdventDesk.Setup.Production).Install()
    if $$$ISERR(sc) write !, "[installer] WARNING: production: ", $system.Status.GetOneErrorText(sc)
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
    for name = "SupplierOnTimeDelivery", "InventoryExpiringSoon", "InventoryExpired", "SalesOrdersLate" {
        if ##class(AdventDesk.Analytics.Kpi).Value(name, .value, .raw, .base) {
            write !, "[installer]   ", name, " = ", value, $select(base = "": "", 1: "% ("_raw_" of "_base_")")
        } else {
            write !, "[installer]   WARNING: ", name, " has no value"
        }
    }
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

ClassMethod CreateWebApps(appDir As %String = "") As %Status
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

    // Static files of the web interface, only when the location is known
    if appDir '= "" {
        kill props
        set props("NameSpace") = ns
        set props("Path") = ##class(%File).NormalizeDirectory("frontend/dist", appDir)
        set props("ServeFiles") = 1
        set props("Recurse") = 1
        set props("AutheEnabled") = 32
        set props("Enabled") = 1
        set props("Description") = "Advent Desk web interface"
        set sc = ..CreateWebApp(..#UIURL, .props)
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
