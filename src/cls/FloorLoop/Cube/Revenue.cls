/// Floor Loop: revenue by product
Class FloorLoop.Cube.Revenue Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SalesOrderLine, FloorLoop.Util), ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="FloorLoopRevenue" displayName="Floor Loop: revenue by product" sourceClass="SC.Data.SalesOrderLine" countMeasureName="%COUNT" defaultListing="L">
<dimension name="Product" hasAll="false"><hierarchy name="H1"><level name="Product" sourceExpression="##class(FloorLoop.Util).ProductName(%source.productId)" nullReplacement="None"/></hierarchy></dimension>
<measure name="Revenue" sourceProperty="value" aggregate="SUM" type="number"/>
<listing name="L" fieldList="uid,salesOrderId,productId,value"/>
</cube>
}

}
