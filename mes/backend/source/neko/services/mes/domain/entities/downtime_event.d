/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.downtime_event;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Downtime of a work center (availability loss of the OEE). The duration is determined by the system
/// when the event is closed.
struct DowntimeEvent {
    enum entitySet = "downtime-events";
    enum collection = "mes_downtime_events";
    enum icon = "sap-icon://lateness";

    mixin EntityKey;
    @Required @Column @Ref("work-centers") string workCenterId;
    @Column @Ref("production-orders") string productionOrderId;
    @Column DowntimeReason reason = DowntimeReason.breakdown;
    @Column @DateTimeValue string startedAt;                        /// default: now
    @DateTimeValue string endedAt;                                  /// default when closed: now
    @Column @Range(0, 1e9) double durationMinutes = 0;              /// system
    @LongText string description;
    @Column DowntimeStatus status = DowntimeStatus.open;
    mixin AuditTrail;
}
