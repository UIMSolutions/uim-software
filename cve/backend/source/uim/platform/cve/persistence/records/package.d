/// Tables of the PostgreSQL store. Statements are repeated with every start.
module uim.platform.cve.persistence.records;

immutable string[] postgresSchema = [
    `CREATE TABLE IF NOT EXISTS cve_documents (
        collection text  NOT NULL,
        id         text  NOT NULL,
        doc        jsonb NOT NULL,
        PRIMARY KEY (collection, id)
    )`,
    `CREATE TABLE IF NOT EXISTS cve_log (
        id  bigserial PRIMARY KEY,
        log text      NOT NULL,
        doc jsonb     NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS cve_log_log_id ON cve_log (log, id)`
];
