-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 00 · Unity Catalog setup
-- MAGIC Creates the `migration_lab` catalog, one schema per layer, and a landing volume.
-- MAGIC Synapse `database.schema.table` maps to Unity Catalog `catalog.schema.table`.
-- MAGIC
-- MAGIC Note: if catalog creation is not permitted in the workspace, use the default `workspace` catalog and update the catalog name in each notebook.

-- COMMAND ----------

CREATE CATALOG IF NOT EXISTS migration_lab
COMMENT 'Practice catalog for a Synapse -> Unity Catalog migration';

USE CATALOG migration_lab;

-- COMMAND ----------

-- One schema per layer; legacy_synapse holds the mock source warehouse.
CREATE SCHEMA IF NOT EXISTS legacy_synapse COMMENT 'Mock of the legacy Azure Synapse dedicated SQL pool (dbo schema)';
CREATE SCHEMA IF NOT EXISTS landing        COMMENT 'Raw files exported from Synapse (UC volume)';
CREATE SCHEMA IF NOT EXISTS bronze         COMMENT 'Raw data as ingested, plus load metadata';
CREATE SCHEMA IF NOT EXISTS silver         COMMENT 'Cleaned, typed, deduplicated, conformed';
CREATE SCHEMA IF NOT EXISTS gold           COMMENT 'Business-ready facts, dimensions and aggregates';
CREATE SCHEMA IF NOT EXISTS audit          COMMENT 'Validation and reconciliation results';

-- COMMAND ----------

-- UC volume for exported files (replaces the ADLS container / external data source used with Synapse).
CREATE VOLUME IF NOT EXISTS landing.synapse_export
COMMENT 'Parquet files exported from Synapse (simulated)';

-- COMMAND ----------

SHOW SCHEMAS IN migration_lab;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ### Source data
-- MAGIC `samples.tpch` (built into every workspace) provides the customers, orders, line items, nations and regions used to model the legacy warehouse.

-- COMMAND ----------

SHOW TABLES IN samples.tpch;

-- COMMAND ----------

SELECT * FROM samples.tpch.orders LIMIT 10;
