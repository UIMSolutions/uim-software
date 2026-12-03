/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.persistence.records;

@safe:

/// Row model shared by the SQL storages (SQLite, PostgreSQL) and the Mongo document layout.
struct DocumentRecord {
    string collection;
    string tenant;
    string id;
    string body;      // JSON text
    string updatedAt;
}

/// Table schema for SQLite.
enum sqliteSchema = `CREATE TABLE IF NOT EXISTS apm_documents (
    collection TEXT NOT NULL,
    tenant     TEXT NOT NULL,
    id         TEXT NOT NULL,
    body       TEXT NOT NULL,
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ','now')),
    PRIMARY KEY (collection, tenant, id))`;

/// Table schema for PostgreSQL (JSONB body, GIN index for ad-hoc queries).
enum postgresSchema = `CREATE TABLE IF NOT EXISTS apm_documents (
    collection TEXT NOT NULL,
    tenant     TEXT NOT NULL,
    id         TEXT NOT NULL,
    body       JSONB NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (collection, tenant, id));
CREATE INDEX IF NOT EXISTS apm_documents_body_gin ON apm_documents USING GIN (body)`;
