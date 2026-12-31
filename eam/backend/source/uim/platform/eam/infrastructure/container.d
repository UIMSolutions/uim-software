/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.eam.application;
import uim.platform.eam.domain;
import uim.platform.eam.infrastructure.clients;
import uim.platform.eam.infrastructure.configuration;
import uim.platform.eam.infrastructure.monitoring;
import uim.platform.eam.infrastructure.security;
import uim.platform.eam.infrastructure.workers;
import uim.platform.eam.persistence;
import uim.platform.eam.ports;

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
    ITenantRepository tenantRepository;
    IPasswordHasher hasher;
    JwtTokenService tokens;
    MemoryAuditLog audit;
    MessageCatalogs messages;
    RequestMetrics metrics;
    IRateLimiter loginLimiter;     /// failed sign-ins per client address
    IRateLimiter apiLimiter;       /// API requests per user

    AuthenticationUseCase authentication;
    ManageUsersUseCase iam;
    ManageTenantsUseCase tenants;
    MaintenanceOperationsUseCase maintenance;
    OverviewUseCase overview;
    GlobalSearchUseCase search;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!MaintenanceOrder.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / EAM_POSTGRES_URL");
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
    c.loginLimiter = new MemoryRateLimiter(config.auth.loginAttemptsPerAddress, config.auth.lockMinutes * 60, c.clock);
    c.apiLimiter = new MemoryRateLimiter(config.server.requestsPerMinute, 60, c.clock);
    c.users = new DocumentUserRepository(c.store);
    c.tenantRepository = new DocumentTenantRepository(c.store);

    // --- JWT ----------------------------------------------------------------------------------
    if (config.auth.mode == "xsuaa") {
        if (!config.auth.verificationKey.length)
            throw new Exception("auth.mode=xsuaa requires the XSUAA verification key (bind the xsuaa service)");
        c.tokens = JwtTokenService.xsuaa(config.auth.xsappname, config.auth.verificationKey, c.clock,
            config.auth.clientId);
    } else {
        auto secret = config.auth.jwtSecret;
        if (secret.length < 32) {
            if (secret.length)
                logWarn("EAM_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
            else
                logWarn("No JWT secret configured - generated a random one; tokens become invalid on restart");
            secret = randomHex(32);
        }
        c.tokens = JwtTokenService.local(secret, config.auth.issuer, config.auth.audience,
            config.auth.tokenTtlMinutes, c.clock);
    }

    // --- Business use cases -------------------------------------------------------------------
    KpiSource[] kpis;
    c.search = new GlobalSearchUseCase;
    static foreach (T; BusinessEntities) {{
        auto repo = new DocumentRepository!T(c.store);
        mixin("c.repo" ~ T.stringof ~ " = repo;");
        auto uc = new ManageEntitiesUseCase!T(repo, c.references, c.clock, c.ids, c.events);
        mixin("c.manage" ~ T.stringof ~ " = uc;");
        c.references.register(T.entitySet, (TenantId tenant, string id) @safe => repo.exists(tenant, id));
        kpis ~= KpiSource(T.entitySet, T.icon, (const ref Principal p) @safe => uc.statusCounts(p));
        c.search.add!T(uc);
    }}

    AuthPolicy policy;
    policy.maxFailedLogins = config.auth.maxFailedLogins;
    policy.lockMinutes = config.auth.lockMinutes;
    policy.minPasswordLength = config.auth.minPasswordLength;
    TenancyPolicy tenancy;
    tenancy.providerTenant = config.tenancy.providerTenant;
    c.authentication = new AuthenticationUseCase(c.users, c.hasher, c.tokens, c.audit, c.clock, policy,
        c.tenantRepository, tenancy, c.loginLimiter);
    c.iam = new ManageUsersUseCase(c.users, c.hasher, c.audit, c.clock, c.ids, policy, tenancy);
    c.tenants = new ManageTenantsUseCase(c.tenantRepository, c.users, new DocumentTenantDataPurger(c.store), c.hasher,
        c.audit, c.clock, c.ids, policy, tenancy);

    // --- Plant maintenance: rules, derivations, postings ---------------------------------------
    MaintenanceSources src;
    src.locations = c.repoFunctionalLocation;
    src.equipment = c.repoEquipment;
    src.workCenters = c.repoWorkCenter;
    src.boms = c.repoMaterialBOM;
    src.notifications = c.repoMaintenanceNotification;
    src.orders = c.repoMaintenanceOrder;
    src.plans = c.repoMaintenancePlan;
    src.items = c.repoMaintenanceItem;
    MaintenancePolicy mp;
    mp.equipmentDownDuringRepair = config.maintenance.equipmentDownDuringRepair;
    mp.completeNotificationWithOrder = config.maintenance.completeNotificationWithOrder;
    mp.requireWorkCenterOnRelease = config.maintenance.requireWorkCenterOnRelease;
    mp.warrantyWarningDays = config.maintenance.warrantyWarningDays;
    c.maintenance = new MaintenanceOperationsUseCase(src, mp, c.clock);
    c.maintenance.useOrders(c.manageMaintenanceOrder);
    auto o = c.maintenance;

    // Unique business keys.
    c.manageFunctionalLocation.addRule((const ref Principal a, const ref FunctionalLocation b, const ref FunctionalLocation x) @safe =>
        o.uniqueRule!(FunctionalLocation, "locationLabel")(a, b, x));
    c.manageEquipment.addRule((const ref Principal a, const ref Equipment b, const ref Equipment x) @safe =>
        o.uniqueRule!(Equipment, "equipmentNumber")(a, b, x));
    c.manageWorkCenter.addRule((const ref Principal a, const ref WorkCenter b, const ref WorkCenter x) @safe =>
        o.uniqueRule!(WorkCenter, "workCenterCode")(a, b, x));
    c.manageMaintenanceNotification.addRule((const ref Principal a, const ref MaintenanceNotification b,
        const ref MaintenanceNotification x) @safe => o.uniqueRule!(MaintenanceNotification, "notificationNumber")(a, b, x));
    c.manageMaintenanceOrder.addRule((const ref Principal a, const ref MaintenanceOrder b, const ref MaintenanceOrder x) @safe =>
        o.uniqueRule!(MaintenanceOrder, "orderNumber")(a, b, x));
    c.manageMaintenancePlan.addRule((const ref Principal a, const ref MaintenancePlan b, const ref MaintenancePlan x) @safe =>
        o.uniqueRule!(MaintenancePlan, "planNumber")(a, b, x));

    // Technical objects: acyclic location hierarchy, no installation at decommissioned locations.
    c.manageFunctionalLocation.addRule((const ref Principal a, const ref FunctionalLocation b, const ref FunctionalLocation x) @safe =>
        o.locationRule(a, b, x));
    c.manageEquipment.addRule((const ref Principal a, const ref Equipment b, const ref Equipment x) @safe =>
        o.equipmentRule(a, b, x));

    // Spare parts: item number per equipment.
    c.manageMaterialBOM.addDerivation((const ref Principal a, const ref MaterialBOM b, ref MaterialBOM x) @safe =>
        o.bomDerivation(a, b, x));
    c.manageMaterialBOM.addRule((const ref Principal a, const ref MaterialBOM b, const ref MaterialBOM x) @safe =>
        o.uniqueRule!(MaterialBOM, "itemNumber", "equipmentId")(a, b, x));

    // Notifications: number, reporter, location, required dates; object in operation, completion gate.
    c.manageMaintenanceNotification.addDerivation((const ref Principal a, const ref MaintenanceNotification b,
        ref MaintenanceNotification x) @safe => o.notificationDerivation(a, b, x));
    c.manageMaintenanceNotification.addRule((const ref Principal a, const ref MaintenanceNotification b,
        const ref MaintenanceNotification x) @safe => o.notificationRule(a, b, x));

    // Orders: number, location, work center, dates, costs; object and work center in operation.
    c.manageMaintenanceOrder.addDerivation((const ref Principal a, const ref MaintenanceOrder b, ref MaintenanceOrder x) @safe =>
        o.orderDerivation(a, b, x));
    c.manageMaintenanceOrder.addRule((const ref Principal a, const ref MaintenanceOrder b, const ref MaintenanceOrder x) @safe =>
        o.orderRule(a, b, x));

    // Preventive maintenance: plan numbers and due dates; items of open plans.
    c.manageMaintenancePlan.addDerivation((const ref Principal a, const ref MaintenancePlan b, ref MaintenancePlan x) @safe =>
        o.planDerivation(a, b, x));
    c.manageMaintenanceItem.addDerivation((const ref Principal a, const ref MaintenanceItem b, ref MaintenanceItem x) @safe =>
        o.itemDerivation(a, b, x));
    c.manageMaintenanceItem.addRule((const ref Principal a, const ref MaintenanceItem b, const ref MaintenanceItem x) @safe =>
        o.itemRule(a, b, x));

    c.overview = new OverviewUseCase(kpis, src, mp, c.clock);

    wireIntegrations(c);
    return c;
}

/// Maintenance events with follow-up postings and the ERP integration.
private void wireIntegrations(Container c) {
    auto gateway = c.integration;
    auto o = c.maintenance;

    // Orders: equipment status during repairs, notification follow-up; release and technical completion are
    // reported to the ERP (cost collection, confirmations).
    c.events.subscribe("maintenance-orders.", (DomainEvent e) @safe {
        auto order = fromRecord!MaintenanceOrder(e.payload);
        immutable deleted = e.topic == "maintenance-orders.deleted";
        o.orderChanged(order, deleted ? order.status.to!string : e.previousStatus, deleted);
        if (e.enteredStatus("released"))
            gateway.trigger("erp-order-release", e.tenantId, e.payload);
        if (e.enteredStatus("completed"))
            gateway.trigger("erp-order-confirmation", e.tenantId, e.payload);
    });

    // Breakdowns are escalated (e.g. on-call alerting) as soon as they are reported.
    c.events.subscribe("maintenance-notifications.created", (DomainEvent e) @safe {
        auto n = fromRecord!MaintenanceNotification(e.payload);
        if (n.breakdown)
            gateway.trigger("breakdown-alert", e.tenantId, e.payload);
    });
}
