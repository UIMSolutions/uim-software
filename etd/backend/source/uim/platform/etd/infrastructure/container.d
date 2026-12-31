/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.etd.application;
import uim.platform.etd.domain;
import uim.platform.etd.infrastructure.clients;
import uim.platform.etd.infrastructure.configuration;
import uim.platform.etd.infrastructure.monitoring;
import uim.platform.etd.infrastructure.security;
import uim.platform.etd.infrastructure.workers;
import uim.platform.etd.persistence;
import uim.platform.etd.ports;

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
    IThreatIntelGateway threatIntel;

    IUserRepository users;
    IPasswordHasher hasher;
    JwtTokenService tokens;
    MemoryAuditLog audit;
    IRateLimiter limiter;
    MessageCatalogs messages;
    RequestMetrics metrics;

    AuthenticationUseCase authentication;
    ManageUsersUseCase iam;
    IncidentResponseUseCase response;
    CorrelationUseCase correlation;
    OverviewUseCase overview;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!Incident.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / ETD_POSTGRES_URL");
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
    c.threatIntel = new StubThreatIntelGateway;
    c.messages = new MessageCatalogs;
    c.metrics = new RequestMetrics;
    c.audit = new MemoryAuditLog;
    c.limiter = new MemoryRateLimiter(c.clock);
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
                logWarn("ETD_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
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

    // --- Incident response: closure gate, escalation, threat intelligence --------------------
    c.response = new IncidentResponseUseCase(c.manageIncident, c.manageAlert, c.repoIncident, c.repoAlert,
        c.repoThreatIndicator, c.threatIntel, c.clock);
    auto response = c.response;
    c.manageIncident.addRule((const ref Principal a, const ref Incident b, const ref Incident x) @safe =>
        response.incidentRule(a, b, x));
    c.manageAlert.addRule((const ref Principal a, const ref Alert b, const ref Alert x) @safe =>
        response.alertRule(a, b, x));

    // --- Detection: real-time correlation of security events ---------------------------------
    c.correlation = new CorrelationUseCase(c.repoSecurityEvent, c.repoDetectionRule, c.repoThreatIndicator,
        c.repoAlert, c.repoLogSource, c.manageAlert, c.clock);

    OverviewSources sources;
    sources.incidents = c.repoIncident;
    sources.alerts = c.repoAlert;
    sources.rules = c.repoDetectionRule;
    sources.indicators = c.repoThreatIndicator;
    sources.events = c.repoSecurityEvent;
    sources.sources = c.repoLogSource;
    c.overview = new OverviewUseCase(kpis, sources, c.response, c.clock);

    wireIntegrations(c);
    return c;
}

/// Domain events with follow-up actions: correlation of new security events and hand-over to external
/// tools (ITSM ticket, SOAR playbook).
private void wireIntegrations(Container c) {
    auto gateway = c.integration;
    auto correlation = c.correlation;

    // Every new security event is correlated against the active rules and indicators.
    c.events.subscribe("security-events.created", (DomainEvent e) @safe {
        correlation.correlate(e.tenantId, e.entityId);
    });

    // Critical alerts are forwarded to the SOAR platform (automated first response).
    c.events.subscribe("alerts.created", (DomainEvent e) @safe {
        if (e.payload["severity"].get!string == "critical")
            gateway.trigger("soar-playbook", e.tenantId, e.payload);
    });

    // High and critical incidents open a ticket in IT service management; closure is reported back.
    c.events.subscribe("incidents.", (DomainEvent e) @safe {
        if (e.topic == "incidents.deleted")
            return;
        immutable severity = e.payload["severity"].get!string;
        if (severity != "high" && severity != "critical")
            return;
        if (e.topic == "incidents.created" || e.enteredStatus("investigating"))
            gateway.trigger("itsm-incident", e.tenantId, e.payload);
        else if (e.enteredStatus("closed"))
            gateway.trigger("itsm-resolve", e.tenantId, e.payload);
    });
}
