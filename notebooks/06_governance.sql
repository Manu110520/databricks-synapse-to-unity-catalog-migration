-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 06 · Governance with Unity Catalog
-- MAGIC Maps Synapse security (database roles, Dynamic Data Masking, row-level security) to Unity Catalog grants, column masks, row filters and tags.
-- MAGIC
-- MAGIC Grants target the built-in `account users` principal; in an enterprise workspace these would be Entra ID groups.

-- COMMAND ----------

USE CATALOG migration_lab;

-- COMMAND ----------

-- Privileges are inherited downward: catalog -> schema -> table.
-- A reader needs USE CATALOG + USE SCHEMA + SELECT.
GRANT USE CATALOG ON CATALOG migration_lab TO `account users`;
GRANT USE SCHEMA ON SCHEMA migration_lab.gold TO `account users`;
GRANT SELECT ON TABLE migration_lab.gold.v_customer_public TO `account users`;

-- COMMAND ----------

SHOW GRANTS ON SCHEMA migration_lab.gold;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC Group-based grants in an enterprise workspace:
-- MAGIC ```sql
-- MAGIC GRANT USE SCHEMA, SELECT ON SCHEMA migration_lab.gold TO `sales_analysts`;
-- MAGIC GRANT ALL PRIVILEGES ON SCHEMA migration_lab.silver TO `data_engineers`;
-- MAGIC ```

-- COMMAND ----------

-- Column masking: replaces Synapse Dynamic Data Masking.
CREATE OR REPLACE FUNCTION migration_lab.gold.mask_balance(balance DECIMAL(18,2))
RETURN CASE WHEN is_account_group_member('finance') THEN balance ELSE NULL END;

ALTER TABLE migration_lab.gold.dim_customer ALTER COLUMN account_balance SET MASK migration_lab.gold.mask_balance;

-- Users outside 'finance' see NULL
SELECT customer_id, account_balance FROM migration_lab.gold.dim_customer LIMIT 5;

-- COMMAND ----------

-- Row filter: replaces Synapse Row-Level Security (security predicates).
CREATE OR REPLACE FUNCTION migration_lab.gold.region_filter(region STRING)
RETURN is_account_group_member('admins') OR region = 'Europe';

ALTER TABLE migration_lab.gold.agg_monthly_sales_by_region SET ROW FILTER migration_lab.gold.region_filter ON (region_name);

SELECT DISTINCT region_name FROM migration_lab.gold.agg_monthly_sales_by_region;

-- COMMAND ----------

-- Remove the mask and filter so downstream consumers see all data
ALTER TABLE migration_lab.gold.dim_customer ALTER COLUMN account_balance DROP MASK;
ALTER TABLE migration_lab.gold.agg_monthly_sales_by_region DROP ROW FILTER;

-- COMMAND ----------

-- Tags: classify sensitive data for discovery and policy.
ALTER TABLE migration_lab.gold.dim_customer ALTER COLUMN account_balance SET TAGS ('classification' = 'confidential');
ALTER TABLE migration_lab.silver.customer SET TAGS ('source_system' = 'synapse', 'domain' = 'sales');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ### Lineage
-- MAGIC Unity Catalog captures lineage automatically: `gold.agg_monthly_sales_by_region` traces back through silver and bronze to `legacy_synapse` (Catalog Explorer → Lineage).
-- MAGIC Lineage can also be queried from system tables where enabled:

-- COMMAND ----------

SELECT source_table_full_name, target_table_full_name, entity_type, event_time
FROM system.access.table_lineage
WHERE target_table_catalog = 'migration_lab'
ORDER BY event_time DESC
LIMIT 50;
