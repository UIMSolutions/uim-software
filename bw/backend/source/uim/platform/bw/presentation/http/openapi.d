/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.presentation.http.openapi;

import vibe.data.json : Json, parseJsonString;
import uim.platform.bw.application.dtos.metadata : entityMetadata;
import uim.platform.bw.domain;

@safe:

/// OpenAPI 3.0 document generated from the entity metadata (single source of truth).
Json buildOpenApi() {
    auto doc = parseJsonString(`{
      "openapi": "3.0.3",
      "info": {"title": "BW API", "version": "1.2.0",
               "description": "Business Warehouse: data modeling (info areas, InfoObjects, hierarchies, aDSOs, composite providers, open hub), data integration (data sources, transformations, DTPs, process chains, data flows, run monitor), analytics (queries, APIs), integrated planning and analysis authorizations, with object versions (draft / active / revised / obsolete), where-used and lineage; multi-tenant IAM with custom roles, notifications and central search. Authenticate with POST /api/v1/auth/login (tenant, username, password) and send the token as 'Authorization: Bearer <token>'. All data is isolated per tenant."},
      "servers": [{"url": "/"}],
      "components": {
        "securitySchemes": {"bearerAuth": {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}},
        "parameters": {"Id": {"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}},
        "schemas": {
          "Error": {"type": "object", "properties": {"error": {"type": "object", "properties": {
            "code": {"type": "string"}, "message": {"type": "string"}, "status": {"type": "integer"},
            "details": {"type": "array", "items": {"type": "object", "properties": {"field": {"type": "string"}, "message": {"type": "string"}}}}}}}},
          "Login": {"type": "object", "required": ["username", "password"], "properties": {"tenant": {"type": "string", "description": "Tenant key; empty selects the provider tenant"},
            "username": {"type": "string"}, "password": {"type": "string", "format": "password"}}},
          "PasswordChange": {"type": "object", "required": ["currentPassword", "newPassword"], "properties": {"currentPassword": {"type": "string", "format": "password"}, "newPassword": {"type": "string", "format": "password"}}},
          "Profile": {"type": "object", "properties": {"displayName": {"type": "string"}, "email": {"type": "string", "format": "email"}, "language": {"type": "string", "enum": ["", "en", "de"]}}},
          "Role": {"type": "object", "properties": {"id": {"type": "string"}, "name": {"type": "string"}, "description": {"type": "string"},
            "scopes": {"type": "array", "items": {"type": "string", "enum": ["Display", "Edit", "Integrate", "Analyze", "Plan", "Approve", "Admin"]}}, "builtIn": {"type": "boolean", "readOnly": true}}},
          "Tenant": {"type": "object", "properties": {"id": {"type": "string", "pattern": "^[a-z][a-z0-9-]{1,30}$"}, "name": {"type": "string"}, "description": {"type": "string"},
            "contactEmail": {"type": "string", "format": "email"}, "status": {"type": "string", "enum": ["active", "suspended"]}, "maxUsers": {"type": "integer"}, "retentionDays": {"type": "integer"},
            "adminUsername": {"type": "string", "writeOnly": true}, "adminPassword": {"type": "string", "format": "password", "writeOnly": true}}},
          "QueryExecution": {"type": "object", "properties": {"language": {"type": "string", "example": "EN"}, "variables": {"type": "object", "additionalProperties": {"type": "string"}, "example": {"VAR_YEAR": "2026"}}}},
          "QueryResult": {"type": "object", "properties": {"columns": {"type": "array", "items": {"type": "object", "properties": {"name": {"type": "string"}, "role": {"type": "string"}}}},
            "rows": {"type": "array", "items": {"type": "object"}}, "meta": {"type": "object"}, "runNumber": {"type": "string"}, "query": {"type": "object"}}},
          "Lineage": {"type": "object", "properties": {"root": {"type": "string"},
            "nodes": {"type": "array", "items": {"type": "object", "properties": {"key": {"type": "string"}, "entitySet": {"type": "string"}, "id": {"type": "string"}, "label": {"type": "string"}, "status": {"type": "string"}, "level": {"type": "integer"}, "direction": {"type": "string", "enum": ["root", "uses", "usedBy"]}}}},
            "edges": {"type": "array", "items": {"type": "object", "properties": {"from": {"type": "string"}, "to": {"type": "string"}, "field": {"type": "string"}}}}}},
          "Notifications": {"type": "object", "properties": {"unread": {"type": "integer"}, "attentionTotal": {"type": "integer"},
            "items": {"type": "array", "items": {"type": "object", "properties": {"id": {"type": "string"}, "title": {"type": "string"}, "message": {"type": "string"}, "priority": {"type": "string"},
              "entitySet": {"type": "string"}, "entityId": {"type": "string"}, "read": {"type": "boolean"}, "createdAt": {"type": "string", "format": "date-time"}}}},
            "attention": {"type": "array", "items": {"type": "object", "properties": {"key": {"type": "string"}, "count": {"type": "integer"}, "severity": {"type": "string"}, "entitySet": {"type": "string"}, "status": {"type": "string"}}}}}},
          "SearchResult": {"type": "object", "properties": {"query": {"type": "string"}, "total": {"type": "integer"}, "groups": {"type": "array", "items": {"type": "object",
            "properties": {"entitySet": {"type": "string"}, "total": {"type": "integer"}, "items": {"type": "array", "items": {"type": "object",
              "properties": {"id": {"type": "string"}, "title": {"type": "string"}, "status": {"type": "string"}}}}}}}}},
          "Token": {"type": "object", "properties": {"access_token": {"type": "string"}, "token_type": {"type": "string"}, "expires_in": {"type": "integer"}}}
        }
      },
      "security": [{"bearerAuth": []}],
      "paths": {
        "/api/v1/auth/config": {"get": {"tags": ["Authentication"], "summary": "Authentication mode, multi-tenancy and password policy", "security": [], "responses": {"200": {"description": "Configuration"}}}},
        "/api/v1/auth/login": {"post": {"tags": ["Authentication"], "summary": "Sign in to a tenant (local IAM)", "security": [],
          "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Login"}}}},
          "responses": {"200": {"description": "Token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "401": {"description": "Invalid credentials or tenant suspended"}, "423": {"description": "Account locked"}}}},
        "/api/v1/auth/refresh": {"post": {"tags": ["Authentication"], "summary": "Refresh token", "responses": {"200": {"description": "Token"}}}},
        "/api/v1/auth/logout": {"post": {"tags": ["Authentication"], "summary": "Revoke token", "responses": {"204": {"description": "Signed out"}}}},
        "/api/v1/auth/me": {"get": {"tags": ["Authentication"], "summary": "Current user with roles, scopes and tenant", "responses": {"200": {"description": "Principal"}}}},
        "/api/v1/auth/tenant": {"get": {"tags": ["Authentication"], "summary": "Tenant of the current user", "responses": {"200": {"description": "Tenant"}}}},
        "/api/v1/auth/password": {"post": {"tags": ["Authentication"], "summary": "Change own password",
          "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/PasswordChange"}}}},
          "responses": {"204": {"description": "Changed"}, "400": {"description": "Policy violation"}}}},
        "/api/v1/auth/profile": {"get": {"tags": ["Authentication"], "summary": "Own profile", "responses": {"200": {"description": "Profile"}}},
                                 "put": {"tags": ["Authentication"], "summary": "Change own display name, e-mail and language",
                                   "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Profile"}}}},
                                   "responses": {"200": {"description": "Profile"}, "400": {"description": "Validation"}}}},
        "/api/v1/iam/users": {"get": {"tags": ["IAM"], "summary": "List users of the tenant (Admin)", "responses": {"200": {"description": "Users"}}},
                              "post": {"tags": ["IAM"], "summary": "Create user (Admin)", "responses": {"201": {"description": "Created"}}}},
        "/api/v1/iam/users/{id}": {"parameters": [{"$ref": "#/components/parameters/Id"}],
                                   "get": {"tags": ["IAM"], "summary": "Read user", "responses": {"200": {"description": "User"}}},
                                   "put": {"tags": ["IAM"], "summary": "Change user / roles / lock / unlock / reset password", "responses": {"200": {"description": "User"}}},
                                   "delete": {"tags": ["IAM"], "summary": "Delete user", "responses": {"204": {"description": "Deleted"}}}},
        "/api/v1/files": {"get": {"tags": ["Files"], "summary": "Stored files (optional entitySet, entityId, search)", "responses": {"200": {"description": "Files"}}},
                          "post": {"tags": ["Files"], "summary": "Upload a file (Edit)", "requestBody": {"required": true, "content": {"multipart/form-data": {"schema": {"type": "object", "required": ["file"],
                            "properties": {"file": {"type": "string", "format": "binary"}, "description": {"type": "string"}, "entitySet": {"type": "string"}, "entityId": {"type": "string"}}}}}},
                            "responses": {"201": {"description": "Created"}, "400": {"description": "Validation"}, "409": {"description": "Quota exceeded"}}}},
        "/api/v1/files/usage": {"get": {"tags": ["Files"], "summary": "Storage usage and quota of the tenant", "responses": {"200": {"description": "Usage"}}}},
        "/api/v1/files/{id}": {"parameters": [{"$ref": "#/components/parameters/Id"}],
                               "get": {"tags": ["Files"], "summary": "File metadata", "responses": {"200": {"description": "File"}}},
                               "patch": {"tags": ["Files"], "summary": "Change the description (own files; Approve: all)", "responses": {"200": {"description": "File"}}},
                               "delete": {"tags": ["Files"], "summary": "Delete a file (own files; Approve: all)", "responses": {"204": {"description": "Deleted"}}}},
        "/api/v1/files/{id}/content": {"parameters": [{"$ref": "#/components/parameters/Id"}],
                               "get": {"tags": ["Files"], "summary": "Download (attachment, audited)", "responses": {"200": {"description": "Content", "content": {"application/octet-stream": {}}}}}},
        "/api/v1/iam/directory": {"get": {"tags": ["IAM"], "summary": "User names for assignment value helps", "responses": {"200": {"description": "Users"}}}},
        "/api/v1/iam/roles": {"get": {"tags": ["IAM"], "summary": "Built-in and custom roles", "responses": {"200": {"description": "Roles"}}},
                              "post": {"tags": ["IAM"], "summary": "Create custom role (Admin)", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Role"}}}},
                                "responses": {"201": {"description": "Created"}, "400": {"description": "Validation"}}}},
        "/api/v1/iam/roles/{id}": {"parameters": [{"$ref": "#/components/parameters/Id"}],
                                   "get": {"tags": ["IAM"], "summary": "Read role", "responses": {"200": {"description": "Role"}}},
                                   "put": {"tags": ["IAM"], "summary": "Change custom role", "responses": {"200": {"description": "Role"}, "409": {"description": "Built-in role"}}},
                                   "delete": {"tags": ["IAM"], "summary": "Delete unused custom role", "responses": {"204": {"description": "Deleted"}, "409": {"description": "Built-in or assigned"}}}},
        "/api/v1/iam/scopes": {"get": {"tags": ["IAM"], "summary": "Scope catalog", "responses": {"200": {"description": "Scopes"}}}},
        "/api/v1/iam/audit": {"get": {"tags": ["IAM"], "summary": "Security audit log", "responses": {"200": {"description": "Events"}}}},
        "/api/v1/platform/tenants": {"get": {"tags": ["Tenancy"], "summary": "List tenants with statistics (TenantAdmin)", "responses": {"200": {"description": "Tenants"}}},
          "post": {"tags": ["Tenancy"], "summary": "Onboard a tenant with its first administrator", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Tenant"}}}},
            "responses": {"201": {"description": "Created"}, "400": {"description": "Validation"}}}},
        "/api/v1/platform/tenants/{id}": {"parameters": [{"$ref": "#/components/parameters/Id"}],
          "get": {"tags": ["Tenancy"], "summary": "Read tenant", "responses": {"200": {"description": "Tenant"}}},
          "put": {"tags": ["Tenancy"], "summary": "Change, suspend or resume a tenant", "responses": {"200": {"description": "Tenant"}}},
          "delete": {"tags": ["Tenancy"], "summary": "Offboard a suspended tenant and purge its data", "responses": {"200": {"description": "Removed documents"}, "409": {"description": "Not suspended or provider"}}}},
        "/api/v1/bw/overview": {"get": {"tags": ["Launchpad"], "summary": "Warehouse KPIs (runs, success rate, load volume, executions), object versions, run trend, recent / next chain runs, attention items", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/bw/summary": {"get": {"tags": ["Launchpad"], "summary": "Alias of /overview", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/bw/notifications": {"get": {"tags": ["Notifications"], "summary": "Personal inbox and items needing attention",
          "responses": {"200": {"description": "Notifications", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Notifications"}}}}}},
          "delete": {"tags": ["Notifications"], "summary": "Dismiss all notifications", "responses": {"204": {"description": "Dismissed"}}}},
        "/api/v1/bw/notifications/read-all": {"post": {"tags": ["Notifications"], "summary": "Mark all as read", "responses": {"204": {"description": "Read"}}}},
        "/api/v1/bw/notifications/{id}/read": {"parameters": [{"$ref": "#/components/parameters/Id"}], "post": {"tags": ["Notifications"], "summary": "Mark one as read", "responses": {"204": {"description": "Read"}}}},
        "/api/v1/bw/notifications/{id}": {"parameters": [{"$ref": "#/components/parameters/Id"}], "delete": {"tags": ["Notifications"], "summary": "Dismiss one", "responses": {"204": {"description": "Dismissed"}}}},
        "/api/v1/bw/search": {"get": {"tags": ["Launchpad"], "summary": "Central search over all entity sets",
          "parameters": [{"name": "q", "in": "query", "required": true, "schema": {"type": "string"}}, {"name": "top", "in": "query", "required": false, "schema": {"type": "integer", "default": 5}}],
          "responses": {"200": {"description": "Hits per entity set", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/SearchResult"}}}}}}},
        "/api/v1/bw/queries/{id}/execute": {"parameters": [{"$ref": "#/components/parameters/Id"}], "post": {"tags": ["BwQuery"], "summary": "Execute an active query through the analytic engine (Analyze); all query variables are mandatory",
          "requestBody": {"required": false, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/QueryExecution"}}}},
          "responses": {"200": {"description": "Result", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/QueryResult"}}}}, "400": {"description": "Variable missing"}, "409": {"description": "Query or provider not active, engine error"}}}},
        "/api/v1/bw/process-chains/{id}/run": {"parameters": [{"$ref": "#/components/parameters/Id"}], "post": {"tags": ["ProcessChain"], "summary": "Run an active process chain now (Integrate); returns the chain run with its step logs",
          "responses": {"201": {"description": "Run log (status succeeded or failed)"}, "409": {"description": "Chain not active or already running"}}}},
        "/api/v1/bw/{set}/{id}/where-used": {"parameters": [{"name": "set", "in": "path", "required": true, "schema": {"type": "string"}}, {"$ref": "#/components/parameters/Id"}],
          "get": {"tags": ["Lineage"], "summary": "Objects that reference the object", "responses": {"200": {"description": "Where-used list"}}}},
        "/api/v1/bw/{set}/{id}/lineage": {"parameters": [{"name": "set", "in": "path", "required": true, "schema": {"type": "string"}}, {"$ref": "#/components/parameters/Id"},
            {"name": "depth", "in": "query", "required": false, "schema": {"type": "integer", "default": 3, "minimum": 1, "maximum": 6}}],
          "get": {"tags": ["Lineage"], "summary": "Dependencies and consumers of the object", "responses": {"200": {"description": "Lineage", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Lineage"}}}}}}},
        "/api/v1/bw/{set}/{id}/runs": {"parameters": [{"name": "set", "in": "path", "required": true, "schema": {"type": "string"}}, {"$ref": "#/components/parameters/Id"}],
          "get": {"tags": ["RunLog"], "summary": "Run history of a process chain, DTP or query, newest first", "responses": {"200": {"description": "Run logs"}}}},
        "/api/v1/bw/search/models": {"get": {"tags": ["Compatibility"], "summary": "Model search (first API; use /search)", "parameters": [{"name": "q", "in": "query", "required": true, "schema": {"type": "string"}}], "responses": {"200": {"description": "Hits"}}}},
        "/api/v1/bw/data-flows/by-source/{id}": {"parameters": [{"$ref": "#/components/parameters/Id"}], "get": {"tags": ["Compatibility"], "summary": "Data flows of a data source", "responses": {"200": {"description": "Data flows"}}}},
        "/api/v1/bw/queries/by-provider/{id}": {"parameters": [{"$ref": "#/components/parameters/Id"}], "get": {"tags": ["Compatibility"], "summary": "Queries on a provider", "responses": {"200": {"description": "Queries"}}}},
        "/api/v1/bw/query-executions": {"post": {"tags": ["Compatibility"], "summary": "Execute a query (first API; body {queryId, language, variables})", "responses": {"200": {"description": "Result"}}}},
        "/api/v1/bw/api-catalog": {"get": {"tags": ["Compatibility"], "summary": "Published (active) API definitions", "responses": {"200": {"description": "APIs"}}}},
        "/api/v1/bw/$metadata": {"get": {"tags": ["Metadata"], "summary": "Entity metadata", "security": [], "responses": {"200": {"description": "Metadata"}}}},
        "/api/v1/openapi.json": {"get": {"tags": ["Metadata"], "summary": "This document", "security": [], "responses": {"200": {"description": "OpenAPI"}}}},
        "/api/v1/metrics": {"get": {"tags": ["System"], "summary": "Request metrics and recent log (Admin)", "responses": {"200": {"description": "Metrics"}}}},
        "/api/v1/health": {"get": {"tags": ["System"], "summary": "Health", "security": [], "responses": {"200": {"description": "OK"}, "503": {"description": "Storage unavailable"}}}}
      }
    }`);

    static foreach (T; BusinessEntities) {{
        auto meta = entityMetadata!T();
        auto schema = Json.emptyObject;
        schema["type"] = "object";
        auto props = Json.emptyObject;
        auto required = Json.emptyArray;
        foreach (f; meta["fields"].byValue) {
            auto p = Json.emptyObject;
            auto type = f["type"].get!string;
            switch (type) {
            case "integer": p["type"] = "integer"; break;
            case "number": p["type"] = "number"; break;
            case "boolean": p["type"] = "boolean"; break;
            case "date": p["type"] = "string"; p["format"] = "date"; break;
            case "datetime": p["type"] = "string"; p["format"] = "date-time"; break;
            case "enum": p["type"] = "string"; p["enum"] = f["values"]; break;
            default: p["type"] = "string";
            }
            if (f["system"].get!bool) p["readOnly"] = true;
            if ("min" in f) { p["minimum"] = f["min"]; p["maximum"] = f["max"]; }
            props[f["name"].get!string] = p;
            if (f["required"].get!bool) required ~= f["name"];
        }
        schema["properties"] = props;
        if (required.length) schema["required"] = required;
        doc["components"]["schemas"][T.stringof] = schema;

        auto ref_ = Json(["$ref": Json("#/components/schemas/" ~ T.stringof)]);
        auto tag = Json.emptyArray;
        tag ~= Json(T.stringof);
        auto errorResponse = Json(["description": Json("Error"), "content": Json(["application/json":
            Json(["schema": Json(["$ref": Json("#/components/schemas/Error")])])])]);
        Json ok(string description, Json schema_) {
            return Json(["description": Json(description), "content": Json(["application/json": Json(["schema": schema_])])]);
        }
        auto listSchema = Json(["type": Json("object"), "properties": Json(["count": Json(["type": Json("integer")]),
            "total": Json(["type": Json("integer")]), "resources": Json(["type": Json("array"), "items": ref_])])]);
        auto params = parseJsonString(`[
            {"name": "search", "in": "query", "schema": {"type": "string"}},
            {"name": "status", "in": "query", "schema": {"type": "string"}},
            {"name": "orderby", "in": "query", "schema": {"type": "string"}, "example": "createdAt desc"},
            {"name": "$top", "in": "query", "schema": {"type": "integer", "maximum": 1000}},
            {"name": "$skip", "in": "query", "schema": {"type": "integer"}}]`);
        auto body_ = Json(["required": Json(true), "content": Json(["application/json": Json(["schema": ref_])])]);

        auto collection = Json.emptyObject;
        collection["get"] = Json(["tags": tag, "summary": Json("List " ~ T.entitySet), "parameters": params,
            "responses": Json(["200": ok("List", listSchema), "401": errorResponse, "403": errorResponse])]);
        collection["post"] = Json(["tags": tag, "summary": Json("Create " ~ T.stringof), "requestBody": body_,
            "responses": Json(["201": ok("Created", ref_), "400": errorResponse, "409": errorResponse])]);
        doc["paths"]["/api/v1/bw/" ~ T.entitySet] = collection;

        auto item = Json.emptyObject;
        item["parameters"] = parseJsonString(`[{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}]`);
        item["get"] = Json(["tags": tag, "summary": Json("Read " ~ T.stringof),
            "responses": Json(["200": ok(T.stringof, ref_), "404": errorResponse])]);
        item["put"] = Json(["tags": tag, "summary": Json("Change " ~ T.stringof), "requestBody": body_,
            "responses": Json(["200": ok(T.stringof, ref_), "400": errorResponse, "404": errorResponse, "409": errorResponse])]);
        item["delete"] = Json(["tags": tag, "summary": Json("Delete " ~ T.stringof),
            "responses": Json(["204": Json(["description": Json("Deleted")]), "404": errorResponse])]);
        doc["paths"]["/api/v1/bw/" ~ T.entitySet ~ "/{id}"] = item;
    }}
    return doc;
}
