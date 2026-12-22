/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.persistence.records;

/// Technical storage schema.

import uim.platform.asset_strategy_performance.domain.entities : BusinessEntities, Notification, RoleDefinition, StoredFile, User;

@safe:

/// Single generic document table for PostgreSQL (JSONB). One row per business object.
enum string postgresTable = "asp_documents";

enum string postgresSchema = `
CREATE TABLE IF NOT EXISTS asp_documents (
    collection  TEXT        NOT NULL,
    id          TEXT        NOT NULL,
    tenant_id   TEXT,
    doc         JSONB       NOT NULL,
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (collection, id)
);
CREATE INDEX IF NOT EXISTS asp_documents_tenant_idx ON asp_documents (collection, tenant_id);
`;

/// MongoDB: one collection per entity (see the entities' `collection` constant), _id = business key.
/// Derived from the domain model, so new entities get their tenant index automatically.
string[] mongoTenantIndexedCollections() {
    string[] names;
    static foreach (T; BusinessEntities)
        names ~= T.collection;
    names ~= User.collection;
    names ~= RoleDefinition.collection;
    names ~= Notification.collection;
    names ~= StoredFile.collection;
    return names;
}
