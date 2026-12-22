/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.entities.analytics;

import uim.platform.bw.domain.entities.base;
import uim.platform.bw.domain.enumerations;
import uim.platform.bw.domain.types;

@safe:

/// BW query (or workbook / KPI built on one): drill-down layout and selections on a provider.
struct BwQuery {
    enum entitySet = "queries";
    enum collection = "bw_queries";
    enum icon = "sap-icon://filter-analytics";
    enum editScope = Scope.Analyze;

    mixin EntityKey;
    mixin WarehouseName;
    @Required @Column @Ref("composite-providers") string providerId;
    @Column QueryKind queryKind = QueryKind.query;
    string rows;                              /// characteristics in the rows, comma separated
    string columns;                           /// key figures / structures in the columns
    string variables;                         /// variable names, comma separated (e.g. VAR_YEAR)
    @LongText string filter;                  /// fixed selections
    @System @DateTimeValue string lastExecutedAt;
    @System @Column long executionCount;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Object of integrated planning: planning model, aggregation level, planning function, sequence or data slice.
struct PlanningObject {
    enum entitySet = "planning-objects";
    enum collection = "bw_planning_objects";
    enum icon = "sap-icon://simulate";
    enum editScope = Scope.Plan;

    mixin EntityKey;
    mixin WarehouseName;
    @Column PlanningType planningType = PlanningType.planningModel;
    @Ref("composite-providers") string providerId;
    @Ref("planning-objects") string parentId;     /// planning model / aggregation level it belongs to
    PlanningFunctionType functionType = PlanningFunctionType.none;
    @LongText string parameters;                  /// function parameters / data slice selection
    @Column bool locked;                          /// data slice: protects the selection against changes
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Published API of the warehouse (OData, InA, SQL) for consumers such as analytics clouds or data marketplaces.
struct ApiDefinition {
    enum entitySet = "api-definitions";
    enum collection = "bw_api_definitions";
    enum icon = "sap-icon://connected";
    enum editScope = Scope.Integrate;

    mixin EntityKey;
    mixin WarehouseName;
    @Column ApiProtocol protocol = ApiProtocol.odataV4;
    @Required @Column string path;                /// e.g. /sap/opu/odata4/bw/sales
    string apiVersion = "1.0";
    @Column ApiVisibility visibility = ApiVisibility.internal;
    @Ref("queries") string queryId;
    @Ref("composite-providers") string providerId;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Analysis authorization: row-level restriction of query results on an authorization-relevant characteristic.
struct AnalysisAuthorization {
    enum entitySet = "analysis-authorizations";
    enum collection = "bw_analysis_authorizations";
    enum icon = "sap-icon://locked";
    enum editScope = Scope.Admin;

    mixin EntityKey;
    mixin WarehouseName;
    @Required @Column @Ref("info-objects") string infoObjectId;
    @Column AuthOperator operator = AuthOperator.equals;
    string lowValue;
    string highValue;                             /// upper bound of "between"
    string[] assignedUsers;                       /// usernames of the tenant
    @DateValue string validFrom;
    @Column @DateValue string validTo;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}
