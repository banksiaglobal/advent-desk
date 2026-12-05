/// The SCO Business KPIs behind the numbers of the Today screen, and the cubes they
/// stand on. The definitions live in SCO (Workbench shows and edits them, the SCO
/// API /api/SC/scbi/v1/kpi/values/{name} answers for them); this class creates the
/// ones that are missing and reads their values for the Advent Desk API.
Class AdventDesk.Analytics.Kpi
{

/// Our cubes. The lot cube depends on the application date.
Parameter DELIVERYCUBE = "AdventDeskDeliveries";

Parameter LOTCUBE = "AdventDeskLots";

/// The SCO cube the KPI of the store deliveries stands on. SCO synchronises it
/// every minute; we also do it right after the feed has written a day.
Parameter STORECUBE = "SalesShipmentCube";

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
    "name": "InventoryExpiringSoon",
    "label": "Lots too close to ship",
    "description": "Share of the warehouse lots that expire within the ship window (21 days) of the application date: they could not reach a store in time.",
    "type": "DeepSee", "baseObject": "ProductInventory", "status": "Active",
    "watchingThreshold": 1, "warningThreshold": 50, "issueKpi": false,
    "deepseeKpiSpec": {
      "namespace": "SC", "cube": "AdventDeskLots", "kpiMeasure": "%COUNT", "valueType": "percentage",
      "baseConditions": ["[Location].[H1].[Location].&[LOC-WARE-001]"],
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
    "description": "Lots past their expiration date on the application date that still have stock. They wait for Sam to write them off.",
    "type": "DeepSee", "baseObject": "ProductInventory", "status": "Active",
    "watchingThreshold": 1, "warningThreshold": 1, "issueKpi": false,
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
                $$$ThrowStatus($$$ERROR($$$GeneralError, "SCO did not create KPI "_name_": "_$select($isobject(answer): answer.%ToJSON(), 1: answer)))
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
    set sc = ..BuildCube(..#DELIVERYCUBE)
    if $$$ISERR(sc) quit sc
    set sc = ..BuildLots()
    if $$$ISERR(sc) quit sc
    quit ..SynchronizeCube(..#STORECUBE)
}

ClassMethod BuildLots() As %Status
{
    set today = ##class(AdventDesk.Config).Today()
    set sc = ..BuildCube(..#LOTCUBE)
    if $$$ISOK(sc) do ##class(AdventDesk.Config).Set("lotCubeDate", today)
    quit sc
}

/// Brings our cubes up to date with the records that changed since they were built.
/// When the application date has moved on, the lot cube is built again instead.
ClassMethod Synchronize() As %Status
{
    set sc = ..SynchronizeCube(..#DELIVERYCUBE)
    set sc = $system.Status.AppendStatus(sc, $select(..LotsAreCurrent(): ..SynchronizeCube(..#LOTCUBE), 1: ..BuildLots()))
    quit $system.Status.AppendStatus(sc, ..SynchronizeCube(..#STORECUBE))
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

/// Calls the SCO KPI API in process: the same code that answers
/// GET /api/SC/scbi/v1/kpi/values/{name}[?expandDimension=]. That code reads its
/// parameters from the web request, so it gets a request of its own here.
ClassMethod Ask(name As %String, expandDimension As %String = "") As %DynamicObject [ Private ]
{
    if ..OnLotCube(name) && '..LotsAreCurrent() quit ""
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
ClassMethod Quietly(api As %RegisteredObject, method As %String, argument) As %DynamicAbstractObject [ Private ]
{
    set device = $io, null = ##class(%Device).GetNullDevice()
    open null
    use null
    try {
        set answer = $method(api, method, argument)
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

/// True for a KPI that is defined on the lot cube
ClassMethod OnLotCube(name As %String) As %Boolean [ Private ]
{
    set iterator = ..Definitions().%GetIterator()
    while iterator.%GetNext(.index, .definition) {
        if definition.name = name return (definition.deepseeKpiSpec.cube = ..#LOTCUBE)
    }
    quit 0
}

}
