/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.entities.log_source;

import uim.platform.etd.domain.entities.base;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.types;

@safe:

/// Monitored system that delivers security log data (SAP S/4HANA security audit log, BTP audit log,
/// identity provider, network devices, ...).
struct LogSource {
    enum entitySet = "log-sources";
    enum collection = "etd_log_sources";
    enum icon = "sap-icon://it-system";

    mixin EntityKey;
    @Required @Column string code;
    @Required @Column string name;
    @Column SystemType systemType = SystemType.s4hana;
    @Column LogSourceStatus status = LogSourceStatus.onboarding;
    @Column string host;
    string owner;
    @Range(1, 3650) long retentionDays = 365;
    @DateTimeValue string lastEventAt;
    @LongText string description;
    mixin AuditTrail;
}
