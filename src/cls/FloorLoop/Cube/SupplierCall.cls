/// Floor Loop: suppliers to call (late trucks)
Class FloorLoop.Cube.SupplierCall Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.Supplier, FloorLoop.Util), ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="FloorLoopSupplierCall" displayName="Floor Loop: suppliers to call" sourceClass="SC.Data.Supplier" countMeasureName="%COUNT" defaultListing="L">
<dimension name="Supplier" hasAll="false"><hierarchy name="H1"><level name="Supplier" sourceProperty="name" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Call" hasAll="false"><hierarchy name="H1"><level name="Call" sourceExpression="##class(FloorLoop.Util).SupplierCall(%source.uid)" nullReplacement="None"/></hierarchy></dimension>
<measure name="LateTrucks" sourceExpression="##class(FloorLoop.Util).SupplierCallValue(%source.uid,&quot;lateTrucks&quot;)" aggregate="SUM" type="integer"/>
<measure name="AtStake" sourceExpression="##class(FloorLoop.Util).SupplierCallValue(%source.uid,&quot;atStake&quot;)" aggregate="SUM" type="number"/>
<listing name="L" fieldList="uid,name"/>
</cube>
}

}
