/// Cube over the SCO supply shipments for contest task 1: which supplier delivers on time.
/// The SCO cube SupplyShipmentCube splits a delivery into Early, OnTime and Late, and
/// a Business KPI condition takes one member only, so "on time" cannot be asked of
/// it. This cube has one member for it, by the rule the REST API uses: delivered on
/// or before the committed day. It also has the week of delivery. A shipment on the
/// road has no week at all: a member such as "Not delivered" would have no deliveries
/// behind it, and SCO divides by that zero when a percentage KPI is broken down by week.
Class AdventDesk.Analytics.SupplyCube Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SupplyShipment, AdventDesk.Analytics.Facts) ]
{

Parameter DOMAIN = "AdventDesk";

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="AdventDeskSupply" displayName="Advent Desk supply deliveries" description="Supply shipments: on time or late against the committed day, by supplier and week" sourceClass="SC.Data.SupplyShipment" countMeasureName="%COUNT" defaultListing="Shipments">
  <dimension name="Punctuality" displayName="Punctuality" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Punctuality" displayName="Punctuality" description="On time, Late, or On the road while not delivered" sourceExpression="##class(AdventDesk.Analytics.Facts).Punctuality(%source.status,%source.committedTimeOfArrival,%source.actualTimeOfArrival)"/>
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
  <dimension name="Status" displayName="Shipment status" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Status" sourceProperty="status" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <listing name="Shipments" displayName="Shipments" fieldList="uid,supplierId,status,actualShipDate,committedTimeOfArrival,actualTimeOfArrival"/>
</cube>
}

}
