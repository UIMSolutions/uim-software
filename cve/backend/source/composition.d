/// Composition root: the only place that knows concrete adapters. Separate from app.d, because the tests use the
/// same wiring.
module composition;

import uim.platform.cve;

@safe:

IDocumentStore createStore(const StorageConfig config) {
    switch (config.type) {
    case "memory": return new MemoryStore;
    case "file": return new FileStore(config.path);
    case "postgres": return new PostgresStore(config.postgresUrl);
    case "mongodb": return new MongoStore(config.mongoUrl, config.mongoDatabase);
    default: throw new Exception("unknown storage " ~ config.type);
    }
}

class Container {
    Services services;
    UsersUseCase users;            /// also creates the first administrator, which is no driving port

    this(AppConfig config, IClock clock = null, IPasswordHasher hasher = null, IDocumentStore store = null) {
        if (clock is null) clock = new SystemClock;
        if (hasher is null) hasher = new Pbkdf2PasswordHasher(cast(uint) config.auth.passwordIterations);
        if (store is null) store = createStore(config.storage);
        auto random = new SystemRandom;
        auto audit = new AuditLog(store, clock);

        // Access tokens live for minutes and are renewed by the session, so a random secret per start is fine
        // for a single instance; several instances need the same auth.jwtSecret.
        auto tokens = config.auth.mode == "xsuaa"
            ? cast(ITokenService) new XsuaaTokenService(config.auth.xsappname, config.auth.clientId, config.auth.verificationKey, clock)
            : new LocalTokenService(config.auth.jwtSecret.length ? config.auth.jwtSecret : random.token,
                config.auth.issuer, config.auth.audience, config.auth.accessTokenMinutes * 60, clock);

        auto userRepository = new Repository!User(store);
        auto sessions = new Repository!Session(store);
        auto roleRepository = new Repository!RoleDefinition(store);
        auto roles = new RoleDirectory(roleRepository, userRepository);
        auto records = Repositories(new Repository!Vulnerability(store), new Repository!Asset(store),
            new Repository!Finding(store));
        users = new UsersUseCase(userRepository, sessions, roles, hasher, audit, clock, random, supportedLanguages);

        UseCases cases;
        cases.authentication = new AuthenticationUseCase(userRepository, sessions, roles, hasher, tokens, audit,
            clock, random, AuthPolicy(config.auth.maxFailedLogins, config.auth.lockMinutes * 60,
                config.auth.sessionHours * 3600, cast(size_t) config.auth.minPasswordLength), supportedLanguages);
        cases.vulnerabilities = new RecordsUseCase!Vulnerability(records, audit, clock, random);
        cases.assets = new RecordsUseCase!Asset(records, audit, clock, random);
        cases.findings = new RecordsUseCase!Finding(records, audit, clock, random);
        cases.queries = new QueriesUseCase(records, clock);
        cases.users = users;
        cases.roles = new RolesUseCase(roleRepository, userRepository, roles, audit, clock, random);
        cases.audit = new ReadAuditUseCase(audit);
        services = Services(config, new MessageCatalogs, clock, cases);
    }
}
