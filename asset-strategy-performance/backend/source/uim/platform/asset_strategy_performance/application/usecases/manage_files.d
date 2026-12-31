/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.manage_files;

import std.algorithm : canFind, filter, sort, sum, map;
import std.array : array;
import std.conv : to;
import std.string : strip, toLower, indexOf;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.services;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Limits of the file storage.
struct FileLimits {
    long maxFileBytes = 25L << 20;          /// largest single file
    long tenantQuotaBytes = 1L << 30;       /// all files of a tenant; 0 = unlimited
}

/// An upload as the driving adapters hand it over (multipart form, REST).
struct FileUpload {
    string name;
    string contentType;
    const(ubyte)[] content;
    string description;
    string entitySet;      /// optional attachment target
    string entityId;
}

/// Storage usage of a tenant.
struct FileUsage {
    size_t files;
    long bytes;
    long quotaBytes;       /// 0 = unlimited
    long maxFileBytes;
}

/// File storage of a tenant: photos, inspection reports, P&IDs, data sheets and certificates, optionally attached to a business object.
///
/// Authorizations (built on the existing scopes, so every role template and custom role works unchanged):
///   - Display: list, open and download files
///   - Collaborate or Edit: upload files (technicians attach photos and inspection reports), change and delete the own files
///   - Approve: change and delete files of other users as well (change control decisions)
/// Every upload, download and deletion is written to the audit log; the SHA-256 digest documents integrity.
class ManageFilesUseCase {
    private IFileRepository files;
    private IBlobStore blobs;
    private ReferenceRegistry references;
    private IAuditLog audit;
    private IClock clock;
    private IIdGenerator ids;
    private FileLimits limits;
    private string[] attachable;

    /// `attachable`: entity sets a file may be attached to.
    this(IFileRepository files, IBlobStore blobs, ReferenceRegistry references, IAuditLog audit, IClock clock,
        IIdGenerator ids, FileLimits limits, string[] attachable) {
        this.files = files;
        this.blobs = blobs;
        this.references = references;
        this.audit = audit;
        this.clock = clock;
        this.ids = ids;
        this.limits = limits;
        this.attachable = attachable;
    }

    /// Files of the tenant, newest first; optionally only those attached to one object, or filtered by a text
    /// (name, description, uploader).
    StoredFile[] list(const ref Principal actor, string entitySet = "", string entityId = "", string search = "") {
        requireScope(actor, Scope.Display);
        auto needle = search.strip.toLower;
        auto result = files.findAll(actor.tenantId)
            .filter!(f => !entitySet.length || (f.entitySet == entitySet && (!entityId.length || f.entityId == entityId)))
            .filter!(f => !needle.length || f.name.toLower.indexOf(needle) >= 0
                || f.description.toLower.indexOf(needle) >= 0 || f.createdBy.toLower.indexOf(needle) >= 0)
            .array;
        result.sort!((a, b) => a.createdAt > b.createdAt || (a.createdAt == b.createdAt && a.id > b.id));
        return result;
    }

    StoredFile get(const ref Principal actor, FileId id) {
        requireScope(actor, Scope.Display);
        return load(actor, id);
    }

    /// Metadata and content of a file. Recorded in the audit log (who read which document).
    immutable(ubyte)[] download(const ref Principal actor, FileId id, out StoredFile file) {
        requireScope(actor, Scope.Display);
        file = load(actor, id);
        auto content = blobs.get(actor.tenantId, file.id);
        record(actor, "download", file, "");
        return content;
    }

    StoredFile upload(const ref Principal actor, FileUpload request) {
        import std.digest : toHexString, LetterCase;
        import std.digest.sha : sha256Of;

        requireUpload(actor);
        FieldError[] errors;
        StoredFile file;
        file.tenantId = actor.tenantId;
        file.name = sanitizeFileName(request.name);
        file.contentType = normalizeContentType(request.contentType);
        file.size = cast(long) request.content.length;
        file.description = request.description.strip;
        file.entitySet = request.entitySet.strip;
        file.entityId = request.entityId.strip;
        if (!file.name.length)
            errors ~= FieldError("file", "validation.fileName");
        if (file.size == 0)
            errors ~= FieldError("file", "validation.fileEmpty");
        else if (file.size > limits.maxFileBytes)
            errors ~= FieldError("file", "validation.fileTooLarge", [formatBytes(limits.maxFileBytes)]);
        if (file.description.length > 1000)
            errors ~= FieldError("description", "validation.range", ["0", "1000"]);
        checkAttachment(actor, file, errors);
        if (errors.length) throw new ValidationException(errors);
        if (limits.tenantQuotaBytes > 0 && usedBytes(actor.tenantId) + file.size > limits.tenantQuotaBytes)
            throw new ConflictException("error.fileQuota", [formatBytes(limits.tenantQuotaBytes)]);

        file.id = ids.next("files");
        file.sha256 = (() @trusted => toHexString!(LetterCase.lower)(sha256Of(request.content)).idup)();
        file.createdBy = actor.username;
        file.createdAt = clock.nowIso();
        file.modifiedBy = file.createdBy;
        file.modifiedAt = file.createdAt;
        // Content first: metadata never points to a missing blob. Roll the blob back if the metadata fails.
        blobs.put(actor.tenantId, file.id, request.content);
        try
            files.save(file);
        catch (Exception e) {
            blobs.remove(actor.tenantId, file.id);
            throw e;
        }
        record(actor, "upload", file, "size=" ~ file.size.to!string ~ " sha256=" ~ file.sha256);
        return file;
    }

