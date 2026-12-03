/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.project;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Delivery initiative that implements (part of) a solution.
struct Project {
    enum entitySet = "projects";
    enum collection = "alm_projects";
    enum icon = "sap-icon://capital-projects";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column @Ref("solutions") string solutionId;
    @LongText string description;
    @Column ProjectStatus status = ProjectStatus.planned;
    @Column string deliveryLead;
    @DateValue string plannedStart;
    @Column @DateValue string plannedEnd;
    @Range(0, 1e12) double budget = 0;
    @Code(3) string currency = "EUR";
    mixin AuditTrail;
}
