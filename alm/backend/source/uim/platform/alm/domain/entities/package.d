/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.alm.domain.entities.base;
    import uim.platform.alm.domain.entities.solution;
    import uim.platform.alm.domain.entities.project;
    import uim.platform.alm.domain.entities.task;
    import uim.platform.alm.domain.entities.test_plan;
    import uim.platform.alm.domain.entities.test_case;
    import uim.platform.alm.domain.entities.defect;
    import uim.platform.alm.domain.entities.release;
    import uim.platform.alm.domain.entities.deployment;
    import uim.platform.alm.domain.entities.environment;
    import uim.platform.alm.domain.entities.alert;
    import uim.platform.alm.domain.entities.user;
}

/// All business entities, in launchpad order (plan → build → test → release → run).
alias BusinessEntities = AliasSeq!(Solution, Project, Task, TestPlan, TestCase, Defect,
    Release, Deployment, Environment, Alert);
