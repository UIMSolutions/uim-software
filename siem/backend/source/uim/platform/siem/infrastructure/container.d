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
    IPasswordHasher hasher;
    JwtTokenService tokens;
    MemoryAuditLog audit;
    MessageCatalogs messages;
    RequestMetrics metrics;

    AuthenticationUseCase authentication;
    ManageUsersUseCase iam;
    ProcurementOperationsUseCase procurement;
    OverviewUseCase overview;
    GlobalSearchUseCase search;

    static foreach (T; BusinessEntities) {
        mixin("DocumentRepository!" ~ T.stringof ~ " repo" ~ T.stringof ~ ";");
        mixin("ManageEntitiesUseCase!" ~ T.stringof ~ " manage" ~ T.stringof ~ ";");
    }

    /// Use case of an entity, e.g. container.useCase!PurchaseOrder.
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
    c.authentication = new AuthenticationUseCase(c.users, c.hasher, c.tokens, c.audit, c.clock, policy);
    c.iam = new ManageUsersUseCase(c.users, c.hasher, c.audit, c.clock, c.ids, policy);

    // --- Procurement and inventory: rules, derivations, postings -------------------------------
    ProcurementSources src;
    src.plants = c.repoPlant;
    src.storageLocations = c.repoStorageLocation;
    src.materials = c.repoMaterial;
    src.vendors = c.repoVendor;
    src.infoRecords = c.repoPurchasingInfoRecord;
    src.requisitions = c.repoPurchaseRequisition;
    src.orders = c.repoPurchaseOrder;
    src.receipts = c.repoGoodsReceipt;
    src.stock = c.repoStockItem;
    ProcurementPolicy policy_;
    policy_.overdeliveryTolerance = config.procurement.overdeliveryTolerance;
    policy_.requireReleasedRequisition = config.procurement.requireReleasedRequisition;
    policy_.requireInfoRecord = config.procurement.requireInfoRecord;
    policy_.closeRequisitionWithOrder = config.procurement.closeRequisitionWithOrder;
    c.procurement = new ProcurementOperationsUseCase(src, policy_, c.clock, c.ids);
    c.procurement.useOrders(c.managePurchaseOrder);
    auto o = c.procurement;

    // Unique business keys.
    c.managePlant.addRule((const ref Principal a, const ref Plant b, const ref Plant x) @safe =>
        o.uniqueRule!(Plant, "plantCode")(a, b, x));
    c.manageStorageLocation.addRule((const ref Principal a, const ref StorageLocation b, const ref StorageLocation x) @safe =>
        o.uniqueRule!(StorageLocation, "storageLocationCode", "plantId")(a, b, x));
    c.manageMaterial.addRule((const ref Principal a, const ref Material b, const ref Material x) @safe =>
        o.uniqueRule!(Material, "materialNumber")(a, b, x));
    c.manageVendor.addRule((const ref Principal a, const ref Vendor b, const ref Vendor x) @safe =>
        o.uniqueRule!(Vendor, "vendorNumber")(a, b, x));
    c.manageStockItem.addRule((const ref Principal a, const ref StockItem b, const ref StockItem x) @safe =>
        o.stockRule(a, b, x));

    // Requisitions: number, requester, unit; active material and plant.
    c.managePurchaseRequisition.addDerivation((const ref Principal a, const ref PurchaseRequisition b,
        ref PurchaseRequisition x) @safe => o.requisitionDerivation(a, b, x));
    c.managePurchaseRequisition.addDerivation((const ref Principal a, const ref PurchaseRequisition b,
        ref PurchaseRequisition x) @safe => o.unitDerivation!PurchaseRequisition(a, b, x));
    c.managePurchaseRequisition.addRule((const ref Principal a, const ref PurchaseRequisition b,
        const ref PurchaseRequisition x) @safe => o.uniqueRule!(PurchaseRequisition, "requisitionNumber")(a, b, x));
    c.managePurchaseRequisition.addRule((const ref Principal a, const ref PurchaseRequisition b,
        const ref PurchaseRequisition x) @safe => o.requisitionRule(a, b, x));

    // Purchase orders: unit, defaults from the info record, net value; vendor / material / plant checks.
    c.managePurchaseOrder.addDerivation((const ref Principal a, const ref PurchaseOrder b, ref PurchaseOrder x) @safe =>
        o.unitDerivation!PurchaseOrder(a, b, x));
    c.managePurchaseOrder.addDerivation((const ref Principal a, const ref PurchaseOrder b, ref PurchaseOrder x) @safe =>
        o.orderDerivation(a, b, x));
    c.managePurchaseOrder.addRule((const ref Principal a, const ref PurchaseOrder b, const ref PurchaseOrder x) @safe =>
        o.uniqueRule!(PurchaseOrder, "orderNumber")(a, b, x));
    c.managePurchaseOrder.addRule((const ref Principal a, const ref PurchaseOrder b, const ref PurchaseOrder x) @safe =>
        o.orderRule(a, b, x));

    // Goods receipts: references from the order; tolerance, storage location and stock checks.
    c.manageGoodsReceipt.addDerivation((const ref Principal a, const ref GoodsReceipt b, ref GoodsReceipt x) @safe =>
        o.receiptDerivation(a, b, x));
    c.manageGoodsReceipt.addRule((const ref Principal a, const ref GoodsReceipt b, const ref GoodsReceipt x) @safe =>
        o.uniqueRule!(GoodsReceipt, "documentNumber")(a, b, x));
    c.manageGoodsReceipt.addRule((const ref Principal a, const ref GoodsReceipt b, const ref GoodsReceipt x) @safe =>
        o.receiptRule(a, b, x));

    // Stock: plant and unit from location and material, last movement of adjustments.
    c.manageStockItem.addDerivation((const ref Principal a, const ref StockItem b, ref StockItem x) @safe =>
        o.stockDerivation(a, b, x));

    c.overview = new OverviewUseCase(kpis, src, c.procurement, c.clock);

    wireIntegrations(c);
    return c;
}

/// Procurement events with follow-up postings and the ERP integration.
private void wireIntegrations(Container c) {
    auto gateway = c.integration;
    auto o = c.procurement;

    // Goods receipts book stock and roll up to the purchase order (also reversals and deleted postings) and are
    // reported to the ERP (material documents).
    c.events.subscribe("goods-receipts.", (DomainEvent e) @safe {
        auto r = fromRecord!GoodsReceipt(e.payload);
        if (e.topic == "goods-receipts.deleted") {
            if (r.status == GoodsReceiptStatus.posted) o.postReceipt(r, true);
        } else if (e.topic == "goods-receipts.created" && r.status == GoodsReceiptStatus.posted) {
            o.postReceipt(r, false);
            gateway.trigger("erp-material-document", e.tenantId, e.payload);
        } else if (e.enteredStatus("reversed")) {
            o.postReceipt(r, true);
            gateway.trigger("erp-material-document-reversal", e.tenantId, e.payload);
        }
    });

    // Purchase orders: release is transmitted to the vendor (EDI / e-mail); cancelled and deleted orders release
    // their requisition again; closing closes the requisition.
    c.events.subscribe("purchase-orders.", (DomainEvent e) @safe {
        auto order = fromRecord!PurchaseOrder(e.payload);
        if (e.topic == "purchase-orders.deleted" || e.enteredStatus("cancelled")) {
            o.orderWithdrawn(order);
            return;
        }
        if (e.enteredStatus("released"))
            gateway.trigger("vendor-order-transmission", e.tenantId, e.payload);
        if (e.enteredStatus("closed"))
            o.orderClosed(order);
    });
}
