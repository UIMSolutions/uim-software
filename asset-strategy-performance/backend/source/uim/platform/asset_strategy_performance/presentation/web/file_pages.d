/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.web.file_pages;

import std.string : strip;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequestDelegate, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.asset_strategy_performance.application;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.infrastructure.container : Container;
import uim.platform.asset_strategy_performance.presentation.http.files : mayPreview, readUpload, writeDownload, writePreview;
import uim.platform.asset_strategy_performance.presentation.web.models;
import uim.platform.asset_strategy_performance.presentation.web.session;

@safe:

alias Secure = HTTPServerRequestDelegate delegate(void delegate(ref WebRequest) @safe handler) @safe;

/// File storage of the web UI:
///   GET  /ui/files                    files of the tenant with search, usage and upload (Display)
///   POST /ui/files                    upload (multipart; `next` returns to an object page)   (Collaborate or Edit)
///   GET  /ui/files/<id>/download      download as attachment (audited)                        (Display)
///   GET  /ui/files/<id>/preview       inline view of images and plain text (audited)          (Display)
///   POST /ui/files/<id>/describe      change the description (own files; Approve: all)
///   POST /ui/files/<id>/delete        delete (own files; Approve: all)
final class FilePages {
    enum path = "/ui/files";

    private Container c;
    private WebSessions sessions;

    this(Container container, WebSessions sessions) {
        this.c = container;
        this.sessions = sessions;
    }

    void registerRoutes(URLRouter router, Secure secured) {
        router.get(path, secured(&list));
        router.post(path, secured(&upload));
        router.get(path ~ "/:id/download", secured(&download));
        router.get(path ~ "/:id/preview", secured(&preview));
        router.post(path ~ "/:id/describe", secured(&describe));
        router.post(path ~ "/:id/delete", secured(&remove));
    }

    /// Rows of a file list, with the label and link of the object each file is attached to.
    FileRowView[] rows(ref WebRequest w, StoredFile[] files, bool withAttachment) {
        FileRowView[] result;
        string[string] labels;
        foreach (ref f; files) {
            FileRowView r;
            r.id = f.id;
            r.name = f.name;
            r.icon = fileIcon(f.contentType, f.name);
            r.downloadHref = path ~ "/" ~ urlEncode(f.id) ~ "/download";
            r.deleteAction = path ~ "/" ~ urlEncode(f.id) ~ "/delete";
            r.describeAction = path ~ "/" ~ urlEncode(f.id) ~ "/describe";
            if (mayPreview(f.name)) r.previewHref = path ~ "/" ~ urlEncode(f.id) ~ "/preview";
            r.size = w.page.bytes(f.size);
            r.contentType = f.contentType;
            r.description = f.description;
            r.createdBy = f.createdBy;
            r.createdAt = f.createdAt.length >= 16 ? f.createdAt[0 .. 10] ~ " " ~ f.createdAt[11 .. 16] : f.createdAt;
            r.sha256 = f.sha256;
            r.canChange = ManageFilesUseCase.mayChange(w.principal, f);
            if (withAttachment && f.entitySet.length) {
                auto key = f.entitySet ~ "/" ~ f.entityId;
                if (!(key in labels)) labels[key] = attachedLabel(w, f.entitySet, f.entityId);
                r.attachedLabel = labels[key];
                r.attachedHref = "/ui/" ~ f.entitySet ~ "/" ~ urlEncode(f.entityId);
            }
            result ~= r;
        }
        return result;
    }

    private void list(ref WebRequest w) @trusted {
        auto page = w.page;
        FilesView v;
        v.search = w.req.query.get("search", "").strip;
        v.rows = rows(w, c.files.list(w.principal, "", "", v.search), true);
        auto u = c.files.usage(w.principal);
        v.count = u.files;
        v.used = page.bytes(u.bytes);
        v.quota = u.quotaBytes > 0 ? page.bytes(u.quotaBytes) : "";
        v.percent = u.quotaBytes > 0 ? u.bytes * 100 / u.quotaBytes : 0;
        v.maxFile = page.bytes(u.maxFileBytes);
        v.maxFileBytes = u.maxFileBytes;
        v.canUpload = ManageFilesUseCase.mayUpload(w.principal);
        page.title = page.t("files.title");
        page.pretitle = page.t("group.workspace");
        w.res.render!("files.dt", page, v);
    }

    private void upload(ref WebRequest w) {
        auto next = safeLocalPath(w.req.form.get("next", ""), path);
        FileUpload request;
        try {
            if (!readUpload(w.req, "file", request))
                throw new ValidationException([FieldError("file", "validation.required")]);
            auto f = c.files.upload(w.principal, request);
            sessions.flash(w.req, "success", w.page.t("files.uploadDone", f.name));
        } catch (AspException e) {
            if (e.kind != ErrorKind.validation && e.kind != ErrorKind.conflict) throw e;
            string text = e.fieldErrors.length ? "" : c.messages.text(w.lang, e.messageKey, e.args);
            foreach (fe; e.fieldErrors)
                text ~= (text.length ? " " : "") ~ c.messages.text(w.lang, fe.messageKey, fe.args);
            sessions.flash(w.req, "danger", text);
        }
        w.res.redirect(next);
    }

    private void download(ref WebRequest w) {
        StoredFile f;
        auto content = c.files.download(w.principal, w.req.params["id"], f);
        writeDownload(w.res, f, content);
    }

    private void preview(ref WebRequest w) {
        StoredFile f;
        auto content = c.files.download(w.principal, w.req.params["id"], f);
        writePreview(w.res, f, content);
    }

    private void describe(ref WebRequest w) {
        auto next = safeLocalPath(w.req.form.get("next", ""), path);
        try {
            auto f = c.files.describe(w.principal, w.req.params["id"], w.req.form.get("description", ""));
            sessions.flash(w.req, "success", w.page.t("files.described", f.name));
        } catch (AspException e) {
            if (e.kind != ErrorKind.validation) throw e;
            string text;
            foreach (fe; e.fieldErrors)
                text ~= (text.length ? " " : "") ~ c.messages.text(w.lang, fe.messageKey, fe.args);
            sessions.flash(w.req, "danger", text);
        }
        w.res.redirect(next);
    }

    private void remove(ref WebRequest w) {
        auto next = safeLocalPath(w.req.form.get("next", ""), path);
        auto f = c.files.get(w.principal, w.req.params["id"]);
        c.files.remove(w.principal, f.id);
        sessions.flash(w.req, "success", w.page.t("files.deleted", f.name));
        w.res.redirect(next);
    }

    /// "Document · DOC-1001 …" for an attached object; the id when it no longer exists.
    private string attachedLabel(ref WebRequest w, string entitySet, string id) {
        import uim.platform.asset_strategy_performance.application.dtos.metadata : objectLabel;

        static foreach (T; BusinessEntities)
            if (entitySet == T.entitySet) {
                try {
                    auto item = c.useCase!T.get(w.principal, id);
                    return w.page.entityOne(T.entitySet) ~ " · " ~ objectLabel(entityMetadata!T(), toJson(item));
                } catch (AspException) {
                    return w.page.entityOne(T.entitySet) ~ " · " ~ id;
                }
            }
        return id;
    }
}
