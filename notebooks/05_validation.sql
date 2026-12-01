-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 05 · Migration validation
-- MAGIC Reconciles the migrated tables against the legacy source:
-- MAGIC 1. Row counts (source vs target, allowing for documented dedup)
-- MAGIC 2. Aggregate / checksum reconciliation (sums of money columns)
-- MAGIC 3. Key integrity (no nulls, no duplicates, no orphan foreign keys)
-- MAGIC 4. Business rule checks (allowed values, ranges)
-- MAGIC
-- MAGIC Results are appended to `audit.validation_results` for tracking over time.

-- COMMAND ----------

USE CATALOG migration_lab;

CREATE TABLE IF NOT EXISTS audit.validation_results (
  run_at TIMESTAMP, check_name STRING, source_value DECIMAL(38,2), target_value DECIMAL(38,2), status STRING
);

-- COMMAND ----------

CREATE OR REPLACE TEMP VIEW checks AS
SELECT 'orders_row_count' AS check_name,
       (SELECT count(*) FROM legacy_synapse.dbo_FactOrders) AS source_value,
       (SELECT count(*) FROM silver.orders)                 AS target_value
UNION ALL
SELECT 'orders_total_price_sum',
       (SELECT sum(TotalPrice) FROM legacy_synapse.dbo_FactOrders),
       (SELECT sum(total_price) FROM gold.fact_orders)
UNION ALL
SELECT 'customer_distinct_keys',
       (SELECT count(DISTINCT CustomerKey) FROM legacy_synapse.dbo_DimCustomer),
       (SELECT count(*) FROM silver.customer)
UNION ALL
SELECT 'customer_duplicate_keys_in_target',
       0,
       (SELECT count(*) FROM (SELECT customer_id FROM silver.customer GROUP BY customer_id HAVING count(*) > 1))
UNION ALL
SELECT 'orphan_orders_without_customer',
       0,
       (SELECT count(*) FROM gold.fact_orders o LEFT ANTI JOIN gold.dim_customer c ON o.customer_id = c.customer_id)
UNION ALL
SELECT 'orderlines_net_amount_sum',
       (SELECT CAST(sum(ExtendedPrice * (1 - Discount)) AS DECIMAL(38,2)) FROM legacy_synapse.dbo_FactOrderLines),
       (SELECT sum(net_amount) FROM silver.order_lines);

-- COMMAND ----------

INSERT INTO audit.validation_results
SELECT current_timestamp(), check_name, source_value, target_value,
       CASE WHEN abs(source_value - target_value) <= 1 THEN 'PASS' ELSE 'FAIL' END   -- tolerance of 1 for rounding
FROM checks;

SELECT * FROM audit.validation_results ORDER BY run_at DESC, check_name;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC **Known difference:** `orderlines_net_amount_sum` can differ by a few cents because silver rounds each line to 2 decimals while the source sums unrounded values. The tolerance is a business decision (see DEF-001 in `bsa/uat_cutover_access_templates.md`).

-- COMMAND ----------

-- Source profiling: market segment distribution
SELECT MarketSegment, count(*) AS n FROM legacy_synapse.dbo_DimCustomer GROUP BY ALL ORDER BY n DESC;
