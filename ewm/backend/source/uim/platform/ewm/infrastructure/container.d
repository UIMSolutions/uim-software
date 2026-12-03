/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.ewm.application;
import uim.platform.ewm.domain;
import uim.platform.ewm.infrastructure.clients;
import uim.platform.ewm.infrastructure.configuration;
import uim.platform.ewm.infrastructure.monitoring;
import uim.platform.ewm.infrastructure.security;
import uim.platform.ewm.infrastructure.workers;
import uim.platform.ewm.persistence;
import uim.platform.ewm.ports;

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
    SopReadinessUseCase sopReadiness;
    OverviewUseCase overview;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!DemandPlan.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / EWM_POSTGRES_URL");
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
                logWarn("EWM_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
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

    // --- S&OP process: consensus gate, supply sign-off, planning area lock -----------------
    ConsensusGate gate;
    gate.minCoverage = config.planning.minSupplyCoverage;
    PlanningSources planning;
    planning.cycles = c.repoSopCycle;
    planning.demand = c.repoDemandPlan;
    planning.supply = c.repoSupplyPlan;
    planning.inventory = c.repoInventoryPlan;
    planning.workspaces = c.repoWorkspace;
    c.sopReadiness = new SopReadinessUseCase(planning, gate);
    auto readiness = c.sopReadiness;
    c.manageSopCycle.addRule((const ref Principal a, const ref SopCycle b, const ref SopCycle x) @safe =>
        readiness.cycleRule(a, b, x));
    c.manageSupplyPlan.addRule((const ref Principal a, const ref SupplyPlan b, const ref SupplyPlan x) @safe =>
        readiness.supplyRule(a, b, x));

    // Plans of a locked or retired planning area are frozen.
    auto areas = c.repoPlanningArea;
    static foreach (T; BusinessEntities) {
        static if (!is(T == PlanningArea) && __traits(hasMember, T, "planningAreaId"))
            mixin("c.manage" ~ T.stringof).addRule((const ref Principal a, const ref T b, const ref T x) @safe =>
                readiness.areaRule!T(a, b, x, areas));
    }

    OverviewSources sources;
    sources.planning = planning;
    sources.responses = c.repoResponsePlan;
    sources.scenarios = c.repoScenario;
    c.overview = new OverviewUseCase(kpis, sources, c.sopReadiness, c.clock);

    wireIntegrations(c);
    return c;
}

/// Planning events with follow-up actions: plan bookkeeping and the execution systems.
private void wireIntegrations(Container c) {
    auto gateway = c.integration;
    auto demand = c.repoDemandPlan;
    auto supply = c.repoSupplyPlan;
    auto clock = c.clock;

    // Executive sign-off: the approved plans of the cycle are released to execution (SAP S/4HANA).
    c.events.subscribe("sop-cycles.updated", (DomainEvent e) @safe {
        if (!e.enteredStatus("closed"))
            return;
        string[] released;
        foreach (d; demand.findAll(e.tenantId)) {
            if (d.sopCycleId != e.entityId || d.status != PlanStatus.approved)
                continue;
            d.status = PlanStatus.released;
            d.modifiedBy = "system";
            d.modifiedAt = clock.nowIso();
            demand.save(d);
            released ~= d.id;
        }
        foreach (s; supply.findAll(e.tenantId)) {
            import std.algorithm.searching : canFind;
            if (s.status != PlanStatus.approved || !released.canFind(s.demandPlanId))
                continue;
            s.status = PlanStatus.released;
            s.modifiedBy = "system";
            s.modifiedAt = clock.nowIso();
            supply.save(s);
        }
        gateway.trigger("s4-plan-release", e.tenantId, e.payload);
    });

    // A demand plan released on its own is handed over individually.
    c.events.subscribe("demand-plans.updated", (DomainEvent e) @safe {
        if (e.enteredStatus("released"))
            gateway.trigger("s4-demand-release", e.tenantId, e.payload);
    });

    // Confirmed orders are written back to the sales order in SAP S/4HANA.
    c.events.subscribe("response-plans.", (DomainEvent e) @safe {
        if (e.topic != "response-plans.deleted" && (e.enteredStatus("confirmed") || e.enteredStatus("partiallyConfirmed")))
            gateway.trigger("s4-order-confirmation", e.tenantId, e.payload);
    });

    // Adopted scenarios are published to analytics.
    c.events.subscribe("scenarios.updated", (DomainEvent e) @safe {
        if (e.enteredStatus("adopted"))
            gateway.trigger("analytics-sync", e.tenantId, e.payload);
    });
}
