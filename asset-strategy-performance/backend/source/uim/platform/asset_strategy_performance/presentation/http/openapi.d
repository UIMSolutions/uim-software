/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.http.openapi;

import vibe.data.json : Json, parseJsonString;
import uim.platform.asset_strategy_performance.application.dtos.metadata : entityMetadata;
import uim.platform.asset_strategy_performance.domain;

@safe:

/// OpenAPI 3.0 document generated from the entity metadata (single source of truth).
Json buildOpenApi() {
    auto doc = parseJsonString(`{
      "openapi": "3.0.3",
      "info": {"title": "Asset Strategy and Performance Management API", "version": "1.0.0",
               "description": "Asset register (functional locations, equipment models, equipment), reliability centered maintenance (functions, failure modes with FMEA risk priority numbers, maintenance instructions with a release lifecycle), risk & criticality assessments with approval and ABC classification, condition monitoring (indicators with thresholds); risk profile, location hierarchy and risk matrix; multi-tenant IAM with custom roles, notifications and central search. Authenticate with POST /api/v1/auth/login (tenant, username, password) and send the token as 'Authorization: Bearer <token>'. All data is isolated per tenant."},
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
            "scopes": {"type": "array", "items": {"type": "string", "enum": ["Display", "Collaborate", "Edit", "Approve", "Admin"]}}, "builtIn": {"type": "boolean", "readOnly": true}}},
          "Tenant": {"type": "object", "properties": {"id": {"type": "string", "pattern": "^[a-z0-9][a-z0-9-]{1,35}$"}, "name": {"type": "string"}, "description": {"type": "string"},
            "contactEmail": {"type": "string", "format": "email"}, "status": {"type": "string", "enum": ["active", "suspended"]}, "maxUsers": {"type": "integer"}, "retentionDays": {"type": "integer"},
            "adminUsername": {"type": "string", "writeOnly": true}, "adminPassword": {"type": "string", "format": "password", "writeOnly": true}}},
          "RiskProfile": {"type": "object", "properties": {"equipmentId": {"type": "string"}, "equipmentNumber": {"type": "string"}, "name": {"type": "string"},
            "criticality": {"type": "string", "enum": ["unassessed", "low", "medium", "high"]}, "riskScore": {"type": "integer"}, "conditionStatus": {"type": "string"},
            "highestRpn": {"type": "integer"}, "openFailureModes": {"type": "integer"}, "functions": {"type": "integer"},
            "failureModes": {"type": "array", "items": {"type": "object", "properties": {"id": {"type": "string"}, "name": {"type": "string"}, "riskPriorityNumber": {"type": "integer"},
              "riskLevel": {"type": "string"}, "severity": {"type": "integer"}, "status": {"type": "string"}, "overdue": {"type": "boolean"}, "open": {"type": "boolean"}}}},
            "indicators": {"type": "array", "items": {"type": "object", "properties": {"id": {"type": "string"}, "name": {"type": "string"}, "currentValue": {"type": "number"},
              "unit": {"type": "string"}, "measuredAt": {"type": "string"}, "status": {"type": "string"}}}},
            "assessments": {"type": "array", "items": {"type": "object", "properties": {"id": {"type": "string"}, "name": {"type": "string"}, "score": {"type": "integer"},
              "riskLevel": {"type": "string"}, "criticality": {"type": "string"}, "status": {"type": "string"}}}},
            "instructions": {"type": "array", "items": {"type": "object", "properties": {"id": {"type": "string"}, "number": {"type": "string"}, "name": {"type": "string"},
              "intervalDays": {"type": "integer"}, "revision": {"type": "string"}, "status": {"type": "string"}}}}}},
          "LocationEquipment": {"type": "object", "properties": {"locationId": {"type": "string"}, "count": {"type": "integer"},
            "entries": {"type": "array", "items": {"type": "object", "properties": {"id": {"type": "string"}, "equipmentNumber": {"type": "string"}, "name": {"type": "string"},
              "locationId": {"type": "string"}, "locationName": {"type": "string"}, "depth": {"type": "integer"}, "criticality": {"type": "string"},
              "conditionStatus": {"type": "string"}, "status": {"type": "string"}}}}}},
          "RiskMatrix": {"type": "object", "properties": {"total": {"type": "integer"}, "unassessed": {"type": "integer"},
            "cells": {"type": "array", "items": {"type": "object", "properties": {"likelihood": {"type": "integer"}, "consequence": {"type": "integer"}, "score": {"type": "integer"},
              "riskLevel": {"type": "string"}, "count": {"type": "integer"}, "equipmentIds": {"type": "array", "items": {"type": "string"}}}}}}},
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
                          "post": {"tags": ["Files"], "summary": "Upload a file (Collaborate or Edit)", "requestBody": {"required": true, "content": {"multipart/form-data": {"schema": {"type": "object", "required": ["file"],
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
        "/api/v1/asset-strategy-performance/overview": {"get": {"tags": ["Launchpad"], "summary": "KPIs, release rate, change cycle time, pending decisions, change hotspots, attention items", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/asset-strategy-performance/summary": {"get": {"tags": ["Launchpad"], "summary": "Alias of /overview", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/asset-strategy-performance/notifications": {"get": {"tags": ["Notifications"], "summary": "Personal inbox and items needing attention",
          "responses": {"200": {"description": "Notifications", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Notifications"}}}}}},
          "delete": {"tags": ["Notifications"], "summary": "Dismiss all notifications", "responses": {"204": {"description": "Dismissed"}}}},
        "/api/v1/asset-strategy-performance/notifications/read-all": {"post": {"tags": ["Notifications"], "summary": "Mark all as read", "responses": {"204": {"description": "Read"}}}},
        "/api/v1/asset-strategy-performance/notifications/{id}/read": {"parameters": [{"$ref": "#/components/parameters/Id"}], "post": {"tags": ["Notifications"], "summary": "Mark one as read", "responses": {"204": {"description": "Read"}}}},
        "/api/v1/asset-strategy-performance/notifications/{id}": {"parameters": [{"$ref": "#/components/parameters/Id"}], "delete": {"tags": ["Notifications"], "summary": "Dismiss one", "responses": {"204": {"description": "Dismissed"}}}},
        "/api/v1/asset-strategy-performance/search": {"get": {"tags": ["Launchpad"], "summary": "Central search over all entity sets",
          "parameters": [{"name": "q", "in": "query", "required": true, "schema": {"type": "string"}}, {"name": "top", "in": "query", "required": false, "schema": {"type": "integer", "default": 5}}],
          "responses": {"200": {"description": "Hits per entity set", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/SearchResult"}}}}}}},
        "/api/v1/asset-strategy-performance/equipment/{id}/risk-profile": {"parameters": [{"$ref": "#/components/parameters/Id"}], "get": {"tags": ["Equipment"], "summary": "Failure modes by RPN, indicators, assessments and instructions of a piece of equipment",
          "responses": {"200": {"description": "Risk profile", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/RiskProfile"}}}}, "404": {"description": "Unknown equipment"}}}},
        "/api/v1/asset-strategy-performance/locations/{id}/equipment": {"parameters": [{"$ref": "#/components/parameters/Id"}], "get": {"tags": ["Location"], "summary": "Equipment installed at the location and below it",
          "responses": {"200": {"description": "Installed equipment", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/LocationEquipment"}}}}, "404": {"description": "Unknown location"}}}},
        "/api/v1/asset-strategy-performance/risk-matrix": {"get": {"tags": ["Launchpad"], "summary": "5 x 5 risk matrix of the equipment in service (approved assessments)",
          "responses": {"200": {"description": "Risk matrix", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/RiskMatrix"}}}}}}},
        "/api/v1/asset-strategy-performance/$metadata": {"get": {"tags": ["Metadata"], "summary": "Entity metadata", "security": [], "responses": {"200": {"description": "Metadata"}}}},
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
        doc["paths"]["/api/v1/asset-strategy-performance/" ~ T.entitySet] = collection;

        auto item = Json.emptyObject;
        item["parameters"] = parseJsonString(`[{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}]`);
        item["get"] = Json(["tags": tag, "summary": Json("Read " ~ T.stringof),
            "responses": Json(["200": ok(T.stringof, ref_), "404": errorResponse])]);
        item["put"] = Json(["tags": tag, "summary": Json("Change " ~ T.stringof), "requestBody": body_,
            "responses": Json(["200": ok(T.stringof, ref_), "400": errorResponse, "404": errorResponse, "409": errorResponse])]);
        item["delete"] = Json(["tags": tag, "summary": Json("Delete " ~ T.stringof),
            "responses": Json(["204": Json(["description": Json("Deleted")]), "404": errorResponse])]);
        doc["paths"]["/api/v1/asset-strategy-performance/" ~ T.entitySet ~ "/{id}"] = item;

    }}
    return doc;
}
