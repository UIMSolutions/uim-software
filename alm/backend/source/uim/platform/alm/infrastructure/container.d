/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.alm.application;
import uim.platform.alm.domain;
import uim.platform.alm.infrastructure.clients;
import uim.platform.alm.infrastructure.configuration;
import uim.platform.alm.infrastructure.monitoring;
import uim.platform.alm.infrastructure.security;
import uim.platform.alm.infrastructure.workers;
import uim.platform.alm.persistence;
import uim.platform.alm.ports;

@safe:

/// Composition root: wires adapters to ports and use cases. The only place that knows concrete classes.
class Container {
    AppConfig config;
    IClock clock;
    IIdGenerator ids;
    IDocumentStore store;
    InProcessEventBus events;
    ReferenceRegistry references;
    IIntegrationGateway integration;

    IUserRepository users;
    IPasswordHasher hasher;
    JwtTokenService tokens;
    MemoryAuditLog audit;
    MessageCatalogs messages;
    RequestMetrics metrics;

    AuthenticationUseCase authentication;
    ManageUsersUseCase iam;
    ReleaseReadinessUseCase releaseReadiness;
    OverviewUseCase overview;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!Release.
    auto useCase(T)() {
        return mixin("manage" ~ T.stringof);
    }

    /// Repository of an entity.
    auto repository(T)() {
        return mixin("repo" ~ T.stringof);
    }
}

/// Creates the document store selected by configuration.
IDocumentStore createStore(const ref StorageConfig cfg) {
    IDocumentStore store;
    switch (cfg.type.toLower) {
    case "memory":
        store = new MemoryDocumentStore;
        break;
    case "file":
        store = new FileDocumentStore(cfg.path);
        break;
    case "postgres", "postgresql", "database", "sql":
        if (!cfg.postgresUrl.length)
            throw new Exception("storage.type=postgres requires storage.postgresUrl / ALM_POSTGRES_URL");
        store = new PostgresDocumentStore(cfg.postgresUrl);
        if (cfg.cache) store = new CachedDocumentStore(store);
        break;
    case "mongodb", "mongo":
        store = new MongoDocumentStore(cfg.mongoUrl, cfg.mongoDatabase);
        if (cfg.cache) store = new CachedDocumentStore(store);
        break;
    default:
        throw new Exception("Unknown storage.type '" ~ cfg.type ~ "' (memory | file | postgres | mongodb)");
    }
    return store;
}

