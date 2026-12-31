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

    /// Use case of an entity, e.g. container.useCase!Equipment.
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

    // --- Asset strategy: derivations, rules, roll-ups -------------------------------------------
    AspSources src;
    src.locations = c.repoLocation;
    src.models = c.repoModel;
    src.equipment = c.repoEquipment;
    src.functions = c.repoFunction;
    src.failureModes = c.repoFailureMode;
    src.assessments = c.repoAssessment;
    src.instructions = c.repoInstruction;
    src.indicators = c.repoIndicator;
    c.operations = new AspOperationsUseCase(src, c.clock, c.events);
    auto o = c.operations;
    static foreach (T; NumberedObjects) {
        c.useCase!T.addDerivation((const ref Principal a, const ref T b, ref T x) @safe => o.numberDerivation!T(a, b, x));
        c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe => o.numberRule!T(a, b, x));
    }
    static foreach (T; EquipmentObjects)
        c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe => o.equipmentAliveRule!T(a, b, x));
    c.manageLocation.addDerivation((const ref Principal a, const ref Location b, ref Location x) @safe => o.locationDerivation(a, b, x));
    c.manageLocation.addRule((const ref Principal a, const ref Location b, const ref Location x) @safe => o.locationRule(a, b, x));
    c.manageEquipment.addDerivation((const ref Principal a, const ref Equipment b, ref Equipment x) @safe =>
        o.equipmentDerivation(a, b, x));
    c.manageEquipment.addRule((const ref Principal a, const ref Equipment b, const ref Equipment x) @safe => o.equipmentRule(a, b, x));
    c.manageFailureMode.addDerivation((const ref Principal a, const ref FailureMode b, ref FailureMode x) @safe =>
        o.failureModeDerivation(a, b, x));
    c.manageFailureMode.addRule((const ref Principal a, const ref FailureMode b, const ref FailureMode x) @safe =>
        o.failureModeRule(a, b, x));
    c.manageAssessment.addDerivation((const ref Principal a, const ref Assessment b, ref Assessment x) @safe =>
        o.assessmentDerivation(a, b, x));
    c.manageAssessment.addRule((const ref Principal a, const ref Assessment b, const ref Assessment x) @safe =>
        o.assessmentRule(a, b, x));
    c.manageInstruction.addDerivation((const ref Principal a, const ref Instruction b, ref Instruction x) @safe =>
        o.instructionDerivation(a, b, x));
    c.manageInstruction.addRule((const ref Principal a, const ref Instruction b, const ref Instruction x) @safe =>
        o.instructionRule(a, b, x));
    c.manageIndicator.addDerivation((const ref Principal a, const ref Indicator b, ref Indicator x) @safe =>
        o.indicatorDerivation(a, b, x));

    c.overview = new OverviewUseCase(kpis, src, c.operations, c.clock);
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

