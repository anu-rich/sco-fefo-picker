/// IRIS BI cube over the SCO inventory lots that have stock (SC.Data.ProductInventory with quantity
/// above 0, one fact per lot), with an expiry status computed against the as-of date (see
/// <class>FEFO.AsOf</class>). Because the status is computed when facts are built,
/// <method>FEFO.AsOf.Refresh</method> rebuilds this cube whenever the effective as-of date or the stock has changed.
/// Products show their names (the key stays the product id, which KPI filters use). The listing makes
/// the cube usable by SCO issue KPIs, which need one.
Class FEFO.Cube.LotExpiry Extends %DeepSee.CubeDefinition [ DependsOn = (FEFO.AsOf, FEFO.Core.Inventory) ]
{

/// Rebuild when the as-of date changes.
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="FEFOLotExpiry" displayName="Lot expiry (as-of date)"
  sourceClass="SC.Data.ProductInventory" countMeasureName="%COUNT"
  buildRestriction="quantity > 0">
  <dimension name="ExpiryStatus" displayName="Expiry status" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Status"
        sourceExpression="##class(FEFO.AsOf).ExpiryStatus(%source.expirationDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="DaysLeft" displayName="Days left" type="data">
    <hierarchy name="H1">
      <level name="Range" displayName="Days left"
        sourceExpression="##class(FEFO.AsOf).DaysLeft(%source.expirationDate)"
        rangeExpression="(,0]:expired;[1,7]:1-7;[8,21]:8-21;[22,60]:22-60;[61,):61+;"
        nullReplacement="no date"/>
    </hierarchy>
  </dimension>
  <dimension name="Product" displayName="Product" type="data">
    <hierarchy name="H1">
      <level name="ProductId" displayName="Product" sourceProperty="productId">
        <property name="Name" displayName="Name" isName="true"
          sourceExpression="##class(FEFO.Core.Inventory).ProductName(%source.productId)"/>
      </level>
    </hierarchy>
  </dimension>
  <dimension name="Site" displayName="Site" type="data">
    <hierarchy name="H1">
      <level name="LocationId" displayName="Site" sourceProperty="siteLocationId"/>
    </hierarchy>
  </dimension>
  <measure name="Quantity" displayName="Quantity" sourceProperty="quantity" aggregate="SUM" type="number" formatString="#,###"/>
  <listing name="Lots" displayName="Lots" fieldList="uid,productId,siteLocationId,quantity,expirationDate"/>
</cube>
}

}
