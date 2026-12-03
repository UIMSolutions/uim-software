/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities.assessment;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// Risk/criticality, FMEA, RCM or checklist assessment.
struct Assessment {
    enum collection = "assessments";
    enum idPrefix = "asm";

    AssessmentId id;
    TenantId tenantId;
    EquipmentId equipmentId;
    ModelId modelId;
    LocationId locationId;
    string name;
    string description;
    AssessmentType assessmentType = AssessmentType.riskCriticality;
    AssessmentStatus status = AssessmentStatus.draft;
    string templateId;
    int score;
    string riskLevel;
    string likelihood;
    string consequence;
    string assessedBy;
    string approvedBy;
    string assessmentDate;
    string nextReviewDate;
    string createdBy;
    string modifiedBy;
    string createdAt;
    string modifiedAt;
}
