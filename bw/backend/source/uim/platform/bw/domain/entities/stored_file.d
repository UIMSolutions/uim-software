/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.entities.stored_file;

import uim.platform.bw.domain.types;

@safe:

/// Metadata of a file in the file storage of a tenant (specifications, mapping sheets, flat-file extracts, exports).
/// The content lives in a blob store under `id`; this record is what lists, searches and audits see.
/// A file may be attached to a business object (`entitySet` + `entityId`, e.g. a data source).
struct StoredFile {
    enum collection = "bw_files";

    FileId id;
    TenantId tenantId;
    string name;              /// sanitized original file name (shown and used for downloads)
    string contentType;       /// MIME type as declared at upload (never trusted for inline rendering)
    long size;                /// bytes
    string sha256;            /// hex digest of the content (integrity / chain of custody)
    string description;
    string entitySet;         /// attached to: entity set ("data-sources") or empty
    string entityId;          /// attached to: object id or empty
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;
}
