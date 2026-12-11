/// Floor Loop: inbound trucks and condensation
Class FloorLoop.Cube.Truck Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SupplyShipment, FloorLoop.Util), ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="FloorLoopTruck" displayName="Floor Loop: inbound trucks and condensation" sourceClass="SC.Data.SupplyShipment" countMeasureName="%COUNT" defaultListing="L">
<dimension name="Supplier" hasAll="false"><hierarchy name="H1"><level name="Supplier" sourceExpression="##class(FloorLoop.Util).SupplierName(%source.supplierId)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Sweat" hasAll="false"><hierarchy name="H1"><level name="Sweat" sourceExpression="##class(FloorLoop.Util).TruckVerdict(%source.uid)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Verdict" displayName="Dew-point check" hasAll="false"><hierarchy name="H1"><level name="Verdict" sourceExpression="##class(FloorLoop.Util).TruckCheck(%source.uid)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="RHAlarm" hasAll="false"><hierarchy name="H1"><level name="RHAlarm" sourceExpression="##class(FloorLoop.Util).TruckRH(%source.uid)" nullReplacement="None"/></hierarchy></dimension>
<listing name="L" fieldList="uid,supplierId,estimatedTimeOfArrival,status"/>
</cube>
}

}
