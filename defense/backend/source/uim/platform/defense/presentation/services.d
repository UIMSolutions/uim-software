/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.services;

import uim.platform.defense.domain;
import uim.platform.defense.infrastructure.configuration.config : AppConfig;
import uim.platform.defense.infrastructure.configuration.i18n : MessageCatalogs;
import uim.platform.defense.ports;

@safe:

/// Everything the driving adapters (REST API, web UI) may use: configuration, texts and ports.
/// The composition root fills it; the adapters never see concrete use cases or storage classes.
abstract class Services {
    AppConfig config;
    MessageCatalogs messages;
    IClock clock;
    ITokenService tokens;
    IAuditLog audit;
    IRequestMetrics metrics;
    IRateLimiter requestLimiter;   /// all API requests, per user or address
    IRateLimiter loginLimiter;     /// sign-in and password attempts, per address
    string delegate() @safe newSecret;   /// unpredictable token (CSRF)

    IAuthentication authentication;
    IManageProfile profile;
    IManageUsers iam;
    IManageRoles roles;
    IOverview overview;

    static foreach (T; BusinessEntities)
        mixin("IManageEntities!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");

    abstract string storageKind();
    abstract bool storageHealthy();

    /// Use case of an entity, e.g. services.useCase!MissionPlan.
    IManageEntities!T useCase(T)() {
        return mixin("manage" ~ T.stringof);
    }
}
