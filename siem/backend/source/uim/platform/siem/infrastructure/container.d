/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.siem.application;
import uim.platform.siem.domain;
import uim.platform.siem.infrastructure.clients;
import uim.platform.siem.infrastructure.configuration;
import uim.platform.siem.infrastructure.monitoring;
import uim.platform.siem.infrastructure.security;
import uim.platform.siem.infrastructure.workers;
import uim.platform.siem.persistence;
import uim.platform.siem.ports;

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
    IRoleRepository roles;
    ITenantRepository tenantRepository;
    INotificationRepository notificationRepository;
    IFileRepository fileRepository;
    IBlobStore blobs;
    RoleResolver roleResolver;
    TenantDirectory tenantDirectory;
    IPasswordHasher hasher;
    JwtTokenService tokens;
    MemoryAuditLog audit;
    MessageCatalogs messages;
    RequestMetrics metrics;

    AuthenticationUseCase authentication;
    ManageUsersUseCase iam;
    ManageRolesUseCase roleManagement;
    ManageTenantsUseCase tenants;
    NotificationsUseCase notifications;
    SecurityOperationsUseCase operations;
    OverviewUseCase overview;
    GlobalSearchUseCase search;
    ManageFilesUseCase files;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!Alert.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / SIEM_POSTGRES_URL");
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

/// Creates the blob store of the file storage selected by configuration ("auto" follows the document store:
/// volatile with the memory store, otherwise the filesystem).
IBlobStore createBlobStore(const ref FileStorageConfig files, const ref StorageConfig storage) {
    auto type = files.type.toLower;
    if (type == "auto")
        type = storage.type.toLower == "memory" ? "memory" : "filesystem";
    switch (type) {
    case "memory":
        return new MemoryBlobStore;
    case "filesystem", "file", "fs":
        return new FileSystemBlobStore(files.path);
    default:
        throw new Exception("Unknown files.type '" ~ files.type ~ "' (auto | memory | filesystem)");
    }
}

