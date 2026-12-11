/// Floor Loop: supplier on-time delivery
Class FloorLoop.Cube.Supplier Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SupplyShipment, FloorLoop.Util), ProcedureBlock ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="FloorLoopSupplier" displayName="Floor Loop: supplier on-time delivery" sourceClass="SC.Data.SupplyShipment" countMeasureName="%COUNT" defaultListing="L">
<dimension name="Supplier" hasAll="false"><hierarchy name="H1"><level name="Supplier" sourceExpression="##class(FloorLoop.Util).SupplierName(%source.supplierId)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Delivered" hasAll="false"><hierarchy name="H1"><level name="Delivered" sourceExpression="##class(FloorLoop.Util).Delivered(%source.actualTimeOfArrival)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="OnTime" hasAll="false"><hierarchy name="H1"><level name="OnTime" sourceExpression="##class(FloorLoop.Util).OnTime(%source.committedTimeOfArrival,%source.actualTimeOfArrival)" nullReplacement="None"/></hierarchy></dimension>
<dimension name="Committed" sourceProperty="committedTimeOfArrival" type="time" calendar="gregorian" hasAll="false"><hierarchy name="H1"><level name="Week" timeFunction="WeekYear"/><level name="Day" timeFunction="DayMonthYear"/></hierarchy></dimension>
<measure name="DaysLate" sourceExpression="##class(FloorLoop.Util).DaysLate(%source.committedTimeOfArrival,%source.actualTimeOfArrival)" aggregate="AVG" type="number"/>
<listing name="L" fieldList="uid,supplierId,committedTimeOfArrival,actualTimeOfArrival,status"/>
</cube>
}

}
