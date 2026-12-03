/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.task;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Delivery work item of a project.
struct Task {
    enum entitySet = "tasks";
    enum collection = "alm_tasks";
    enum icon = "sap-icon://task";

    mixin EntityKey;
    @Required @Column string title;
    @Required @Column @Ref("projects") string projectId;
    @Ref("solutions") string solutionId;
    @LongText string description;
    @Column TaskStatus status = TaskStatus.backlog;
    @Column Priority priority = Priority.medium;
    @Column string assignee;
    @Column @DateValue string dueDate;
    @Range(0, 10_000) long estimateHours;
    @Ref("tasks") string dependencyTaskId;
    mixin AuditTrail;
}
