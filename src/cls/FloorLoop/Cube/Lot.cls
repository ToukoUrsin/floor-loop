/// Floor Loop: lots by expiry
Class FloorLoop.Cube.Lot Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.ProductInventory, FloorLoop.Util), ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="FloorLoopLot" displayName="Floor Loop: lots by expiry" sourceClass="SC.Data.ProductInventory" countMeasureName="%COUNT" defaultListing="L">
<dimension name="Product" hasAll="false"><hierarchy name="H1"><level name="Product" sourceExpression="##class(FloorLoop.Util).ProductName(%source.productId)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Band" hasAll="false"><hierarchy name="H1"><level name="Band" sourceExpression="##class(FloorLoop.Util).LotBand(%source.expirationDate,%source.quantity)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Shippable" hasAll="false"><hierarchy name="H1"><level name="Shippable" sourceExpression="##class(FloorLoop.Util).LotShippable(%source.expirationDate,%source.quantity)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Pull" hasAll="false"><hierarchy name="H1"><level name="Pull" sourceExpression="##class(FloorLoop.Util).LotPull(%source.uid,%source.expirationDate,%source.quantity)" nullReplacement="None"/></hierarchy></dimension>
<measure name="Quantity" sourceProperty="quantity" aggregate="SUM" type="number"/>
<listing name="L" fieldList="uid,productId,lotNumber,expirationDate,quantity"/>
</cube>
}

}
