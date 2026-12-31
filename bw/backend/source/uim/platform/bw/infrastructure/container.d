/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.bw.application;
import uim.platform.bw.domain;
import uim.platform.bw.infrastructure.clients;
import uim.platform.bw.infrastructure.configuration;
import uim.platform.bw.infrastructure.monitoring;
import uim.platform.bw.infrastructure.security;
import uim.platform.bw.infrastructure.workers;
import uim.platform.bw.persistence;
import uim.platform.bw.ports;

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
    IQueryRuntime queryRuntime;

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
    WarehouseOperationsUseCase operations;
    OverviewUseCase overview;
    GlobalSearchUseCase search;
    ManageFilesUseCase files;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!BwQuery.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / BW_POSTGRES_URL");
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
                logWarn("BW_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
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

    // --- Warehouse operations: references, rules, derivations ----------------------------------------
    wireReferences(c);
    WarehouseSources src;
    src.infoObjects = c.repoInfoObject;
    src.adsos = c.repoDataStoreObject;
    src.providers = c.repoCompositeProvider;
    src.dataSources = c.repoDataSource;
    src.transformations = c.repoTransformation;
    src.dtps = c.repoDataTransferProcess;
    src.chains = c.repoProcessChain;
    src.runs = c.repoRunLog;
    src.queries = c.repoBwQuery;
    src.authorizations = c.repoAnalysisAuthorization;
    src.planning = c.repoPlanningObject;
    src.apis = c.repoApiDefinition;
    if (config.warehouse.queryRuntimeUrl.length)
        c.queryRuntime = new HttpQueryRuntime(config.warehouse.queryRuntimeUrl, config.warehouse.queryRuntimeToken,
            config.warehouse.queryRuntimeTimeoutSeconds);
    else
        c.queryRuntime = new SimulatedQueryRuntime;
    c.operations = new WarehouseOperationsUseCase(src, c.references, c.queryRuntime, c.events, c.clock);
    auto users = c.users;
    c.operations.useDirectory((TenantId tenant, string username) @safe {
        User u;
        return users.tryFindByUsername(tenant, username, u) && u.active;
    });
    auto o = c.operations;
    // Technical names: upper case and unique per entity set.
    static foreach (T; VersionedEntities) {{
        auto repo = c.repository!T;
        c.useCase!T.addDerivation((const ref Principal a, const ref T b, ref T x) @safe => o.normalizeName!T(a, b, x));
        c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe =>
            uniqueRule!(T, "technicalName")(repo, x));
    }}
    c.manageInfoObject.addRule((const ref Principal a, const ref InfoObject b, const ref InfoObject x) @safe =>
        o.infoObjectRule(a, b, x));
    c.manageAnalysisAuthorization.addRule((const ref Principal a, const ref AnalysisAuthorization b,
        const ref AnalysisAuthorization x) @safe => o.authorizationRule(a, b, x));
    c.manageProcessChain.addRule((const ref Principal a, const ref ProcessChain b, const ref ProcessChain x) @safe =>
        o.chainRule(a, b, x));
    c.manageProcessChain.addDerivation((const ref Principal a, const ref ProcessChain b, ref ProcessChain x) @safe =>
        o.chainDerivation(a, b, x));
    c.manageRunLog.addDerivation((const ref Principal a, const ref RunLog b, ref RunLog x) @safe =>
        o.runLogDerivation(a, b, x));
    auto runRepo = c.repoRunLog;
    c.manageRunLog.addRule((const ref Principal a, const ref RunLog b, const ref RunLog x) @safe =>
        uniqueRule!(RunLog, "runNumber")(runRepo, x));

    c.overview = new OverviewUseCase(kpis, src, c.clock);
    wireWarehouseProcesses(c);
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

/// Reference index of all @Ref fields: status and label lookups, outgoing references and where-used finders.
/// Process chain steps (DTP ids) count as references too, so DTPs in a chain cannot be deleted.
private void wireReferences(Container c) {
    auto registry = c.references;
    static foreach (T; BusinessEntities) {{
        auto repo = c.repository!T;
        auto meta = entityMetadata!T();
        registry.registerLookup(T.entitySet, (TenantId t, string id) @safe {
            T item;
            static if (__traits(hasMember, T, "status"))
                return repo.tryFind(t, id, item) ? item.status.to!string : "";
            else
                return "";
        }, (TenantId t, string id) @safe {
            T item;
            return repo.tryFind(t, id, item) ? objectLabel(meta, toJson(item)) : "";
        });
        registry.registerOutgoing(T.entitySet, (TenantId t, string id) @safe {
            T item;
            if (!repo.tryFind(t, id, item)) return cast(Reference[]) null;
            auto refs = referencesOf(item);
            static if (is(T == ProcessChain))
                foreach (step; item.steps) refs ~= Reference("steps", DataTransferProcess.entitySet, step);
            return refs;
        });
        static foreach (target; BusinessEntities) {{
            static if (referencesSet!(T, target.entitySet)) {
                registry.registerUsage(target.entitySet, (TenantId t, string id) @safe {
                    Usage[] found;
                    foreach (item; repo.findAll(t))
                        foreach (r; referencesOf(item))
                            if (r.entitySet == target.entitySet && r.id == id && item.id != id)
                                found ~= usageOf(meta, item, r.field);
                    return found;
                });
            }
        }}
    }}
    auto chains = c.repository!ProcessChain;
    auto chainMeta = entityMetadata!ProcessChain();
    registry.registerUsage(DataTransferProcess.entitySet, (TenantId t, string id) @safe {
        Usage[] found;
        foreach (chain; chains.findAll(t))
            foreach (step; chain.steps)
                if (step == id) {
                    found ~= usageOf(chainMeta, chain, "steps");
                    break;
                }
        return found;
    });
}

