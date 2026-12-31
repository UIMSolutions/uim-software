module uim.platform.cve.presentation.rest.openapi;

import std.algorithm.searching : canFind, endsWith, startsWith;
import std.array : split;
import vibe.data.json : Json;

@safe:

private struct Op { string method, path, summary; string scope_; }

private immutable Op[] operations = [
    Op("get", "/health", "Liveness"),
    Op("get", "/auth/config", "Authentication mode and supported languages"),
    Op("post", "/auth/login", "Sign in with username and password; sets the session cookie"),
    Op("post", "/auth/refresh", "New access token for the session cookie"),
    Op("post", "/auth/logout", "End the session"),
    Op("post", "/auth/password", "Change the own password", "signed in"),
    Op("get", "/auth/me", "Own profile and permissions", "signed in"),
    Op("patch", "/auth/me", "Change display name, email or language", "signed in"),
    Op("get", "/overview", "Key figures and the most urgent findings", "Display"),
    Op("get", "/vulnerabilities", "List; filters: search, severity, status", "Display"),
    Op("post", "/vulnerabilities", "Create; score and severity are derived from cvssVector", "Vulnerabilities"),
    Op("get", "/vulnerabilities/{id}", "Read", "Display"),
    Op("patch", "/vulnerabilities/{id}", "Change; requires version", "Vulnerabilities"),
    Op("delete", "/vulnerabilities/{id}", "Delete", "Vulnerabilities"),
    Op("get", "/assets", "List; filter: search", "Display"),
    Op("post", "/assets", "Create", "Assets"),
    Op("get", "/assets/{id}", "Read", "Display"),
    Op("patch", "/assets/{id}", "Change; requires version", "Assets"),
    Op("delete", "/assets/{id}", "Delete", "Assets"),
    Op("get", "/findings", "List; filters: search, status (or active), vulnerabilityId", "Display"),
    Op("post", "/findings", "Create; dueOn is derived when empty", "Findings"),
    Op("get", "/findings/{id}", "Read", "Display"),
    Op("patch", "/findings/{id}", "Change; requires version; accepted and falsePositive need Approve", "Findings"),
    Op("delete", "/findings/{id}", "Delete", "Findings"),
    Op("get", "/users", "List; filter: search", "Users"),
    Op("post", "/users", "Create; returns the initial password once", "Users"),
    Op("patch", "/users/{id}", "Change; requires version", "Users"),
    Op("delete", "/users/{id}", "Delete", "Users"),
    Op("post", "/users/{id}/password", "Reset the password; returns the new one once", "Users"),
    Op("get", "/roles", "List of built-in and own roles with their rights", "Roles or Users"),
    Op("post", "/roles", "Create; rights can only be granted by users who have them", "Roles"),
    Op("get", "/roles/{id}", "Read", "Roles or Users"),
    Op("patch", "/roles/{id}", "Change description or rights; requires version; not for built-in roles", "Roles"),
    Op("delete", "/roles/{id}", "Delete; only when no user has the role", "Roles"),
    Op("get", "/audit", "Security log, newest first", "Audit"),
];

/// OpenAPI 3.1 description of the API.
Json openApi() {
    auto paths = Json.emptyObject;
    foreach (op; operations) {
        if (op.path !in paths) paths[op.path] = Json.emptyObject;
        auto parameters = Json.emptyArray;
        if (op.path.canFind("{id}")) parameters ~= parameter("id", "path", true);
        if (op.method == "get" && op.summary.startsWith("List") || op.path == "/audit")
            foreach (name; ["search", "skip", "top"]) parameters ~= parameter(name, "query", false);

        immutable success = op.method == "delete" || op.path == "/auth/logout" ? "204"
            : op.method == "post" && !op.path.startsWith("/auth") && !op.path.endsWith("/password") ? "201" : "200";
        auto responses = Json.emptyObject;
        responses[success] = Json(["description": Json("Success")]);
        responses["default"] = Json(["$ref": Json("#/components/responses/Error")]);

        auto j = Json(["summary": Json(op.summary), "tags": Json([Json(op.path.split("/")[1])]),
            "parameters": parameters, "responses": responses]);
        if (op.scope_.length) {
            j["security"] = Json([Json(["bearer": Json.emptyArray])]);
            j["description"] = "Permission: " ~ op.scope_;
        }
        if (op.method == "post" || op.method == "patch")
            j["requestBody"] = Json(["required": Json(true), "content": Json(["application/json":
                Json(["schema": Json(["type": Json("object")])])])]);
        paths[op.path][op.method] = j;
    }
    auto text = Json(["type": Json("string")]);
    auto error = Json(["type": Json("object"), "properties": Json(["error": Json(["type": Json("object"),
        "properties": Json(["code": text, "messageKey": text, "message": text,
            "details": Json(["type": Json("array"), "items": Json(["type": Json("object")])])])])])]);
    return Json([
        "openapi": Json("3.1.0"),
        "info": Json(["title": Json("CVE Manager API"), "version": Json("1.0.0")]),
        "servers": Json([Json(["url": Json("/api/v1")])]),
        "paths": paths,
        "components": Json([
            "securitySchemes": Json(["bearer": Json(["type": Json("http"), "scheme": Json("bearer"),
                "bearerFormat": Json("JWT")])]),
            "responses": Json(["Error": Json(["description": Json("Localized error (Accept-Language)"),
                "content": Json(["application/json": Json(["schema": error])])])])
        ])
    ]);
}

private Json parameter(string name, string location, bool required) {
    return Json(["name": Json(name), "in": Json(location), "required": Json(required),
        "schema": Json(["type": Json("string")])]);
}
