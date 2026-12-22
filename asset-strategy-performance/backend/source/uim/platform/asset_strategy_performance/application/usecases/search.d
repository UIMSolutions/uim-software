/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.search;

import std.string : strip;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.dtos;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Central search over all entity sets the principal may display (header search of the Fiori shell and the
/// web UI). Every entity set contributes its first hits; sets without hits are left out.
class GlobalSearchUseCase {
    private alias Searcher = Json delegate(const ref Principal actor, string query, size_t top) @safe;

    private struct Source {
        string entitySet;
        string icon;
        Searcher search;
    }

    private Source[] sources;

    /// Registers the list interactor of an entity set (composition root).
    void add(T)(IManageEntities!T uc) if (isEntity!T) {
        sources ~= Source(T.entitySet, T.icon, (const ref Principal actor, string query, size_t top) @safe {
            ListQuery q;
            q.search = query;
            q.top = top;
            auto page = uc.list(actor, q);
            auto meta = entityMetadata!T();
            auto items = Json.emptyArray;
            foreach (ref item; page.items) {
                auto data = toJson(item);
                auto hit = Json.emptyObject;
                hit["id"] = item.id;
                hit["title"] = objectLabel(meta, data);
                static if (__traits(hasMember, T, "status"))
                    hit["status"] = data["status"];
                else
                    hit["status"] = "";
                items ~= hit;
            }
            auto group = Json.emptyObject;
            group["entitySet"] = T.entitySet;
            group["icon"] = T.icon;
            group["total"] = cast(long) page.total;
            group["items"] = items;
            return group;
        });
    }

    /// { query, total, groups: [{ entitySet, icon, total, items: [{ id, title, status }] }] }
    Json search(const ref Principal actor, string query, size_t top = 5) {
        if (!actor.authenticated)
            throw new AuthenticationException();
        query = query.strip;
        auto groups = Json.emptyArray;
        long total;
        if (query.length) {
            foreach (s; sources) {
                try {
                    auto g = s.search(actor, query, top);
                    if (g["total"].get!long == 0) continue;
                    total += g["total"].get!long;
                    groups ~= g;
                } catch (AccessDeniedException) {
                    // entity sets the principal may not display are skipped
                }
            }
        }
        auto j = Json.emptyObject;
        j["query"] = query;
        j["total"] = total;
        j["groups"] = groups;
        return j;
    }
}
