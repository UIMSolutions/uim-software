/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.assessment;

import uim.platform.asset_strategy_performance.domain.entities.base;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Risk & criticality assessment of a piece of equipment: likelihood and the impacts on safety, environment,
/// production and cost (1..5) give the consequence (worst impact), the score (likelihood × consequence), the risk
/// level and the ABC criticality. Approval (Approve) transfers criticality and score to the equipment and archives
/// the previously approved assessment of the same type.
struct Assessment {
    enum entitySet = "assessments";
    enum collection = "asp_assessments";
    enum icon = "sap-icon://inspection";
    enum editScope = Scope.Collaborate;                   /// performed in the field
    enum deleteScope = Scope.Edit;

    mixin EntityKey;
    @Required @Column string name;
    @LongText string description;
    @Required @Column @Ref("equipment") string equipmentId;
    @Column AssessmentType assessmentType = AssessmentType.riskCriticality;
    @Range(1, 5) long likelihood = 3;
    @Range(1, 5) long safetyImpact = 1;
    @Range(1, 5) long environmentalImpact = 1;
    @Range(1, 5) long productionImpact = 1;
    @Range(1, 5) long costImpact = 1;
    @System long consequence;                             /// worst impact (system)
    @System @Column long score;                           /// likelihood × consequence, 1..25 (system)
    @System @Column RiskLevel riskLevel;                  /// (system)
    @System @Column Criticality criticality;              /// ABC classification (system)
    @LongText string findings;
    @LongText string recommendations;
    string assessedBy;                                    /// defaults to the user
    @DateValue string assessmentDate;                     /// defaults to today
    @Column @DateValue string nextReviewDate;
    @System bool overdue;                                 /// approved and the review date passed (system)
    @System UserId approvedBy;                            /// who approved or rejected
    @System @DateTimeValue string approvedAt;
    @Column AssessmentStatus status = AssessmentStatus.draft;
    mixin AuditTrail;
}
