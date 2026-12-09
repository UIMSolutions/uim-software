/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.presentation.http.openapi;

import vibe.data.json : Json, parseJsonString;
import neko.services.mes.application.dtos.metadata : entityMetadata;
import neko.services.mes.domain;

@safe:

/// OpenAPI 3.0 document generated from the entity metadata (single source of truth).
Json buildOpenApi() {
    auto doc = parseJsonString(`{
      "openapi": "3.0.3",
      "info": {"title": "Manufacturing Execution System API", "version": "1.0.0",
               "description": "Work centers, materials, production orders, operations, production confirmations, downtime events, quality inspections, nonconformances, batches and material consumptions with confirmation roll-up, completion gate, batch genealogy and OEE. Authenticate with POST /api/v1/auth/login and send the token as 'Authorization: Bearer <token>'."},
      "servers": [{"url": "/"}],
      "components": {
        "securitySchemes": {"bearerAuth": {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}},
        "schemas": {
          "Error": {"type": "object", "properties": {"error": {"type": "object", "properties": {
            "code": {"type": "string"}, "message": {"type": "string"}, "status": {"type": "integer"},
            "details": {"type": "array", "items": {"type": "object", "properties": {"field": {"type": "string"}, "message": {"type": "string"}}}}}}}},
          "Login": {"type": "object", "required": ["username", "password"], "properties": {"username": {"type": "string"}, "password": {"type": "string", "format": "password"}}},
          "Readiness": {"type": "object", "properties": {"operations": {"type": "integer"}, "openOperations": {"type": "integer"},
            "planned": {"type": "number"}, "confirmed": {"type": "number"}, "confirmedPercent": {"type": "number"},
            "scrap": {"type": "number"}, "scrapPercent": {"type": "number"}, "scrapAllowance": {"type": "number"},
            "inspections": {"type": "integer"}, "openInspections": {"type": "integer"}, "rejectedInspections": {"type": "integer"},
            "openNonconformances": {"type": "integer"}, "minorNonconformances": {"type": "integer"}, "finalInspection": {"type": "boolean"},
            "ready": {"type": "boolean"}, "blockers": {"type": "array", "items": {"type": "string"}}, "warnings": {"type": "array", "items": {"type": "string"}},
            "messageArgs": {"type": "array", "items": {"type": "string"}}}},
          "Genealogy": {"type": "object", "properties": {"batch": {"type": "object"},
            "whereFrom": {"type": "array", "items": {"$ref": "#/components/schemas/GenealogyNode"}},
            "whereUsed": {"type": "array", "items": {"$ref": "#/components/schemas/GenealogyNode"}}}},
          "GenealogyNode": {"type": "object", "properties": {"batchId": {"type": "string"}, "batchNumber": {"type": "string"},
            "materialId": {"type": "string"}, "productionOrderId": {"type": "string"}, "quantity": {"type": "number"}, "level": {"type": "integer"}}},
          "Oee": {"type": "object", "properties": {"day": {"type": "string", "format": "date"}, "plannedMinutes": {"type": "number"},
            "downtimeMinutes": {"type": "number"}, "availability": {"type": "number"}, "performance": {"type": "number"},
            "quality": {"type": "number"}, "oee": {"type": "number"}, "yield": {"type": "number"}, "scrap": {"type": "number"},
            "workCenters": {"type": "array", "items": {"type": "object"}}}},
          "Token": {"type": "object", "properties": {"access_token": {"type": "string"}, "token_type": {"type": "string"}, "expires_in": {"type": "integer"}}}
        }
      },
      "security": [{"bearerAuth": []}],
      "paths": {
        "/api/v1/auth/login": {"post": {"tags": ["Authentication"], "summary": "Sign in (local IAM)", "security": [],
          "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Login"}}}},
          "responses": {"200": {"description": "Token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "401": {"description": "Invalid credentials"}, "423": {"description": "Account locked"}}}},
        "/api/v1/auth/refresh": {"post": {"tags": ["Authentication"], "summary": "Refresh token", "responses": {"200": {"description": "Token"}}}},
        "/api/v1/auth/logout": {"post": {"tags": ["Authentication"], "summary": "Revoke token", "responses": {"204": {"description": "Signed out"}}}},
        "/api/v1/auth/me": {"get": {"tags": ["Authentication"], "summary": "Current user", "responses": {"200": {"description": "Principal"}}}},
        "/api/v1/auth/password": {"post": {"tags": ["Authentication"], "summary": "Change own password", "responses": {"204": {"description": "Changed"}}}},
        "/api/v1/iam/users": {"get": {"tags": ["IAM"], "summary": "List users (Admin)", "responses": {"200": {"description": "Users"}}},
                              "post": {"tags": ["IAM"], "summary": "Create user (Admin)", "responses": {"201": {"description": "Created"}}}},
        "/api/v1/iam/users/{id}": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
                                   "get": {"tags": ["IAM"], "summary": "Read user", "responses": {"200": {"description": "User"}}},
                                   "put": {"tags": ["IAM"], "summary": "Change user / roles / unlock / reset password", "responses": {"200": {"description": "User"}}},
                                   "delete": {"tags": ["IAM"], "summary": "Delete user", "responses": {"204": {"description": "Deleted"}}}},
        "/api/v1/iam/roles": {"get": {"tags": ["IAM"], "summary": "Role catalog", "responses": {"200": {"description": "Roles"}}}},
        "/api/v1/iam/audit": {"get": {"tags": ["IAM"], "summary": "Security audit log", "responses": {"200": {"description": "Events"}}}},
        "/api/v1/mes/overview": {"get": {"tags": ["Launchpad"], "summary": "KPIs, exceptions, today's output and OEE, next orders with completion readiness", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/mes/summary": {"get": {"tags": ["Launchpad"], "summary": "Shop floor summary (alias of /overview)", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/mes/performance": {"get": {"tags": ["Launchpad"], "summary": "OEE per work center for a day",
          "parameters": [{"name": "day", "in": "query", "required": false, "schema": {"type": "string", "format": "date"}}],
          "responses": {"200": {"description": "OEE", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Oee"}}}}}}},
        "/api/v1/mes/production-orders/{id}/readiness": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
          "get": {"tags": ["ProductionOrder"], "summary": "Completion gate evaluation of a production order", "responses": {"200": {"description": "Readiness",
            "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Readiness"}}}}, "404": {"description": "Not found"}}}},
        "/api/v1/mes/batches/{id}/genealogy": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
          "get": {"tags": ["Batch"], "summary": "Batch genealogy: where-from (components) and where-used (products)", "responses": {"200": {"description": "Genealogy",
            "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Genealogy"}}}}, "404": {"description": "Not found"}}}},
        "/api/v1/mes/$metadata": {"get": {"tags": ["Metadata"], "summary": "Entity metadata", "security": [], "responses": {"200": {"description": "Metadata"}}}},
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
        doc["paths"]["/api/v1/mes/" ~ T.entitySet] = collection;

        auto item = Json.emptyObject;
        item["parameters"] = parseJsonString(`[{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}]`);
        item["get"] = Json(["tags": tag, "summary": Json("Read " ~ T.stringof),
            "responses": Json(["200": ok(T.stringof, ref_), "404": errorResponse])]);
        item["put"] = Json(["tags": tag, "summary": Json("Change " ~ T.stringof), "requestBody": body_,
            "responses": Json(["200": ok(T.stringof, ref_), "400": errorResponse, "404": errorResponse, "409": errorResponse])]);
        item["delete"] = Json(["tags": tag, "summary": Json("Delete " ~ T.stringof),
            "responses": Json(["204": Json(["description": Json("Deleted")]), "404": errorResponse])]);
        doc["paths"]["/api/v1/mes/" ~ T.entitySet ~ "/{id}"] = item;
    }}
    return doc;
}
