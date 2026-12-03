/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.openapi;

import std.conv : to;
import std.traits : EnumMembers, FieldNameTuple, isIntegral, isFloatingPoint, isSomeString;
import vibe.data.json;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.application.dtos : UserDto;
import uim.software.asset_performance.application.services.query : fieldKey;
import uim.software.asset_performance.presentation.http.controllers.entity : apiBase, readOnlyKeys;

@safe:

/// OpenAPI 3.0 document generated from the entity structs (always in sync with the code).
Json buildOpenApi(string version_) {
    auto paths = Json.emptyObject;
    auto schemas = Json.emptyObject;
    schemas["Error"] = parseJsonString(`{"type":"object","properties":{"error":{"type":"object","properties":{
        "code":{"type":"string"},"message":{"type":"string"},"details":{"type":"array","items":{"type":"object",
        "properties":{"target":{"type":"string"},"code":{"type":"string"}}}}}}}}`);

    static foreach (T; BusinessEntities) {{
        schemas[T.stringof] = schemaOf!T(readOnlyKeys!T);
        immutable tag = T.stringof;
        immutable ref_ = Json(["$ref": Json("#/components/schemas/" ~ T.stringof)]);
        auto list = Json.emptyObject;
        list["get"] = op(tag, "List " ~ T.collection, listParams(), ok(Json(["type": Json("object"), "properties": Json([
            "count": Json(["type": Json("integer")]), "resources": Json(["type": Json("array"), "items": ref_])])])));
        list["post"] = op(tag, "Create", Json.emptyArray, ok(ref_, "201"), ref_);
        paths[apiBase ~ "/" ~ T.collection] = list;
        auto item = Json.emptyObject;
        auto idParam = Json([Json(["name": Json("id"), "in": Json("path"), "required": Json(true), "schema": Json(["type": Json("string")])])]);
        item["get"] = op(tag, "Read", idParam, ok(ref_));
        item["put"] = op(tag, "Update (merge)", idParam, ok(ref_), ref_);
        item["patch"] = op(tag, "Partial update", idParam, ok(ref_), ref_);
        item["delete"] = op(tag, "Delete", idParam, Json(["204": Json(["description": Json("Deleted")])]));
        paths[apiBase ~ "/" ~ T.collection ~ "/{id}"] = item;
    }}
    schemas["User"] = schemaOf!UserDto(["id", "tenantId", "lastLoginAt", "createdAt", "modifiedAt"]);

    paths["/api/v1/auth/login"] = Json(["post": op("Auth", "Log on with user name and password; returns a JWT", Json.emptyArray,
        ok(Json(["type": Json("object")])), parseJsonString(`{"type":"object","required":["username","password"],
        "properties":{"username":{"type":"string"},"password":{"type":"string","format":"password"}}}`), false)]);
    paths["/api/v1/auth/config"] = Json(["get": op("Auth", "Authentication mode", Json.emptyArray, ok(Json(["type": Json("object")])), Json.undefined, false)]);
    paths["/api/v1/auth/me"] = Json(["get": op("Auth", "Current user and permissions", Json.emptyArray, ok(Json(["type": Json("object")])))]);
    paths["/api/v1/auth/refresh"] = Json(["post": op("Auth", "Renew the token", Json.emptyArray, ok(Json(["type": Json("object")])))]);
    paths["/api/v1/auth/password"] = Json(["put": op("Auth", "Change own password", Json.emptyArray,
        Json(["204": Json(["description": Json("Changed")])]), parseJsonString(`{"type":"object",
        "properties":{"currentPassword":{"type":"string"},"newPassword":{"type":"string"}}}`))]);
    immutable userRef = Json(["$ref": Json("#/components/schemas/User")]);
    paths["/api/v1/iam/users"] = Json(["get": op("IAM", "List users (APM.Admin)", Json.emptyArray, ok(Json(["type": Json("object")]))),
        "post": op("IAM", "Create user (APM.Admin); body additionally takes 'password'", Json.emptyArray, ok(userRef, "201"), userRef)]);
    paths["/api/v1/iam/users/{id}"] = Json(["get": op("IAM", "Read user", Json.emptyArray, ok(userRef)),
        "put": op("IAM", "Update user", Json.emptyArray, ok(userRef), userRef),
        "delete": op("IAM", "Delete user", Json.emptyArray, Json(["204": Json(["description": Json("Deleted")])]))]);
    paths["/api/v1/iam/roles"] = Json(["get": op("IAM", "Available roles", Json.emptyArray, ok(Json(["type": Json("object")])))]);
    paths[apiBase ~ "/overview"] = Json(["get": op("Overview", "KPIs for the overview page", Json.emptyArray, ok(Json(["type": Json("object")])))]);
    paths[apiBase ~ "/demo/seed"] = Json(["post": op("Overview", "Insert demo data (APM.Admin)", Json.emptyArray, ok(Json(["type": Json("object")])))]);
    paths["/health"] = Json(["get": op("System", "Health probe", Json.emptyArray, ok(Json(["type": Json("object")])), Json.undefined, false)]);

    auto doc = Json.emptyObject;
    doc["openapi"] = "3.0.3";
    doc["info"] = Json(["title": Json("UIM Asset Performance Management API"), "version": Json(version_),
        "description": Json("Roles: APM.Display (read), APM.Edit (write), APM.Admin (IAM, demo data).")]);
    doc["paths"] = paths;
    doc["components"] = Json(["schemas": schemas, "securitySchemes": Json(["bearer": Json(["type": Json("http"),
        "scheme": Json("bearer"), "bearerFormat": Json("JWT")])])]);
    doc["security"] = Json([Json(["bearer": Json.emptyArray])]);
    return doc;
}

