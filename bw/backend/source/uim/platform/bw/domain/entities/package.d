/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.bw.domain.entities.base;
    import uim.platform.bw.domain.entities.modeling;
    import uim.platform.bw.domain.entities.integration;
    import uim.platform.bw.domain.entities.analytics;
    import uim.platform.bw.domain.entities.user;
    import uim.platform.bw.domain.entities.role;
    import uim.platform.bw.domain.entities.tenant;
    import uim.platform.bw.domain.entities.notification;
    import uim.platform.bw.domain.entities.stored_file;
}

/// All business entities, in launchpad order (modeling → integration → monitoring → analytics → governance).
alias BusinessEntities = AliasSeq!(InfoArea, InfoObject, Hierarchy, DataStoreObject, CompositeProvider,
    DataSource, Transformation, DataTransferProcess, ProcessChain, DataFlow, RunLog,
    BwQuery, PlanningObject, OpenHubDestination, ApiDefinition, AnalysisAuthorization);

/// Warehouse objects with an object version (all business entities but the run log).
alias VersionedEntities = AliasSeq!(InfoArea, InfoObject, Hierarchy, DataStoreObject, CompositeProvider,
    DataSource, Transformation, DataTransferProcess, ProcessChain, DataFlow,
    BwQuery, PlanningObject, OpenHubDestination, ApiDefinition, AnalysisAuthorization);
