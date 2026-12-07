/// Cube over the SCO products: how each basket stands on the board of baskets at
/// risk (AdventDesk.Core.Baskets). The KPI BasketsShort counts the baskets that are
/// short even if every truck on the road arrives, and SCO raises an issue about
/// each of them.
/// The standing depends on the application date, the stock and the shipments, not
/// on the product record, so the cube is built again every night and at every
/// start (AdventDesk.Analytics.Kpi).
/// The class carries the name of its cube, as the cubes of SCO do: SCO Workbench
/// finds a cube by the last part of its class name.
Class AdventDesk.Analytics.AdventDeskBaskets Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.Product, AdventDesk.Core.Baskets) ]
{

Parameter DOMAIN = "AdventDesk";

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="AdventDeskBaskets" displayName="Advent Desk baskets" description="Baskets by whether the warehouse can build them for the demand plan up to Christmas Eve" sourceClass="SC.Data.Product" countMeasureName="%COUNT" defaultListing="Baskets">
  <dimension name="Board" displayName="Baskets at risk" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Standing" displayName="Standing on the board" description="Short, Waiting for trucks, Covered, Not a basket" sourceExpression="##class(AdventDesk.Core.Baskets).Standing(%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="Basket" displayName="Basket" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Product name" sourceProperty="name" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <listing name="Baskets" displayName="Baskets" fieldList="uid,name"/>
</cube>
}

}
