/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.notifications;

import std.algorithm : canFind, filter, sort;
import std.array : array;
import std.conv : ConvException, to;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.services;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Translates an i18n key with arguments into the language of the reader (presentation layer).
alias Translate = string delegate(string key, const string[] args) @safe;

/// What a notification says and opens.
struct NotificationMessage {
    string severity = "Information";   /// Error | Warning | Information | Success
    string category = "system";
    string messageKey;
    string[] args;
    string entitySet;
    string entityId;
}

/// Notification center: system messages for one user or broadcast to every user of a tenant holding a scope,
/// with read and dismissed state per user. Messages are stored as i18n keys and translated when read.
class NotificationsUseCase {
    private INotificationRepository repo;
    private IClock clock;
    private IIdGenerator ids;
    private size_t maxPerTenant;

    this(INotificationRepository repo, IClock clock, IIdGenerator ids, size_t maxPerTenant = 500) {
        this.repo = repo;
        this.clock = clock;
        this.ids = ids;
        this.maxPerTenant = maxPerTenant;
    }

    /// Message to one user.
    void notifyUser(TenantId tenant, string username, NotificationMessage m, string actor = systemActor) {
        if (!username.length || username == actor) return;
        store(tenant, username, "", m, actor);
    }

    /// Message to all users of the tenant holding the scope (except the actor who caused it).
    void broadcast(TenantId tenant, Scope audience, NotificationMessage m, string actor = systemActor) {
        store(tenant, "", audience.to!string, m, actor);
    }

    /// Inbox of the principal, newest first: { unread, total, items: [...] }.
    Json inbox(const ref Principal actor, Translate translate, size_t top = 50, bool unreadOnly = false) {
        if (!actor.authenticated) throw new AuthenticationException();
        auto mine = visible(actor);
        mine.sort!((a, b) => a.createdAt != b.createdAt ? a.createdAt > b.createdAt : a.id > b.id);
        long unread;
        auto items = Json.emptyArray;
        foreach (ref n; mine) {
            immutable read = n.isReadBy(actor.username);
            if (!read) unread++;
            if (unreadOnly && read) continue;
            if (items.length >= top) continue;
            items ~= view(n, read, translate);
        }
        auto j = Json.emptyObject;
        j["unread"] = unread;
        j["total"] = cast(long) mine.length;
        j["items"] = items;
        j["generatedAt"] = clock.nowIso();
        return j;
    }

    /// Number of unread notifications (badge of the bell).
    long unreadCount(const ref Principal actor) {
        if (!actor.authenticated) return 0;
        long n;
        foreach (ref item; visible(actor))
            if (!item.isReadBy(actor.username)) n++;
        return n;
    }

    void markRead(const ref Principal actor, NotificationId id) {
        auto n = load(actor, id);
        if (!n.readBy.canFind(actor.username)) {
            n.readBy ~= actor.username;
            repo.save(n);
        }
    }

    void markAllRead(const ref Principal actor) {
        foreach (n; visible(actor))
            if (!n.readBy.canFind(actor.username)) {
                n.readBy ~= actor.username;
                repo.save(n);
            }
    }

    /// Removes a notification from the inbox of the principal (others still see broadcasts).
    void dismiss(const ref Principal actor, NotificationId id) {
        auto n = load(actor, id);
        if (n.recipient == actor.username) {
            repo.remove(n.tenantId, n.id);
            return;
        }
        n.dismissedBy ~= actor.username;
        repo.save(n);
    }

    void dismissAll(const ref Principal actor) {
        foreach (n; visible(actor)) {
            if (n.recipient == actor.username) {
                repo.remove(n.tenantId, n.id);
                continue;
            }
            n.dismissedBy ~= actor.username;
            repo.save(n);
        }
    }

    /// Housekeeping: removes notifications older than `maxAgeDays`.
    size_t purge(TenantId tenant, long maxAgeDays) {
        immutable limit = clock.iso(clock.nowUnix() - maxAgeDays * 86_400);
        size_t removed;
        foreach (n; repo.findAll(tenant))
            if (n.createdAt < limit && repo.remove(tenant, n.id))
                removed++;
        return removed;
    }

    private Notification[] visible(const ref Principal actor) {
        return repo.findAll(actor.tenantId).filter!((ref n) {
            if (!n.addressedTo(actor.username)) return false;
            if (n.recipient.length) return true;
            if (n.actor == actor.username) return false;
            try {
                return !n.requiredScope.length || actor.has(n.requiredScope.to!Scope);
            } catch (ConvException) {
                return false;
            }
        }).array;
    }

    private Notification load(const ref Principal actor, NotificationId id) {
        if (!actor.authenticated) throw new AuthenticationException();
        Notification n;
        if (!repo.tryFind(actor.tenantId, id, n) || !visible(actor).canFind!(v => v.id == id))
            throw new NotFoundException("notifications", id);
        return n;
    }

    private void store(TenantId tenant, string recipient, string audience, NotificationMessage m, string actor) {
        Notification n;
        n.id = ids.next("notifications");
        n.tenantId = tenant;
        n.recipient = recipient;
        n.requiredScope = audience;
        n.severity = m.severity;
        n.category = m.category;
        n.messageKey = m.messageKey;
        n.args = m.args;
        n.entitySet = m.entitySet;
        n.entityId = m.entityId;
        n.actor = actor;
        n.createdAt = clock.nowIso();
        repo.save(n);
        trim(tenant);
    }

    /// Keeps the newest `maxPerTenant` notifications of a tenant.
    private void trim(TenantId tenant) {
        auto all = repo.findAll(tenant);
        if (all.length <= maxPerTenant) return;
        all.sort!((a, b) => a.createdAt < b.createdAt);
        foreach (n; all[0 .. all.length - maxPerTenant])
            repo.remove(tenant, n.id);
    }

    private static Json view(const ref Notification n, bool read, Translate translate) {
        auto j = Json.emptyObject;
        j["id"] = n.id;
        j["severity"] = n.severity;
        j["category"] = n.category;
        j["title"] = translate is null ? n.messageKey : translate(n.messageKey, n.args);
        j["messageKey"] = n.messageKey;
        j["entitySet"] = n.entitySet;
        j["entityId"] = n.entityId;
        j["actor"] = n.actor;
        j["createdAt"] = n.createdAt;
        j["read"] = read;
        j["broadcast"] = n.recipient.length == 0;
        return j;
    }
}