/// Domain events: roll-ups to the equipment, the locations and the models, approval effects and notifications.
private void wireProcesses(Container c) {
    auto o = c.operations;
    auto n = c.notifications;
    auto gateway = c.integration;

    // Objects of a piece of equipment roll up to it (also to the previous one when they moved).
    static foreach (T; [FailureMode.entitySet, Assessment.entitySet, Indicator.entitySet])
        c.events.subscribe(T ~ ".", (DomainEvent e) @safe {
            o.refreshEquipment(e.tenantId, e.field("equipmentId"));
            if (e.changed("equipmentId"))
                o.refreshEquipment(e.tenantId, e.previousField("equipmentId"));
        });

    c.events.subscribe("equipment.", (DomainEvent e) @safe {
        o.recountLocation(e.tenantId, e.field("locationId"));
        o.recountModel(e.tenantId, e.field("modelId"));
        if (e.changed("locationId")) o.recountLocation(e.tenantId, e.previousField("locationId"));
        if (e.changed("modelId")) o.recountModel(e.tenantId, e.previousField("modelId"));
        if (e.topic == "equipment.deleted") return;
        auto x = fromRecord!Equipment(e.payload);
        auto args = [x.equipmentNumber, x.name];
        if (e.enteredStatus("decommissioned"))
            n.broadcast(e.tenantId, Scope.Display, NotificationMessage("Information", "asset",
                "notification.equipment.decommissioned", args, Equipment.entitySet, x.id), e.actor);
        if (e.actor == systemActor && e.changed("criticality") && x.criticality == Criticality.high) {
            n.broadcast(e.tenantId, Scope.Edit, NotificationMessage("Warning", "risk", "notification.equipment.critical",
                args, Equipment.entitySet, x.id), e.actor);
            gateway.trigger("equipment-critical", e.tenantId, e.payload);
        }
    });

    c.events.subscribe("assessments.", (DomainEvent e) @safe {
        if (e.topic == "assessments.deleted") return;
        auto a = fromRecord!Assessment(e.payload);
        auto args = [a.name, a.riskLevel.to!string];
        if (e.enteredStatus("completed"))
            n.broadcast(e.tenantId, Scope.Approve, NotificationMessage(a.riskLevel >= RiskLevel.high ? "Warning" : "Information",
                "assessment", "notification.assessment.completed", args, Assessment.entitySet, a.id), e.actor);
        if (e.enteredStatus("approved")) {
            o.assessmentApproved(a);
            n.notifyUser(e.tenantId, a.createdBy, NotificationMessage("Success", "assessment",
                "notification.assessment.approved", args, Assessment.entitySet, a.id), e.actor);
        }
        if (e.enteredStatus("rejected"))
            n.notifyUser(e.tenantId, a.createdBy, NotificationMessage("Warning", "assessment",
                "notification.assessment.rejected", args, Assessment.entitySet, a.id), e.actor);
    });

    c.events.subscribe("failure-modes.", (DomainEvent e) @safe {
        if (e.topic == "failure-modes.deleted") return;
        auto f = fromRecord!FailureMode(e.payload);
        auto args = [f.name, f.riskPriorityNumber.to!string];
        immutable becameSevere = f.riskLevel >= RiskLevel.high && AspEngine.isOpen(f.status)
            && (e.topic == "failure-modes.created" || e.changed("riskLevel"));
        if (becameSevere && e.actor != systemActor) {
            n.broadcast(e.tenantId, Scope.Edit, NotificationMessage(f.riskLevel == RiskLevel.critical ? "Error" : "Warning",
                "risk", "notification.failureMode.highRisk", args, FailureMode.entitySet, f.id), e.actor);
            gateway.trigger("failure-mode-high-risk", e.tenantId, e.payload);
        }
        if (e.changed("assignedTo") && f.assignedTo.length && f.assignedTo != e.actor && AspEngine.isOpen(f.status))
            n.notifyUser(e.tenantId, f.assignedTo, NotificationMessage("Information", "risk",
                "notification.failureMode.assigned", args, FailureMode.entitySet, f.id), e.actor);
        if (e.enteredStatus("accepted"))
            n.notifyUser(e.tenantId, f.createdBy, NotificationMessage("Information", "risk",
                "notification.failureMode.accepted", args, FailureMode.entitySet, f.id), e.actor);
    });

    c.events.subscribe("indicators.", (DomainEvent e) @safe {
        if (e.topic == "indicators.deleted" || !e.changed("status")) return;
        auto i = fromRecord!Indicator(e.payload);
        Equipment eq;
        c.repoEquipment.tryFind(e.tenantId, i.equipmentId, eq);
        auto args = [i.name, eq.equipmentNumber.length ? eq.equipmentNumber : i.equipmentId, fmt(i.currentValue) ~ " " ~ i.unit];
        if (e.enteredStatus("critical")) {
            n.broadcast(e.tenantId, Scope.Collaborate, NotificationMessage("Error", "condition",
                "notification.indicator.critical", args, Indicator.entitySet, i.id), e.actor);
            gateway.trigger("indicator-critical", e.tenantId, e.payload);
        } else if (e.enteredStatus("warning") && e.previousStatus != "critical")
            n.broadcast(e.tenantId, Scope.Collaborate, NotificationMessage("Warning", "condition",
                "notification.indicator.warning", args, Indicator.entitySet, i.id), e.actor);
    });

    c.events.subscribe("instructions.updated", (DomainEvent e) @safe {
        if (e.status == e.previousStatus) return;
        auto x = fromRecord!Instruction(e.payload);
        auto args = [x.instructionNumber, x.name, x.revision];
        if (e.enteredStatus("released"))
            n.notifyUser(e.tenantId, x.createdBy, NotificationMessage("Success", "release", "notification.instruction.released",
                args, Instruction.entitySet, x.id), e.actor);
        if (e.enteredStatus("inReview") && e.actor != systemActor)
            n.broadcast(e.tenantId, Scope.Approve, NotificationMessage("Information", "release", "notification.instruction.inReview",
                args, Instruction.entitySet, x.id), e.actor);
    });

    c.events.subscribe("models.updated", (DomainEvent e) @safe {
        auto m = fromRecord!Model(e.payload);
        if (e.enteredStatus("published"))
            n.broadcast(e.tenantId, Scope.Edit, NotificationMessage("Success", "release", "notification.model.published",
                [m.modelNumber, m.name], Model.entitySet, m.id), e.actor);
    });
}

private string fmt(double v) {
    import std.format : format;
    return format("%g", v);
}

/// Business housekeeping of all tenants: overdue mitigations, reviews and maintenance (notified), retention of
/// archived assessments and old notifications.
void runHousekeeping(Container c) {
    c.store.batch(() @safe { checkTenants(c); });
}

private void checkTenants(Container c) @safe {
    auto n = c.notifications;
    foreach (tenant; c.tenantDirectory.withData()) {
        auto result = c.operations.housekeeping(tenant, c.tenantDirectory.retentionDays(tenant),
            (TenantId t, string set, string id, string number, string name, string assignee) @safe {
                immutable category = set == Equipment.entitySet ? "maintenance" : (set == Assessment.entitySet ? "assessment" : "risk");
                auto message = NotificationMessage("Warning", category, "notification." ~ set ~ ".overdue", [number, name], set, id);
                if (assignee.length) n.notifyUser(t, assignee, message);
                else n.broadcast(t, Scope.Edit, message);
            });
        n.purge(tenant, c.config.lifecycle.notificationRetentionDays);
        if (result.overdue || result.purged)
            logInfo("housekeeping %s: %s object(s) overdue, %s archived assessment(s) purged", tenant, result.overdue,
                result.purged);
    }
}
