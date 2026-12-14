/// Cube over the closed SCO purchase orders for contest task 1: which supplier
/// delivers its orders on time. The statement asks for on-time delivery by supplier
/// "using purchase orders and supply shipments"; the cube AdventDeskDeliveries counts
/// the shipments, this one counts the orders they carried.
/// A purchase order is in the cube when it is closed, which in SC_Data means that
/// everything on it has shipped and arrived. It is "On time" when every supply
/// shipment that carried it arrived on or before its committed day and "Late" when
/// at least one did not (AdventDesk.Analytics.Facts). The purchase orders of the
/// contest dataset have no committed dates of their own, only requested ones, so
/// the promise is the committed day of each shipment, as everywhere on the desk.
/// SC.Data.PurchaseOrder keeps no record of changes for cube synchronisation (it
/// has no DSTIME), and the verdict depends on the shipments, not on the order
/// record: the cube is built again every night and at every start
/// (AdventDesk.Analytics.Kpi).
/// The class carries the name of its cube, as the cubes of SCO do: SCO Workbench
/// finds a cube by the last part of its class name.
Class AdventDesk.Analytics.AdventDeskPurchaseOrders Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.PurchaseOrder, AdventDesk.Analytics.Facts) ]
{

Parameter DOMAIN = "AdventDesk";

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="AdventDeskPurchaseOrders" displayName="Advent Desk purchase orders" description="Closed purchase orders: delivered on time or late, by the supply shipments that carried them, by supplier and week" sourceClass="SC.Data.PurchaseOrder" buildRestriction="orderStatus='Closed'" countMeasureName="%COUNT" defaultListing="Orders">
  <dimension name="Punctuality" displayName="Punctuality" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Punctuality" displayName="Punctuality" description="On time: every supply shipment of the order arrived on or before its committed day. Late: at least one arrived after it" sourceExpression="##class(AdventDesk.Analytics.Facts).OrderPunctuality(%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="Supplier" displayName="Supplier" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Supplier" displayName="Supplier id" sourceProperty="supplierId" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="SupplierName" displayName="Supplier name" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Supplier name" sourceExpression="##class(AdventDesk.Analytics.Facts).SupplierName(%source.supplierId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="CompletionWeek" displayName="Week of the last delivery" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Week" displayName="Week starting" description="Monday of the week the last supply shipment of the order arrived in" sourceExpression="##class(AdventDesk.Analytics.Facts).OrderWeek(%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="Status" displayName="Order status" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Status" description="Delivered: every supply shipment of the order has arrived. The base of a percentage KPI" sourceExpression="##class(AdventDesk.Analytics.Facts).OrderStatus(%source.uid)"/>
    </hierarchy>
  </dimension>
  <measure name="Shipments" displayName="Supply shipments" description="Supply shipments that carried the order" sourceExpression="$list(##class(AdventDesk.Analytics.Facts).OrderDelivery(%source.uid),3)" aggregate="SUM" type="integer"/>
  <measure name="LateShipments" displayName="Late supply shipments" description="Supply shipments of the order that arrived after their committed day" sourceExpression="$list(##class(AdventDesk.Analytics.Facts).OrderDelivery(%source.uid),4)" aggregate="SUM" type="integer"/>
  <listing name="Orders" displayName="Purchase orders" fieldList="uid,supplierId,orderPlacedDate,requestedDeliveryDate,orderStatus"/>
</cube>
}

}