Container buildContainer(AppConfig config, IDocumentStore store = null, IBlobStore blobs = null) {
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
    c.roles = new DocumentRoleRepository(c.store);
    c.tenantRepository = new DocumentTenantRepository(c.store);
    c.notificationRepository = new DocumentNotificationRepository(c.store);
    c.fileRepository = new DocumentFileRepository(c.store);
    c.blobs = blobs !is null ? blobs : (store !is null ? new MemoryBlobStore : createBlobStore(config.files, config.storage));
    c.roleResolver = new RoleResolver(c.roles);
    c.tenantDirectory = new TenantDirectory(c.tenantRepository, config.tenancy.providerTenant, config.auth.mode != "xsuaa");
    c.notifications = new NotificationsUseCase(c.notificationRepository, c.clock, c.ids);

    // --- JWT ----------------------------------------------------------------------------------
    if (config.auth.mode == "xsuaa") {
        if (!config.auth.verificationKey.length)
            throw new Exception("auth.mode=xsuaa requires the XSUAA verification key (bind the xsuaa service)");
        c.tokens = JwtTokenService.xsuaa(config.auth.xsappname, config.auth.verificationKey, c.clock);
    } else {
        auto secret = config.auth.jwtSecret;
        if (secret.length < 32) {
            if (secret.length)
                logWarn("SIEM_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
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
        if (immutable moved = repo.migrateKeys())
            logInfo("storage: %s document(s) of '%s' moved to tenant keys", moved, T.collection);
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
    c.authentication = new AuthenticationUseCase(c.users, c.hasher, c.tokens, c.audit, c.clock, policy,
        c.roleResolver, c.tenantDirectory, c.notifications);
    c.iam = new ManageUsersUseCase(c.users, c.hasher, c.audit, c.clock, c.ids, policy, c.roleResolver,
        c.tenantDirectory, c.notifications);
    c.roleManagement = new ManageRolesUseCase(c.roles, c.users, c.roleResolver, c.tenantDirectory, c.audit, c.clock, c.ids);
    c.tenants = new ManageTenantsUseCase(c.tenantRepository, c.users, c.store, tenantCollections(), c.tenantDirectory,
        c.hasher, c.audit, c.clock, c.ids, policy, c.notifications);

    // --- File storage -----------------------------------------------------------------------------
    FileLimits fileLimits;
    fileLimits.maxFileBytes = config.files.maxFileMb << 20;
    fileLimits.tenantQuotaBytes = config.files.tenantQuotaMb << 20;
    string[] attachable;
    static foreach (T; BusinessEntities) attachable ~= T.entitySet;
    c.files = new ManageFilesUseCase(c.fileRepository, c.blobs, c.references, c.audit, c.clock, c.ids, fileLimits, attachable);
    auto fileStore = c.files;
    c.tenants.onPurge((TenantId tenant) @safe => fileStore.purgeTenant(tenant));

    // --- Security operations: rules, derivations, correlation ------------------------------------
    SecuritySources src;
    src.assets = c.repoAsset;
    src.indicators = c.repoThreatIndicator;
    src.rules = c.repoCorrelationRule;
    src.events = c.repoSecurityEvent;
    src.alerts = c.repoAlert;
    src.incidents = c.repoIncident;
    DetectionPolicy detection;
    detection.alertDedupMinutes = config.detection.alertDedupMinutes;
    detection.lookbackMinutes = config.detection.lookbackMinutes;
    c.operations = new SecurityOperationsUseCase(src, detection, c.clock);
    c.operations.useInteractors(c.manageSecurityEvent, c.manageAlert, c.manageIncident);
    auto users = c.users;
    c.operations.useDirectory((TenantId tenant, string username) @safe {
        User u;
        return users.tryFindByUsername(tenant, username, u) && u.active;
    });
    auto o = c.operations;
    // Unique business keys.
    c.manageAsset.addRule((const ref Principal a, const ref Asset b, const ref Asset x) @safe =>
        o.uniqueRule!(Asset, "assetTag")(a, b, x));
    c.manageCorrelationRule.addRule((const ref Principal a, const ref CorrelationRule b, const ref CorrelationRule x) @safe =>
        o.uniqueRule!(CorrelationRule, "ruleCode")(a, b, x));
    c.manageThreatIndicator.addRule((const ref Principal a, const ref ThreatIndicator b, const ref ThreatIndicator x) @safe =>
        o.indicatorRule(a, b, x));
    // Events: received time, asset.
    c.manageSecurityEvent.addDerivation((const ref Principal a, const ref SecurityEvent b, ref SecurityEvent x) @safe =>
        o.eventDerivation(a, b, x));
    // Alerts: number, first / last seen, risk score; assignee and incident checks.
    c.manageAlert.addDerivation((const ref Principal a, const ref Alert b, ref Alert x) @safe =>
        o.alertDerivation(a, b, x));
    c.manageAlert.addRule((const ref Principal a, const ref Alert b, const ref Alert x) @safe =>
        o.uniqueRule!(Alert, "alertNumber")(a, b, x));
    c.manageAlert.addRule((const ref Principal a, const ref Alert b, const ref Alert x) @safe =>
        o.alertRule(a, b, x));
    // Incidents: number, detection time, lead analyst, SLA.
    c.manageIncident.addDerivation((const ref Principal a, const ref Incident b, ref Incident x) @safe =>
        o.incidentDerivation(a, b, x));
    c.manageIncident.addRule((const ref Principal a, const ref Incident b, const ref Incident x) @safe =>
        o.uniqueRule!(Incident, "incidentNumber")(a, b, x));
    c.manageIncident.addRule((const ref Principal a, const ref Incident b, const ref Incident x) @safe =>
        o.incidentRule(a, b, x));

    c.overview = new OverviewUseCase(kpis, src, c.clock);
    wireSecurityProcesses(c);
    return c;
}

/// Every collection that holds tenant data (offboarding purges them).
string[] tenantCollections() {
    string[] names;
    static foreach (T; BusinessEntities)
        names ~= T.collection;
    names ~= [User.collection, RoleDefinition.collection, Notification.collection, StoredFile.collection];
    return names;
}

/// Domain events: correlation of received events, follow-ups of incidents, notifications and integrations.
private void wireSecurityProcesses(Container c) {
    auto gateway = c.integration;
    auto o = c.operations;
    auto n = c.notifications;
    Severity notifyFrom = Severity.high;
    try notifyFrom = c.config.detection.notifySeverity.to!Severity;
    catch (Exception) logWarn("Unknown detection.notifySeverity '%s' - using high", c.config.detection.notifySeverity);

    // Every received event is correlated with the rules and the threat intelligence of its tenant.
    c.events.subscribe("security-events.created", (DomainEvent e) @safe {
        o.correlate(fromRecord!SecurityEvent(e.payload));
    });

    c.events.subscribe("alerts.", (DomainEvent e) @safe {
        if (e.topic == "alerts.deleted") return;
        auto alert = fromRecord!Alert(e.payload);
        if (e.topic == "alerts.created" && alert.severity >= notifyFrom)
            n.broadcast(e.tenantId, Scope.Display, NotificationMessage(alert.severity == Severity.critical ? "Error" : "Warning",
                "alert", "notification.alertRaised", [alert.alertNumber, alert.title, alert.severity.to!string],
                Alert.entitySet, alert.id), e.actor);
        if (alert.assignedTo.length && e.changed("assignedTo"))
            n.notifyUser(e.tenantId, alert.assignedTo, NotificationMessage("Information", "alert",
                "notification.alertAssigned", [alert.alertNumber, alert.title], Alert.entitySet, alert.id), e.actor);
    });

    c.events.subscribe("incidents.", (DomainEvent e) @safe {
        auto incident = fromRecord!Incident(e.payload);
        if (e.topic == "incidents.deleted") {
            o.incidentWithdrawn(incident);
            return;
        }
        if (e.topic == "incidents.created") {
            n.broadcast(e.tenantId, Scope.Respond, NotificationMessage(incident.severity >= Severity.high ? "Error" : "Warning",
                "incident", "notification.incidentOpened", [incident.incidentNumber, incident.title, incident.severity.to!string],
                Incident.entitySet, incident.id), e.actor);
            if (incident.severity == Severity.critical)
                gateway.trigger("ticketing-major-incident", e.tenantId, e.payload);
        }
        if (incident.leadAnalyst.length && e.changed("leadAnalyst"))
            n.notifyUser(e.tenantId, incident.leadAnalyst, NotificationMessage("Information", "incident",
                "notification.incidentAssigned", [incident.incidentNumber, incident.title], Incident.entitySet, incident.id), e.actor);
        if (e.enteredStatus("closed")) {
            o.incidentClosed(incident);
            n.broadcast(e.tenantId, Scope.Respond, NotificationMessage("Success", "incident",
                "notification.incidentClosed", [incident.incidentNumber, incident.title], Incident.entitySet, incident.id), e.actor);
        }
    });

    c.events.subscribe("correlation-rules.updated", (DomainEvent e) @safe {
        if (!e.enteredStatus("enabled")) return;
        auto rule = fromRecord!CorrelationRule(e.payload);
        n.broadcast(e.tenantId, Scope.Engineer, NotificationMessage("Information", "rule",
            "notification.ruleEnabled", [rule.ruleCode, rule.name], CorrelationRule.entitySet, rule.id), e.actor);
    });

    c.events.subscribe("assets.updated", (DomainEvent e) @safe {
        if (e.changed("criticality")) o.assetChanged(fromRecord!Asset(e.payload));
    });
}

/// Business housekeeping of all tenants: indicator expiry, SLA breaches (notified), event retention and old
/// notifications.
void runHousekeeping(Container c) {
    auto n = c.notifications;
    foreach (tenant; c.tenantDirectory.ids()) {
        auto result = c.operations.housekeeping(tenant, c.tenantDirectory.retentionDays(tenant), (Incident i) @safe {
            auto m = NotificationMessage("Error", "incident", "notification.slaBreached", [i.incidentNumber, i.title],
                Incident.entitySet, i.id);
            n.broadcast(i.tenantId, Scope.Respond, m);
            if (i.leadAnalyst.length) n.notifyUser(i.tenantId, i.leadAnalyst, m);
        });
        n.purge(tenant, c.config.detection.notificationRetentionDays);
        if (result.expiredIndicators || result.breachedIncidents || result.purgedEvents)
            logInfo("housekeeping %s: %s indicator(s) expired, %s SLA breach(es), %s event(s) purged", tenant,
                result.expiredIndicators, result.breachedIncidents, result.purgedEvents);
    }
}
