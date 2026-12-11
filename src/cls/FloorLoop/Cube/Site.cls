/// Floor Loop: damp air at the warehouse
Class FloorLoop.Cube.Site Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.Location, FloorLoop.Util, FloorLoop.Data.LateShip), ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="FloorLoopSite" displayName="Floor Loop: damp air at the warehouse" sourceClass="SC.Data.Location" countMeasureName="%COUNT" defaultListing="L">
<dimension name="Site" hasAll="false"><hierarchy name="H1"><level name="Site" sourceProperty="name" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Damp" hasAll="false"><hierarchy name="H1"><level name="Damp" sourceExpression="##class(FloorLoop.Util).SiteDamp(%source.uid)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="LateShip" hasAll="false"><hierarchy name="H1"><level name="LateShip" sourceExpression="##class(FloorLoop.Util).SiteLate(%source.uid)" nullReplacement="None"/></hierarchy></dimension>
<measure name="DampHours" sourceExpression="##class(FloorLoop.Util).SiteDampHours(%source.uid)" aggregate="SUM" type="integer"/>
<listing name="L" fieldList="uid,name,city"/>
</cube>
}

}
