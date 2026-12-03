/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.persistence.storages.mongo;

import std.conv : to;
import vibe.data.json : Json, parseJsonString;
import uim.platform.defense.persistence.records : mongoTenantIndexedCollections;
import uim.platform.defense.persistence.storages.shell;
import uim.platform.defense.ports.storages;

@safe:

/// MongoDB store: one collection per entity, _id = business key, accessed via mongosh.
/// The connection URL is embedded in a private temp script, not passed on the command line.
class MongoDocumentStore : IDocumentStore {
    private CliRunner runner;
    private string prelude;

    this(string url, string database, bool createIndexes = true) {
        runner = CliRunner(["mongosh", "--nodb", "--quiet"]);
        prelude = "const db = connect(" ~ js(url) ~ ").getSiblingDB(" ~ js(database) ~ ");\n";
        if (createIndexes) {
            string script;
            foreach (c; mongoTenantIndexedCollections)
                script ~= "db.getCollection(" ~ js(c) ~ ").createIndex({tenantId: 1});\n";
            script ~= "db.getCollection('defense_users').createIndex({username: 1}, {unique: true});\n";
            exec(script);
        }
    }

    string kind() const { return "mongodb"; }

    Json[] list(string collection, string tenantId = null) {
        auto filter = tenantId.length ? "{tenantId: " ~ js(tenantId) ~ "}" : "{}";
        Json[] docs;
        foreach (line; exec("db.getCollection(" ~ js(collection) ~ ").find(" ~ filter
                ~ ", {_id: 0}).sort({id: 1}).forEach(d => print(EJSON.stringify(d, {relaxed: true})));"))
            docs ~= parseJsonString(line);
        return docs;
    }

    Json find(string collection, string id) {
        auto lines = exec("const d = db.getCollection(" ~ js(collection) ~ ").findOne({_id: " ~ js(id)
                ~ "}, {_id: 0}); if (d) print(EJSON.stringify(d, {relaxed: true}));");
        return lines.length ? parseJsonString(lines[0]) : Json.undefined;
    }

    void upsert(string collection, string id, Json document) {
        exec("db.getCollection(" ~ js(collection) ~ ").replaceOne({_id: " ~ js(id) ~ "}, Object.assign({_id: "
                ~ js(id) ~ "}, " ~ document.toString ~ "), {upsert: true});");
    }

    bool remove(string collection, string id) {
        auto lines = exec("print(db.getCollection(" ~ js(collection) ~ ").deleteOne({_id: " ~ js(id) ~ "}).deletedCount);");
        return lines.length && lines[0] != "0";
    }

    size_t count(string collection) {
        auto lines = exec("print(db.getCollection(" ~ js(collection) ~ ").countDocuments({}));");
        return lines.length ? lines[0].to!size_t : 0;
    }

    bool healthy() {
        try {
            auto lines = exec("print(db.runCommand({ping: 1}).ok);");
            return lines.length && lines[0] == "1";
        } catch (Exception) return false;
    }

    private string[] exec(string script) {
        return runner.run(prelude ~ script, true);
    }
}

/// JavaScript string literal (JSON encoding is a valid JS literal).
string js(string value) {
    return Json(value).toString;
}

unittest {
    assert(js(`a'b"c`) == `"a'b\"c"`);
}
