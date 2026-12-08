/// Read-only SQL for a BI tool (Apache Superset, anything that speaks JDBC or ODBC):
/// five views in the schema AdventDesk_BI, and an account that may read them and
/// nothing else.
///
///   AdventDesk_BI.Lots               a lot on the shelves, with its status on the application date
///   AdventDesk_BI.SupplyDeliveries   a delivered supply shipment: on time or late, by supplier and week
///   AdventDesk_BI.StoreDeliveries    a delivered store shipment: late or not, by store
///   AdventDesk_BI.HumidityDays       a day of the humidity forecast in use, with its outlook
///   AdventDesk_BI.HumidityReadings   an hour of the humidity history and forecast (the own dataset)
///
/// Text columns keep their case when a tool groups by them (%EXACT).
/// A day is a timestamp at midnight: the Python driver Superset uses gives a DATE
/// back as a number when a query groups by it.
/// The statuses come from the methods the cubes and the REST API use
/// (AdventDesk.Analytics.Facts), so a number in a BI tool agrees with the desk.
/// The views are made on every installation. The account is made only when asked:
/// EnableReader(), which scripts/superset.sh calls.
Class AdventDesk.BI.Views
{

/// The views, in the order they are made
Parameter VIEWS = "Lots,SupplyDeliveries,StoreDeliveries,HumidityDays,HumidityReadings";

/// The SQL functions the views call
Parameter FUNCTIONS = "LotStatus,Punctuality,DaysLate,DeliveryWeek,Outlook";

/// The role of the reader: may open an SQL connection, and read the five views
Parameter ROLE = "AdventDesk_BI_Reader";

/// Makes the views, or makes them again. Nothing else changes.
ClassMethod Create() As %Status
{
    set sc = $$$OK
    for n = 1:1:$length(..#VIEWS, ",") {
        set view = $piece(..#VIEWS, ",", n)
        set rs = ##class(%SQL.Statement).%ExecDirect(, "CREATE OR REPLACE VIEW AdventDesk_BI."_view_" AS "_..Definition(view))
        if rs.%SQLCODE < 0 set sc = $$$ADDSC(sc, $$$ERROR($$$GeneralError, "View AdventDesk_BI."_view_": SQLCODE "_rs.%SQLCODE_" "_rs.%Message))
    }
    quit sc
}

/// The SELECT of a view
ClassMethod Definition(view As %String) As %String
{
    if view = "Lots" {
        quit "SELECT i.uid AS lotId, %EXACT(i.productId) AS itemId, %EXACT(p.name) AS itemName, %EXACT(i.siteLocationId) AS locationId, "_
             "i.quantity AS quantity, CAST(CAST(i.expirationDate AS DATE) AS TIMESTAMP) AS expirationDate, "_
             "AdventDesk_BI.LotStatus(i.quantity, i.expirationDate) AS status "_
             "FROM SC_Data.ProductInventory i LEFT JOIN SC_Data.Product p ON p.uid = i.productId"
    }
    if view = "SupplyDeliveries" {
        quit "SELECT s.uid AS shipmentId, %EXACT(s.supplierId) AS supplierId, %EXACT(u.name) AS supplierName, "_
             "CAST(CAST(s.committedTimeOfArrival AS DATE) AS TIMESTAMP) AS committedDay, CAST(CAST(s.actualTimeOfArrival AS DATE) AS TIMESTAMP) AS arrivedDay, "_
             "CAST(CAST(AdventDesk_BI.DeliveryWeek(s.status, s.actualTimeOfArrival) AS DATE) AS TIMESTAMP) AS weekStart, "_
             "AdventDesk_BI.Punctuality(s.status, s.committedTimeOfArrival, s.actualTimeOfArrival) AS punctuality, "_
             "AdventDesk_BI.DaysLate(s.committedTimeOfArrival, s.actualTimeOfArrival) AS daysLate "_
             "FROM SC_Data.SupplyShipment s LEFT JOIN SC_Data.Supplier u ON u.uid = s.supplierId "_
             "WHERE s.status = 'Delivered' AND s.actualTimeOfArrival IS NOT NULL AND s.committedTimeOfArrival IS NOT NULL"
    }
    if view = "StoreDeliveries" {
        // Late as GET /stores and the KPI SalesOrdersLate count it: after the committed time
        quit "SELECT s.uid AS shipmentId, %EXACT(s.customerId) AS storeId, %EXACT(c.name) AS storeName, "_
             "CAST(CAST(s.committedTimeOfArrival AS DATE) AS TIMESTAMP) AS committedDay, CAST(CAST(s.actualTimeOfArrival AS DATE) AS TIMESTAMP) AS arrivedDay, "_
             "CASE WHEN s.actualTimeOfArrival > s.committedTimeOfArrival THEN 'Late' ELSE 'Not late' END AS arrival, "_
             "CASE WHEN s.actualTimeOfArrival > s.committedTimeOfArrival THEN 1 ELSE 0 END AS late "_
             "FROM SC_Data.SalesShipment s LEFT JOIN SC_Data.Customer c ON c.uid = s.customerId "_
             "WHERE s.status = 'Delivered' AND s.actualTimeOfArrival IS NOT NULL AND s.committedTimeOfArrival IS NOT NULL"
    }
    if view = "HumidityDays" {
        quit "SELECT CAST(CAST(d.forecastDate AS DATE) AS TIMESTAMP) AS day, %EXACT(d.locationId) AS locationId, %EXACT(d.scenario) AS scenario, "_
             "d.humidity AS humidity, d.peakHumidity AS peakHumidity, d.lowHumidity AS lowHumidity, "_
             "d.temperature AS temperature, d.precipitation AS precipitation, %EXACT(d.source) AS source, "_
             "AdventDesk_BI.Outlook(d.forecastDate, d.humidity, d.scenario) AS outlook "_
             "FROM SC_Data.HumidityDay d "_
             "WHERE AdventDesk_BI.Outlook(d.forecastDate, d.humidity, d.scenario) <> 'Not in use'"
    }
    if view = "HumidityReadings" {
        quit "SELECT r.readingTime AS readingTime, CAST(CAST(r.readingTime AS DATE) AS TIMESTAMP) AS day, %EXACT(r.locationId) AS locationId, "_
             "r.relativeHumidity AS relativeHumidity, r.temperature AS temperature, r.dewPoint AS dewPoint, "_
             "r.precipitation AS precipitation, %EXACT(r.kind) AS kind, %EXACT(r.source) AS source "_
             "FROM SC_Data.HumidityReading r"
    }
    quit ""
}

/// Makes the account of a BI tool, or resets its password: it may open an SQL
/// connection to this namespace, SELECT from the five views, and read the
/// definitions of properties and indices in the class dictionary (a driver asks
/// for them to describe a view). No table, no global, no method of a class, no
/// web application.
/// Name and password come from the environment when they are not given
/// (ADVENT_DESK_BI_USER, ADVENT_DESK_BI_PASSWORD). Without a password nothing is made.
ClassMethod EnableReader(username As %String = "", password As %String = "") As %Status
{
    if username = "" set username = $system.Util.GetEnviron("ADVENT_DESK_BI_USER")
    if password = "" set password = $system.Util.GetEnviron("ADVENT_DESK_BI_PASSWORD")
    if username = "" set username = "advent_bi"
    if password = "" quit $$$ERROR($$$GeneralError, "ADVENT_DESK_BI_PASSWORD is not set: no account for BI tools was made")
    if username '? 1A.(1AN,1"_") quit $$$ERROR($$$GeneralError, "'"_username_"' is not a plain user name")
    $$$QuitOnError(..Create())

    $$$QuitOnError(..Account(username, password, $namespace, "%Service_SQL:U,"_..DatabaseResource()_":R"))

    set sc = $$$OK
    for n = 1:1:$length(..#VIEWS, ",") {
        set sc = $$$ADDSC(sc, ..Grant("SELECT ON AdventDesk_BI."_$piece(..#VIEWS, ",", n)))
    }
    for n = 1:1:$length(..#FUNCTIONS, ",") {
        set sc = $$$ADDSC(sc, ..Grant("EXECUTE ON AdventDesk_BI."_$piece(..#FUNCTIONS, ",", n)))
    }
    // sqlalchemy-iris joins the class dictionary when it lists the columns of a view
    // and when it looks for its indices. Definitions, no data: without them a BI
    // tool cannot show a column list, and Superset does not take a view as a dataset.
    set sc = $$$ADDSC(sc, ..Grant("SELECT ON %Dictionary.PropertyDefinition"))
    set sc = $$$ADDSC(sc, ..Grant("SELECT ON %Dictionary.IndexDefinition"))
    quit sc
}

/// The role and the user, in %SYS. In a method of its own, so that the namespace
/// is this one again when it returns.
ClassMethod Account(username As %String, password As %String, namespace As %String, resources As %String) As %Status [ Private ]
{
    new $namespace
    set $namespace = "%SYS"
    if ##class(Security.Roles).Exists(..#ROLE) {
        set props("Resources") = resources
        $$$QuitOnError(##class(Security.Roles).Modify(..#ROLE, .props))
    } else {
        $$$QuitOnError(##class(Security.Roles).Create(..#ROLE, "Reads the Advent Desk views for BI tools (schema AdventDesk_BI)", resources))
    }
    kill props
    if '##class(Security.Users).Exists(username, .user) {
        quit ##class(Security.Users).Create(username, ..#ROLE, password, "Advent Desk BI reader", namespace, , , 0, 1, ..#COMMENT)
    }
    // Never an account somebody else made: this one gets a password and loses its other roles
    if user.Comment '= ..#COMMENT quit $$$ERROR($$$GeneralError, "User '"_username_"' exists and was not made for BI tools: choose another name")
    kill user
    set props("Password") = password, props("ChangePassword") = 0, props("Enabled") = 1, props("Roles") = ..#ROLE
    quit ##class(Security.Users).Modify(username, .props)
}

/// What EnableReader() writes into the account it makes, and how it knows its own
Parameter COMMENT = "Created by AdventDesk.BI.Views";

/// Removes the account of a BI tool, and the role when no other account has it.
/// The views stay.
ClassMethod DisableReader(username As %String = "") As %Status
{
    if username = "" set username = $system.Util.GetEnviron("ADVENT_DESK_BI_USER")
    if username = "" set username = "advent_bi"
    new $namespace
    set $namespace = "%SYS"
    if ##class(Security.Users).Exists(username, .user) {
        if user.Comment '= ..#COMMENT quit $$$ERROR($$$GeneralError, "User '"_username_"' was not made for BI tools: it is left as it is")
        kill user
        $$$QuitOnError(##class(Security.Users).Delete(username))
    }
    if '##class(Security.Roles).Exists(..#ROLE) quit $$$OK
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM Security.Users")
    set held = 0
    while (rs.%SQLCODE = 0) && rs.%Next() {
        kill props
        if ##class(Security.Users).Get(rs.%Get("Name"), .props) && ((","_$get(props("Roles"))_",") [ (","_..#ROLE_",")) set held = 1
    }
    if held quit $$$OK
    quit ##class(Security.Roles).Delete(..#ROLE)
}

/// For the command line: makes the account ("enable") or removes it ("disable"),
/// and says what happened.
///   iris session IRIS -U SC '##class(AdventDesk.BI.Views).Reader()'
ClassMethod Reader(action As %String = "enable")
{
    set username = $system.Util.GetEnviron("ADVENT_DESK_BI_USER")
    if username = "" set username = "advent_bi"
    if action = "disable" {
        set sc = ..DisableReader(username), done = "BI account "_username_" removed"
    } else {
        set sc = ..EnableReader(username), done = "BI account "_username_" may read the views of AdventDesk_BI"
    }
    write !, $select($$$ISOK(sc): done, 1: "FAILED: "_$system.Status.GetOneErrorText(sc)), !
}

/// Is there an account of this name that EnableReader() made?
ClassMethod HasReader(username As %String = "advent_bi") As %Boolean
{
    new $namespace
    set $namespace = "%SYS"
    if '##class(Security.Users).Exists(username, .user) quit 0
    quit user.Comment = ..#COMMENT
}

ClassMethod Grant(what As %String) As %Status [ Private ]
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "GRANT "_what_" TO "_..#ROLE)
    if rs.%SQLCODE < 0 quit $$$ERROR($$$GeneralError, "GRANT "_what_": SQLCODE "_rs.%SQLCODE_" "_rs.%Message)
    quit $$$OK
}

/// The resource of the database this namespace keeps its data in
ClassMethod DatabaseResource() As %String
{
    set directory = ##class(%SYS.Namespace).GetGlobalDest($namespace)
    new $namespace
    set $namespace = "%SYS"
    set database = ##class(SYS.Database).%OpenId($piece(directory, "^", 2))
    quit $select($isobject(database) && (database.ResourceName '= ""): database.ResourceName, 1: "%DB_%DEFAULT")
}

/// The SQL functions of the views: the rules of AdventDesk.Analytics.Facts

ClassMethod LotStatus(quantity As %Numeric, expiration As %String) As %String [ SqlName = LotStatus, SqlProc ]
{
    quit ##class(AdventDesk.Analytics.Facts).LotStatus(quantity, expiration)
}

ClassMethod Punctuality(status As %String, committed As %String, arrived As %String) As %String [ SqlName = Punctuality, SqlProc ]
{
    quit ##class(AdventDesk.Analytics.Facts).Punctuality(status, committed, arrived)
}

ClassMethod DaysLate(committed As %String, arrived As %String) As %Integer [ SqlName = DaysLate, SqlProc ]
{
    quit ##class(AdventDesk.Analytics.Facts).DaysLate(committed, arrived)
}

ClassMethod DeliveryWeek(status As %String, arrived As %String) As %String [ SqlName = DeliveryWeek, SqlProc ]
{
    quit ##class(AdventDesk.Analytics.Facts).DeliveryWeek(status, arrived)
}

ClassMethod Outlook(date As %String, humidity As %Numeric, scenario As %String) As %String [ SqlName = Outlook, SqlProc ]
{
    quit ##class(AdventDesk.Analytics.Facts).Outlook(date, humidity, scenario)
}

}