    /// Changes the description (the content of a file is immutable: upload a new file instead).
    StoredFile describe(const ref Principal actor, FileId id, string description) {
        requireScope(actor, Scope.Display);
        auto file = load(actor, id);
        requireChange(actor, file);
        description = description.strip;
        if (description.length > 1000)
            throw new ValidationException([FieldError("description", "validation.range", ["0", "1000"])]);
        file.description = description;
        file.modifiedBy = actor.username;
        file.modifiedAt = clock.nowIso();
        files.save(file);
        record(actor, "update", file, "");
        return file;
    }

    void remove(const ref Principal actor, FileId id) {
        requireScope(actor, Scope.Display);
        auto file = load(actor, id);
        requireChange(actor, file);
        files.remove(actor.tenantId, file.id);
        blobs.remove(actor.tenantId, file.id);
        record(actor, "delete", file, "sha256=" ~ file.sha256);
    }

    /// True if the actor may upload files.
    static bool mayUpload(const ref Principal actor) {
        return actor.has(Scope.Collaborate) || actor.has(Scope.Edit);
    }

    /// True if the actor may change or delete the file (shown / hidden in the UI accordingly).
    static bool mayChange(const ref Principal actor, const ref StoredFile file) {
        return actor.has(Scope.Approve) || (mayUpload(actor) && file.createdBy == actor.username);
    }

    FileUsage usage(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        auto all = files.findAll(actor.tenantId);
        return FileUsage(all.length, all.map!(f => f.size).sum(0L), limits.tenantQuotaBytes, limits.maxFileBytes);
    }

    /// Removes every file of a tenant (offboarding hook); returns the number of blobs removed.
    size_t purgeTenant(TenantId tenant) {
        return blobs.purgeTenant(tenant);
    }

    static Json view(const ref StoredFile f) {
        auto j = Json.emptyObject;
        j["id"] = f.id;
        j["name"] = f.name;
        j["contentType"] = f.contentType;
        j["size"] = f.size;
        j["sha256"] = f.sha256;
        j["description"] = f.description;
        j["entitySet"] = f.entitySet;
        j["entityId"] = f.entityId;
        j["createdBy"] = f.createdBy;
        j["createdAt"] = f.createdAt;
        j["modifiedBy"] = f.modifiedBy;
        j["modifiedAt"] = f.modifiedAt;
        return j;
    }

    private long usedBytes(TenantId tenant) {
        return files.findAll(tenant).map!(f => f.size).sum(0L);
    }

    private void checkAttachment(const ref Principal actor, const ref StoredFile file, ref FieldError[] errors) {
        if (!file.entitySet.length && !file.entityId.length) return;
        if (!attachable.canFind(file.entitySet) || !file.entityId.length)
            errors ~= FieldError("entityId", "validation.attachment");
        else if (!references.exists(file.entitySet, actor.tenantId, file.entityId))
            errors ~= FieldError("entityId", "validation.reference", [file.entitySet, file.entityId]);
    }

    private static void requireUpload(const ref Principal actor) {
        if (!mayUpload(actor))
            requireScope(actor, Scope.Collaborate);
    }

    private static void requireChange(const ref Principal actor, const ref StoredFile file) {
        if (!mayChange(actor, file))
            requireScope(actor, mayUpload(actor) ? Scope.Approve : Scope.Collaborate);
    }

    private StoredFile load(const ref Principal actor, FileId id) {
        StoredFile file;
        if (!files.tryFind(actor.tenantId, id, file))
            throw new NotFoundException("files", id);
        return file;
    }

    private void record(const ref Principal actor, string action, const ref StoredFile file, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), actor.tenantId, actor.username, "file." ~ action,
                file.id ~ " " ~ file.name, true, detail));
    }
}
