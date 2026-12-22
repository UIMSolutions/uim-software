/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.notification;

import std.algorithm.searching : canFind;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Message of the notification center (bell in the shell header). Addressed to one user or, with an empty
/// recipient, to every user of the tenant who holds `requiredScope`. Read and dismissed state is kept per user.
/// The text is an i18n key with arguments, so every user reads it in the own language.
struct Notification {
    enum collection = "asp_notifications";

    NotificationId id;
    TenantId tenantId;
    string recipient;         /// username; empty: broadcast
    string requiredScope;     /// broadcast audience, e.g. Display or Admin
    string severity;          /// Error | Warning | Information | Success (Fiori message types)
    string category;          /// risk | condition | assessment | maintenance | release | asset | security | system
    string messageKey;        /// i18n key of the title (notification.<...>)
    string[] args;
    string entitySet;         /// object the notification opens (may be empty)
    string entityId;
    string actor;             /// who caused it ("system" for automatic postings)
    string createdAt;
    string[] readBy;
    string[] dismissedBy;

    /// True if the user is a recipient (scope check of broadcasts is done by the caller).
    bool addressedTo(string username) const pure nothrow {
        return (recipient.length == 0 || recipient == username) && !dismissedBy.canFind(username);
    }

    bool isReadBy(string username) const pure nothrow {
        return readBy.canFind(username);
    }
}

unittest {
    Notification n;
    n.recipient = "ann";
    assert(n.addressedTo("ann") && !n.addressedTo("bob"));
    n.recipient = "";
    n.dismissedBy = ["bob"];
    assert(n.addressedTo("ann") && !n.addressedTo("bob"));
    n.readBy = ["ann"];
    assert(n.isReadBy("ann") && !n.isReadBy("bob"));
}
