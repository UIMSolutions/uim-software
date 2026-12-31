/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.ps.domain.entities.base;
    import uim.platform.ps.domain.entities.project;
    import uim.platform.ps.domain.entities.wbs_element;
    import uim.platform.ps.domain.entities.network_activity;
    import uim.platform.ps.domain.entities.milestone;
    import uim.platform.ps.domain.entities.project_cost;
    import uim.platform.ps.domain.entities.project_budget;
    import uim.platform.ps.domain.entities.user;
    import uim.platform.ps.domain.entities.role;
    import uim.platform.ps.domain.entities.tenant;
    import uim.platform.ps.domain.entities.notification;
}

/// All business entities, in launchpad order (structure -> controlling).
alias BusinessEntities = AliasSeq!(Project, WBSElement, NetworkActivity, Milestone, ProjectCost, ProjectBudget);
/// Objects that belong to a project.
alias ProjectObjects = AliasSeq!(WBSElement, NetworkActivity, Milestone, ProjectCost, ProjectBudget);
