/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.stored_file;

import uim.platform.gtt.domain.types;

@safe:

/// Metadata of a file in the file storage of a tenant (proofs of delivery, freight documents, photos, reports).
/// The content lives in a blob store under `id`; this record is what lists, searches and audits see.
/// A file may be attached to a business object (`entitySet` + `entityId`, e.g. a shipment).
struct StoredFile {
    enum collection = "gtt_files";

    FileId id;
    TenantId tenantId;
    string name;              /// sanitized original file name (shown and used for downloads)
    string contentType;       /// MIME type as declared at upload (never trusted for inline rendering)
    long size;                /// bytes
    string sha256;            /// hex digest of the content (integrity)
    string description;
    string entitySet;         /// attached to: entity set ("shipments") or empty
    string entityId;          /// attached to: object id or empty
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;
}
