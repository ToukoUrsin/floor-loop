/// Floor Loop: parts to order (the plan runs short of them)
Class FloorLoop.Cube.PartOrder Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.Product, FloorLoop.Util), ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="FloorLoopPartOrder" displayName="Floor Loop: parts to order" sourceClass="SC.Data.Product" countMeasureName="%COUNT" defaultListing="L">
<dimension name="Product" hasAll="false"><hierarchy name="H1"><level name="Product" sourceProperty="name" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Order" hasAll="false"><hierarchy name="H1"><level name="Order" sourceExpression="##class(FloorLoop.Util).PartOrder(%source.uid)" nullReplacement="None"/></hierarchy></dimension>
<measure name="Short" sourceExpression="##class(FloorLoop.Util).PartOrderValue(%source.uid,&quot;lost&quot;)" aggregate="SUM" type="integer"/>
<measure name="BasketValue" sourceExpression="##class(FloorLoop.Util).PartOrderValue(%source.uid,&quot;basketValue&quot;)" aggregate="SUM" type="number"/>
<listing name="L" fieldList="uid,name"/>
</cube>
}

}
