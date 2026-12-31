/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.http.openapi;

import vibe.data.json : Json, parseJsonString;
import uim.platform.defense.application.dtos.metadata : entityMetadata;
import uim.platform.defense.domain;

@safe:

/// OpenAPI 3.0 document generated from the entity metadata (single source of truth).
Json buildOpenApi() {
    auto doc = parseJsonString(`{
      "openapi": "3.0.3",
      "info": {"title": "Defense & Security API", "version": "1.0.0",
               "description": "Mission planning, exercises, contingents, readiness, redeployment, maintenance, budget triggers and offline synchronisation. Authenticate with POST /api/v1/auth/login and send the token as 'Authorization: Bearer <token>'."},
      "servers": [{"url": "/"}],
      "components": {
        "securitySchemes": {"bearerAuth": {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}},
        "schemas": {
          "Error": {"type": "object", "properties": {"error": {"type": "object", "properties": {
            "code": {"type": "string"}, "message": {"type": "string"}, "status": {"type": "integer"},
            "details": {"type": "array", "items": {"type": "object", "properties": {"field": {"type": "string"}, "message": {"type": "string"}}}}}}}},
          "Login": {"type": "object", "required": ["username", "password"], "properties": {"username": {"type": "string"}, "password": {"type": "string", "format": "password"}}},
          "PasswordChange": {"type": "object", "required": ["currentPassword", "newPassword"], "properties": {"currentPassword": {"type": "string", "format": "password"}, "newPassword": {"type": "string", "format": "password"}}},
          "User": {"type": "object", "properties": {"username": {"type": "string", "pattern": "^[a-z0-9._@-]{3,64}$"}, "displayName": {"type": "string"}, "email": {"type": "string", "format": "email"},
            "language": {"type": "string"}, "roles": {"type": "array", "description": "Names of built-in or custom roles, see /api/v1/iam/roles", "items": {"type": "string"}}, "active": {"type": "boolean"},
            "password": {"type": "string", "format": "password", "writeOnly": true}, "mustChangePassword": {"type": "boolean", "description": "Default true when an administrator sets the password"},
            "unlock": {"type": "boolean", "writeOnly": true}, "endSessions": {"type": "boolean", "writeOnly": true, "description": "Invalidates all tokens of the user"}}},
          "Role": {"type": "object", "required": ["name"], "properties": {"name": {"type": "string", "pattern": "^[A-Za-z][A-Za-z0-9_-]{1,39}$"}, "description": {"type": "string"},
            "scopes": {"type": "array", "items": {"type": "string", "enum": ["Display", "Edit", "Approve", "Admin"]}, "description": "Display is always included"}, "builtIn": {"type": "boolean", "readOnly": true}}},
          "Profile": {"type": "object", "properties": {"displayName": {"type": "string"}, "email": {"type": "string", "format": "email"}, "language": {"type": "string"}}},
          "Token": {"type": "object", "properties": {"access_token": {"type": "string"}, "token_type": {"type": "string"}, "expires_in": {"type": "integer"}}}
        }
      },
      "security": [{"bearerAuth": []}],
      "paths": {
        "/api/v1/auth/login": {"post": {"tags": ["Authentication"], "summary": "Sign in (local IAM)", "security": [],
          "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Login"}}}},
          "responses": {"200": {"description": "Token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "401": {"description": "Invalid credentials"}, "423": {"description": "Account locked"}, "429": {"description": "Too many attempts, see Retry-After"}}}},
        "/api/v1/auth/refresh": {"post": {"tags": ["Authentication"], "summary": "Refresh token", "responses": {"200": {"description": "Token"}}}},
        "/api/v1/auth/logout": {"post": {"tags": ["Authentication"], "summary": "Revoke token", "responses": {"204": {"description": "Signed out"}}}},
        "/api/v1/auth/me": {"get": {"tags": ["Authentication"], "summary": "Current user", "responses": {"200": {"description": "Principal"}}}},
        "/api/v1/auth/profile": {"get": {"tags": ["Authentication"], "summary": "Own profile", "responses": {"200": {"description": "User"}}},
                                 "put": {"tags": ["Authentication"], "summary": "Change own display name, e-mail and language", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Profile"}}}}, "responses": {"200": {"description": "User"}, "400": {"description": "Invalid data"}}}},
        "/api/v1/auth/password": {"post": {"tags": ["Authentication"], "summary": "Change own password; all sessions end and a new token is returned",
          "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/PasswordChange"}}}},
          "responses": {"200": {"description": "Token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "400": {"description": "Policy violated or wrong current password"}, "429": {"description": "Too many attempts, see Retry-After"}}}},
        "/api/v1/iam/users": {"get": {"tags": ["IAM"], "summary": "List users (Admin)", "responses": {"200": {"description": "Users"}}},
                              "post": {"tags": ["IAM"], "summary": "Create user (Admin)", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/User"}}}}, "responses": {"201": {"description": "Created"}}}},
        "/api/v1/iam/users/{id}": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
                                   "get": {"tags": ["IAM"], "summary": "Read user", "responses": {"200": {"description": "User"}}},
                                   "put": {"tags": ["IAM"], "summary": "Change user / roles / unlock / reset password / end sessions", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/User"}}}}, "responses": {"200": {"description": "User"}}},
                                   "delete": {"tags": ["IAM"], "summary": "Delete user", "responses": {"204": {"description": "Deleted"}}}},
        "/api/v1/iam/roles": {"get": {"tags": ["IAM"], "summary": "Built-in and custom roles with their rights", "responses": {"200": {"description": "Roles"}}},
                              "post": {"tags": ["IAM"], "summary": "Create a custom role", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Role"}}}}, "responses": {"201": {"description": "Created"}, "400": {"description": "Invalid or existing name, unknown scope"}}}},
        "/api/v1/iam/roles/{name}": {"parameters": [{"name": "name", "in": "path", "required": true, "schema": {"type": "string"}}],
                                     "get": {"tags": ["IAM"], "summary": "Read role", "responses": {"200": {"description": "Role"}}},
                                     "put": {"tags": ["IAM"], "summary": "Change description and rights of a custom role", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Role"}}}}, "responses": {"200": {"description": "Role"}, "409": {"description": "Built-in role, or no administrator would remain"}}},
                                     "delete": {"tags": ["IAM"], "summary": "Delete a custom role", "responses": {"204": {"description": "Deleted"}, "409": {"description": "Built-in role, or still assigned"}}}},
        "/api/v1/iam/audit": {"get": {"tags": ["IAM"], "summary": "Security audit log", "responses": {"200": {"description": "Events"}}}},
        "/api/v1/defense/overview": {"get": {"tags": ["Launchpad"], "summary": "KPIs and alerts", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/defense/$metadata": {"get": {"tags": ["Metadata"], "summary": "Entity metadata", "security": [], "responses": {"200": {"description": "Metadata"}}}},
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
        doc["paths"]["/api/v1/defense/" ~ T.entitySet] = collection;

        auto item = Json.emptyObject;
        item["parameters"] = parseJsonString(`[{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}]`);
        item["get"] = Json(["tags": tag, "summary": Json("Read " ~ T.stringof),
            "responses": Json(["200": ok(T.stringof, ref_), "404": errorResponse])]);
        item["put"] = Json(["tags": tag, "summary": Json("Change " ~ T.stringof), "requestBody": body_,
            "responses": Json(["200": ok(T.stringof, ref_), "400": errorResponse, "404": errorResponse, "409": errorResponse])]);
        item["delete"] = Json(["tags": tag, "summary": Json("Delete " ~ T.stringof),
            "responses": Json(["204": Json(["description": Json("Deleted")]), "404": errorResponse])]);
        doc["paths"]["/api/v1/defense/" ~ T.entitySet ~ "/{id}"] = item;
    }}
    return doc;
}
