/// Chance of a late arrival for a supply shipment on the road, written by
/// AdventDesk.ML.LateDelivery.Score(). SQL table AdventDesk_ML.LatePrediction.
/// A row stays after the shipment arrives, so predictions can be compared with what happened.
Class AdventDesk.ML.LatePrediction Extends %Persistent
{

/// uid of the SC_Data.SupplyShipment record
Property shipmentId As %String(MAXLEN = 100) [ Required ];

Property supplierId As %String(MAXLEN = 100);

/// 0 to 100
Property lateChancePct As %Integer;

/// The chance is at or above the model threshold
Property likelyLate As %Boolean;

/// When the shipment was scored, UTC
Property scoredAt As %TimeStamp;

Index ShipmentIndex On shipmentId [ Unique ];

Index SupplierIndex On supplierId;

}
