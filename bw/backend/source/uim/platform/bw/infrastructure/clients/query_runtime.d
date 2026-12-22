/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.infrastructure.clients.query_runtime;

import std.algorithm : map, filter;
import std.array : array, split;
import std.conv : to;
import std.string : strip;
import core.time : seconds;
import vibe.data.json : Json;
import uim.platform.bw.ports.gateways;

@safe:

/// Built-in analytic engine for development and demos: deterministic result rows for the characteristics in the
/// rows and the key figures in the columns of the query (no data plane is attached to the service).
class SimulatedQueryRuntime : IQueryRuntime {
    string kind() const {
        return "simulated";
    }

    Json execute(QueryExecution request) {
        auto dims = names(request.rows, "0CALMONTH");
        auto measures = names(request.columns, "0AMOUNT");

        auto columns = Json.emptyArray;
        foreach (d; dims) columns ~= column(d, "characteristic");
        foreach (m; measures) columns ~= column(m, "keyFigure");

        // Deterministic per query (FNV-1a over technical name and variables).
        uint seed = 2_166_136_261;
        foreach (c; request.technicalName ~ request.providerName) { seed ^= c; seed *= 16_777_619; }
        foreach (k, v; request.variables) foreach (c; k ~ "=" ~ v) { seed ^= c; seed *= 16_777_619; }

        auto rows = Json.emptyArray;
        foreach (i; 0 .. 6) {
            auto row = Json.emptyObject;
            foreach (d; dims) row[d] = member(d, i);
            foreach (j, m; measures) {
                immutable h = (seed ^ cast(uint) (i * 7919 + j * 104_729)) * 2_654_435_761u;
                row[m] = cast(double) (10_000 + h % 990_000) / 100.0;
            }
            rows ~= row;
        }

        auto meta = Json.emptyObject;
        meta["executionMode"] = "simulated";
        meta["provider"] = request.providerName;
        meta["language"] = request.language;
        auto vars = Json.emptyObject;
        foreach (k, v; request.variables) vars[k] = v;
        meta["variables"] = vars;
        meta["message"] = "No remote analytic engine configured - deterministic sample result.";

        auto result = Json.emptyObject;
        result["columns"] = columns;
        result["rows"] = rows;
        result["meta"] = meta;
        return result;
    }

    private static string[] names(string csv, string fallback) {
        auto list = csv.split(",").map!(s => s.strip).filter!(s => s.length > 0).array;
        return list.length ? list : [fallback];
    }

    private static Json column(string name, string role) {
        auto c = Json.emptyObject;
        c["name"] = name;
        c["role"] = role;
        return c;
    }

    private static string member(string dimension, size_t i) {
        switch (dimension) {
        case "0CALMONTH": return "2026" ~ (i + 1 < 10 ? "0" : "") ~ (i + 1).to!string;
        case "0CALYEAR": return (2021 + i).to!string;
        case "0COUNTRY": return ["DE", "FR", "US", "GB", "IT", "ES"][i];
        case "0COMP_CODE": return ["1000", "1010", "2000", "3000", "4000", "5000"][i];
        default: return dimension ~ "_" ~ (i + 1).to!string;
        }
    }
}

/// Remote analytic engine (BW / HANA runtime behind an HTTP endpoint): POSTs the request as JSON and returns the
/// JSON answer under "response". Uses the asynchronous vibe.d HTTP client (no subprocess, the bearer token never
/// shows up in a process list).
class HttpQueryRuntime : IQueryRuntime {
    private string endpoint;
    private string token;
    private long timeoutSeconds;

    this(string endpoint, string token, long timeoutSeconds) {
        this.endpoint = endpoint;
        this.token = token;
        this.timeoutSeconds = timeoutSeconds > 0 ? timeoutSeconds : 15;
    }

    string kind() const {
        return "remote";
    }

    Json execute(QueryExecution request) @trusted {
        import vibe.http.client : HTTPClientSettings, requestHTTP;
        import vibe.http.common : HTTPMethod;

        auto body_ = Json.emptyObject;
        body_["queryId"] = request.queryId;
        body_["query"] = request.technicalName;
        body_["provider"] = request.providerName;
        body_["rows"] = request.rows;
        body_["columns"] = request.columns;
        body_["language"] = request.language;
        auto vars = Json.emptyObject;
        foreach (k, v; request.variables) vars[k] = v;
        body_["variables"] = vars;

        auto settings = new HTTPClientSettings;
        settings.connectTimeout = timeoutSeconds.seconds;
        settings.readTimeout = timeoutSeconds.seconds;

        Json answer;
        int status;
        requestHTTP(endpoint, (scope req) {
            req.method = HTTPMethod.POST;
            req.headers["Accept"] = "application/json";
            if (token.length) req.headers["Authorization"] = "Bearer " ~ token;
            req.writeJsonBody(body_);
        }, (scope res) {
            status = res.statusCode;
            answer = res.readJson();
        }, settings);
        if (status < 200 || status >= 300)
            throw new Exception("analytic engine answered HTTP " ~ status.to!string);

        // Accept both { columns, rows } and arbitrary payloads (kept under "response").
        auto result = answer.type == Json.Type.object && "rows" in answer ? answer : Json.emptyObject;
        if (!("rows" in result)) {
            result["rows"] = Json.emptyArray;
            result["response"] = answer;
        }
        auto meta = "meta" in result && result["meta"].type == Json.Type.object ? result["meta"] : Json.emptyObject;
        meta["executionMode"] = "remote";
        meta["backend"] = endpoint;
        result["meta"] = meta;
        return result;
    }
}

unittest {
    auto rt = new SimulatedQueryRuntime;
    QueryExecution q;
    q.technicalName = "ZQ_SALES";
    q.providerName = "ZCP_SALES";
    q.rows = "0COUNTRY";
    q.columns = "0AMOUNT, 0QUANTITY";
    auto a = rt.execute(q), b = rt.execute(q);
    assert(a["rows"].length == 6 && a["columns"].length == 3);
    assert(a["rows"][0]["0COUNTRY"].get!string == "DE");
    assert(a == b);   // deterministic
    q.variables["VAR_YEAR"] = "2025";
    assert(rt.execute(q)["rows"][0]["0AMOUNT"] != a["rows"][0]["0AMOUNT"]);
    assert(rt.kind == "simulated" && new HttpQueryRuntime("http://x", "", 0).kind == "remote");
}
