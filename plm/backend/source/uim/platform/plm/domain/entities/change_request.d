/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities.change_request;

import uim.platform.plm.domain.entities.base;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.types;

@safe:

/// Engineering change request: why and what changes, decided by the change board (Approve). Approval opens the
/// affected released objects for revision, implementation releases them again.
struct ChangeRequest {
    enum entitySet = "change-requests";
    enum collection = "plm_change_requests";
    enum icon = "sap-icon://request";
    enum editScope = Scope.Collaborate;                   /// raised by everyone who collaborates
    enum deleteScope = Scope.Edit;                        /// but only removed by engineers

    mixin EntityKey;
    @Column string changeNumber;                          /// unique per tenant; defaults to the key
    @Required @Column string name;                        /// title
    @LongText string description;
    @Required @Column @Ref("products") string productId;
    @Column ChangeType changeType = ChangeType.design;
    @Column Priority priority = Priority.medium;
    @LongText string reason;
    @LongText string impact;
    string requestedBy;                                   /// defaults to the user
    @Column string assignedTo;                            /// username
    @LongText string affectedBomIds;                      /// comma-separated keys
    @LongText string affectedSpecificationIds;
    @LongText string affectedRecipeIds;
    @LongText string affectedDocumentIds;
    mixin DueDate;
    @System UserId decidedBy;                             /// who approved or rejected
    @System @DateTimeValue string decidedAt;
    @System @DateTimeValue string implementedAt;
    @Column ChangeStatus status = ChangeStatus.draft;
    mixin AuditTrail;
}
