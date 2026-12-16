/// The SCO Business KPIs behind the numbers of the Today screen, and the cubes they
/// stand on. The definitions live in SCO (Workbench shows and edits them, the SCO
/// API /api/SC/scbi/v1/kpi/values/{name} answers for them); this class creates the
/// ones that are missing and reads their values for the Advent Desk API.
Class AdventDesk.Analytics.Kpi
{

/// Our cubes. The lot cube depends on the application date, and so does the level
/// Window of the delivery cube.
Parameter DELIVERYCUBE = "AdventDeskDeliveries";

/// The KPI on the level Window of the delivery cube: the share on time in the
/// days the supplier numbers are reported on, the headline of the coupon SUP
Parameter WINDOWKPI = "SupplierOnTimeLast7Days";

Parameter LOTCUBE = "AdventDeskLots";

/// The SCO cube the KPI of the store deliveries stands on. SCO synchronises it
/// every minute; we also do it right after the feed has written a day.
Parameter STORECUBE = "SalesShipmentCube";

/// The cube over the days of the humidity forecast. Its class is made on
/// installation (AdventDesk.Analytics.HumidityCube); it depends on the application
/// date, the humidity threshold and the scenario in use.
Parameter HUMIDITYCUBE = "AdventDeskHumidity";

/// The KPI behind the humidity alert. Its warning threshold is the humidity
/// threshold of the desk, its watching threshold lies HUMIDITYWATCHGAP below.
Parameter HUMIDITYKPI = "WarehouseHumidityHigh";

Parameter HUMIDITYWATCHGAP = 10;

/// The cube over the suppliers: how each one stands in the reported week. It
/// depends on the application date and on the deliveries, so it is built again
/// every night.
Parameter SUPPLIERCUBE = "AdventDeskSuppliers";

Parameter BASKETCUBE = "AdventDeskBaskets";

/// The cube over the closed purchase orders: on time or late by the supply
/// shipments that carried them. SC.Data.PurchaseOrder keeps no record of changes
/// for cube synchronisation, so the cube is built again when the orders or the
/// deliveries have changed.
Parameter ORDERCUBE = "AdventDeskPurchaseOrders";

/// The KPI of the purchase orders, the second half of contest task 1
Parameter ORDERKPI = "PurchaseOrdersOnTime";

/// The SCO cube over the lines of the store orders, which the revenue KPI stands
/// on. SCO synchronises it every minute; we also do it right after the feed has
/// written a day.
Parameter REVENUECUBE = "SalesOrderLineCube";

/// The KPI of the revenue, and its dimension by basket
Parameter REVENUEKPI = "RevenueByBasket";

Parameter REVENUEDIMENSION = "basket";

/// The KPIs that raise SCO issues, each with the kind of issue it raises
/// (the IssueSource of the Advent Desk API). SCO raises one issue per record that
/// meets the conditions of the KPI and closes it when the record no longer does.
Parameter ISSUEKINDS = "InventoryExpired:expiry,HumidityDampDays:humidity,SuppliersOnNaughtyList:supplier,BasketsShort:basket";

/// The KPI definitions in the format of POST /api/SC/scbi/v1/kpi/definitions.
/// A percentage KPI is kpiConditions within baseConditions. A condition is one
/// member of a cube level: SCO 1.7.3 takes nothing else.
XData Definitions [ MimeType = application/json ]
{
[
  {
    "name": "SupplierOnTimeDelivery",
    "label": "Suppliers on time",
    "description": "Share of supply deliveries that arrived on or before the committed day. Break it down with expandDimension=supplier or expandDimension=week.",
    "type": "DeepSee", "baseObject": "SupplyShipment", "status": "Active",
    "watchingThreshold": 75, "warningThreshold": 50, "issueKpi": false,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskDeliveries", "kpiMeasure": "%COUNT", "valueType": "percentage",
      "baseConditions": ["[Status].[H1].[Status].&[Delivered]"],
      "kpiConditions": ["[Punctuality].[H1].[Punctuality].&[On time]"],
      "kpiDimensions": [
        {"name": "supplier", "label": "Supplier", "cubeDimension": "[Supplier].[H1].[Supplier]"},
        {"name": "supplierName", "label": "Supplier name", "cubeDimension": "[SupplierName].[H1].[Name]"},
        {"name": "week", "label": "Week of delivery", "cubeDimension": "[DeliveryWeek].[H1].[Week]"}
      ]
    }
  },
  {
    "name": "SupplierOnTimeLast7Days",
    "label": "Suppliers on time, last 7 days",
    "description": "Share of the supply deliveries of the last 7 days, up to the application date, that arrived on or before the committed day. The headline of the Today screen; SupplierOnTimeDelivery is the same share over all deliveries.",
    "type": "DeepSee", "baseObject": "SupplyShipment", "status": "Active",
    "watchingThreshold": 75, "warningThreshold": 50, "issueKpi": false,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskDeliveries", "kpiMeasure": "%COUNT", "valueType": "percentage",
      "baseConditions": ["[Window].[H1].[Window].&[Last 7 days]"],
      "kpiConditions": ["[Punctuality].[H1].[Punctuality].&[On time]"],
      "kpiDimensions": [
        {"name": "supplier", "label": "Supplier", "cubeDimension": "[Supplier].[H1].[Supplier]"},
        {"name": "supplierName", "label": "Supplier name", "cubeDimension": "[SupplierName].[H1].[Name]"}
      ]
    }
  },
  {
    "name": "PurchaseOrdersOnTime",
    "label": "Purchase orders on time",
    "description": "Share of the closed purchase orders whose every supply shipment arrived on or before its committed day. Break it down with expandDimension=supplier or expandDimension=week.",
    "type": "DeepSee", "baseObject": "PurchaseOrder", "status": "Active",
    "watchingThreshold": 75, "warningThreshold": 50, "issueKpi": false,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskPurchaseOrders", "kpiMeasure": "%COUNT", "valueType": "percentage",
      "baseConditions": ["[Status].[H1].[Status].&[Delivered]"],
      "kpiConditions": ["[Punctuality].[H1].[Punctuality].&[On time]"],
      "kpiDimensions": [
        {"name": "supplier", "label": "Supplier", "cubeDimension": "[Supplier].[H1].[Supplier]"},
        {"name": "supplierName", "label": "Supplier name", "cubeDimension": "[SupplierName].[H1].[Name]"},
        {"name": "week", "label": "Week of the last delivery", "cubeDimension": "[CompletionWeek].[H1].[Week]"}
      ]
    }
  },
  {
    "name": "InventoryExpiringSoon",
    "label": "Lots too close to ship",
    "description": "Share of the warehouse lots with stock that expire within the ship window (21 days) of the application date: they could not reach a store in time.",
    "type": "DeepSee", "baseObject": "ProductInventory", "status": "Active",
    "watchingThreshold": 1, "warningThreshold": 50, "issueKpi": false,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskLots", "kpiMeasure": "%COUNT", "valueType": "percentage",
      "baseConditions": ["[Location].[H1].[Location].&[LOC-WARE-001]", "[Stock].[H1].[Stock].&[In stock]"],
      "kpiConditions": ["[LotStatus].[H1].[Status].&[Too close to ship]"],
      "kpiDimensions": [
        {"name": "part", "label": "Part", "cubeDimension": "[Product].[H1].[Product]"},
        {"name": "partName", "label": "Part name", "cubeDimension": "[ProductName].[H1].[Name]"}
      ]
    }
  },
  {
    "name": "InventoryExpired",
    "label": "Expired lots on the shelves",
    "description": "Expired lots that still have stock on the application date. Each raises an issue until Sam writes it off.",
    "type": "DeepSee", "baseObject": "ProductInventory", "status": "Active",
    "watchingThreshold": 1, "warningThreshold": 1,
    "issueKpi": true, "analysisService": "Advent Desk issue analysis", "defaultIssueSeverity": 2,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskLots", "kpiMeasure": "%COUNT", "valueType": "raw",
      "kpiConditions": ["[LotStatus].[H1].[Status].&[Expired]"],
      "kpiDimensions": [
        {"name": "part", "label": "Part", "cubeDimension": "[Product].[H1].[Product]"},
        {"name": "partName", "label": "Part name", "cubeDimension": "[ProductName].[H1].[Name]"}
      ]
    }
  },
  {
    "name": "SalesOrdersLate",
    "label": "Late store deliveries",
    "description": "Share of the deliveries to stores that arrived after the committed time. On the SCO cube SalesShipmentCube.",
    "type": "DeepSee", "baseObject": "SalesShipment", "status": "Active",
    "watchingThreshold": 33.3, "warningThreshold": 50, "issueKpi": false,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "SalesShipmentCube", "kpiMeasure": "%COUNT", "valueType": "percentage",
      "baseConditions": ["[status].[H1].[status].&[Delivered]"],
      "kpiConditions": ["[actualVsCommittedDelivery].[H1].[status].&[Late]"],
      "kpiDimensions": [
        {"name": "store", "label": "Store", "cubeDimension": "[customer].[H1].[name]"}
      ]
    }
  },
  {
    "name": "RevenueByBasket",
    "label": "Revenue of the store orders",
    "description": "Value of the lines of the store orders, in the currency of the orders. Break it down with expandDimension=basket for the revenue of each basket. On the SCO cube SalesOrderLineCube.",
    "type": "DeepSee", "baseObject": "SalesOrderLine", "status": "Active", "issueKpi": false,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "SalesOrderLineCube", "kpiMeasure": "lineValue", "valueType": "raw",
      "kpiDimensions": [
        {"name": "basket", "label": "Basket", "cubeDimension": "[productBrand].[H1].[productName]"}
      ]
    }
  },
  {
    "name": "WarehouseHumidityHigh",
    "label": "Dampest day ahead",
    "description": "Highest daily average of the relative humidity forecast for the warehouse over the next 7 days, percent. A day is damp when its average is above the warning threshold. PUT /humidity/threshold of the Advent Desk API changes that threshold.",
    "type": "DeepSee", "baseObject": "HumidityDay", "status": "Active",
    "watchingThreshold": 70, "warningThreshold": 80, "issueKpi": false,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskHumidity", "kpiMeasure": "HumidityAhead", "valueType": "raw",
      "kpiDimensions": [
        {"name": "day", "label": "Day", "cubeDimension": "[Day].[H1].[Day]"}
      ]
    }
  },
  {
    "name": "HumidityDampDays",
    "label": "Damp days ahead",
    "description": "Days of the next 7 with a forecast daily humidity above the threshold of WarehouseHumidityHigh. Each raises an issue.",
    "type": "DeepSee", "baseObject": "HumidityDay", "status": "Active",
    "watchingThreshold": 1, "warningThreshold": 3,
    "issueKpi": true, "analysisService": "Advent Desk issue analysis", "defaultIssueSeverity": 3,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskHumidity", "kpiMeasure": "%COUNT", "valueType": "raw",
      "kpiConditions": ["[Outlook].[H1].[Outlook].&[Damp]"],
      "kpiDimensions": [
        {"name": "day", "label": "Day", "cubeDimension": "[Day].[H1].[Day]"}
      ]
    }
  },
  {
    "name": "SuppliersOnNaughtyList",
    "label": "Suppliers on the naughty list",
    "description": "Suppliers that delivered almost nothing on time in the reported week. Each raises an issue.",
    "type": "DeepSee", "baseObject": "Supplier", "status": "Active",
    "watchingThreshold": 1, "warningThreshold": 2,
    "issueKpi": true, "analysisService": "Advent Desk issue analysis", "defaultIssueSeverity": 2,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskSuppliers", "kpiMeasure": "%COUNT", "valueType": "raw",
      "kpiConditions": ["[Week].[H1].[Standing].&[Naughty list]"],
      "kpiDimensions": [
        {"name": "supplierName", "label": "Supplier name", "cubeDimension": "[SupplierName].[H1].[Name]"}
      ]
    }
  },
  {
    "name": "BasketsShort",
    "label": "Baskets short by Christmas Eve",
    "description": "Baskets the warehouse cannot build for the demand plan even if every truck on the road arrives. Each raises an issue.",
    "type": "DeepSee", "baseObject": "Product", "status": "Active",
    "watchingThreshold": 1, "warningThreshold": 2,
    "issueKpi": true, "analysisService": "Advent Desk issue analysis", "defaultIssueSeverity": 1,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskBaskets", "kpiMeasure": "%COUNT", "valueType": "raw",
      "kpiConditions": ["[Board].[H1].[Standing].&[Short]"],
      "kpiDimensions": [
        {"name": "basket", "label": "Basket", "cubeDimension": "[Basket].[H1].[Name]"}
      ]
    }
  }
]
}

