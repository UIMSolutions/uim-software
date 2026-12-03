/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.support;

import std.algorithm.searching : findSplit;
import std.conv : to, ConvException;
import std.string : strip, toLower, endsWith;
import vibe.core.log;
import vibe.data.json;
import vibe.http.server;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.application.dtos;
import uim.software.asset_performance.presentation.http.messages;

@safe:

void writeJson(scope HTTPServerResponse res, Json body, int status = 200) {
    res.headers["Cache-Control"] = "no-store";
    res.writeJsonBody(body, status);
}

/// OData-style error body: { "error": { "code", "message", "details": [{ "target", "code" }] } }
void writeError(scope HTTPServerRequest req, scope HTTPServerResponse res, int status, string code, in string[] details = null) {
    auto err = Json.emptyObject;
    err["code"] = code;
    err["message"] = message(languageOf(req), code);
    auto d = Json.emptyArray;
    foreach (entry; details) {
        auto item = Json.emptyObject;
        if (auto parts = entry.findSplit(":")) {
            item["target"] = parts[0];
            item["code"] = parts[2];
        } else {
            item["code"] = entry;
        }
        d ~= item;
    }
    err["details"] = d;
    if (status == 401) res.headers["WWW-Authenticate"] = `Bearer realm="uim-apm"`;
    writeJson(res, Json(["error": err]), status);
}

/// Runs a handler and maps business exceptions to HTTP status codes.
void guarded(scope HTTPServerRequest req, scope HTTPServerResponse res, scope void delegate() @safe action) {
    try {
        action();
    } catch (ValidationException e) {
        writeError(req, res, 400, e.code, e.details);
    } catch (AuthenticationException e) {
        writeError(req, res, 401, e.code);
    } catch (AuthorizationException e) {
        writeError(req, res, 403, e.code);
    } catch (NotFoundException e) {
        writeError(req, res, 404, e.code);
    } catch (ConflictException e) {
        writeError(req, res, 409, e.code);
    } catch (DomainException e) {
        writeError(req, res, 400, e.code);
    } catch (JSONException e) {
        writeError(req, res, 400, "badRequest", ["body:json"]);
    } catch (Exception e) {
        logError("%s %s failed: %s", req.method, req.requestPath.toString, e.msg);
        writeError(req, res, 500, "internal");
    }
}

/// Parsed JSON body; throws ValidationException when missing or not an object.
Json jsonBody(scope HTTPServerRequest req) @trusted {
    auto j = req.json;
    if (j.type != Json.Type.object) throw new ValidationException(["body:object"]);
    return j;
}

/// Maps $search, $top, $skip, $orderby ("field desc") and plain field=value filters.
QueryOptions queryOptions(scope HTTPServerRequest req, in string[] filterableKeys) {
    QueryOptions o;
    foreach (key, value; req.query.byKeyValue) {
        immutable k = key.length && key[0] == '$' ? key[1 .. $] : key;
        try {
            switch (k) {
                case "search": o.search = value.strip; break;
                case "top": o.top = value.to!size_t > 1000 ? 1000 : value.to!size_t; break;
                case "skip": o.skip = value.to!size_t; break;
                case "orderby":
                    auto v = value.strip;
                    o.descending = v.toLower.endsWith(" desc");
                    if (o.descending) v = v[0 .. $ - 5].strip;
                    else if (v.toLower.endsWith(" asc")) v = v[0 .. $ - 4].strip;
                    o.orderBy = v;
                    break;
                default:
                    foreach (f; filterableKeys) if (f == k && value.length) o.filters[k] = value;
            }
        } catch (ConvException) {
            throw new ValidationException([k ~ ":number"]);
        }
    }
    return o;
}
