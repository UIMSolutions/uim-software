/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.shipment;

import uim.platform.gtt.domain.entities.base;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// Freight movement by a carrier. Departure, arrival and exceptions are posted by tracking events.
struct Shipment {
    enum entitySet = "shipments";
    enum collection = "gtt_shipments";
    enum icon = "sap-icon://shipping-status";

    mixin EntityKey;
    @Column string shipmentNumber;                        /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Required @Column string carrierName;
    string carrierTrackingId;
    @Column TransportMode transportMode = TransportMode.road;
    @Ref("locations") string originLocationId;
    @Column @Ref("locations") string destinationLocationId;
    @DateTimeValue string plannedDeparture;
    @Column @DateTimeValue string plannedArrival;
    @DateTimeValue string actualDeparture;
    @DateTimeValue string actualArrival;
    @LongText string waypoints;
    @Ref("tracking-models") string trackingModelId;
    @Column ShipmentStatus status = ShipmentStatus.created;
    mixin TrackingState;
    mixin AuditTrail;
}
