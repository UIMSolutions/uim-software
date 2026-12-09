/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.infrastructure.container;

import std.conv : to;
import std.string : toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import neko.services.mes.application;
import neko.services.mes.domain;
import neko.services.mes.infrastructure.clients;
import neko.services.mes.infrastructure.configuration;
import neko.services.mes.infrastructure.monitoring;
import neko.services.mes.infrastructure.security;
import neko.services.mes.infrastructure.workers;
import neko.services.mes.persistence;
import neko.services.mes.ports;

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
    ProductionOperationsUseCase operations;
    OverviewUseCase overview;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!ProductionOrder.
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
            throw new Exception("storage.type=postgres requires storage.postgresUrl / MES_POSTGRES_URL");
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
                logWarn("MES_JWT_SECRET is shorter than 32 characters - generating a random secret instead");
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

    // --- Production processes: rules, derivations, completion gate -----------------------------
    ProductionSources src;
    src.workCenters = c.repoWorkCenter;
    src.materials = c.repoMaterial;
    src.orders = c.repoProductionOrder;
    src.operations = c.repoOperation;
    src.confirmations = c.repoProductionConfirmation;
    src.consumptions = c.repoMaterialConsumption;
    src.batches = c.repoBatch;
    src.inspections = c.repoQualityInspection;
    src.nonconformances = c.repoNonconformance;
    src.downtimes = c.repoDowntimeEvent;
    OperationsPolicy ops;
    ops.underdeliveryTolerance = config.operations.underdeliveryTolerance;
    ops.overconfirmationTolerance = config.operations.overconfirmationTolerance;
    ops.autoCreateOperations = config.operations.autoCreateOperations;
    ops.createOutputBatch = config.operations.createOutputBatch;
    ops.autoNonconformance = config.operations.autoNonconformance;
    c.operations = new ProductionOperationsUseCase(src, ops, c.clock, c.ids);
    auto o = c.operations;

    // Units of measure default from the material master.
    c.manageProductionOrder.addDerivation((const ref Principal a, const ref ProductionOrder b, ref ProductionOrder x) @safe =>
        o.unitDerivation!ProductionOrder(a, b, x));
    c.manageBatch.addDerivation((const ref Principal a, const ref Batch b, ref Batch x) @safe =>
        o.unitDerivation!Batch(a, b, x));

    // Unique business keys.
    c.manageWorkCenter.addRule((const ref Principal a, const ref WorkCenter b, const ref WorkCenter x) @safe =>
        o.uniqueRule!(WorkCenter, "workCenterCode")(a, b, x));
    c.manageMaterial.addRule((const ref Principal a, const ref Material b, const ref Material x) @safe =>
        o.uniqueRule!(Material, "materialNumber")(a, b, x));
    c.manageProductionOrder.addRule((const ref Principal a, const ref ProductionOrder b, const ref ProductionOrder x) @safe =>
        o.uniqueRule!(ProductionOrder, "orderNumber")(a, b, x));
    c.manageOperation.addRule((const ref Principal a, const ref Operation b, const ref Operation x) @safe =>
        o.uniqueRule!(Operation, "operationNumber", "productionOrderId")(a, b, x));
    c.manageBatch.addRule((const ref Principal a, const ref Batch b, const ref Batch x) @safe =>
        o.uniqueRule!(Batch, "batchNumber", "materialId")(a, b, x));

    // Execution rules and system-determined values.
    c.manageProductionOrder.addDerivation((const ref Principal a, const ref ProductionOrder b, ref ProductionOrder x) @safe =>
        o.orderDerivation(a, b, x));
    c.manageProductionOrder.addRule((const ref Principal a, const ref ProductionOrder b, const ref ProductionOrder x) @safe =>
        o.orderRule(a, b, x));
    c.manageOperation.addDerivation((const ref Principal a, const ref Operation b, ref Operation x) @safe =>
        o.operationDerivation(a, b, x));
    c.manageOperation.addRule((const ref Principal a, const ref Operation b, const ref Operation x) @safe =>
        o.operationRule(a, b, x));
    c.manageProductionConfirmation.addDerivation((const ref Principal a, const ref ProductionConfirmation b,
        ref ProductionConfirmation x) @safe => o.confirmationDerivation(a, b, x));
    c.manageProductionConfirmation.addRule((const ref Principal a, const ref ProductionConfirmation b,
        const ref ProductionConfirmation x) @safe => o.confirmationRule(a, b, x));
    c.manageMaterialConsumption.addDerivation((const ref Principal a, const ref MaterialConsumption b,
        ref MaterialConsumption x) @safe => o.consumptionDerivation(a, b, x));
    c.manageMaterialConsumption.addRule((const ref Principal a, const ref MaterialConsumption b,
        const ref MaterialConsumption x) @safe => o.consumptionRule(a, b, x));
    c.manageQualityInspection.addDerivation((const ref Principal a, const ref QualityInspection b,
        ref QualityInspection x) @safe => o.inspectionDerivation(a, b, x));
    c.manageNonconformance.addDerivation((const ref Principal a, const ref Nonconformance b, ref Nonconformance x) @safe =>
        o.nonconformanceDerivation(a, b, x));
    c.manageDowntimeEvent.addDerivation((const ref Principal a, const ref DowntimeEvent b, ref DowntimeEvent x) @safe =>
        o.downtimeDerivation(a, b, x));

    c.overview = new OverviewUseCase(kpis, src, c.operations, c.clock);

    wireIntegrations(c);
    return c;
}

