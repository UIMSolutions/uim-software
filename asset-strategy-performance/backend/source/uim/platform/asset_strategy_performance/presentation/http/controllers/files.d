/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.http.controllers.files;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.asset_strategy_performance.application;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.presentation.http.files;
import uim.platform.asset_strategy_performance.presentation.http.pipeline;

@safe:

/// File storage of the tenant (photos, inspection reports, P&IDs, data sheets, certificates):
///   GET    /api/v1/files[?entitySet=&entityId=&search=]   list                      (Display)
///   POST   /api/v1/files                                  upload, multipart field "file" plus optional
///                                                         description, entitySet, entityId  (Collaborate or Edit)
///   GET    /api/v1/files/usage                            files, bytes, quota       (Display)
///   GET    /api/v1/files/:id                              metadata                  (Display)
///   GET    /api/v1/files/:id/content                      download (attachment)     (Display, audited)
///   PATCH  /api/v1/files/:id                              {"description": "..."}    (own files; Approve: all)
///   DELETE /api/v1/files/:id                              delete                    (own files; Approve: all)
class FileController {
    private ManageFilesUseCase files;

    this(ManageFilesUseCase files) {
        this.files = files;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/api/v1/files", api.secured(&list));
        router.post("/api/v1/files", api.secured(&upload));
        router.get("/api/v1/files/usage", api.secured(&usage));
        router.get("/api/v1/files/:id", api.secured(&getOne));
        router.get("/api/v1/files/:id/content", api.secured(&download));
        router.patch("/api/v1/files/:id", api.secured(&describe));
        router.put("/api/v1/files/:id", api.secured(&describe));
        router.delete_("/api/v1/files/:id", api.secured(&remove));
    }

    private void list(ref ApiContext ctx) {
        auto arr = Json.emptyArray;
        foreach (ref f; files.list(ctx.principal, ctx.query("entitySet"), ctx.query("entityId"), ctx.query("search")))
            arr ~= ManageFilesUseCase.view(f);
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }

    private void upload(ref ApiContext ctx) {
        FileUpload request;
        if (!readUpload(ctx.req, "file", request))
            throw new ValidationException([FieldError("file", "validation.required")]);
        auto f = files.upload(ctx.principal, request);
        ctx.res.headers["Location"] = "/api/v1/files/" ~ f.id;
        ctx.send(ManageFilesUseCase.view(f), 201);
    }

    private void usage(ref ApiContext ctx) {
        auto u = files.usage(ctx.principal);
        auto j = Json.emptyObject;
        j["files"] = cast(long) u.files;
        j["bytes"] = u.bytes;
        j["quotaBytes"] = u.quotaBytes;
        j["maxFileBytes"] = u.maxFileBytes;
        ctx.send(j);
    }

    private void getOne(ref ApiContext ctx) {
        auto f = files.get(ctx.principal, ctx.param("id"));
        ctx.send(ManageFilesUseCase.view(f));
    }

    private void download(ref ApiContext ctx) {
        StoredFile f;
        auto content = files.download(ctx.principal, ctx.param("id"), f);
        writeDownload(ctx.res, f, content);
    }

    private void describe(ref ApiContext ctx) {
        auto body_ = ctx.body_;
        auto d = "description" in body_;
        auto f = files.describe(ctx.principal, ctx.param("id"),
            d !is null && d.type == Json.Type.string ? d.get!string : "");
        ctx.send(ManageFilesUseCase.view(f));
    }

    private void remove(ref ApiContext ctx) {
        files.remove(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }
}
