/// IRIS BI cube over the expiry risk simulation (one fact per lot in stock, from <class>FEFO.Data.LotRisk</class>):
/// units at risk by reason, severity, suggested action and product. The table and the cube are refreshed
/// together by <class>FEFO.Risk.Issues</class>; the SCO Business KPIs FEFOUnitsAtRisk and
/// FEFOUnitsNotUsedInTime read it. The listing makes the cube usable by SCO issue KPIs, which need one.
Class FEFO.Cube.LotRisk Extends %DeepSee.CubeDefinition [ DependsOn = FEFO.Data.LotRisk ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="FEFOLotRisk" displayName="Lot expiry risk (FEFO simulation of the demand plan)"
  sourceClass="FEFO.Data.LotRisk" countMeasureName="%COUNT">
  <dimension name="Reason" displayName="Risk" type="data">
    <hierarchy name="H1">
      <level name="Reason" displayName="Reason" sourceProperty="Reason"/>
    </hierarchy>
  </dimension>
  <dimension name="Severity" displayName="Severity" type="data">
    <hierarchy name="H1">
      <level name="Severity" displayName="Severity" sourceProperty="Severity"/>
    </hierarchy>
  </dimension>
  <dimension name="Action" displayName="Suggested action" type="data">
    <hierarchy name="H1">
      <level name="Action" displayName="Action" sourceProperty="Action"/>
    </hierarchy>
  </dimension>
  <dimension name="Product" displayName="Product" type="data">
    <hierarchy name="H1">
      <level name="ProductId" displayName="Product" sourceProperty="ProductId">
        <property name="Name" displayName="Name" isName="true" sourceProperty="ProductName"/>
      </level>
    </hierarchy>
  </dimension>
  <dimension name="Status" displayName="Expiry status" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Status" sourceProperty="Status"/>
    </hierarchy>
  </dimension>
  <measure name="AtRisk" displayName="Units at risk" sourceProperty="AtRisk" aggregate="SUM" type="number" formatString="#,###"/>
  <measure name="Quantity" displayName="Units in stock" sourceProperty="Quantity" aggregate="SUM" type="number" formatString="#,###"/>
  <measure name="UsedByPlan" displayName="Units used by the plan" sourceProperty="UsedByPlan" aggregate="SUM" type="number" formatString="#,###"/>
  <listing name="Lots" displayName="Lots" fieldList="LotId,ProductId,Quantity,Reason,Severity,Action,AtRisk,LastPickDate"/>
</cube>
}

}
