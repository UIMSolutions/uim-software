/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.presentation.web.file_pages;

import std.algorithm : canFind, filter, reverse, sort, SwapStrategy;
import std.array : array;
import std.string : strip;
import std.uni : icmp;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequestDelegate, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.bw.application;
import uim.platform.bw.domain;
import uim.platform.bw.infrastructure.container : Container;
import uim.platform.bw.presentation.http.files : readUpload, writeDownload;
import uim.platform.bw.presentation.web.models;
import uim.platform.bw.presentation.web.session;

@safe:

alias Secure = HTTPServerRequestDelegate delegate(void delegate(ref WebRequest) @safe handler) @safe;

/// File storage of the web UI:
///   GET  /ui/files                    files of the tenant with search, usage and upload (Display / Edit)
///   POST /ui/files                    upload (multipart; `next` returns to an object page)   (Edit)
///   GET  /ui/files/<id>/download      download as attachment (audited)                        (Display)
///   POST /ui/files/<id>/describe      change the description (own files; Approve: all)        (Edit)
///   POST /ui/files/<id>/delete        delete (own files; Approve: all)                        (Edit)
/// The list sorts (`sort`: newest, oldest, name, size) and filters by text (`search`) and file type (`kind`).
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
            r.size = w.page.bytes(f.size);
            r.contentType = f.contentType;
            r.description = f.description;
            r.createdBy = f.createdBy;
            r.createdAt = w.page.time(f.createdAt);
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
        v.sort = w.req.query.get("sort", "newest");
        if (!["newest", "oldest", "name", "size"].canFind(v.sort)) v.sort = "newest";
        v.kind = w.req.query.get("kind", "");
        if (!fileKinds.canFind(v.kind)) v.kind = "";

        auto all = c.files.list(w.principal, "", "", v.search);   // newest first
        bool[string] present;
        foreach (ref f; all) present[fileKind(f.contentType, f.name)] = true;
        foreach (k; fileKinds)
            if (k in present || k == v.kind) v.kinds ~= k;
        auto shown = all.filter!(f => !v.kind.length || fileKind(f.contentType, f.name) == v.kind).array;
        switch (v.sort) {
        case "oldest": shown.reverse(); break;
        case "name": shown.sort!((a, b) => icmp(a.name, b.name) < 0, SwapStrategy.stable); break;
        case "size": shown.sort!((a, b) => a.size > b.size, SwapStrategy.stable); break;
        default: break;
        }
        v.rows = rows(w, shown, true);

        auto u = c.files.usage(w.principal);
        v.count = u.files;
        v.used = page.bytes(u.bytes);
        v.quota = u.quotaBytes > 0 ? page.bytes(u.quotaBytes) : "";
        v.percent = u.quotaBytes > 0 ? u.bytes * 100 / u.quotaBytes : 0;
        v.maxFile = page.bytes(u.maxFileBytes);
        v.maxFileBytes = u.maxFileBytes;
        v.canUpload = isContributor(w.principal);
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
        } catch (BwException e) {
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

    private void describe(ref WebRequest w) {
        auto next = safeLocalPath(w.req.form.get("next", ""), path);
        try {
            auto f = c.files.describe(w.principal, w.req.params["id"], w.req.form.get("description", ""));
            sessions.flash(w.req, "success", w.page.t("files.described", f.name));
        } catch (BwException e) {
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

    /// "Data Source · 2LIS_11_VAITM …" for an attached object; the id when it no longer exists.
    private string attachedLabel(ref WebRequest w, string entitySet, string id) {
        import uim.platform.bw.application.dtos.metadata : objectLabel;

        static foreach (T; BusinessEntities)
            if (entitySet == T.entitySet) {
                try {
                    auto item = c.useCase!T.get(w.principal, id);
                    return w.page.entityOne(T.entitySet) ~ " · " ~ objectLabel(entityMetadata!T(), toJson(item));
                } catch (BwException) {
                    return w.page.entityOne(T.entitySet) ~ " · " ~ id;
                }
            }
        return id;
    }
}
