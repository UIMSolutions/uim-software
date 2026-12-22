/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.siem.domain.entities.base;
    import uim.platform.siem.domain.entities.asset;
    import uim.platform.siem.domain.entities.threat_indicator;
    import uim.platform.siem.domain.entities.correlation_rule;
    import uim.platform.siem.domain.entities.security_event;
    import uim.platform.siem.domain.entities.alert;
    import uim.platform.siem.domain.entities.incident;
    import uim.platform.siem.domain.entities.user;
    import uim.platform.siem.domain.entities.role;
    import uim.platform.siem.domain.entities.tenant;
    import uim.platform.siem.domain.entities.notification;
    import uim.platform.siem.domain.entities.stored_file;
}

/// All business entities, in launchpad order (response → detection → evidence → context).
alias BusinessEntities = AliasSeq!(Incident, Alert, SecurityEvent, CorrelationRule, ThreatIndicator, Asset);
