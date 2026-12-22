/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.infrastructure.clients;
import uim.platform.asset_strategy_performance.infrastructure.configuration;
import uim.platform.asset_strategy_performance.infrastructure.monitoring;
import uim.platform.asset_strategy_performance.infrastructure.security;
import uim.platform.asset_strategy_performance.infrastructure.workers;
import uim.platform.asset_strategy_performance.persistence;
import uim.platform.asset_strategy_performance.ports;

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
    AspOperationsUseCase operations;
    OverviewUseCase overview;
    GlobalSearchUseCase search;
    ManageFilesUseCase files;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!Product.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / ASP_POSTGRES_URL");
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
                logWarn("ASP_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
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

    // --- Product lifecycle: derivations, rules, change control --------------------------------
    AspSources src;
    src.products = c.repoProduct;
    src.structures = c.repoProductStructure;
    src.boms = c.repoBillOfMaterial;
    src.specifications = c.repoSpecification;
    src.recipes = c.repoRecipe;
    src.documents = c.repoDocument;
    src.changes = c.repoChangeRequest;
    src.collaborations = c.repoCollaboration;
    c.operations = new AspOperationsUseCase(src, c.clock, c.events);
    c.operations.registerUsages(c.references);
    auto o = c.operations;
    static foreach (T; NumberedObjects) {
        c.useCase!T.addDerivation((const ref Principal a, const ref T b, ref T x) @safe => o.numberDerivation!T(a, b, x));
        c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe => o.numberRule!T(a, b, x));
    }
    static foreach (T; BusinessEntities)
        static if (!is(T == Product))
            c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe => o.productAliveRule!T(a, b, x));
    c.manageProduct.addRule((const ref Principal a, const ref Product b, const ref Product x) @safe => o.productRule(a, b, x));
    c.manageBillOfMaterial.addDerivation((const ref Principal a, const ref BillOfMaterial b, ref BillOfMaterial x) @safe =>
        o.bomDerivation(a, b, x));
    c.manageBillOfMaterial.addRule((const ref Principal a, const ref BillOfMaterial b, const ref BillOfMaterial x) @safe =>
        o.bomRule(a, b, x));
    c.manageRecipe.addDerivation((const ref Principal a, const ref Recipe b, ref Recipe x) @safe => o.recipeDerivation(a, b, x));
    c.manageRecipe.addRule((const ref Principal a, const ref Recipe b, const ref Recipe x) @safe => o.recipeRule(a, b, x));
    c.manageProductStructure.addDerivation((const ref Principal a, const ref ProductStructure b, ref ProductStructure x) @safe =>
        o.structureDerivation(a, b, x));
    c.manageProductStructure.addRule((const ref Principal a, const ref ProductStructure b, const ref ProductStructure x) @safe =>
        o.structureRule(a, b, x));
    c.manageDocument.addDerivation((const ref Principal a, const ref Document b, ref Document x) @safe =>
        o.documentDerivation(a, b, x));
    c.manageChangeRequest.addDerivation((const ref Principal a, const ref ChangeRequest b, ref ChangeRequest x) @safe =>
        o.changeDerivation(a, b, x));
    c.manageChangeRequest.addRule((const ref Principal a, const ref ChangeRequest b, const ref ChangeRequest x) @safe =>
        o.changeRule(a, b, x));
    c.manageCollaboration.addDerivation((const ref Principal a, const ref Collaboration b, ref Collaboration x) @safe =>
        o.collaborationDerivation(a, b, x));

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

