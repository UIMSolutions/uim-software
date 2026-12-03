/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.etd.domain.entities.base;
    import uim.platform.etd.domain.entities.log_source;
    import uim.platform.etd.domain.entities.security_event;
    import uim.platform.etd.domain.entities.detection_rule;
    import uim.platform.etd.domain.entities.alert;
    import uim.platform.etd.domain.entities.incident;
    import uim.platform.etd.domain.entities.threat_indicator;
    import uim.platform.etd.domain.entities.user;
}

/// All business entities, in launchpad order (respond → detect → collect).
alias BusinessEntities = AliasSeq!(Incident, Alert, DetectionRule, ThreatIndicator, SecurityEvent, LogSource);
