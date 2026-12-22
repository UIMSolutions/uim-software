/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities.document;

import uim.platform.plm.domain.entities.base;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.types;

@safe:

/// Product document (drawing, CAD model, certificate, test report, ...). The file itself is attached through the
/// file storage.
struct Document {
    enum entitySet = "documents";
    enum collection = "plm_documents";
    enum icon = "sap-icon://document";

    mixin EntityKey;
    @Column string documentNumber;                        /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Column @Ref("products") string productId;
    @Column DocumentType documentType = DocumentType.drawing;
    string language = "en";
    string author;                                        /// defaults to the user
    string fileName;
    @DateValue string validUntil;                         /// certificates expire
    mixin ReleaseInfo;
    @Column ReleaseStatus status = ReleaseStatus.draft;
    mixin AuditTrail;
}
