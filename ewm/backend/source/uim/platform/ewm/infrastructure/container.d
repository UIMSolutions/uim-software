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
    IRateLimiter loginLimiter;
    IRateLimiter apiLimiter;

    AuthenticationUseCase authentication;
    ManageUsersUseCase iam;
    WarehouseOperationsUseCase operations;
    OverviewUseCase overview;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!WarehouseTask.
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
    c.loginLimiter = new WindowRateLimiter(c.clock, config.auth.loginAttemptsPerMinute);
    c.apiLimiter = new WindowRateLimiter(c.clock, config.auth.requestsPerMinute);
    c.hasher = new Pbkdf2PasswordHasher(config.auth.passwordIterations);
    c.users = new DocumentUserRepository(c.store);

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
    policy.maxSessionHours = config.auth.maxSessionHours;
    c.authentication = new AuthenticationUseCase(c.users, c.hasher, c.tokens, c.audit, c.clock, policy,
        c.loginLimiter);
    c.iam = new ManageUsersUseCase(c.users, c.hasher, c.audit, c.clock, c.ids, policy);

    // --- Warehouse processes: rules, derivations, goods issue gate -----------------------------
    WarehouseSources src;
    src.warehouses = c.repoWarehouse;
    src.bins = c.repoStorageBin;
    src.products = c.repoProduct;
    src.stock = c.repoStockItem;
    src.handlingUnits = c.repoHandlingUnit;
    src.inbound = c.repoInboundDelivery;
    src.outbound = c.repoOutboundDelivery;
    src.tasks = c.repoWarehouseTask;
    src.resources = c.repoResource;
    src.counts = c.repoPhysicalInventory;
    OperationsPolicy ops;
    ops.overdeliveryTolerance = config.operations.overdeliveryTolerance;
    ops.allowPartialGoodsIssue = config.operations.allowPartialGoodsIssue;
    ops.autoCreateTasks = config.operations.autoCreateTasks;
    c.operations = new WarehouseOperationsUseCase(src, ops, c.clock, c.ids);
    auto o = c.operations;

    // Objects of a blocked or closed warehouse are frozen; units default from the product master.
    static foreach (T; BusinessEntities) {
        static if (!is(T == Warehouse) && __traits(hasMember, T, "warehouseId"))
            mixin("c.manage" ~ T.stringof).addRule((const ref Principal a, const ref T b, const ref T x) @safe =>
                o.warehouseRule!T(a, b, x));
        static if (__traits(hasMember, T, "productId") && __traits(hasMember, T, "unit"))
            mixin("c.manage" ~ T.stringof).addDerivation((const ref Principal a, const ref T b, ref T x) @safe =>
                o.unitDerivation!T(a, b, x));
    }
    c.manageWarehouse.addRule((const ref Principal a, const ref Warehouse b, const ref Warehouse x) @safe =>
        o.uniqueRule!(Warehouse, "warehouseNumber")(a, b, x));
    c.manageProduct.addRule((const ref Principal a, const ref Product b, const ref Product x) @safe =>
        o.uniqueRule!(Product, "productNumber")(a, b, x));
    c.manageStorageBin.addRule((const ref Principal a, const ref StorageBin b, const ref StorageBin x) @safe =>
        o.uniqueRule!(StorageBin, "binCode", "warehouseId")(a, b, x));
    c.manageStockItem.addRule((const ref Principal a, const ref StockItem b, const ref StockItem x) @safe =>
        o.binWarehouseRule!(StockItem, "storageBinId")(a, b, x));
    c.manageStockItem.addRule((const ref Principal a, const ref StockItem b, const ref StockItem x) @safe =>
        o.stockRule(a, b, x));
    c.manageHandlingUnit.addRule((const ref Principal a, const ref HandlingUnit b, const ref HandlingUnit x) @safe =>
        o.binWarehouseRule!(HandlingUnit, "storageBinId")(a, b, x));
    c.manageInboundDelivery.addRule((const ref Principal a, const ref InboundDelivery b, const ref InboundDelivery x) @safe =>
        o.binWarehouseRule!(InboundDelivery, "doorBinId")(a, b, x));
    c.manageInboundDelivery.addRule((const ref Principal a, const ref InboundDelivery b, const ref InboundDelivery x) @safe =>
        o.inboundRule(a, b, x));
    c.manageOutboundDelivery.addRule((const ref Principal a, const ref OutboundDelivery b, const ref OutboundDelivery x) @safe =>
        o.binWarehouseRule!(OutboundDelivery, "stagingBinId")(a, b, x));
    c.manageOutboundDelivery.addRule((const ref Principal a, const ref OutboundDelivery b, const ref OutboundDelivery x) @safe =>
        o.outboundRule(a, b, x));
    c.manageWarehouseTask.addRule((const ref Principal a, const ref WarehouseTask b, const ref WarehouseTask x) @safe =>
        o.binWarehouseRule!(WarehouseTask, "sourceBinId", "destinationBinId")(a, b, x));
    c.manageWarehouseTask.addRule((const ref Principal a, const ref WarehouseTask b, const ref WarehouseTask x) @safe =>
        o.taskRule(a, b, x));
    c.managePhysicalInventory.addRule((const ref Principal a, const ref PhysicalInventory b, const ref PhysicalInventory x) @safe =>
        o.binWarehouseRule!(PhysicalInventory, "storageBinId")(a, b, x));
    c.managePhysicalInventory.addDerivation((const ref Principal a, const ref PhysicalInventory b, ref PhysicalInventory x) @safe =>
        o.bookQuantityDerivation(a, b, x));

    c.overview = new OverviewUseCase(kpis, src, c.operations, c.clock);

    wireIntegrations(c);
    return c;
}

