/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.asset;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Monitored asset (configuration item). Events are linked to it by IP address or host name; its criticality
/// raises the risk of alerts on it.
struct Asset {
    enum entitySet = "assets";
    enum collection = "siem_assets";
    enum icon = "sap-icon://it-host";

    mixin EntityKey;
    @Required @Column string assetTag;                    /// unique per tenant
    @Required @Column string name;
    @Column AssetType assetType = AssetType.server;
    @Column AssetCriticality criticality = AssetCriticality.medium;
    @Column string ipAddress;
    @Column string hostname;
    string macAddress;
    string operatingSystem;
    string owner;
    string department;
    string location;
    string tags;
    @System @DateTimeValue string lastSeenAt;             /// last event of the asset (system)
    @LongText string description;
    @Column AssetStatus status = AssetStatus.active;
    mixin AuditTrail;
}
