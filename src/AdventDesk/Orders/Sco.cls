/// The hands of the desk on the purchase orders of SCO. A purchase order is a
/// row of SC_Data.PurchaseOrder with its lines in SC_Data.PurchaseOrderLine, and
/// it is written by the code of the SCO Data API (SC.Core.API.Data.
/// PurchaseOrderApiImpl, the class behind POST /api/SC/scdata/v1/purchaseorders),
/// called in process: never by an INSERT of our own.
///
/// What SCO 1.7.3 does and does not do, as found on the image (docs/sco-notes.md):
///   - CreatePurchaseOrder with "lineItems" saves the order and its lines in one call
///   - it checks that the uid is new, and nothing else: a supplier or a product
///     that does not exist is saved all the same, so the desk checks both first
///   - a date must be ISO 8601 with a time (2026-12-15T00:00:00Z), a value has
///     two decimals; anything else is "bad JSON body in request"
///   - UpdatePurchaseOrder changes the fields it is given and keeps the others
///   - DeletePurchaseOrder takes the lines with the order
///
/// These methods need the rights of the instance: a business user of SCO may
/// read purchase orders and not write them, and the API code does not even read
/// for him outside the SCO web application. The REST API reaches them through
/// the production (AdventDesk.Orders.Service); the tests call them directly.
Class AdventDesk.Orders.Sco
{

/// Creates purchase orders, all of them or none. orders is an array of bodies of
/// the SCO Data API, each with its lineItems. created has every order as SCO
/// holds it afterwards, lines included.
ClassMethod Create(orders As %DynamicArray, Output created As %DynamicArray) As %Status
{
    set sc = $$$OK, created = [], made = ""
    // The SCO code sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        if '$isobject(orders) || (orders.%Size() = 0) {
            set sc = $$$ERROR($$$GeneralError, "No purchase order to create")
            quit
        }
        set api = ##class(SC.Core.API.Data.PurchaseOrderApiImpl).%New()
        set iterator = orders.%GetIterator()
        while iterator.%GetNext(.index, .body) {
            set sc = ..Check(body)
            quit:$$$ISERR(sc)
            set answer = ..Object(##class(AdventDesk.Analytics.Kpi).Quietly(api, "CreatePurchaseOrder", body))
            // Whatever SCO answered: is the order there?
            if ..Exists(body.uid) set made = made_$listbuild(body.uid)
            if '$isobject(answer) || (answer.uid '= body.uid) {
                set sc = $$$ERROR($$$GeneralError, "SCO did not create purchase order "_body.uid_$select($isobject(answer) && (answer.Message '= ""): ": "_answer.Message, 1: ""))
                quit
            }
            if ..LineCount(body.uid) '= body.lineItems.%Size() {
                set sc = $$$ERROR($$$GeneralError, "SCO saved purchase order "_body.uid_" without all of its lines")
                quit
            }
        }
        quit:$$$ISERR(sc)
        for i = 1:1:$listlength(made) {
            set order = ..Read($list(made, i))
            if '$isobject(order) {
                set sc = $$$ERROR($$$GeneralError, "SCO does not give purchase order "_$list(made, i)_" back")
                quit
            }
            do created.%Push(order)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    if $$$ISERR(sc) {
        // None: what was created before the failure goes again
        for i = 1:1:$listlength(made) {
            set gone = ..Delete($list(made, i))
            if $$$ISERR(gone) set sc = $system.Status.AppendStatus(sc, gone)
        }
        set created = []
    }
    quit sc
}

/// What SCO does not check about a new order: that its supplier and the product
/// of every line exist, and that every line has units
ClassMethod Check(body As %DynamicObject) As %Status
{
    if '$isobject(body) || (body.uid = "") quit $$$ERROR($$$GeneralError, "A purchase order needs an id")
    if ..Exists(body.uid) quit $$$ERROR($$$GeneralError, "SCO has a purchase order "_body.uid_" already")
    if '..Has("SC_Data.Supplier", body.supplierId) quit $$$ERROR($$$GeneralError, "SCO has no supplier '"_body.supplierId_"'")
    if '$isobject(body.lineItems) || (body.lineItems.%Size() = 0) quit $$$ERROR($$$GeneralError, "Purchase order "_body.uid_" has no lines")
    set sc = $$$OK
    set iterator = body.lineItems.%GetIterator()
    while iterator.%GetNext(.index, .line) {
        if '..Has("SC_Data.Product", line.productId) set sc = $$$ERROR($$$GeneralError, "SCO has no product '"_line.productId_"'")
        if +line.quantity '> 0 set sc = $$$ERROR($$$GeneralError, "Line "_line.lineNumber_" of purchase order "_body.uid_" has no units")
        quit:$$$ISERR(sc)
    }
    quit sc
}

/// Takes an order back: the status Cancelled for the order and its lines, with
/// the SCO Data API. Only while SCO has the order as Open: one that has shipped
/// is on a truck. order is the order as SCO holds it afterwards.
ClassMethod Cancel(orderId As %String, Output order As %DynamicObject) As %Status
{
    set sc = $$$OK, order = ""
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set status = ..Status(orderId)
        if status = "" {
            set sc = $$$ERROR($$$GeneralError, "SCO has no purchase order "_orderId)
            quit
        }
        if status '= "Open" {
            set sc = $$$ERROR($$$GeneralError, "Purchase order "_orderId_" is "_status_" in SCO, not Open")
            quit
        }
        set change = {"orderStatus": "Cancelled", "changeOrderDate": (##class(AdventDesk.Config).Today()_"T00:00:00Z")}
        set answer = ..Object(##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.API.Data.PurchaseOrderApiImpl).%New(), "UpdatePurchaseOrder", orderId, change))
        if ..Status(orderId) '= "Cancelled" {
            set sc = $$$ERROR($$$GeneralError, "SCO did not cancel purchase order "_orderId_$select($isobject(answer) && (answer.Message '= ""): ": "_answer.Message, 1: ""))
            quit
        }
        // The lines follow their order. An order that is cancelled is cancelled
        // whatever comes of this: the feed and the desk go by the order.
        set lineApi = ##class(SC.Core.API.Data.PurchaseOrderLineApiImpl).%New()
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ?", orderId)
        while (rs.%SQLCODE = 0) && rs.%Next() {
            do ##class(AdventDesk.Analytics.Kpi).Quietly(lineApi, "UpdatePurchaseOrderLine", rs.%Get("uid"), {"status": "Cancelled"})
        }
        set order = ..Read(orderId)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// The order as the SCO Data API gives it, with its lines in lineItems. "" when
/// SCO has none.
ClassMethod Read(orderId As %String) As %DynamicObject
{
    new %request, %response
    set order = ""
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set order = ..Object(##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.API.Data.PurchaseOrderApiImpl).%New(), "GetPurchaseOrderById", orderId))
        if '$isobject(order) || (order.uid '= orderId) set order = ""
    } catch ex {
        set order = ""
    }
    quit order
}

/// Deletes an order and its lines with the SCO Data API. For a placement that
/// failed half way, and for the tests, which clean up after themselves: the desk
/// never deletes an order somebody placed. An order SCO does not have is no error.
ClassMethod Delete(orderId As %String) As %Status
{
    set sc = $$$OK
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        quit:'..Exists(orderId)
        do ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.API.Data.PurchaseOrderApiImpl).%New(), "DeletePurchaseOrder", orderId)
        if ..Exists(orderId) || (..LineCount(orderId) > 0) set sc = $$$ERROR($$$GeneralError, "SCO did not delete purchase order "_orderId)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// The orderStatus of an order in SCO, "" when SCO has no such order
ClassMethod Status(orderId As %String) As %String
{
    if orderId = "" quit ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT orderStatus FROM SC_Data.PurchaseOrder WHERE uid = ?", orderId)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    quit $select(rs.%Get("orderStatus") = "": "Open", 1: rs.%Get("orderStatus"))
}

ClassMethod Exists(orderId As %String) As %Boolean
{
    quit ..Has("SC_Data.PurchaseOrder", orderId)
}

/// How many lines SCO has for an order
ClassMethod LineCount(orderId As %String) As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS lines FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ?", orderId)
    quit $select((rs.%SQLCODE = 0) && rs.%Next(): +rs.%Get("lines"), 1: 0)
}

/// Does a table of SC_Data have a record with this uid, written exactly so?
ClassMethod Has(table As %String, uid As %String) As %Boolean
{
    if uid = "" quit 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM "_table_" WHERE uid = ?", uid)
    if rs.%SQLCODE < 0 quit 0
    set found = 0
    while rs.%Next() {
        if rs.%Get("uid") = uid set found = 1
    }
    quit found
}

/// SCO answers with an object, or with the same as JSON text
ClassMethod Object(answer) As %DynamicObject [ Private ]
{
    if $isobject(answer) quit answer
    if $extract(answer) = "{" {
        try {
            set answer = {}.%FromJSON(answer)
        } catch ex {
            set answer = ""
        }
        quit answer
    }
    quit ""
}

}