/// Production events with follow-up postings and the ERP integration.
private void wireIntegrations(Container c) {
    auto gateway = c.integration;
    auto o = c.operations;

    // Release: default operation for orders without routing. Completion: output batch, order confirmation to S/4.
    c.events.subscribe("production-orders.", (DomainEvent e) @safe {
        if (e.topic == "production-orders.deleted")
            return;
        if (e.enteredStatus("released"))
            o.createDefaultOperation(fromRecord!ProductionOrder(e.payload));
        if (e.enteredStatus("completed")) {
            o.createOutputBatch(fromRecord!ProductionOrder(e.payload));
            gateway.trigger("s4-goods-receipt", e.tenantId, e.payload);
        }
    });

    // Operation start moves the order to in process; completion, cancellation and deletion re-compute it.
    c.events.subscribe("operations.", (DomainEvent e) @safe {
        auto op = fromRecord!Operation(e.payload);
        if (e.topic != "operations.deleted" && e.enteredStatus("active"))
            o.operationStarted(op);
        else
            o.operationChanged(op);
    });

    // Confirmations roll up to operation and order and are reported to SAP S/4HANA (also reversals).
    // Deleting a posted confirmation removes it from the roll-up like a reversal.
    c.events.subscribe("production-confirmations.", (DomainEvent e) @safe {
        auto conf = fromRecord!ProductionConfirmation(e.payload);
        if (e.topic == "production-confirmations.deleted") {
            conf.status = ConfirmationStatus.reversed;
            o.postConfirmation(conf);
        } else if (e.enteredStatus("posted") || e.enteredStatus("reversed")) {
            o.postConfirmation(conf);
            gateway.trigger("s4-production-confirmation", e.tenantId, e.payload);
        }
    });

    // Consumptions reduce the batch (goods issue to the order); reversals and deleted postings return it.
    c.events.subscribe("material-consumptions.", (DomainEvent e) @safe {
        auto k = fromRecord!MaterialConsumption(e.payload);
        if (e.topic == "material-consumptions.deleted") {
            if (k.status == ConsumptionStatus.posted) o.postConsumption(k, true);
        } else if (e.enteredStatus("posted")) {
            o.postConsumption(k, false);
            gateway.trigger("s4-goods-issue", e.tenantId, e.payload);
        } else if (e.enteredStatus("reversed")) {
            o.postConsumption(k, true);
            gateway.trigger("s4-goods-issue", e.tenantId, e.payload);
        }
    });

    // Rejected inspection: blocked batch, major nonconformance, quality notification to SAP S/4HANA.
    c.events.subscribe("quality-inspections.", (DomainEvent e) @safe {
        if (e.topic == "quality-inspections.deleted" || !e.enteredStatus("rejected"))
            return;
        o.postRejection(fromRecord!QualityInspection(e.payload));
        gateway.trigger("s4-quality-notification", e.tenantId, e.payload);
    });
}
