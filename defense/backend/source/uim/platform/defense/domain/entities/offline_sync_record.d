/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.offline_sync_record;

import uim.platform.defense.domain.entities.base;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.types;

@safe:

/// Change captured during disconnected operations, reconciled later.
struct OfflineSyncRecord {
    enum entitySet = "offline-sync-records";
    enum collection = "defense_offline_sync_records";
    enum icon = "sap-icon://synchronize";

    mixin EntityKey;
    @Required @Column string recordType;
    @Required @Column string recordId;
    @Column SyncAction action = SyncAction.update;
    @JsonText string payload;
    @Column OfflineSyncStatus status = OfflineSyncStatus.pending;
    @Column @DateTimeValue string lastSyncedAt;
    mixin AuditTrail;
}
