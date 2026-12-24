/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.ps.application;
import uim.platform.ps.domain;
import uim.platform.ps.infrastructure.clients;
import uim.platform.ps.infrastructure.configuration;
import uim.platform.ps.infrastructure.monitoring;
import uim.platform.ps.infrastructure.security;
import uim.platform.ps.infrastructure.workers;
import uim.platform.ps.persistence;
import uim.platform.ps.ports;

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
    PsOperationsUseCase operations;
    OverviewUseCase overview;
    GlobalSearchUseCase search;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!Project.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / PS_POSTGRES_URL");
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
    c.roles = new DocumentRoleRepository(c.store);
    c.tenantRepository = new DocumentTenantRepository(c.store);
    c.notificationRepository = new DocumentNotificationRepository(c.store);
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
                logWarn("PS_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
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

    // --- Project system: derivations, rules, roll-ups -------------------------------------------
    PsSources src;
    src.projects = c.repoProject;
    src.elements = c.repoWBSElement;
    src.activities = c.repoNetworkActivity;
    src.milestones = c.repoMilestone;
    src.costs = c.repoProjectCost;
    src.budgets = c.repoProjectBudget;
    c.operations = new PsOperationsUseCase(src, c.clock, c.events);
    auto o = c.operations;
    static foreach (T; BusinessEntities) {
        c.useCase!T.addDerivation((const ref Principal a, const ref T b, ref T x) @safe => o.numberDerivation!T(a, b, x));
        static if (__traits(hasMember, T, "teamFields"))
            c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe => o.teamRule!T(a, b, x));
        static if (!is(T == Project))
            c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe => o.projectRule!T(a, b, x));
        c.useCase!T.addRule((const ref Principal a, const ref T b, const ref T x) @safe => o.numberRule!T(a, b, x));
        c.useCase!T.addRemovalRule((const ref Principal a, const ref T x) @safe => o.removalRule!T(a, x));
    }
    c.manageProject.addDerivation((const ref Principal a, const ref Project b, ref Project x) @safe => o.projectDerivation(a, b, x));
    c.manageProject.addRule((const ref Principal a, const ref Project b, const ref Project x) @safe => o.projectStatusRule(a, b, x));
    c.manageWBSElement.addDerivation((const ref Principal a, const ref WBSElement b, ref WBSElement x) @safe =>
        o.elementDerivation(a, b, x));
    c.manageWBSElement.addRule((const ref Principal a, const ref WBSElement b, const ref WBSElement x) @safe => o.elementRule(a, b, x));
    c.manageNetworkActivity.addDerivation((const ref Principal a, const ref NetworkActivity b, ref NetworkActivity x) @safe =>
        o.activityDerivation(a, b, x));
    c.manageNetworkActivity.addRule((const ref Principal a, const ref NetworkActivity b, const ref NetworkActivity x) @safe =>
        o.activityRule(a, b, x));
    c.references.registerUsage(NetworkActivity.entitySet, NetworkActivity.entitySet,
        (TenantId tenant, string id) @safe => o.isPredecessor(tenant, id));
    c.manageMilestone.addDerivation((const ref Principal a, const ref Milestone b, ref Milestone x) @safe =>
        o.milestoneDerivation(a, b, x));
    c.manageMilestone.addRule((const ref Principal a, const ref Milestone b, const ref Milestone x) @safe => o.milestoneRule(a, b, x));
    c.manageProjectCost.addDerivation((const ref Principal a, const ref ProjectCost b, ref ProjectCost x) @safe =>
        o.costDerivation(a, b, x));
    c.manageProjectCost.addRule((const ref Principal a, const ref ProjectCost b, const ref ProjectCost x) @safe => o.costRule(a, b, x));
    c.manageProjectBudget.addDerivation((const ref Principal a, const ref ProjectBudget b, ref ProjectBudget x) @safe =>
        o.budgetDerivation(a, b, x));
    c.manageProjectBudget.addRule((const ref Principal a, const ref ProjectBudget b, const ref ProjectBudget x) @safe =>
        o.budgetRule(a, b, x));

    c.overview = new OverviewUseCase(kpis, src, c.clock);
    wireProcesses(c);
    return c;
}

/// Every collection that holds tenant data (offboarding purges them).
string[] tenantCollections() {
    string[] names;
    static foreach (T; BusinessEntities)
        names ~= T.collection;
    names ~= [User.collection, RoleDefinition.collection, Notification.collection];
    return names;
}

