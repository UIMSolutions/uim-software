/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.container;

import vibe.core.log;
import vibe.http.fileserver : serveStaticFiles, HTTPFileServerSettings;
import vibe.http.router : URLRouter;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application;
import uim.software.asset_performance.infrastructure;
import uim.software.asset_performance.persistence;
import uim.software.asset_performance.presentation;

@safe:

/// Composition root: wires adapters to ports and use cases to controllers.
final class Container {
    AppConfig config;
    Metrics metrics;
    IDocumentStorage storage;
    IClock clock;
    IIdGenerator ids;
    IEventPublisher events;
    IPasswordHasher hasher;
    ITokenService tokens;

    DocumentRepository!Equipment equipmentRepo;
    DocumentRepository!Model modelRepo;
    DocumentRepository!Location locationRepo;
    DocumentRepository!FailureMode failureModeRepo;
    DocumentRepository!Assessment assessmentRepo;
    DocumentRepository!Instruction instructionRepo;
    DocumentRepository!Function functionRepo;
    DocumentRepository!Indicator indicatorRepo;
    DocumentUserRepository userRepo;

    ManageEntityUseCase!Equipment equipment;
    ManageEntityUseCase!Model models;
    ManageEntityUseCase!Location locations;
    ManageEntityUseCase!FailureMode failureModes;
    ManageEntityUseCase!Assessment assessments;
    ManageEntityUseCase!Instruction instructions;
    ManageEntityUseCase!Function functions;
    ManageEntityUseCase!Indicator indicators;
    AuthenticateUseCase authenticate;
    ManageUsersUseCase users;
    OverviewUseCase overview;
    SeedDemoUseCase seeder;
    AuthMiddleware authMiddleware;

    this(AppConfig config, IDocumentStorage storage = null) {
        if (config.localLogin && config.auth.jwtSecret.length == 0) {
            config.auth.jwtSecret = randomToken(48);
            config.warnings ~= "APM_JWT_SECRET not set: generated a random secret (tokens become invalid on restart "
                ~ "and are not shared between instances)";
        } else if (config.localLogin && config.auth.jwtSecret.length < 32) {
            config.warnings ~= "APM_JWT_SECRET is shorter than 32 characters";
        }
        this.config = config;
        metrics = new Metrics();
        this.storage = storage !is null ? storage : createStorage(config.storage);
        clock = new SystemClock();
        ids = new RandomIdGenerator();
        events = new LogEventPublisher(metrics);
        hasher = new Pbkdf2PasswordHasher(config.auth.pbkdf2Iterations);
        tokens = new JwtTokenService(config, clock);

        equipmentRepo = new DocumentRepository!Equipment(this.storage);
        modelRepo = new DocumentRepository!Model(this.storage);
        locationRepo = new DocumentRepository!Location(this.storage);
        failureModeRepo = new DocumentRepository!FailureMode(this.storage);
        assessmentRepo = new DocumentRepository!Assessment(this.storage);
        instructionRepo = new DocumentRepository!Instruction(this.storage);
        functionRepo = new DocumentRepository!Function(this.storage);
        indicatorRepo = new DocumentRepository!Indicator(this.storage);
        userRepo = new DocumentUserRepository(this.storage);

        equipment = new ManageEntityUseCase!Equipment(equipmentRepo, clock, ids, events);
        models = new ManageEntityUseCase!Model(modelRepo, clock, ids, events);
        locations = new ManageEntityUseCase!Location(locationRepo, clock, ids, events);
        failureModes = new ManageEntityUseCase!FailureMode(failureModeRepo, clock, ids, events);
        assessments = new ManageEntityUseCase!Assessment(assessmentRepo, clock, ids, events);
        instructions = new ManageEntityUseCase!Instruction(instructionRepo, clock, ids, events);
        functions = new ManageEntityUseCase!Function(functionRepo, clock, ids, events);
        indicators = new ManageEntityUseCase!Indicator(indicatorRepo, clock, ids, events);
        authenticate = new AuthenticateUseCase(userRepo, hasher, tokens, clock);
        users = new ManageUsersUseCase(userRepo, hasher, clock, ids);
        overview = new OverviewUseCase(equipmentRepo, modelRepo, locationRepo, failureModeRepo, assessmentRepo,
            instructionRepo, functionRepo, indicatorRepo, clock);
        seeder = new SeedDemoUseCase(equipment, models, locations, failureModes, assessments, instructions,
            functions, indicators, userRepo, hasher, clock);
        authMiddleware = new AuthMiddleware(tokens, authenticate);
    }

    /// Creates the first administrator; returns the password when it was generated.
    string bootstrapAdmin() {
        if (!config.localLogin) return null;
        auto pw = ensureInitialAdmin(userRepo, hasher, clock, config.auth.adminUser, config.auth.adminPassword,
            config.auth.defaultTenant, () => randomToken(12));
        return config.auth.adminPassword.length ? null : pw;
    }

    /// Principal used for start-up tasks (seeding) in the default tenant.
    Principal systemPrincipal() const {
        return Principal("system", "system", "System", "", config.auth.defaultTenant,
            [cast(string) Role.display, Role.edit, Role.admin], "en", "system");
    }

    URLRouter router() {
        auto r = new URLRouter();
        auto auth = authMiddleware;
        new EntityController!Equipment(equipment, auth).registerRoutes(r);
        new EntityController!Model(models, auth).registerRoutes(r);
        new EntityController!Location(locations, auth).registerRoutes(r);
        new EntityController!FailureMode(failureModes, auth).registerRoutes(r);
        new EntityController!Assessment(assessments, auth).registerRoutes(r);
        new EntityController!Instruction(instructions, auth).registerRoutes(r);
        new EntityController!Function(functions, auth).registerRoutes(r);
        new EntityController!Indicator(indicators, auth).registerRoutes(r);
        new OverviewController(overview, seeder, metrics, auth).registerRoutes(r);
        new AuthController(authenticate, tokens, auth, config).registerRoutes(r);
        new UsersController(users, auth).registerRoutes(r);
        new SystemController(storage, metrics, auth, config).registerRoutes(r);

        // Web UI (tabler.io, Diet templates) under /ui; menu order = registration order.
        auto web = new WebController(authenticate, tokens, overview, config);
        web.registerRoutes(r);
        web.registerEntity!Equipment(r, equipment);
        web.registerEntity!Model(r, models);
        web.registerEntity!Location(r, locations);
        web.registerEntity!Function(r, functions);
        web.registerEntity!FailureMode(r, failureModes);
        web.registerEntity!Assessment(r, assessments);
        web.registerEntity!Instruction(r, instructions);
        web.registerEntity!Indicator(r, indicators);
        if (config.http.serveFrontend) {
            auto fs = new HTTPFileServerSettings;
            fs.maxAge = 0.seconds;
            r.get("*", serveStaticFiles(config.http.frontendPath, fs));
        }
        return r;
    }
}

/// Storage adapter factory (memory | file | sqlite | postgres | mongodb).
IDocumentStorage createStorage(in StorageConfig s) {
    logInfo("storage: %s", s.kind);
    switch (s.kind) {
        case "file": return new FileDocumentStorage(s.filePath);
        case "sqlite": return new SqliteDocumentStorage(s.sqlitePath);
        case "postgres":
            if (s.postgresUrl.length == 0) throw new Exception("storage 'postgres' requires APM_POSTGRES_URL");
            return new PostgresDocumentStorage(s.postgresUrl);
        case "mongodb": return new MongoDocumentStorage(s.mongoUrl, s.mongoDatabase);
        default: return new MemoryDocumentStorage();
    }
}

private import core.time : seconds;