/// The definitions of the XData block as a dynamic array
ClassMethod Definitions() As %DynamicArray
{
    set xdata = ##class(%Dictionary.CompiledXData).%OpenId($classname()_"||Definitions")
    quit [].%FromJSON(xdata.Data)
}

/// Creates the KPI definitions SCO does not have yet. A definition that is already
/// there is left alone: thresholds changed in SCO Workbench are kept.
ClassMethod Install(Output created As %Integer) As %Status
{
    set sc = $$$OK, created = 0
    try {
        set api = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
        set iterator = ..Definitions().%GetIterator()
        while iterator.%GetNext(.index, .definition) {
            // SCO takes the body apart while it reads it, so the name is kept aside
            set name = definition.name
            continue:+api.GetKpiIdByName(name)>0
            set answer = ..Quietly(api, "CreateKpiDefinition", definition)
            if +api.GetKpiIdByName(name) '> 0 {
                // The others are still created
                set sc = $system.Status.AppendStatus(sc, $$$ERROR($$$GeneralError, "SCO did not create KPI "_name_": "_$select($isobject(answer): answer.%ToJSON(), 1: answer)))
                continue
            }
            set created = created + 1
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Builds our cubes from scratch. The lot cube is built for the application date
/// of this moment, which is remembered so a reader can tell when it is out of date.
ClassMethod Build() As %Status
{
    set sc = ..BuildDeliveries()
    if $$$ISERR(sc) quit sc
    set sc = ..BuildLots()
    if $$$ISERR(sc) quit sc
    set sc = ..SynchronizeCube(..#STORECUBE)
    if $$$ISERR(sc) quit sc
    set sc = ..SynchronizeCube(..#REVENUECUBE)
    if $$$ISERR(sc) quit sc
    set sc = ..BuildOrders()
    if $$$ISERR(sc) quit sc
    set sc = ..BuildCube(..#SUPPLIERCUBE)
    if $$$ISERR(sc) quit sc
    set sc = ..BuildCube(..#BASKETCUBE)
    // The humidity cube stands apart: without it the other KPIs still work
    quit $system.Status.AppendStatus(sc, ..BuildHumidity())
}

/// Builds the cube of the purchase orders, and remembers what it was built for
ClassMethod BuildOrders() As %Status
{
    set key = ..OrdersKey()
    set sc = ..BuildCube(..#ORDERCUBE)
    if $$$ISOK(sc) do ##class(AdventDesk.Config).Set("orderCubeKey", key)
    quit sc
}

/// True when the cube of the purchase orders was built for the closed orders and
/// the deliveries of this moment
ClassMethod OrdersAreCurrent() As %Boolean
{
    quit ##class(AdventDesk.Config).Get("orderCubeKey") = ..OrdersKey()
}

/// What the cube of the purchase orders depends on: an order enters it when it is
/// closed, and its verdict is settled by then, because every shipment of a closed
/// order has arrived
ClassMethod OrdersKey() As %String [ Private ]
{
    set (orders, deliveries) = 0
    &sql(SELECT COUNT(*) INTO :orders FROM SC_Data.PurchaseOrder WHERE orderStatus = 'Closed')
    &sql(SELECT COUNT(*) INTO :deliveries FROM SC_Data.SupplyShipment WHERE status = 'Delivered')
    quit orders_"|"_deliveries
}

/// Builds the delivery cube for the application date of this moment: its level
/// Window is the last 7 days up to that date
ClassMethod BuildDeliveries() As %Status
{
    set today = ##class(AdventDesk.Config).Today()
    set sc = ..BuildCube(..#DELIVERYCUBE)
    if $$$ISOK(sc) do ##class(AdventDesk.Config).Set("deliveryCubeDate", today)
    quit sc
}

/// True when the delivery cube was built for the application date of this moment
ClassMethod DeliveriesAreCurrent() As %Boolean
{
    quit ##class(AdventDesk.Config).Get("deliveryCubeDate") = ##class(AdventDesk.Config).Today()
}

ClassMethod BuildLots() As %Status
{
    set today = ##class(AdventDesk.Config).Today()
    set sc = ..BuildCube(..#LOTCUBE)
    if $$$ISOK(sc) do ##class(AdventDesk.Config).Set("lotCubeDate", today)
    quit sc
}

/// Brings our cubes up to date with the records that changed since they were built.
/// When the application date has moved on, the lot cube and the delivery cube are
/// built again instead.
/// The cube of the purchase orders cannot be synchronised (see ORDERCUBE): it is
/// built again when an order was closed or a shipment delivered since its build.
/// The supplier cube, the basket cube and the humidity cube are small and are always built again,
/// the humidity cube after the days of the storm scenario have been moved to the
/// new date.
ClassMethod Synchronize() As %Status
{
    set sc = $select(..DeliveriesAreCurrent(): ..SynchronizeCube(..#DELIVERYCUBE), 1: ..BuildDeliveries())
    set sc = $system.Status.AppendStatus(sc, $select(..LotsAreCurrent(): ..SynchronizeCube(..#LOTCUBE), 1: ..BuildLots()))
    set sc = $system.Status.AppendStatus(sc, ..SynchronizeCube(..#STORECUBE))
    set sc = $system.Status.AppendStatus(sc, ..SynchronizeCube(..#REVENUECUBE))
    if '..OrdersAreCurrent() set sc = $system.Status.AppendStatus(sc, ..BuildOrders())
    set sc = $system.Status.AppendStatus(sc, ..BuildCube(..#SUPPLIERCUBE))
    set sc = $system.Status.AppendStatus(sc, ..BuildCube(..#BASKETCUBE))
    quit $system.Status.AppendStatus(sc, ##class(AdventDesk.Weather.Forecast).Roll())
}

/// Builds the humidity cube, making its class first when that is needed. What the
/// cube was built for is remembered, so a reader can tell when it is out of date.
ClassMethod BuildHumidity() As %Status
{
    set sc = ##class(AdventDesk.Analytics.HumidityCube).Ensure()
    if $$$ISERR(sc) quit sc
    set key = ..HumidityKey()
    set sc = ..BuildCube(..#HUMIDITYCUBE)
    if $$$ISOK(sc) do ##class(AdventDesk.Config).Set("humidityCubeKey", key)
    quit sc
}

/// True when the humidity cube was built for the application date, the threshold
/// and the scenario of this moment
ClassMethod HumidityIsCurrent() As %Boolean
{
    quit ##class(AdventDesk.Config).Get("humidityCubeKey") = ..HumidityKey()
}

ClassMethod HumidityKey() As %String [ Private ]
{
    quit ##class(AdventDesk.Config).Today()_"|"_##class(AdventDesk.Config).HumidityThreshold()_"|"_##class(AdventDesk.Weather.Forecast).Scenario()
}

/// After a lot changed (a write-off): only the lot cube, and never an error for the caller
ClassMethod SynchronizeLots()
{
    try {
        if ..LotsAreCurrent() do ..SynchronizeCube(..#LOTCUBE, 2, 1)
    } catch ex {
    }
}

/// Synchronises one cube, quietly, trying again when another process holds it
ClassMethod SynchronizeCube(cube As %String, attempts As %Integer = 5, pause As %Integer = 5) As %Status
{
    set sc = $$$OK
    for attempt = 1:1:attempts {
        try {
            set sc = ##class(%DeepSee.Utils).%SynchronizeCube(cube, 0)
        } catch ex {
            set sc = ex.AsStatus()
        }
        quit:$$$ISOK(sc)
        if attempt < attempts hang pause
    }
    quit sc
}

/// True when the lot cube was built for the application date of this moment
ClassMethod LotsAreCurrent() As %Boolean
{
    quit ##class(AdventDesk.Config).Get("lotCubeDate") = ##class(AdventDesk.Config).Today()
}

/// Builds one cube, quietly. Another process may hold the cube for a moment
/// (SCO synchronises cubes every minute), so the build is tried again.
ClassMethod BuildCube(cube As %String, attempts As %Integer = 5, pause As %Integer = 5) As %Status
{
    set sc = $$$OK
    for attempt = 1:1:attempts {
        try {
            set sc = ##class(%DeepSee.Utils).%BuildCube(cube, 1, 0)
        } catch ex {
            set sc = ex.AsStatus()
        }
        quit:$$$ISOK(sc)
        if attempt < attempts hang pause
    }
    quit sc
}

/// The value of a KPI as SCO computes it. For a percentage KPI value is the share
/// in percent with one decimal (SCO itself rounds to a whole number), raw is the
/// count behind it and base the count it is a share of. For a raw KPI value and raw
/// are the same and base is "". Returns 0 when SCO has no answer; a KPI on the lot
/// cube also has none while that cube is out of date.
ClassMethod Value(name As %String, Output value As %Numeric, Output raw As %Numeric, Output base As %Numeric) As %Boolean
{
    set (value, raw, base) = ""
    set answer = ..Ask(name)
    if '$isobject(answer) || '$isobject(answer.values) || (answer.values.%Size() '= 1) quit 0
    quit ..Read(answer.values.%Get(0), .value, .raw, .base)
}

/// The value of a KPI for every member of one of its dimensions:
/// values(label) = $listbuild(value, raw, base). Returns 0 when SCO has no answer.
ClassMethod Breakdown(name As %String, dimension As %String, Output values) As %Boolean
{
    kill values
    set answer = ..Ask(name, dimension)
    if '$isobject(answer) || '$isobject(answer.values) || (answer.expandDimension '= dimension) quit 0
    set iterator = answer.values.%GetIterator()
    while iterator.%GetNext(.index, .entry) {
        continue:'..Read(entry, .value, .raw, .base)
        set values(entry.label) = $listbuild(value, raw, base)
    }
    quit 1
}

/// The kind of issue a KPI of ours raises: expiry, humidity or supplier.
/// "" for any other KPI.
ClassMethod IssueKind(name As %String) As %String
{
    if name = "" quit ""
    set kinds = ..#ISSUEKINDS
    for i = 1:1:$length(kinds, ",") {
        if $zconvert($piece($piece(kinds, ",", i), ":", 1), "U") = $zconvert(name, "U") return $piece($piece(kinds, ",", i), ":", 2)
    }
    quit ""
}

/// The KPIs of ours that raise issues, as a $list
ClassMethod IssueKpis() As %List
{
    set list = ""
    for i = 1:1:$length(..#ISSUEKINDS, ",") {
        set list = list_$listbuild($piece($piece(..#ISSUEKINDS, ",", i), ":", 1))
    }
    quit list
}

/// Makes the KPIs of ISSUEKINDS raise issues in an SCO that got them before they
/// did: the issue flag, the analysis service, the severity of a new issue and the
/// description (it becomes the first text of an issue, and SCO keeps 128
/// characters of it) are written into the definition SCO has. Thresholds and
/// everything else stay as they are in SCO. changed counts the definitions written.
ClassMethod EnsureIssues(Output changed As %Integer) As %Status
{
    set sc = $$$OK, changed = 0
    // The SCO code sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set api = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
        set iterator = ..Definitions().%GetIterator()
        while iterator.%GetNext(.index, .ours) {
            continue:..IssueKind(ours.name)=""
            set name = ours.name
            set theirs = ..Definition(name)
            continue:'$isobject(theirs)
            continue:(+theirs.issueKpi=1)&&(theirs.analysisService=ours.analysisService)&&(theirs.defaultIssueSeverity=ours.defaultIssueSeverity)&&($length(theirs.description)<=128)
            do theirs.%Set("issueKpi", 1, "boolean")
            set theirs.analysisService = ours.analysisService
            do theirs.%Set("defaultIssueSeverity", ours.defaultIssueSeverity, "number")
            if $length(theirs.description) > 128 set theirs.description = ours.description
            set answer = ..Quietly(api, "UpdateKpiDefinition", name, theirs)
            set theirs = ..Definition(name)
            if '$isobject(theirs) || (+theirs.issueKpi '= 1) {
                set sc = $system.Status.AppendStatus(sc, $$$ERROR($$$GeneralError, "SCO did not update KPI "_name_": "_$select($isobject(answer): answer.%ToJSON(), 1: answer)))
                continue
            }
            set changed = changed + 1
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Makes the conditions of our KPIs in SCO the ones of the Definitions block, in
/// an SCO that got a KPI when the desk counted it another way: InventoryExpiringSoon
/// was a share of every row of a lot, the empty ones with them, and is a share of
/// the lots with stock. What a KPI counts is the desk's to say, because the
/// coupons count the same by SQL and the two must agree. The base conditions, the
/// KPI conditions and the description are written into the definition SCO has;
/// thresholds, the issue settings and everything else stay as they are in SCO.
/// changed counts the definitions written.
ClassMethod EnsureConditions(Output changed As %Integer) As %Status
{
    set sc = $$$OK, changed = 0
    // The SCO code sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set api = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
        set iterator = ..Definitions().%GetIterator()
        while iterator.%GetNext(.index, .ours) {
            set name = ours.name
            set theirs = ..Definition(name)
            continue:'$isobject(theirs)||'$isobject(theirs.deepseeKpiSpec)||'$isobject(ours.deepseeKpiSpec)
            set wanted = ..Conditions(ours.deepseeKpiSpec)
            continue:..Conditions(theirs.deepseeKpiSpec)=wanted
            for key = "baseConditions", "kpiConditions" {
                if $isobject(ours.deepseeKpiSpec.%Get(key)) { do theirs.deepseeKpiSpec.%Set(key, [].%FromJSON(ours.deepseeKpiSpec.%Get(key).%ToJSON())) } else { do theirs.deepseeKpiSpec.%Remove(key) }
            }
            set theirs.description = ours.description
            set answer = ..Quietly(api, "UpdateKpiDefinition", name, theirs)
            set theirs = ..Definition(name)
            if '$isobject(theirs) || '$isobject(theirs.deepseeKpiSpec) || (..Conditions(theirs.deepseeKpiSpec) '= wanted) {
                set sc = $system.Status.AppendStatus(sc, $$$ERROR($$$GeneralError, "SCO did not update the conditions of KPI "_name_": "_$select($isobject(answer): answer.%ToJSON(), 1: answer)))
                continue
            }
            set changed = changed + 1
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// The conditions of a KPI specification in one string, to compare two of them
ClassMethod Conditions(spec As %DynamicObject) As %String [ Private ]
{
    set text = ""
    for key = "baseConditions", "kpiConditions" {
        set text = text_key_"="_$select($isobject(spec.%Get(key)): spec.%Get(key).%ToJSON(), 1: "[]")_";"
    }
    quit text
}

/// The definition of a KPI as SCO has it now, "" when it has none
ClassMethod Definition(name As %String) As %DynamicObject
{
    set definition = ""
    try {
        set api = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
        if +api.GetKpiIdByName(name) > 0 {
            set object = api.GetKpiDefinitionByName(name)
            if $isobject(object) {
                do object.%JSONExportToString(.json)
                set definition = {}.%FromJSON(json)
            }
        }
    } catch ex {
        set definition = ""
    }
    quit definition
}

/// A threshold of a KPI as SCO has it now ("watching" or "warning"), the default
/// when SCO has no such KPI. Changing a threshold in SCO Workbench changes the
/// colours in Advent Desk.
ClassMethod Threshold(name As %String, which As %String, default As %Numeric = "") As %Numeric
{
    set value = ""
    try {
        set api = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
        if +api.GetKpiIdByName(name) > 0 {
            set definition = api.GetKpiDefinitionByName(name)
            if $isobject(definition) set value = $select(which = "warning": definition.warningThreshold, 1: definition.watchingThreshold)
        }
    } catch ex {
        set value = ""
    }
    quit $select(value = "": default, 1: +value)
}

/// Writes the thresholds of a KPI into its definition in SCO, the way SCO Workbench
/// does: SCO takes the whole definition back. found is 0 when SCO has no such KPI,
/// and nothing is written then.
ClassMethod SetThresholds(name As %String, watching As %Numeric, warning As %Numeric, Output found As %Boolean) As %Status
{
    set found = 0
    set definition = ..Definition(name)
    if '$isobject(definition) quit $$$OK
    set found = 1
    if (definition.watchingThreshold = watching) && (definition.warningThreshold = warning) quit $$$OK
    set sc = $$$OK
    // The SCO code sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        do definition.%Set("watchingThreshold", watching, "number")
        do definition.%Set("warningThreshold", warning, "number")
        set api = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
        set answer = ..Quietly(api, "UpdateKpiDefinition", name, definition)
        if ..Threshold(name, "warning") '= warning {
            set sc = $$$ERROR($$$GeneralError, "SCO did not update KPI "_name_": "_$select($isobject(answer): answer.%ToJSON(), 1: answer))
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Calls the SCO KPI API in process: the same code that answers
/// GET /api/SC/scbi/v1/kpi/values/{name}[?expandDimension=]. That code reads its
/// parameters from the web request, so it gets a request of its own here.
ClassMethod Ask(name As %String, expandDimension As %String = "") As %DynamicObject [ Private ]
{
    if '..IsCurrent(name) quit ""
    // It also sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    set answer = ""
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        if expandDimension '= "" set %request.Data("expandDimension", 1) = expandDimension
        set api = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
        if +api.GetKpiIdByName(name) > 0 set answer = ..Quietly(api, "GetKpiValue", name)
    } catch ex {
        set answer = ""
    }
    quit answer
}

/// Calls a method of the SCO API implementation with the output device switched
/// off: outside a web request that code prints what it was given, and inside one
/// anything printed would end up in the middle of our JSON.
ClassMethod Quietly(api As %RegisteredObject, method As %String, argument, second) As %DynamicAbstractObject
{
    set device = $io, null = ##class(%Device).GetNullDevice()
    open null
    use null
    try {
        if $data(second) {
            set answer = $method(api, method, argument, second)
        } else {
            set answer = $method(api, method, argument)
        }
    } catch ex {
        use device
        close null
        throw ex
    }
    use device
    close null
    quit answer
}

ClassMethod Read(entry As %DynamicObject, Output value As %Numeric, Output raw As %Numeric, Output base As %Numeric) As %Boolean [ Private ]
{
    set (value, raw, base) = ""
    if '$isobject(entry) || (entry.value = "") quit 0
    if $isobject(entry.details) {
        set raw = +entry.details.rawValue, base = +entry.details.baseValue
        set value = ##class(AdventDesk.Core.Dates).Pct(raw, base)
    } else {
        set value = +entry.value, raw = value
    }
    quit 1
}

/// True when the cube a KPI of ours stands on is up to date: the lot cube, the
/// level Window of the delivery cube and the humidity cube are built for a date, and a number read from yesterday's cube
/// would be yesterday's; the cube of the purchase orders is built for the orders
/// that were closed by then
ClassMethod IsCurrent(name As %String) As %Boolean
{
    set cube = ""
    set iterator = ..Definitions().%GetIterator()
    while iterator.%GetNext(.index, .definition) {
        if definition.name = name set cube = definition.deepseeKpiSpec.cube quit
    }
    if cube = ..#LOTCUBE quit ..LotsAreCurrent()
    // Of the delivery cube only the KPI of the last 7 days depends on the date
    if name = ..#WINDOWKPI quit ..DeliveriesAreCurrent()
    if cube = ..#HUMIDITYCUBE quit ..HumidityIsCurrent()
    if cube = ..#ORDERCUBE quit ..OrdersAreCurrent()
    quit 1
}

}
