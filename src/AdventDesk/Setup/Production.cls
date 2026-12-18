/// Adds the Advent Desk items to the SCO production. A namespace runs one
/// production, and in SCO that is SC.Core.BP.SCDefaultProduction, so the items are
/// added to it. Items that are already there are left as they are, with whatever
/// settings they were given in the Management Portal.
Class AdventDesk.Setup.Production
{

/// Scores a supply shipment with the late-delivery model
Parameter OPERATION = "Advent Desk late delivery risk";

/// Sends every supply shipment on the road that has no chance yet to the operation
Parameter SERVICE = "Advent Desk new shipments";

/// Keeps the weather forecast in the SCO data model
Parameter WEATHEROPERATION = "Advent Desk humidity store";

/// Reads the weather forecast for the warehouse every hour
Parameter WEATHERSERVICE = "Advent Desk weather forecast";

/// Analyses an SCO issue and writes the recommendation. The issue KPIs name this
/// item as their analysis service, so the name is the one in AdventDesk.Issues.Sco.
Parameter ANALYSIS = "Advent Desk issue analysis";

/// Has SCO look at the issue KPIs at once, when the REST API asks for it
Parameter ISSUEOPERATION = "Advent Desk issue update";

/// Where the REST API asks: a service without an adapter
Parameter ISSUESERVICE = "Advent Desk issue desk";

/// An impact rule of the scenario analysis template, as a BPL process: the
/// template names this item (AdventDesk.Scenario.Template)
Parameter BASKETSLOST = "Advent Desk baskets lost";

/// The call action of the scenario analysis template: the Workflow task for the
/// warehouse manager. The template names this item.
Parameter TRUCKCALL = "Advent Desk truck call";

/// Hands the Workflow tasks of the role out: the item is named after the role
/// (AdventDesk.Scenario.Desk)
Parameter WORKFLOW = "Warehouse manager";

/// Looks whether SCO has answered the scenario analyses the desk asked for
Parameter SCENARIOSERVICE = "Advent Desk scenario watch";

/// Completes a Workflow task with its answer, when the REST API asks for it
Parameter TASKOPERATION = "Advent Desk task answer";

/// Where the REST API asks: a service without an adapter
Parameter TASKSERVICE = "Advent Desk task desk";

/// Where the REST API and the answer page hand a question to a supplier, and its
/// answer, into the production: a service without an adapter
Parameter SUPPLIERSERVICE = "Advent Desk supplier desk";

/// Writes to the supplier and defers its response until the answer is in. The
/// process names this item.
Parameter SUPPLIEROPERATION = "Advent Desk supplier request";

/// The rounds: asks about the trucks at risk, reads the answers of the Telegram chat
Parameter SUPPLIERROUNDS = "Advent Desk supplier rounds";

/// Simulated suppliers: idle unless ADVENT_DESK_SUPPLIER_SIMULATOR is set
Parameter SUPPLIERSIMULATOR = "Advent Desk supplier simulator";

/// Writes the purchase orders of the "order now" button with the SCO Data API
Parameter ORDEROPERATION = "Advent Desk purchase order";

/// Where the REST API asks for a purchase order: a service without an adapter
Parameter ORDERSERVICE = "Advent Desk order desk";

Parameter CATEGORY = "Advent Desk";

/// Seconds an item gets to stop when it is restarted: longer than the weather
/// service waits for Open-Meteo
Parameter STOPTIMEOUT = 30;

/// The production of the namespace: the running one, or the one that ran last
ClassMethod Name() As %String
{
    set name = ##class(Ens.Director).GetActiveProductionName()
    if name = "" set name = $get(^Ens.Configuration("csp", "LastProduction"))
    quit name
}

ClassMethod Install() As %Status
{
    set sc = $$$OK
    try {
        set name = ..Name()
        if name = "" throw ##class(%Exception.General).%New("Production", 5001, , "The namespace has no production")
        set production = ##class(Ens.Config.Production).%OpenId(name, , .sc)
        $$$ThrowOnError(sc)

        set added = 0
        if '$isobject(production.FindItemByConfigName(..#OPERATION)) {
            set item = ..NewItem(..#OPERATION, "AdventDesk.RealTimeML.ScoreOperation", "Asks the IntegratedML model LateDelivery for the chance that a supply shipment arrives late")
            do ..Setting(item, "Host", "Model", ##class(AdventDesk.ML.LateDelivery).#NAME)
            do ..Setting(item, "Host", "ProbabilityOf", ##class(AdventDesk.ML.LateDelivery).#LATEVALUE)
            do ..Setting(item, "Host", "SourceTable", ##class(AdventDesk.ML.LateDelivery).#TABLE)
            do ..Setting(item, "Host", "KeyColumn", ##class(AdventDesk.ML.LateDelivery).#KEYCOLUMN)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#SERVICE)) {
            set item = ..NewItem(..#SERVICE, "AdventDesk.RealTimeML.NewRecordService", "Watches the supply shipments on the road and has each new one scored")
            do ..Setting(item, "Host", "TargetConfigName", ..#OPERATION)
            do ..Setting(item, "Host", "Filter", ##class(AdventDesk.ML.LateDelivery).#FILTER)
            do ..Setting(item, "Adapter", "CallInterval", 5)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#WEATHEROPERATION)) {
            set item = ..NewItem(..#WEATHEROPERATION, "AdventDesk.Weather.StoreOperation", "Keeps the humidity forecast in the SCO objects HumidityReading and HumidityDay")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#WEATHERSERVICE)) {
            set item = ..NewItem(..#WEATHERSERVICE, "AdventDesk.Weather.ForecastService", "Reads the weather forecast for the warehouse from Open-Meteo")
            do ..Setting(item, "Host", "TargetConfigName", ..#WEATHEROPERATION)
            do ..Setting(item, "Adapter", "CallInterval", 3600)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#ANALYSIS)) {
            set item = ..NewItem(..#ANALYSIS, "AdventDesk.Issues.Analysis", "Analyses an SCO issue about an expired lot, a late supplier or a damp day and writes the recommendation")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#ISSUEOPERATION)) {
            set item = ..NewItem(..#ISSUEOPERATION, "AdventDesk.Issues.UpdateOperation", "Has SCO raise and close the issues of the issue KPIs now instead of a minute later")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#ISSUESERVICE)) {
            set item = ..NewItem(..#ISSUESERVICE, "AdventDesk.Issues.UpdateService", "Where the REST API asks for the issues to be looked at after a write-off or a new humidity threshold")
            do ..Setting(item, "Host", "TargetConfigName", ..#ISSUEOPERATION)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#BASKETSLOST)) {
            set item = ..NewItem(..#BASKETSLOST, "AdventDesk.Scenario.BasketsLost", "An impact rule of the SCO scenario analysis: the gift baskets a late truck costs, counted on the snapshot of the scenario")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#WORKFLOW)) {
            set item = ..NewItem(..#WORKFLOW, "EnsLib.Workflow.Operation", "Hands the Workflow tasks of the desk to the role of the same name")
            do ..Setting(item, "Host", "AutoCreateRole", 1)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#TRUCKCALL)) {
            set item = ..NewItem(..#TRUCKCALL, "AdventDesk.Scenario.TruckCall", "The call action of the SCO scenario analysis: a Workflow task to call the supplier of a truck that baskets depend on")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#SCENARIOSERVICE)) {
            set item = ..NewItem(..#SCENARIOSERVICE, "AdventDesk.Scenario.WatchService", "Looks whether SCO has answered the scenario analyses the desk asked for")
            do ..Setting(item, "Adapter", "CallInterval", 5)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#TASKOPERATION)) {
            set item = ..NewItem(..#TASKOPERATION, "AdventDesk.Scenario.TaskOperation", "Completes a Workflow task of the desk with the answer of the warehouse manager")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#TASKSERVICE)) {
            set item = ..NewItem(..#TASKSERVICE, "AdventDesk.Scenario.TaskService", "Where the REST API hands in the answer to a Workflow task")
            do ..Setting(item, "Host", "TargetConfigName", ..#TASKOPERATION)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#SUPPLIEROPERATION)) {
            set item = ..NewItem(..#SUPPLIEROPERATION, "AdventDesk.Supplier.AskOperation", "Asks the supplier of a truck when it arrives, over the channels of the alerts, and defers its response until the answer is in")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        set process = ##class(AdventDesk.Supplier.Desk).#PROCESS
        if '$isobject(production.FindItemByConfigName(process)) {
            set item = ..NewItem(process, "AdventDesk.Supplier.Process", "The way of one question to a supplier: ask, wait by a timer, weigh the answer, and a Workflow task for the warehouse manager when it settles nothing")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#SUPPLIERSERVICE)) {
            set item = ..NewItem(..#SUPPLIERSERVICE, "AdventDesk.Supplier.DeskService", "Where the REST API starts a question to a supplier and the answer page hands the answer in")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#SUPPLIERROUNDS)) {
            set item = ..NewItem(..#SUPPLIERROUNDS, "AdventDesk.Supplier.RoundsService", "Asks the suppliers of the trucks at risk (when the desk is told to ask by itself) and reads their answers from the Telegram chat")
            do ..Setting(item, "Adapter", "CallInterval", 15)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#SUPPLIERSIMULATOR)) {
            set item = ..NewItem(..#SUPPLIERSIMULATOR, "AdventDesk.Supplier.Simulator", "A SIMULATOR of suppliers: answers the questions of the desk by a seed. Idle unless ADVENT_DESK_SUPPLIER_SIMULATOR is set")
            do ..Setting(item, "Adapter", "CallInterval", 5)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#ORDEROPERATION)) {
            set item = ..NewItem(..#ORDEROPERATION, "AdventDesk.Orders.Operation", "Creates and cancels the purchase orders of the desk with the SCO Data API")
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        if '$isobject(production.FindItemByConfigName(..#ORDERSERVICE)) {
            set item = ..NewItem(..#ORDERSERVICE, "AdventDesk.Orders.Service", "Where the REST API hands in an order for a basket at risk, and takes one back")
            do ..Setting(item, "Host", "TargetConfigName", ..#ORDEROPERATION)
            $$$ThrowOnError(production.Items.Insert(item))
            set added = added + 1
        }
        set running = ##class(Ens.Director).IsProductionRunning(name)
        if added > 0 {
            $$$ThrowOnError(production.%Save())
            if running $$$ThrowOnError(##class(Ens.Director).UpdateProduction())
        } elseif running {
            // The classes may have just been compiled again: a running item keeps the
            // old code until it is restarted. An item that was disabled by hand stays disabled.
            set restart = ""
            for item = ..#OPERATION, ..#SERVICE, ..#WEATHEROPERATION, ..#WEATHERSERVICE, ..#ANALYSIS, ..#ISSUEOPERATION, ..#ISSUESERVICE, ..#BASKETSLOST, ..#SCENARIOSERVICE, ..#TASKOPERATION, ..#TASKSERVICE, ..#SUPPLIEROPERATION, ..#SUPPLIERSERVICE, ..#SUPPLIERROUNDS, ..#SUPPLIERSIMULATOR, ..#ORDEROPERATION, ..#ORDERSERVICE {
                if ##class(Ens.Director).IsItemEnabled(item) set restart = restart_$listbuild(item)
            }
            for i = 1:1:$listlength(restart) {
                do ##class(Ens.Director).EnableConfigItem($list(restart, i), 0, 0)
            }
            set stopped = ##class(Ens.Director).UpdateProduction(..#STOPTIMEOUT)
            // Switched on again whatever happened: a job that was only just started may
            // miss the request to stop, and its item must not stay off because of that
            for i = 1:1:$listlength(restart) {
                do ##class(Ens.Director).EnableConfigItem($list(restart, i), 1, 0)
            }
            $$$ThrowOnError(##class(Ens.Director).UpdateProduction(..#STOPTIMEOUT))
            $$$ThrowOnError(stopped)
        }
        write !, "[installer] production ", name, ": ", $select(added = 0: "items already there", 1: added_" item(s) added")
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// True when the production runs and both items are enabled, so new shipments are scored by it
ClassMethod IsScoring() As %Boolean
{
    set name = ..Name()
    if (name = "") || '##class(Ens.Director).IsProductionRunning(name) quit 0
    quit ##class(Ens.Director).IsItemEnabled(..#SERVICE) && ##class(Ens.Director).IsItemEnabled(..#OPERATION)
}

ClassMethod NewItem(name As %String, class As %String, comment As %String) As Ens.Config.Item [ Private ]
{
    set item = ##class(Ens.Config.Item).%New()
    set item.Name = name, item.ClassName = class, item.Comment = comment
    set item.Category = ..#CATEGORY, item.PoolSize = 1, item.Enabled = 1
    quit item
}

ClassMethod Setting(item As Ens.Config.Item, target As %String, name As %String, value As %String) [ Private ]
{
    set setting = ##class(Ens.Config.Setting).%New()
    set setting.Target = target, setting.Name = name, setting.Value = value
    do item.Settings.Insert(setting)
}

}
