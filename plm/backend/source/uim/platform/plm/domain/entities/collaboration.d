/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities.collaboration;

import uim.platform.plm.domain.entities.base;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.types;

@safe:

/// Cross-functional work item about a product: design review, supplier inquiry, quality issue, compliance check.
struct Collaboration {
    enum entitySet = "collaborations";
    enum collection = "plm_collaborations";
    enum icon = "sap-icon://group";
    enum editScope = Scope.Collaborate;

    mixin EntityKey;
    @Required @Column string name;                        /// title
    @LongText string description;
    @Required @Column @Ref("products") string productId;
    @Column CollaborationType collaborationType = CollaborationType.designReview;
    @Column Priority priority = Priority.medium;
    @Column string assignedTo;                            /// username
    string participants;                                  /// comma-separated usernames or partner names
    @Ref("documents") string relatedDocumentId;
    @Ref("change-requests") string relatedChangeRequestId;
    mixin DueDate;
    @LongText string resolution;
    @System @DateTimeValue string resolvedAt;
    @Column CollaborationStatus status = CollaborationStatus.open;
    mixin AuditTrail;
}