private Usage usageOf(T)(Json meta, const ref T item, string field) {
    static if (__traits(hasMember, T, "status"))
        immutable status = item.status.to!string;
    else
        immutable status = "";
    return Usage(T.entitySet, item.id, objectLabel(meta, toJson(item)), status, field);
}

/// True if T has a @Ref field pointing to the entity set.
private template referencesSet(T, string set) {
    import std.traits : FieldNameTuple, getUDAs, hasUDA;

    enum referencesSet = () {
        bool found;
        static foreach (name; FieldNameTuple!T)
            static if (hasUDA!(__traits(getMember, T, name), Ref))
                if (getUDAs!(__traits(getMember, T, name), Ref)[0].entitySet == set) found = true;
        return found;
    }();
}

/// Domain events: notifications about activations, obsolescences, chain runs and query layout changes.
private void wireWarehouseProcesses(Container c) {
    auto gateway = c.integration;
    auto n = c.notifications;

    // Chain runs: failures go to all integrators and the chain's contact, successes to the person who started it.
    c.events.subscribe("process-chains.run", (DomainEvent e) @safe {
        auto run = fromRecord!RunLog(e.payload);
        auto chain = fromRecord!ProcessChain(e.previous);
        if (run.status == RunStatus.failed) {
            auto m = NotificationMessage("Error", "load", "notification.chainFailed",
                [run.objectName, run.runNumber, run.message], ProcessChain.entitySet, chain.id);
            n.broadcast(e.tenantId, Scope.Integrate, m, e.actor);
            if (chain.notifyUser.length) n.notifyUser(e.tenantId, chain.notifyUser, m, e.actor);
            gateway.trigger("chain-failure-ticket", e.tenantId, e.payload);
        } else if (e.actor != systemActor) {
            n.notifyUser(e.tenantId, e.actor, NotificationMessage("Success", "load", "notification.chainSucceeded",
                [run.objectName, run.runNumber, run.records.to!string], ProcessChain.entitySet, chain.id), systemActor);
        }
    });

    // Activations and obsolescences of warehouse objects inform the modeling community of the tenant.
    static foreach (T; VersionedEntities) {
        c.events.subscribe(T.entitySet ~ ".updated", (DomainEvent e) @safe {
            if (e.enteredStatus("active")) {
                n.broadcast(e.tenantId, Scope.Display, NotificationMessage("Information", category!T,
                    "notification.objectActivated", [T.entitySet, e.field("technicalName"), e.field("name")],
                    T.entitySet, e.entityId), e.actor);
            } else if (e.enteredStatus("obsolete")) {
                n.broadcast(e.tenantId, Scope.Display, NotificationMessage("Warning", category!T,
                    "notification.objectObsolete", [T.entitySet, e.field("technicalName"), e.field("name")],
                    T.entitySet, e.entityId), e.actor);
            }
        });
    }

    // Analysis authorizations: assigned users learn about new restrictions.
    c.events.subscribe("analysis-authorizations.", (DomainEvent e) @safe {
        if (e.topic == "analysis-authorizations.deleted" || !e.enteredStatus("active")) return;
        auto auth = fromRecord!AnalysisAuthorization(e.payload);
        foreach (u; auth.assignedUsers)
            n.notifyUser(e.tenantId, u, NotificationMessage("Information", "security", "notification.authorizationAssigned",
                [auth.technicalName, auth.name], AnalysisAuthorization.entitySet, auth.id), e.actor);
    });
}

/// Notification category of an entity set.
private template category(T) {
    static if (is(T == BwQuery) || is(T == ApiDefinition))
        enum category = "query";
    else static if (is(T == PlanningObject))
        enum category = "planning";
    else static if (is(T == AnalysisAuthorization))
        enum category = "security";
    else static if (is(T == DataSource) || is(T == Transformation) || is(T == DataTransferProcess)
            || is(T == ProcessChain) || is(T == DataFlow))
        enum category = "load";
    else
        enum category = "modeling";
}

/// Scheduler and housekeeping of all tenants: due process chains, run log retention and old notifications.
void runHousekeeping(Container c) {
    auto n = c.notifications;
    foreach (tenant; c.tenantDirectory.ids()) {
        immutable started = c.operations.runDueChains(tenant);
        immutable purged = c.operations.purgeRuns(tenant, c.tenantDirectory.retentionDays(tenant));
        n.purge(tenant, c.config.warehouse.notificationRetentionDays);
        if (started || purged)
            logInfo("scheduler %s: %s chain run(s) started, %s run log entr(ies) purged", tenant, started, purged);
    }
}
