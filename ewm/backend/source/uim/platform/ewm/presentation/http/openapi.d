/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.presentation.http.openapi;

import vibe.data.json : Json, parseJsonString;
import uim.platform.ewm.application.dtos.metadata : entityMetadata;
import uim.platform.ewm.domain;

@safe:

/// OpenAPI 3.0 document generated from the entity metadata (single source of truth).
Json buildOpenApi() {
    auto doc = parseJsonString(`{
      "openapi": "3.0.3",
      "info": {"title": "Extended Warehouse Management API", "version": "1.0.0",
               "description": "Warehouses, storage bins, products, stock, handling units, inbound and outbound deliveries, warehouse tasks, resources and physical inventory with putaway / FIFO stock removal strategies and goods issue gate. Authenticate with POST /api/v1/auth/login and send the token as 'Authorization: Bearer <token>'. Error messages follow Accept-Language. Every call can answer 429 with a Retry-After header when the request limit is reached."},
      "servers": [{"url": "/"}],
      "components": {
        "securitySchemes": {"bearerAuth": {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}},
        "schemas": {
          "Error": {"type": "object", "properties": {"error": {"type": "object", "properties": {
            "code": {"type": "string"}, "message": {"type": "string"}, "status": {"type": "integer"},
            "details": {"type": "array", "items": {"type": "object", "properties": {"field": {"type": "string"}, "message": {"type": "string"}}}}}}}},
          "Login": {"type": "object", "required": ["username", "password"], "properties": {"username": {"type": "string"}, "password": {"type": "string", "format": "password"}}},
          "Readiness": {"type": "object", "properties": {"tasks": {"type": "integer"}, "openTasks": {"type": "integer"},
            "requested": {"type": "number"}, "picked": {"type": "number"}, "pickedPercent": {"type": "number"},
            "handlingUnits": {"type": "integer"}, "unpackedHandlingUnits": {"type": "integer"}, "allowPartial": {"type": "boolean"},
            "ready": {"type": "boolean"}, "blockers": {"type": "array", "items": {"type": "string"}}, "warnings": {"type": "array", "items": {"type": "string"}}}},
          "Token": {"type": "object", "properties": {"access_token": {"type": "string"}, "token_type": {"type": "string"}, "expires_in": {"type": "integer"},
            "expires_at": {"type": "integer", "description": "Unix time"}, "language": {"type": "string"}, "user": {"$ref": "#/components/schemas/Principal"}}},
          "Principal": {"type": "object", "properties": {"id": {"type": "string"}, "username": {"type": "string"}, "displayName": {"type": "string"}, "tenantId": {"type": "string"},
            "roles": {"type": "array", "items": {"type": "string"}}, "scopes": {"type": "array", "items": {"type": "string"}},
            "mustChangePassword": {"type": "boolean", "description": "Only the /auth endpoints are open until the password is changed"}, "expiresAt": {"type": "integer"}}},
          "PasswordChange": {"type": "object", "required": ["currentPassword", "newPassword"], "properties": {"currentPassword": {"type": "string", "format": "password"}, "newPassword": {"type": "string", "format": "password"}}},
          "Profile": {"type": "object", "properties": {"username": {"type": "string", "readOnly": true}, "displayName": {"type": "string"}, "email": {"type": "string", "format": "email"},
            "language": {"type": "string"}, "lastLoginAt": {"type": "string", "readOnly": true}, "passwordChangedAt": {"type": "string", "readOnly": true}}},
          "UserInput": {"type": "object", "properties": {"username": {"type": "string", "description": "On creation only: 3 to 64 characters a-z 0-9 . _ @ -"}, "password": {"type": "string", "format": "password"},
            "displayName": {"type": "string"}, "email": {"type": "string", "format": "email"}, "language": {"type": "string"}, "roles": {"type": "array", "items": {"type": "string"}}, "active": {"type": "boolean"},
            "mustChangePassword": {"type": "boolean", "description": "The user has to choose a new password at the next sign-in"},
            "unlock": {"type": "boolean", "description": "On change only"}, "endSessions": {"type": "boolean", "description": "On change only: all tokens of the user become invalid"}}}
        }
      },
      "security": [{"bearerAuth": []}],
      "paths": {
        "/api/v1/auth/login": {"post": {"tags": ["Authentication"], "summary": "Sign in (local IAM)", "security": [],
          "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Login"}}}},
          "responses": {"200": {"description": "Token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "401": {"description": "Invalid credentials"}, "423": {"description": "Account locked"}, "429": {"description": "Too many failed sign-ins from this address; see Retry-After"}}}},
        "/api/v1/auth/refresh": {"post": {"tags": ["Authentication"], "summary": "Refresh token (the old one is revoked)", "responses": {"200": {"description": "Token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "401": {"description": "Token invalid or session older than the maximum"}}}},
        "/api/v1/auth/logout": {"post": {"tags": ["Authentication"], "summary": "Revoke token", "responses": {"204": {"description": "Signed out"}}}},
        "/api/v1/auth/me": {"get": {"tags": ["Authentication"], "summary": "Current user", "responses": {"200": {"description": "Principal", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Principal"}}}}}}},
        "/api/v1/auth/profile": {"get": {"tags": ["Authentication"], "summary": "Own profile (local IAM)", "responses": {"200": {"description": "Profile", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Profile"}}}}}},
                                 "put": {"tags": ["Authentication"], "summary": "Change own display name, e-mail or language", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Profile"}}}}, "responses": {"200": {"description": "Profile", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Profile"}}}}, "400": {"description": "Invalid data"}}}},
        "/api/v1/auth/password": {"post": {"tags": ["Authentication"], "summary": "Change own password; ends all sessions and returns a new token", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/PasswordChange"}}}},
          "responses": {"200": {"description": "Token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "400": {"description": "Wrong current password or password policy"}, "429": {"description": "Too many failed attempts"}}}},
        "/api/v1/iam/users": {"get": {"tags": ["IAM"], "summary": "List users (Admin)", "responses": {"200": {"description": "Users"}}},
                              "post": {"tags": ["IAM"], "summary": "Create user (Admin)", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/UserInput"}}}}, "responses": {"201": {"description": "Created"}}}},
        "/api/v1/iam/users/{id}": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
                                   "get": {"tags": ["IAM"], "summary": "Read user", "responses": {"200": {"description": "User"}}},
                                   "put": {"tags": ["IAM"], "summary": "Change user / roles / unlock / reset password / end sessions", "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/UserInput"}}}}, "responses": {"200": {"description": "User"}}},
                                   "delete": {"tags": ["IAM"], "summary": "Delete user", "responses": {"204": {"description": "Deleted"}}}},
        "/api/v1/iam/roles": {"get": {"tags": ["IAM"], "summary": "Role catalog", "responses": {"200": {"description": "Roles"}}}},
        "/api/v1/iam/audit": {"get": {"tags": ["IAM"], "summary": "Security audit log", "responses": {"200": {"description": "Events"}}}},
        "/api/v1/ewm/overview": {"get": {"tags": ["Launchpad"], "summary": "KPIs, exceptions, bin occupancy, task throughput, next outbound deliveries", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/ewm/summary": {"get": {"tags": ["Launchpad"], "summary": "Warehouse summary (alias of /overview)", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/ewm/outbound-deliveries/{id}/readiness": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
          "get": {"tags": ["Outbound"], "summary": "Goods issue gate evaluation of an outbound delivery", "responses": {"200": {"description": "Readiness",
            "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Readiness"}}}}, "404": {"description": "Not found"}}}},
        "/api/v1/ewm/$metadata": {"get": {"tags": ["Metadata"], "summary": "Entity metadata", "security": [], "responses": {"200": {"description": "Metadata"}}}},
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
        doc["paths"]["/api/v1/ewm/" ~ T.entitySet] = collection;

        auto item = Json.emptyObject;
        item["parameters"] = parseJsonString(`[{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}]`);
        item["get"] = Json(["tags": tag, "summary": Json("Read " ~ T.stringof),
            "responses": Json(["200": ok(T.stringof, ref_), "404": errorResponse])]);
        item["put"] = Json(["tags": tag, "summary": Json("Change " ~ T.stringof), "requestBody": body_,
            "responses": Json(["200": ok(T.stringof, ref_), "400": errorResponse, "404": errorResponse, "409": errorResponse])]);
        item["delete"] = Json(["tags": tag, "summary": Json("Delete " ~ T.stringof),
            "responses": Json(["204": Json(["description": Json("Deleted")]), "404": errorResponse])]);
        doc["paths"]["/api/v1/ewm/" ~ T.entitySet ~ "/{id}"] = item;
    }}
    return doc;
}
