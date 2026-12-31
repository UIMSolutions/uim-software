/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.persistence.records;

/// Technical storage schema.

@safe:

/// Single generic document table for PostgreSQL (JSONB). One row per business object.
enum string postgresTable = "defense_documents";

/// Idempotent statements that create the schema. User names are unique across tenants.
enum string[] postgresSchema = [
    `CREATE TABLE IF NOT EXISTS defense_documents (
        collection  TEXT        NOT NULL,
        id          TEXT        NOT NULL,
        tenant_id   TEXT,
        doc         JSONB       NOT NULL,
        updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
        PRIMARY KEY (collection, id)
    )`,
    `CREATE INDEX IF NOT EXISTS defense_documents_tenant_idx ON defense_documents (collection, tenant_id)`,
    `CREATE UNIQUE INDEX IF NOT EXISTS defense_documents_username_idx ON defense_documents ((doc->>'username'))
        WHERE collection = 'defense_users'`,
];

/// MongoDB: one collection per entity (see the entities' \`collection\` constant), _id = business key.
enum string[] mongoTenantIndexedCollections = [
    "defense_missions", "defense_exercises", "defense_contingents", "defense_readiness",
    "defense_redeployment_orders", "defense_maintenance_tasks", "defense_budget_triggers",
    "defense_offline_sync_records", "defense_users", "defense_roles"
];
