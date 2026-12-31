/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.infrastructure.container;

import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.gtt.application;
import uim.platform.gtt.domain;
import uim.platform.gtt.infrastructure.clients;
import uim.platform.gtt.infrastructure.configuration;
import uim.platform.gtt.infrastructure.monitoring;
import uim.platform.gtt.infrastructure.security;
import uim.platform.gtt.infrastructure.workers;
import uim.platform.gtt.persistence;
import uim.platform.gtt.ports;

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
    TrackingOperationsUseCase operations;
    OverviewUseCase overview;
    GlobalSearchUseCase search;
    ManageFilesUseCase files;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!Shipment.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / GTT_POSTGRES_URL");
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
                logWarn("GTT_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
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
        c.references.register!T(repo);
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

    // --- Track and trace: derivations, rules, correlation ---------------------------------------
    TrackingSources src;
    src.shipments = c.repoShipment;
    src.deliveries = c.repoDelivery;
    src.purchaseOrders = c.repoPurchaseOrder;
    src.salesOrders = c.repoSalesOrder;
    src.events = c.repoTrackingEvent;
    src.processes = c.repoTrackedProcess;
    src.locations = c.repoLocation;
    src.models = c.repoTrackingModel;
    c.operations = new TrackingOperationsUseCase(src, c.clock, c.events, cast(size_t) config.tracking.maxBatch);
    c.operations.useUnitOfWork(&c.store.batch);
    c.operations.useInteractor(c.manageTrackingEvent);
    c.operations.registerUsages(c.references);
    auto o = c.operations;
    static foreach (T; TrackedDocuments) {
        c.useCase!T.addDerivation((const ref Principal a, const ref T b, ref T x) @safe => o.documentDerivation!T(a, b, x));
        c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe => o.documentRule!T(a, b, x));
    }
    c.manageTrackingEvent.addDerivation((const ref Principal a, const ref TrackingEvent b, ref TrackingEvent x) @safe =>
        o.eventDerivation(a, b, x));
    c.manageTrackingEvent.addRule((const ref Principal a, const ref TrackingEvent b, const ref TrackingEvent x) @safe =>
        o.eventRule(a, b, x));
    c.manageTrackedProcess.addDerivation((const ref Principal a, const ref TrackedProcess b, ref TrackedProcess x) @safe =>
        o.processDerivation(a, b, x));
    c.manageTrackedProcess.addRule((const ref Principal a, const ref TrackedProcess b, const ref TrackedProcess x) @safe =>
        o.processRule(a, b, x));

    c.overview = new OverviewUseCase(kpis, src, c.clock);
    wireProcesses(c);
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

/// Domain events: correlation of new tracking events, follow-ups between the documents and notifications.
private void wireProcesses(Container c) {
    auto o = c.operations;
    auto n = c.notifications;

    c.events.subscribe("tracking-events.created", (DomainEvent e) @safe {
        o.correlate(fromRecord!TrackingEvent(e.payload));
    });

    static foreach (T; TrackedDocuments)
        wireDocument!T(c);

    c.events.subscribe("deliveries.", (DomainEvent e) @safe {
        if (e.topic == "deliveries.deleted") return;
        auto delivery = fromRecord!Delivery(e.payload);
        o.deliveryChanged(delivery);
    });
    c.events.subscribe("shipments.updated", (DomainEvent e) @safe {
        if (!e.enteredStatus("inTransit")) return;
        auto shipment = fromRecord!Shipment(e.payload);
        o.shipmentDeparted(shipment);
    });

    c.events.subscribe("tracked-processes.", (DomainEvent e) @safe {
        if (e.topic == "tracked-processes.deleted") return;
        auto p = fromRecord!TrackedProcess(e.payload);
        if (e.topic == "tracked-processes.created") {
            o.documentCreated(p);
            c.repoTrackedProcess.tryFind(e.tenantId, p.id, p);   // with the events that were waiting for it
        }
        auto old = e.topic == "tracked-processes.updated" ? fromRecord!TrackedProcess(e.previous) : TrackedProcess.init;
        if (old.shipmentIds != p.shipmentIds || old.deliveryIds != p.deliveryIds
                || old.purchaseOrderIds != p.purchaseOrderIds || old.salesOrderIds != p.salesOrderIds)
            o.processLinked(p);
        if (e.enteredStatus("exception"))
            n.broadcast(e.tenantId, Scope.Edit, NotificationMessage("Error", "process", "notification.process.exception",
                [p.name], TrackedProcess.entitySet, p.id), e.actor);
        if (e.enteredStatus("completed"))
            n.notifyUser(e.tenantId, p.createdBy, NotificationMessage("Success", "process", "notification.process.completed",
                [p.name], TrackedProcess.entitySet, p.id), e.actor);
    });

    c.events.subscribe("tracking-models.updated", (DomainEvent e) @safe {
        if (!e.enteredStatus("active")) return;
        auto m = fromRecord!TrackingModel(e.payload);
        n.broadcast(e.tenantId, Scope.Edit, NotificationMessage("Information", "model", "notification.model.activated",
            [m.name, m.version_], TrackingModel.entitySet, m.id), e.actor);
    });
}

private void wireDocument(T)(Container c) {
    auto o = c.operations;
    auto n = c.notifications;
    auto gateway = c.integration;

    c.events.subscribe(T.entitySet ~ ".", (DomainEvent e) @safe {
        if (e.topic == T.entitySet ~ ".deleted") return;
        auto doc = fromRecord!T(e.payload);
        if (e.topic == T.entitySet ~ ".created") o.documentCreated(doc);
        if (e.status == e.previousStatus) return;
        o.documentMoved(e.tenantId, objectTypeOf!T, doc.id);
        auto args = [TrackingEngine.numberOf(doc), doc.name];
        if (e.enteredStatus("exception")) {
            n.broadcast(e.tenantId, Scope.Edit, NotificationMessage("Error", "tracking",
                "notification." ~ T.entitySet ~ ".exception", args, T.entitySet, doc.id), e.actor);
            gateway.trigger(T.entitySet ~ "-exception", e.tenantId, e.payload);
        }
        // Arrivals are only news for whoever created the document.
        if (e.enteredStatus("delivered") || e.enteredStatus("received"))
            n.notifyUser(e.tenantId, doc.createdBy, NotificationMessage("Success", "tracking",
                "notification." ~ T.entitySet ~ ".arrived", args, T.entitySet, doc.id), e.actor);
    });
}

/// Business housekeeping of all tenants: overdue documents (notified), event retention and old notifications.
void runHousekeeping(Container c) {
    c.store.batch(() @safe { checkTenants(c); });
}

private void checkTenants(Container c) @safe {
    auto n = c.notifications;
    foreach (tenant; c.tenantDirectory.withData()) {
        auto result = c.operations.housekeeping(tenant, c.tenantDirectory.retentionDays(tenant),
            (TenantId t, string set, string id, string number, string name) @safe {
                n.broadcast(t, Scope.Edit, NotificationMessage("Warning", "tracking", "notification." ~ set ~ ".overdue",
                    [number, name], set, id));
            });
        n.purge(tenant, c.config.tracking.notificationRetentionDays);
        if (result.overdue || result.purgedEvents)
            logInfo("housekeeping %s: %s document(s) overdue, %s event(s) purged", tenant, result.overdue, result.purgedEvents);
    }
}