/// Domain events: change control, open change counters and notifications.
private void wireProcesses(Container c) {
    auto o = c.operations;
    auto n = c.notifications;
    auto gateway = c.integration;

    c.events.subscribe("change-requests.", (DomainEvent e) @safe {
        auto cr = fromRecord!ChangeRequest(e.payload);
        o.recountChanges(e.tenantId, cr.productId);
        if (e.topic == "change-requests.updated" && e.changed("productId"))
            o.recountChanges(e.tenantId, e.previousField("productId"));
        if (e.topic == "change-requests.deleted") return;
        auto args = [cr.changeNumber, cr.name];
        if (e.enteredStatus("submitted")) {
            n.broadcast(e.tenantId, Scope.Approve, NotificationMessage(cr.priority == Priority.critical ? "Error" : "Warning",
                "change", "notification.change.submitted", args, ChangeRequest.entitySet, cr.id), e.actor);
            gateway.trigger("change-submitted", e.tenantId, e.payload);
        }
        if (e.enteredStatus("approved")) {
            immutable revised = o.changeApproved(cr);
            n.notifyUser(e.tenantId, cr.requestedBy, NotificationMessage("Success", "change", "notification.change.approved",
                args, ChangeRequest.entitySet, cr.id), e.actor);
            if (cr.assignedTo.length)
                n.notifyUser(e.tenantId, cr.assignedTo, NotificationMessage("Information", "change",
                    "notification.change.toImplement", args ~ revised.to!string, ChangeRequest.entitySet, cr.id), e.actor);
        }
        if (e.enteredStatus("rejected"))
            n.notifyUser(e.tenantId, cr.requestedBy, NotificationMessage("Warning", "change", "notification.change.rejected",
                args, ChangeRequest.entitySet, cr.id), e.actor);
        if (e.enteredStatus("implemented")) {
            immutable released = o.changeImplemented(cr);
            n.broadcast(e.tenantId, Scope.Edit, NotificationMessage("Success", "change", "notification.change.implemented",
                args ~ released.to!string, ChangeRequest.entitySet, cr.id), e.actor);
            gateway.trigger("change-implemented", e.tenantId, e.payload);
        }
        if (e.changed("assignedTo") && cr.assignedTo.length && cr.assignedTo != e.actor && AspEngine.isOpen(cr.status))
            n.notifyUser(e.tenantId, cr.assignedTo, NotificationMessage("Information", "change", "notification.change.assigned",
                args, ChangeRequest.entitySet, cr.id), e.actor);
    });

    c.events.subscribe("collaborations.", (DomainEvent e) @safe {
        if (e.topic == "collaborations.deleted") return;
        auto k = fromRecord!Collaboration(e.payload);
        if (e.changed("assignedTo") && k.assignedTo.length && k.assignedTo != e.actor && AspEngine.isOpen(k.status))
            n.notifyUser(e.tenantId, k.assignedTo, NotificationMessage("Information", "collaboration",
                "notification.collaboration.assigned", [k.name], Collaboration.entitySet, k.id), e.actor);
        if (e.topic == "collaborations.created" && k.collaborationType == CollaborationType.qualityIssue)
            n.broadcast(e.tenantId, Scope.Edit, NotificationMessage(k.priority >= Priority.high ? "Error" : "Warning",
                "collaboration", "notification.collaboration.qualityIssue", [k.name], Collaboration.entitySet, k.id), e.actor);
        if (e.enteredStatus("resolved"))
            n.notifyUser(e.tenantId, k.createdBy, NotificationMessage("Success", "collaboration",
                "notification.collaboration.resolved", [k.name], Collaboration.entitySet, k.id), e.actor);
    });

    c.events.subscribe("products.updated", (DomainEvent e) @safe {
        auto p = fromRecord!Product(e.payload);
        auto args = [p.productNumber, p.name];
        if (e.enteredStatus("released"))
            n.broadcast(e.tenantId, Scope.Display, NotificationMessage("Success", "release", "notification.product.released",
                args, Product.entitySet, p.id), e.actor);
        if (e.enteredStatus("blocked")) {
            n.broadcast(e.tenantId, Scope.Edit, NotificationMessage("Error", "release", "notification.product.blocked",
                args, Product.entitySet, p.id), e.actor);
            gateway.trigger("product-blocked", e.tenantId, e.payload);
        }
        if (e.enteredStatus("phaseOut"))
            n.broadcast(e.tenantId, Scope.Display, NotificationMessage("Warning", "release", "notification.product.phaseOut",
                args, Product.entitySet, p.id), e.actor);
    });

    static foreach (T; ReleasableObjects)
        wireReleasable!T(c);
}

/// Releases are news for whoever created the object; objects sent to review are news for the change board.
private void wireReleasable(T)(Container c) {
    auto n = c.notifications;
    c.events.subscribe(T.entitySet ~ ".updated", (DomainEvent e) @safe {
        if (e.status == e.previousStatus) return;
        auto x = fromRecord!T(e.payload);
        auto args = [numberOf(x), x.name, x.revision];
        if (e.enteredStatus("released"))
            n.notifyUser(e.tenantId, x.createdBy, NotificationMessage("Success", "release", "notification.object.released",
                args, T.entitySet, x.id), e.actor);
        if (e.enteredStatus("inReview") && e.actor != systemActor)
            n.broadcast(e.tenantId, Scope.Approve, NotificationMessage("Information", "release", "notification.object.inReview",
                args, T.entitySet, x.id), e.actor);
    });
}

/// Business housekeeping of all tenants: overdue work items (notified), retention of closed collaborations and old
/// notifications.
void runHousekeeping(Container c) {
    c.store.batch(() @safe { checkTenants(c); });
}

private void checkTenants(Container c) @safe {
    auto n = c.notifications;
    foreach (tenant; c.tenantDirectory.withData()) {
        auto result = c.operations.housekeeping(tenant, c.tenantDirectory.retentionDays(tenant),
            (TenantId t, string set, string id, string number, string name, string assignee) @safe {
                auto message = NotificationMessage("Warning", set == ChangeRequest.entitySet ? "change" : "collaboration",
                    "notification." ~ set ~ ".overdue", [number, name], set, id);
                if (assignee.length) n.notifyUser(t, assignee, message);
                else n.broadcast(t, Scope.Edit, message);
            });
        n.purge(tenant, c.config.lifecycle.notificationRetentionDays);
        if (result.overdue || result.purged)
            logInfo("housekeeping %s: %s work item(s) overdue, %s closed collaboration(s) purged", tenant, result.overdue,
                result.purged);
    }
}