/// Warehouse events with follow-up postings and the execution / ERP systems.
private void wireIntegrations(Container c) {
    auto gateway = c.integration;
    auto o = c.operations;

    // Goods receipt: stock into the door bin, putaway tasks (putaway strategy), GR to SAP S/4HANA.
    c.events.subscribe("inbound-deliveries.", (DomainEvent e) @safe {
        if (e.topic == "inbound-deliveries.deleted" || !e.enteredStatus("received"))
            return;
        o.postGoodsReceipt(fromRecord!InboundDelivery(e.payload));
        gateway.trigger("s4-goods-receipt", e.tenantId, e.payload);
    });

    // Picking start: FIFO picking tasks. Goods issue: stock leaves the warehouse, HUs shipped, GI to SAP S/4HANA.
    c.events.subscribe("outbound-deliveries.", (DomainEvent e) @safe {
        if (e.topic == "outbound-deliveries.deleted")
            return;
        if (e.enteredStatus("picking"))
            o.createPickingTasks(fromRecord!OutboundDelivery(e.payload));
        if (e.enteredStatus("goodsIssued")) {
            o.postGoodsIssue(fromRecord!OutboundDelivery(e.payload));
            gateway.trigger("s4-goods-issue", e.tenantId, e.payload);
        }
    });

    // Task confirmation posts the stock movement and advances the deliveries.
    c.events.subscribe("warehouse-tasks.", (DomainEvent e) @safe {
        if (e.topic != "warehouse-tasks.deleted" && e.enteredStatus("confirmed"))
            o.postTaskConfirmation(fromRecord!WarehouseTask(e.payload));
    });

    // Posted physical inventory: book stock := counted stock, difference to SAP S/4HANA.
    c.events.subscribe("physical-inventories.", (DomainEvent e) @safe {
        if (e.topic == "physical-inventories.deleted" || !e.enteredStatus("posted"))
            return;
        auto count = fromRecord!PhysicalInventory(e.payload);
        o.postInventoryCount(count);
        if (count.countedQuantity != count.bookQuantity)
            gateway.trigger("s4-inventory-difference", e.tenantId, e.payload);
    });
}