Container buildContainer(AppConfig config, IDocumentStore store = null) {
    auto c = new Container;
    c.config = config;
    c.clock = new SystemClock;
    c.ids = new PrefixedIdGenerator;
    c.store = store !is null ? store : createStore(config.storage);
    c.events = new InProcessEventBus;
    c.references = new ReferenceRegistry;
    c.integration = new LoggingIntegrationGateway;
    c.messages = new MessageCatalogs;
    c.metrics = new RequestMetrics;
    c.audit = new MemoryAuditLog;
    c.hasher = new Pbkdf2PasswordHasher(config.auth.passwordIterations);
    c.users = new DocumentUserRepository(c.store);

    // --- JWT ----------------------------------------------------------------------------------
    if (config.auth.mode == "xsuaa") {
        if (!config.auth.verificationKey.length)
            throw new Exception("auth.mode=xsuaa requires the XSUAA verification key (bind the xsuaa service)");
        c.tokens = JwtTokenService.xsuaa(config.auth.xsappname, config.auth.verificationKey, c.clock);
    } else {
        auto secret = config.auth.jwtSecret;
        if (secret.length < 32) {
            if (secret.length)
                logWarn("ALM_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
            else
                logWarn("No JWT secret configured - generated a random one; tokens become invalid on restart");
            secret = randomHex(32);
        }
        c.tokens = JwtTokenService.local(secret, config.auth.issuer, config.auth.audience,
            config.auth.tokenTtlMinutes, c.clock);
    }

    // --- Business use cases -------------------------------------------------------------------
    KpiSource[] kpis;
    static foreach (T; BusinessEntities) {{
        auto repo = new DocumentRepository!T(c.store);
        mixin("c.repo" ~ T.stringof ~ " = repo;");
        auto uc = new ManageEntitiesUseCase!T(repo, c.references, c.clock, c.ids, c.events);
        mixin("c.manage" ~ T.stringof ~ " = uc;");
        c.references.register(T.entitySet, (TenantId tenant, string id) @safe => repo.exists(tenant, id));
        kpis ~= KpiSource(T.entitySet, T.icon, (const ref Principal p) @safe => uc.statusCounts(p));
    }}

    AuthPolicy policy;
    policy.maxFailedLogins = config.auth.maxFailedLogins;
    policy.lockMinutes = config.auth.lockMinutes;
    policy.minPasswordLength = config.auth.minPasswordLength;
    c.authentication = new AuthenticationUseCase(c.users, c.hasher, c.tokens, c.audit, c.clock, policy);
    c.iam = new ManageUsersUseCase(c.users, c.hasher, c.audit, c.clock, c.ids, policy);

    // --- Release process: quality gate and deployment gate ----------------------------------
    QualityGate gate;
    gate.minPassRate = config.quality.minPassRate;
    c.releaseReadiness = new ReleaseReadinessUseCase(c.repoRelease, c.repoTestPlan, c.repoTestCase,
        c.repoDefect, c.repoEnvironment, gate);
    auto readiness = c.releaseReadiness;
    c.manageRelease.addRule((const ref Principal a, const ref Release b, const ref Release x) @safe =>
        readiness.releaseRule(a, b, x));
    c.manageDeployment.addRule((const ref Principal a, const ref Deployment b, const ref Deployment x) @safe =>
        readiness.deploymentRule(a, b, x));

    OverviewSources sources;
    sources.tasks = c.repoTask;
    sources.defects = c.repoDefect;
    sources.alerts = c.repoAlert;
    sources.deployments = c.repoDeployment;
    sources.environments = c.repoEnvironment;
    sources.releases = c.repoRelease;
    sources.testCases = c.repoTestCase;
    c.overview = new OverviewUseCase(kpis, sources, c.releaseReadiness, c.clock);

    wireIntegrations(c);
    return c;
}

/// Lifecycle events with follow-up actions: release bookkeeping and external tools (CI/CD, ITSM).
private void wireIntegrations(Container c) {
    auto gateway = c.integration;
    auto releases = c.repoRelease;
    auto environments = c.repoEnvironment;
    auto clock = c.clock;

    // An approved release starts the delivery pipeline.
    c.events.subscribe("releases.updated", (DomainEvent e) @safe {
        if (e.enteredStatus("approved"))
            gateway.trigger("cicd-pipeline", e.tenantId, e.payload);
    });

    // A successful production rollout marks the release as deployed; a failed one opens an incident.
    c.events.subscribe("deployments.", (DomainEvent e) @safe {
        if (e.topic == "deployments.deleted")
            return;
        if (e.enteredStatus("failed")) {
            gateway.trigger("itsm-incident", e.tenantId, e.payload);
            return;
        }
        if (!e.enteredStatus("succeeded"))
            return;
        Environment env;
        Release release;
        if (!environments.tryFind(e.tenantId, e.payload["environmentId"].get!string, env)
                || env.environmentType != EnvironmentType.prod
                || !releases.tryFind(e.tenantId, e.payload["releaseId"].get!string, release)
                || release.status != ReleaseStatus.approved)
            return;
        release.status = ReleaseStatus.deployed;
        release.actualGoLive = clock.nowIso()[0 .. 10];
        release.modifiedBy = "system";
        release.modifiedAt = clock.nowIso();
        releases.save(release);
    });

    // Critical operations alerts are forwarded to IT service management.
    c.events.subscribe("alerts.created", (DomainEvent e) @safe {
        if (e.payload["severity"].get!string == "critical" && e.status != "closed" && e.status != "resolved")
            gateway.trigger("itsm-incident", e.tenantId, e.payload);
    });
}
