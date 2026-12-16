/// Cube over the delivered SCO supply shipments for contest task 1: which supplier
/// delivers on time.
/// The SCO cube SupplyShipmentCube splits a delivery into Early, OnTime and Late, and
/// a Business KPI condition takes one member only, so "on time" cannot be asked of
/// it. This cube has one member for it, by the rule the REST API uses: delivered on
/// or before the committed day. It also has the week of delivery.
/// Shipments on the road are left out (buildRestriction). With them in the cube a
/// week member without deliveries would exist, and SCO divides by that zero when a
/// percentage KPI is broken down by week. A shipment enters the cube when it is
/// delivered and the cube is synchronised.
/// The level Window says whether a delivery is in the last 7 days, the days the
/// supplier numbers are reported on. It depends on the application date: the cube
/// is built again when the date moves (AdventDesk.Analytics.Kpi.BuildDeliveries()).
/// The class carries the name of its cube, as the cubes of SCO do: SCO Workbench
/// finds a cube by the last part of its class name.
Class AdventDesk.Analytics.AdventDeskDeliveries Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SupplyShipment, AdventDesk.Analytics.Facts) ]
{

Parameter DOMAIN = "AdventDesk";

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="AdventDeskDeliveries" displayName="Advent Desk supply deliveries" description="Delivered supply shipments: on time or late against the committed day, by supplier and week" sourceClass="SC.Data.SupplyShipment" buildRestriction="status='Delivered' AND actualTimeOfArrival IS NOT NULL AND committedTimeOfArrival IS NOT NULL" countMeasureName="%COUNT" defaultListing="Deliveries">
  <dimension name="Punctuality" displayName="Punctuality" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Punctuality" displayName="Punctuality" description="On time: delivered on or before the committed day. Late: after it" sourceExpression="##class(AdventDesk.Analytics.Facts).Punctuality(%source.status,%source.committedTimeOfArrival,%source.actualTimeOfArrival)"/>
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
  <dimension name="DeliveryWeek" displayName="Week of delivery" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Week" displayName="Week starting" description="Monday of the week the shipment was delivered in" sourceExpression="##class(AdventDesk.Analytics.Facts).DeliveryWeek(%source.status,%source.actualTimeOfArrival)"/>
    </hierarchy>
  </dimension>
  <dimension name="Window" displayName="Reported days" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Window" displayName="Reported days" description="Last 7 days: delivered in the 7 days up to the application date the cube was built for, the days the supplier numbers are reported on. Earlier: before them" sourceExpression="##class(AdventDesk.Analytics.Facts).DeliveryWindow(%source.status,%source.actualTimeOfArrival)"/>
    </hierarchy>
  </dimension>
  <dimension name="Status" displayName="Shipment status" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Status" description="Always Delivered: the whole of the cube, for the base of a percentage KPI" sourceExpression="&quot;Delivered&quot;"/>
    </hierarchy>
  </dimension>
  <measure name="DaysLate" displayName="Days late" description="Days after the committed day, 0 for a delivery on time" sourceExpression="##class(AdventDesk.Analytics.Facts).DaysLate(%source.committedTimeOfArrival,%source.actualTimeOfArrival)" aggregate="SUM" type="integer"/>
  <listing name="Deliveries" displayName="Deliveries" fieldList="uid,supplierId,actualShipDate,committedTimeOfArrival,actualTimeOfArrival"/>
</cube>
}

}
