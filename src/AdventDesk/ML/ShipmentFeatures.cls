/// SQL view AdventDesk_ML.ShipmentFeatures: one row per supply shipment with what is
/// known about it on the day it ships. The late-delivery model learns from the
/// delivered rows ("late" is filled) and scores the rows that are still on the road.
Class AdventDesk.ML.ShipmentFeatures [ ClassType = view, CompileAfter = AdventDesk.Config, DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = ShipmentFeatures, ViewQuery = { SELECT s.uid AS shipmentId, s.supplierId AS supplierId, s.carrierId AS carrierId, %EXACT(s.status) AS status,
        DATEDIFF('dd', s.actualShipDate, s.committedTimeOfArrival) AS plannedTransitDays,
        DATEDIFF('dd', s.committedTimeOfArrival, s.estimatedTimeOfArrival) AS etaVsCommittedDays,
        DATEDIFF('dd', s.requestedTimeOfArrival, s.committedTimeOfArrival) AS committedVsRequestedDays,
        (SELECT COUNT(*) FROM SC_Data.SupplyShipmentLine l WHERE l.supplyShipmentId = s.uid) AS lineCount,
        (SELECT SUM(l.quantityShipped) FROM SC_Data.SupplyShipmentLine l WHERE l.supplyShipmentId = s.uid) AS quantity,
        CASE WHEN s.status = 'Delivered' AND s.actualTimeOfArrival > s.committedTimeOfArrival THEN 1 WHEN s.status = 'Delivered' THEN 0 ELSE NULL END AS late
    FROM SC_Data.SupplyShipment s } ]
{

}