/// Domain events: roll-ups to the activities, WBS elements, budgets and projects, and notifications.
private void wireProcesses(Container c) {
    auto o = c.operations;
    auto n = c.notifications;
    auto gateway = c.integration;

    // Changes made by users roll up through the project; the resulting system postings do not trigger again.
    static foreach (set; [WBSElement.entitySet, NetworkActivity.entitySet, ProjectCost.entitySet, ProjectBudget.entitySet])
        c.events.subscribe(set ~ ".", (DomainEvent e) @safe {
            if (e.actor != systemActor) o.refreshProject(e.tenantId, e.field("projectId"));
        });

    c.events.subscribe("projects.", (DomainEvent e) @safe {
        if (e.topic == "projects.deleted") return;
        auto p = fromRecord!Project(e.payload);
        auto args = [p.projectDefinition, p.name];
        if (e.changed("currency") && e.topic == "projects.updated") o.refreshProject(e.tenantId, p.id);
        void tell(string severity, string category, string key, string[] texts) @safe {
            notifyManager(c, p, NotificationMessage(severity, category, key, texts, Project.entitySet, p.id), e.actor);
        }
        if (e.enteredStatus("released") && e.previousStatus != "locked")
            n.broadcast(e.tenantId, Scope.Collaborate, NotificationMessage("Success", "project", "notification.project.released",
                args, Project.entitySet, p.id), e.actor);
        if (e.enteredStatus("technically_completed"))
            n.broadcast(e.tenantId, Scope.Approve, NotificationMessage("Information", "project", "notification.project.completed",
                args, Project.entitySet, p.id), e.actor);
        if (e.enteredStatus("locked"))
            n.broadcast(e.tenantId, Scope.Collaborate, NotificationMessage("Warning", "project", "notification.project.locked",
                args, Project.entitySet, p.id), e.actor);
        if (!e.changed("budgetHealth")) return;
        auto usage = args ~ [p.budgetUsage.to!string];
        if (p.budgetHealth == BudgetHealth.exceeded) {
            tell("Error", "budget", "notification.project.budgetExceeded", usage);
            gateway.trigger("project-budget-exceeded", e.tenantId, e.payload);
        } else if (p.budgetHealth == BudgetHealth.warning && e.previousField("budgetHealth") != "exceeded")
            tell("Warning", "budget", "notification.project.budgetWarning", usage);
    });

    c.events.subscribe("budgets.", (DomainEvent e) @safe {
        if (e.topic == "budgets.deleted") return;
        auto b = fromRecord!ProjectBudget(e.payload);
        Project p;
        c.repoProject.tryFind(e.tenantId, b.projectId, p);
        auto args = [p.projectDefinition, amountText(b.currentBudget), b.currency];
        if (e.enteredStatus("approved") && e.previousStatus != "released")
            n.broadcast(e.tenantId, Scope.Approve, NotificationMessage("Information", "budget", "notification.budget.approved",
                args, ProjectBudget.entitySet, b.id), e.actor);
        if (e.enteredStatus("released") && e.previousStatus != "locked")
            notifyManager(c, p, NotificationMessage("Success", "budget", "notification.budget.released", args,
                ProjectBudget.entitySet, b.id), e.actor);
    });

    c.events.subscribe("milestones.", (DomainEvent e) @safe {
        if (e.topic == "milestones.deleted") return;
        auto m = fromRecord!Milestone(e.payload);
        if (!m.isReached || (e.topic == "milestones.updated" && fromRecord!Milestone(e.previous).isReached)) return;
        Project p;
        c.repoProject.tryFind(e.tenantId, m.projectId, p);
        if (m.category == MilestoneCategory.project_) {
            notifyManager(c, p, NotificationMessage("Success", "milestone", "notification.milestone.reached",
                [m.name, p.projectDefinition], Milestone.entitySet, m.id), e.actor);
            return;
        }
        notifyManager(c, p, NotificationMessage("Information", "milestone", "notification.milestone.billing",
            [m.name, p.projectDefinition, amountText(m.billingAmount), m.currency], Milestone.entitySet, m.id), e.actor);
        gateway.trigger("billing-milestone-reached", e.tenantId, e.payload);
    });
}

/// Message to the project manager if that is a user of the tenant, otherwise to everybody who plans projects.
private void notifyManager(Container c, const ref Project p, NotificationMessage message, string actor = systemActor) {
    User manager;
    if (p.projectManager.length && c.users.tryFindByUsername(p.tenantId, p.projectManager, manager))
        c.notifications.notifyUser(p.tenantId, manager.username, message, actor);
    else
        c.notifications.broadcast(p.tenantId, Scope.Edit, message, actor);
}

/// Housekeeping of all tenants: overdue projects, WBS elements, activities and milestones (notified), and the
/// retention of notifications. Project data is never deleted.
void runHousekeeping(Container c) {
    c.store.batch(() @safe { checkTenants(c); });
}

private void checkTenants(Container c) @safe {
    foreach (tenant; c.tenantDirectory.withData()) {
        immutable overdue = c.operations.housekeeping(tenant,
            (TenantId t, string set, string id, string number, string name, string manager) @safe {
                Project p;
                p.tenantId = t;
                p.projectManager = manager;
                notifyManager(c, p, NotificationMessage("Warning", "schedule", "notification." ~ set ~ ".overdue",
                    [number, name], set, id));
            });
        immutable purged = c.notifications.purge(tenant, c.tenantDirectory.retentionDays(tenant));
        if (overdue || purged)
            logInfo("housekeeping %s: %s object(s) overdue, %s old notification(s) removed", tenant, overdue, purged);
    }
}
