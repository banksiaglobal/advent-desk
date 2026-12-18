/// Cube over the SCO lots (ProductInventory) for the lot numbers of the Today screen.
/// The SCO cube ProductInventoryCube measures a lot against the clock of the server
/// with a window of 7 days. This cube uses the Advent Desk application date and the
/// ship window (21 days), the same rule as GET /lots/next. Because the status of a
/// lot changes with the date and not with the record, the cube is built again every
/// night and at every start (AdventDesk.Analytics.Kpi).
/// The class carries the name of its cube, as the cubes of SCO do: SCO Workbench
/// finds a cube by the last part of its class name.
Class AdventDesk.Analytics.AdventDeskLots Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.ProductInventory, AdventDesk.Analytics.Facts) ]
{

Parameter DOMAIN = "AdventDesk";

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="AdventDeskLots" displayName="Advent Desk lots" description="Lots on the shelves: expired, too close to ship, shippable or empty on the application date" sourceClass="SC.Data.ProductInventory" countMeasureName="%COUNT" defaultListing="Lots">
  <dimension name="LotStatus" displayName="Lot status" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Lot status" description="Empty, Expired, Too close to ship, Shippable" sourceExpression="##class(AdventDesk.Analytics.Facts).LotStatus(%source.quantity,%source.expirationDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="Stock" displayName="Stock" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Stock" displayName="Stock" description="In stock, or Empty for the row of a lot that was packed out or written off" sourceExpression="##class(AdventDesk.Analytics.Facts).LotStock(%source.quantity)"/>
    </hierarchy>
  </dimension>
  <dimension name="Product" displayName="Part" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Product" displayName="Part id" sourceProperty="productId" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="ProductName" displayName="Part name" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Part name" sourceExpression="##class(AdventDesk.Analytics.Facts).ProductName(%source.productId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Location" displayName="Location" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Location" displayName="Location id" sourceProperty="siteLocationId" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <measure name="Units" displayName="Units" description="Units on the shelf" sourceProperty="quantity" aggregate="SUM" type="number"/>
  <listing name="Lots" displayName="Lots" fieldList="uid,productId,siteLocationId,quantity,quantityUom,expirationDate"/>
</cube>
}

}
