/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.presentation.http.openapi;

import vibe.data.json : Json, parseJsonString;
import uim.platform.eam.application.dtos.metadata : entityMetadata;
import uim.platform.eam.domain;

@safe:

/// OpenAPI 3.0 document generated from the entity metadata (single source of truth).
Json buildOpenApi() {
    auto doc = parseJsonString(`{
      "openapi": "3.0.3",
      "info": {"title": "Enterprise Asset Management API", "version": "1.0.0",
               "description": "Multi-tenant plant maintenance: functional locations, equipment, work centers, spare parts (equipment BOMs), maintenance notifications, maintenance orders, preventive maintenance plans and items, with order creation from notifications, plan scheduling, equipment history, notifications, central search, user and tenant administration. Authenticate with POST /api/v1/auth/login and send the token as 'Authorization: Bearer <token>'. Request bodies must be application/json (otherwise 415). More than the configured number of requests per user and minute are answered with 429 and Retry-After."},
      "servers": [{"url": "/"}],
      "components": {
        "securitySchemes": {"bearerAuth": {"type": "http", "scheme": "bearer", "bearerFormat": "JWT"}},
        "schemas": {
          "Error": {"type": "object", "properties": {"error": {"type": "object", "properties": {
            "code": {"type": "string"}, "message": {"type": "string"}, "status": {"type": "integer"},
            "details": {"type": "array", "items": {"type": "object", "properties": {"field": {"type": "string"}, "message": {"type": "string"}}}}}}}},
          "Login": {"type": "object", "required": ["username", "password"], "properties": {"username": {"type": "string"}, "password": {"type": "string", "format": "password"},
            "tenant": {"type": "string", "description": "Tenant key; required when the username exists in several tenants"}}},
          "Tenant": {"type": "object", "properties": {"id": {"type": "string", "pattern": "^[a-z0-9][a-z0-9-]{0,34}[a-z0-9]$"}, "name": {"type": "string"},
            "subdomain": {"type": "string"}, "contactEmail": {"type": "string", "format": "email"}, "status": {"type": "string", "enum": ["active", "suspended"]},
            "source": {"type": "string"}, "provider": {"type": "boolean"}, "userCount": {"type": "integer"}}},
          "TenantOnboarding": {"type": "object", "required": ["id", "name", "adminPassword"], "properties": {"id": {"type": "string"}, "name": {"type": "string"},
            "subdomain": {"type": "string"}, "contactEmail": {"type": "string"}, "adminUsername": {"type": "string", "default": "admin"},
            "adminPassword": {"type": "string", "format": "password"}, "adminEmail": {"type": "string"}}},
          "Profile": {"type": "object", "properties": {"displayName": {"type": "string"}, "email": {"type": "string", "format": "email"}, "language": {"type": "string", "enum": ["", "en", "fr", "de", "ja"]}}},
          "User": {"type": "object", "required": ["username", "password", "roles"], "properties": {"id": {"type": "string", "readOnly": true},
            "username": {"type": "string", "pattern": "^[a-z0-9._@-]{3,64}$"}, "displayName": {"type": "string"}, "email": {"type": "string", "format": "email"},
            "language": {"type": "string", "enum": ["", "en", "fr", "de", "ja"]}, "active": {"type": "boolean"}, "unlock": {"type": "boolean", "writeOnly": true},
            "password": {"type": "string", "format": "password", "writeOnly": true, "maxLength": 256},
            "roles": {"type": "array", "items": {"type": "string", "enum": ["Viewer", "Technician", "MaintenancePlanner", "MaintenanceSupervisor", "Administrator", "PlatformAdministrator"]}}}},
          "PasswordChange": {"type": "object", "required": ["currentPassword", "newPassword"], "properties": {
            "currentPassword": {"type": "string", "format": "password"}, "newPassword": {"type": "string", "format": "password", "maxLength": 256}}},
          "OrderFromNotification": {"type": "object", "description": "Optional overrides of the maintenance order created from a notification",
            "properties": {"orderType": {"type": "string"}, "workCenterId": {"type": "string"}, "plannedStartDate": {"type": "string", "format": "date"},
              "plannedEndDate": {"type": "string", "format": "date"}, "plannedHours": {"type": "number"}, "assignedTo": {"type": "string"}, "orderNumber": {"type": "string"}}},
          "EquipmentHistory": {"type": "object", "properties": {"equipmentId": {"type": "string"}, "openOrders": {"type": "integer"},
            "openNotifications": {"type": "integer"}, "breakdowns": {"type": "integer"}, "mttrHours": {"type": "number"},
            "costYtd": {"type": "array", "items": {"type": "object"}}, "orders": {"type": "array", "items": {"type": "object"}},
            "notifications": {"type": "array", "items": {"type": "object"}}, "spareParts": {"type": "array", "items": {"type": "object"}},
            "plans": {"type": "array", "items": {"type": "object"}}}},
          "Notifications": {"type": "object", "properties": {"total": {"type": "integer"}, "items": {"type": "array", "items": {"type": "object",
            "properties": {"key": {"type": "string"}, "count": {"type": "integer"}, "severity": {"type": "string"}, "entitySet": {"type": "string"}, "status": {"type": "string"}}}}}},
          "SearchResult": {"type": "object", "properties": {"query": {"type": "string"}, "total": {"type": "integer"}, "groups": {"type": "array", "items": {"type": "object",
            "properties": {"entitySet": {"type": "string"}, "total": {"type": "integer"}, "items": {"type": "array", "items": {"type": "object",
              "properties": {"id": {"type": "string"}, "title": {"type": "string"}, "status": {"type": "string"}}}}}}}}},
          "Token": {"type": "object", "properties": {"access_token": {"type": "string"}, "token_type": {"type": "string"}, "expires_in": {"type": "integer"}}}
        }
      },
      "security": [{"bearerAuth": []}],
      "paths": {
        "/api/v1/auth/login": {"post": {"tags": ["Authentication"], "summary": "Sign in (local IAM)", "security": [],
          "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Login"}}}},
          "responses": {"200": {"description": "Token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "401": {"description": "Invalid credentials"}, "423": {"description": "Account locked"}, "429": {"description": "Too many failed attempts from this address (Retry-After)"}}}},
        "/api/v1/auth/refresh": {"post": {"tags": ["Authentication"], "summary": "Refresh token", "responses": {"200": {"description": "Token"}}}},
        "/api/v1/auth/logout": {"post": {"tags": ["Authentication"], "summary": "Revoke token", "responses": {"204": {"description": "Signed out"}}}},
        "/api/v1/auth/me": {"get": {"tags": ["Authentication"], "summary": "Current user", "responses": {"200": {"description": "Principal"}}}},
        "/api/v1/auth/password": {"post": {"tags": ["Authentication"], "summary": "Change own password; all issued tokens become invalid, the response carries a new one",
          "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/PasswordChange"}}}},
          "responses": {"200": {"description": "New token", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Token"}}}}, "400": {"description": "Validation"}, "429": {"description": "Too many attempts"}}}},
        "/api/v1/auth/profile": {"get": {"tags": ["Authentication"], "summary": "Own profile", "responses": {"200": {"description": "Profile"}}},
                                 "put": {"tags": ["Authentication"], "summary": "Change own display name, e-mail and language",
                                   "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Profile"}}}},
                                   "responses": {"200": {"description": "Profile"}, "400": {"description": "Validation"}}}},
        "/api/v1/iam/users": {"get": {"tags": ["IAM"], "summary": "List users (Admin)", "responses": {"200": {"description": "Users"}}},
                              "post": {"tags": ["IAM"], "summary": "Create user (Admin)",
                                "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/User"}}}},
                                "responses": {"201": {"description": "Created", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/User"}}}}, "400": {"description": "Validation"}}}},
        "/api/v1/iam/users/{id}": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
                                   "get": {"tags": ["IAM"], "summary": "Read user", "responses": {"200": {"description": "User"}}},
                                   "put": {"tags": ["IAM"], "summary": "Change user / roles / unlock / reset password", "responses": {"200": {"description": "User"}}},
                                   "delete": {"tags": ["IAM"], "summary": "Delete user", "responses": {"204": {"description": "Deleted"}}}},
        "/api/v1/iam/roles": {"get": {"tags": ["IAM"], "summary": "Role catalog", "responses": {"200": {"description": "Roles"}}}},
        "/api/v1/iam/audit": {"get": {"tags": ["IAM"], "summary": "Security audit log", "responses": {"200": {"description": "Events"}}}},
        "/api/v1/eam/overview": {"get": {"tags": ["Launchpad"], "summary": "KPIs, exceptions, maintenance figures, orders and preventive maintenance due", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/eam/summary": {"get": {"tags": ["Launchpad"], "summary": "Alias of /overview", "responses": {"200": {"description": "Overview"}}}},
        "/api/v1/eam/notifications": {"get": {"tags": ["Launchpad"], "summary": "Exceptions for the notification bell, most severe first",
          "responses": {"200": {"description": "Notifications", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Notifications"}}}}}}},
        "/api/v1/eam/search": {"get": {"tags": ["Launchpad"], "summary": "Central search over all entity sets",
          "parameters": [{"name": "q", "in": "query", "required": true, "schema": {"type": "string"}}, {"name": "top", "in": "query", "required": false, "schema": {"type": "integer", "default": 5}}],
          "responses": {"200": {"description": "Hits per entity set", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/SearchResult"}}}}}}},
        "/api/v1/eam/maintenance-notifications/{id}/order": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
          "post": {"tags": ["MaintenanceNotification"], "summary": "Create a maintenance order from a notification",
            "requestBody": {"required": false, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/OrderFromNotification"}}}},
            "responses": {"201": {"description": "Maintenance order"}, "404": {"description": "Not found"}, "409": {"description": "Notification closed or already has an order"}}}},
        "/api/v1/eam/maintenance-plans/{id}/schedule": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
          "post": {"tags": ["MaintenancePlan"], "summary": "Create the orders of the next due date and advance the plan by one cycle",
            "responses": {"200": {"description": "Created orders"}, "409": {"description": "Plan not active, not calendar based or without items"}}}},
        "/api/v1/eam/maintenance-plans/schedule": {"post": {"tags": ["MaintenancePlan"], "summary": "Scheduling run over all plans due within their call horizon",
            "responses": {"200": {"description": "{ plans, orders }"}}}},
        "/api/v1/eam/equipment/{id}/history": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
          "get": {"tags": ["Equipment"], "summary": "Maintenance history of an equipment", "responses": {"200": {"description": "History",
            "content": {"application/json": {"schema": {"$ref": "#/components/schemas/EquipmentHistory"}}}}, "404": {"description": "Not found"}}}},
        "/api/v1/platform/tenants": {"get": {"tags": ["Platform"], "summary": "List tenants (Platform)", "responses": {"200": {"description": "Tenants"}}},
          "post": {"tags": ["Platform"], "summary": "Onboard a tenant with its first administrator (Platform)",
            "requestBody": {"required": true, "content": {"application/json": {"schema": {"$ref": "#/components/schemas/TenantOnboarding"}}}},
            "responses": {"201": {"description": "Tenant", "content": {"application/json": {"schema": {"$ref": "#/components/schemas/Tenant"}}}}, "400": {"description": "Validation"}}}},
        "/api/v1/platform/tenants/{id}": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
          "get": {"tags": ["Platform"], "summary": "Read tenant", "responses": {"200": {"description": "Tenant"}}},
          "put": {"tags": ["Platform"], "summary": "Change name, subdomain, contact; suspend or reactivate", "responses": {"200": {"description": "Tenant"}}},
          "delete": {"tags": ["Platform"], "summary": "Offboard a suspended tenant and purge its data", "responses": {"204": {"description": "Deleted"}, "409": {"description": "Not suspended / provider tenant"}}}},
        "/callback/v1.0/tenants/{id}": {"parameters": [{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}],
          "put": {"tags": ["Platform"], "summary": "SaaS provisioning: subscribe", "responses": {"200": {"description": "Application URL of the tenant"}}},
          "delete": {"tags": ["Platform"], "summary": "SaaS provisioning: unsubscribe", "responses": {"204": {"description": "Removed"}}}},
        "/api/v1/eam/$metadata": {"get": {"tags": ["Metadata"], "summary": "Entity metadata", "security": [], "responses": {"200": {"description": "Metadata"}}}},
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
        doc["paths"]["/api/v1/eam/" ~ T.entitySet] = collection;

        auto item = Json.emptyObject;
        item["parameters"] = parseJsonString(`[{"name": "id", "in": "path", "required": true, "schema": {"type": "string"}}]`);
        item["get"] = Json(["tags": tag, "summary": Json("Read " ~ T.stringof),
            "responses": Json(["200": ok(T.stringof, ref_), "404": errorResponse])]);
        item["put"] = Json(["tags": tag, "summary": Json("Change " ~ T.stringof), "requestBody": body_,
            "responses": Json(["200": ok(T.stringof, ref_), "400": errorResponse, "404": errorResponse, "409": errorResponse])]);
        item["delete"] = Json(["tags": tag, "summary": Json("Delete " ~ T.stringof),
            "responses": Json(["204": Json(["description": Json("Deleted")]), "404": errorResponse])]);
        doc["paths"]["/api/v1/eam/" ~ T.entitySet ~ "/{id}"] = item;
    }}
    return doc;
}