private Json schemaOf(T)(in string[] readOnly) {
    auto props = Json.emptyObject;
    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T, name));
        enum key = fieldKey(name);
        auto p = typeSchema!F();
        foreach (r; readOnly) if (r == key) p["readOnly"] = true;
        props[key] = p;
    }}
    return Json(["type": Json("object"), "properties": props]);
}

private Json typeSchema(F)() {
    static if (is(F == enum)) {
        auto values = Json.emptyArray;
        static foreach (m; EnumMembers!F) values ~= Json(m.to!string);
        return Json(["type": Json("string"), "enum": values]);
    } else static if (is(F == bool)) return Json(["type": Json("boolean")]);
    else static if (isIntegral!F) return Json(["type": Json("integer")]);
    else static if (isFloatingPoint!F) return Json(["type": Json("number")]);
    else static if (isSomeString!F) return Json(["type": Json("string")]);
    else static if (is(F : E[], E)) return Json(["type": Json("array"), "items": typeSchema!E()]);
    else static assert(0);
}

private Json listParams() {
    auto a = Json.emptyArray;
    foreach (n; ["$search", "$top", "$skip", "$orderby"])
        a ~= Json(["name": Json(n), "in": Json("query"), "required": Json(false), "schema": Json(["type": Json("string")])]);
    return a;
}

private Json ok(Json schema, string status = "200") {
    auto r = Json.emptyObject;
    r[status] = Json(["description": Json("Success"), "content": Json(["application/json": Json(["schema": schema])])]);
    r["400"] = err("Invalid input");
    r["401"] = err("Not authenticated");
    r["403"] = err("Missing role");
    return r;
}

private Json err(string d) {
    return Json(["description": Json(d), "content": Json(["application/json": Json(["schema":
        Json(["$ref": Json("#/components/schemas/Error")])])])]);
}

private Json op(string tag, string summary, Json params, Json responses, Json body = Json.undefined, bool secured = true) {
    auto o = Json.emptyObject;
    o["tags"] = Json([Json(tag)]);
    o["summary"] = summary;
    if (params.length) o["parameters"] = params;
    o["responses"] = responses;
    if (body.type != Json.Type.undefined)
        o["requestBody"] = Json(["required": Json(true), "content": Json(["application/json": Json(["schema": body])])]);
    if (!secured) o["security"] = Json.emptyArray;
    return o;
}
