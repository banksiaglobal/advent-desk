/// Cube over the SCO suppliers: how each one stands in the reported week. The KPI
/// SuppliersOnNaughtyList counts the suppliers on the naughty list, and SCO raises
/// an issue about each of them.
/// The standing depends on the application date and on the deliveries, not on the
/// supplier record, so the cube is built again every night and at every start
/// (AdventDesk.Analytics.Kpi).
/// The class carries the name of its cube, as the cubes of SCO do: SCO Workbench
/// finds a cube by the last part of its class name.
Class AdventDesk.Analytics.AdventDeskSuppliers Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.Supplier, AdventDesk.Analytics.Facts) ]
{

Parameter DOMAIN = "AdventDesk";

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="AdventDeskSuppliers" displayName="Advent Desk suppliers" description="Suppliers by how they delivered in the reported days, the last 7" sourceClass="SC.Data.Supplier" countMeasureName="%COUNT" defaultListing="Suppliers">
  <dimension name="Week" displayName="Reported days" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Standing" displayName="Standing in the last 7 days" description="Naughty list, Warning, Watching, On time, Too few deliveries, No deliveries" sourceExpression="##class(AdventDesk.Analytics.Facts).SupplierWeek(%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="Supplier" displayName="Supplier" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Supplier" displayName="Supplier id" sourceProperty="uid" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="SupplierName" displayName="Supplier name" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Supplier name" sourceProperty="name" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <listing name="Suppliers" displayName="Suppliers" fieldList="uid,name"/>
</cube>
}

}
