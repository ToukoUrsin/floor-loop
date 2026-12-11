/// Floor Loop: store orders and promises
Class FloorLoop.Cube.Promise Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SalesOrder, FloorLoop.Util), ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="FloorLoopPromise" displayName="Floor Loop: store orders and promises" sourceClass="SC.Data.SalesOrder" countMeasureName="%COUNT" defaultListing="L">
<dimension name="Customer" hasAll="false"><hierarchy name="H1"><level name="Customer" sourceExpression="##class(FloorLoop.Util).CustomerName(%source.customerId)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Promise" hasAll="false"><hierarchy name="H1"><level name="Promise" sourceExpression="##class(FloorLoop.Util).PromiseState(%source.uid)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Late" hasAll="false"><hierarchy name="H1"><level name="Late" sourceExpression="##class(FloorLoop.Util).LateOrder(%source.committedDeliveryDate,%source.orderStatus)" nullReplacement="None"/></hierarchy></dimension>
<measure name="OrderValue" sourceProperty="orderValue" aggregate="SUM" type="number"/>
<listing name="L" fieldList="uid,customerId,committedDeliveryDate,orderStatus"/>
</cube>
}

}
