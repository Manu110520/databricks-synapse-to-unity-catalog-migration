-- Databricks notebook source
-- MAGIC %md
-- MAGIC # Orders migration: legacy extract to governed gold table
-- MAGIC
-- MAGIC End-to-end walkthrough of a single subject area (Orders) migrated from a Synapse extract into Unity Catalog, with data quality handling, reconciliation and documentation.
-- MAGIC
-- MAGIC | Step | Description | Layer |
-- MAGIC |---|---|---|
-- MAGIC | 1 | Create the project schema | setup |
-- MAGIC | 2 | Profile the source | source |
-- MAGIC | 3 | Land the extract unchanged | bronze |
-- MAGIC | 4 | Clean the data and quarantine rejected rows | silver |
-- MAGIC | 5 | Build the monthly sales summary | gold |
-- MAGIC | 6 | Reconcile and validate | audit |
-- MAGIC | 7 | Document tables and columns | governance |
-- MAGIC | 8 | Reporting queries | consumption |
-- MAGIC
-- MAGIC Source: `samples.tpch.orders` (orders from 1997 onwards). Runs on serverless compute with **Run all**.

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Step 1 · Project schema
-- MAGIC Creates `workspace.bsa_mini_project` for all objects in this notebook. Catalog and schema placement is a mapping decision recorded in the source-to-target mapping.

-- COMMAND ----------

USE CATALOG workspace;

CREATE SCHEMA IF NOT EXISTS bsa_mini_project
COMMENT 'BSA mini project: legacy Orders extract migrated to Unity Catalog (bronze, silver, gold, audit)';

USE SCHEMA bsa_mini_project;

SELECT current_catalog() AS catalog_in_use, current_schema() AS schema_in_use;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Step 2 · Source profile
-- MAGIC Baseline row count, date range, status codes and total value. These figures are the reference for reconciliation in Step 6.

-- COMMAND ----------

SELECT * FROM samples.tpch.orders WHERE o_orderdate >= DATE'1997-01-01' LIMIT 10;

-- COMMAND ----------

SELECT
  count(*)                       AS source_row_count,
  min(o_orderdate)               AS earliest_order,
  max(o_orderdate)               AS latest_order,
  count(DISTINCT o_orderstatus)  AS distinct_status_codes,
  sum(o_totalprice)              AS source_total_value
FROM samples.tpch.orders
WHERE o_orderdate >= DATE'1997-01-01';

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Step 3 · Bronze: land the extract as-is
-- MAGIC Copies the source into `bronze_orders`, renames columns, and adds `source_system` and `loaded_at` audit columns.
-- MAGIC
-- MAGIC To reflect a realistic legacy extract, the following issues are injected:
-- MAGIC - **Duplicates:** the first 100 orders are loaded twice (re-run load).
-- MAGIC - **Missing customer:** some orders have a NULL `customer_id`.
-- MAGIC - **Negative amounts:** some orders have a negative `total_price`.
-- MAGIC - **Inconsistent codes:** some status codes are lowercase with padding (e.g. `' f '`).
-- MAGIC
-- MAGIC Bronze is kept unchanged so every downstream figure can be traced back to what the source sent.

-- COMMAND ----------

CREATE OR REPLACE TABLE bronze_orders AS
WITH src AS (
  SELECT
    o_orderkey AS order_id,
    CASE WHEN o_orderkey % 997  = 0 THEN NULL ELSE o_custkey END                          AS customer_id,
    CASE WHEN o_orderkey % 10   = 3 THEN concat(' ', lower(o_orderstatus), ' ')
         ELSE o_orderstatus END                                                         AS order_status,
    CASE WHEN o_orderkey % 1009 = 0 THEN -o_totalprice ELSE o_totalprice END             AS total_price,
    o_orderdate     AS order_date,
    o_orderpriority AS order_priority
  FROM samples.tpch.orders
  WHERE o_orderdate >= DATE'1997-01-01'
),
dupes AS (
  SELECT * FROM src ORDER BY order_id LIMIT 100
)
SELECT
  all_rows.*,
  'legacy_synapse_extract' AS source_system,
  current_timestamp()      AS loaded_at
FROM (
  SELECT * FROM src
  UNION ALL
  SELECT * FROM dupes
) AS all_rows;

-- COMMAND ----------

-- Bronze profile: count of each data quality issue
SELECT
  count(*)                                                     AS bronze_rows,
  count(DISTINCT order_id)                                     AS distinct_orders,
  count(*) - count(DISTINCT order_id)                          AS duplicate_rows,
  count_if(customer_id IS NULL)                                AS missing_customer,
  count_if(total_price < 0)                                    AS negative_price,
  count_if(order_status NOT IN ('F', 'O', 'P'))                AS messy_status_codes
FROM bronze_orders;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Step 4 · Silver: clean and quarantine
-- MAGIC Business rules applied:
-- MAGIC
-- MAGIC | Rule | Implementation |
-- MAGIC |---|---|
-- MAGIC | One row per order | Deduplicate, keeping the first row loaded |
-- MAGIC | Standard status codes | Trim, uppercase, decode `F/O/P` to `Fulfilled / Open / Partially fulfilled` |
-- MAGIC | Every order has a customer | Rows without one are rejected |
-- MAGIC | Order value is non-negative | Rows with a negative price are rejected |
-- MAGIC
-- MAGIC Rejected rows are written to `silver_orders_rejected` with a `reject_reason` for business review. `silver_customers` provides the conformed customer list with country and region.

-- COMMAND ----------

-- Staging view: deduplicate, standardise, and flag rejected rows
CREATE OR REPLACE VIEW stg_orders AS
SELECT
  order_id,
  customer_id,
  upper(trim(order_status)) AS order_status_code,
  CASE upper(trim(order_status))
    WHEN 'F' THEN 'Fulfilled'
    WHEN 'O' THEN 'Open'
    WHEN 'P' THEN 'Partially fulfilled'
    ELSE 'Unknown'
  END                       AS order_status,
  total_price,
  order_date,
  order_priority,
  source_system,
  loaded_at,
  CASE
    WHEN customer_id IS NULL THEN 'Missing customer_id'
    WHEN total_price < 0     THEN 'Negative total_price'
  END                       AS reject_reason
FROM bronze_orders
QUALIFY row_number() OVER (PARTITION BY order_id ORDER BY loaded_at) = 1;

-- COMMAND ----------

-- Good rows -> silver_orders
CREATE OR REPLACE TABLE silver_orders AS
SELECT * EXCEPT (reject_reason)
FROM stg_orders
WHERE reject_reason IS NULL;

-- Bad rows -> silver_orders_rejected (kept for review, never silently dropped)
CREATE OR REPLACE TABLE silver_orders_rejected AS
SELECT *
FROM stg_orders
WHERE reject_reason IS NOT NULL;

-- Clean customer list with country and region
CREATE OR REPLACE TABLE silver_customers AS
SELECT
  c.c_custkey               AS customer_id,
  c.c_name                  AS customer_name,
  initcap(c.c_mktsegment)   AS market_segment,
  initcap(n.n_name)         AS country,
  initcap(r.r_name)         AS region
FROM samples.tpch.customer AS c
JOIN samples.tpch.nation   AS n ON c.c_nationkey = n.n_nationkey
JOIN samples.tpch.region   AS r ON n.n_regionkey = r.r_regionkey;

-- COMMAND ----------

SELECT reject_reason, count(*) AS rejected_rows
FROM silver_orders_rejected
GROUP BY reject_reason
ORDER BY rejected_rows DESC;

-- COMMAND ----------

-- Status codes after cleaning
SELECT order_status_code, order_status, count(*) AS orders
FROM silver_orders
GROUP BY ALL
ORDER BY orders DESC;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Step 5 · Gold: monthly sales summary
-- MAGIC Orders joined to customers and aggregated by month, region, country and market segment: order count, active customers, total revenue, average order value and open orders.
-- MAGIC
-- MAGIC Definition note: `total_revenue` includes open orders.

-- COMMAND ----------

CREATE OR REPLACE TABLE gold_monthly_sales AS
SELECT
  CAST(date_trunc('MONTH', o.order_date) AS DATE) AS order_month,
  c.region,
  c.country,
  c.market_segment,
  count(*)                                        AS order_count,
  count(DISTINCT o.customer_id)                   AS active_customers,
  sum(o.total_price)                              AS total_revenue,
  round(avg(o.total_price), 2)                    AS avg_order_value,
  count_if(o.order_status_code = 'O')             AS open_orders
FROM silver_orders    AS o
JOIN silver_customers AS c ON o.customer_id = c.customer_id
GROUP BY ALL;

-- COMMAND ----------

SELECT * FROM gold_monthly_sales ORDER BY order_month, region, country, market_segment LIMIT 20;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Step 6 · Reconciliation and validation
-- MAGIC Results are persisted to `audit_validation_results`.
-- MAGIC
-- MAGIC | Check | Question |
-- MAGIC |---|---|
-- MAGIC | Row reconciliation | Source rows = clean rows + rejected rows? |
-- MAGIC | Duplicates removed | Bronze distinct orders = silver + rejected? |
-- MAGIC | Unique keys | Is every `order_id` in silver unique? |
-- MAGIC | No orphan orders | Does every clean order reference a known customer? |
-- MAGIC | Revenue reconciliation | Does gold revenue equal silver revenue? |
-- MAGIC | Order count reconciliation | Does gold order count equal silver order count? |
-- MAGIC | Clean status codes | Are there zero `Unknown` statuses? |
-- MAGIC
-- MAGIC All checks are expected to return **PASS**.

-- COMMAND ----------

CREATE OR REPLACE TABLE audit_validation_results AS
WITH n AS (
  SELECT
    (SELECT count(*) FROM samples.tpch.orders WHERE o_orderdate >= DATE'1997-01-01') AS source_rows,
    (SELECT count(*) FROM bronze_orders)                                            AS bronze_rows,
    (SELECT count(DISTINCT order_id) FROM bronze_orders)                            AS bronze_distinct,
    (SELECT count(*) FROM silver_orders)                                            AS silver_rows,
    (SELECT count(DISTINCT order_id) FROM silver_orders)                            AS silver_distinct,
    (SELECT count(*) FROM silver_orders_rejected)                                   AS rejected_rows,
    (SELECT count(*) FROM silver_orders o
       LEFT ANTI JOIN silver_customers c ON o.customer_id = c.customer_id)          AS orphan_orders,
    (SELECT sum(total_price) FROM silver_orders)                                    AS silver_revenue,
    (SELECT sum(total_revenue) FROM gold_monthly_sales)                             AS gold_revenue,
    (SELECT sum(order_count) FROM gold_monthly_sales)                               AS gold_orders,
    (SELECT count_if(order_status = 'Unknown') FROM silver_orders)                  AS unknown_status
)
SELECT check_name, expected, actual,
       CASE WHEN expected = actual THEN 'PASS' ELSE 'FAIL' END AS result,
       current_timestamp() AS checked_at
FROM (
  SELECT 1 AS check_order, 'Row reconciliation: source = silver + rejected' AS check_name,
         CAST(source_rows AS STRING) AS expected, CAST(silver_rows + rejected_rows AS STRING) AS actual FROM n
  UNION ALL
  SELECT 2, 'Duplicates removed: bronze - duplicates = distinct orders',
         CAST(bronze_distinct AS STRING), CAST(silver_rows + rejected_rows AS STRING) FROM n
  UNION ALL
  SELECT 3, 'Unique keys: every order_id in silver is unique',
         CAST(silver_rows AS STRING), CAST(silver_distinct AS STRING) FROM n
  UNION ALL
  SELECT 4, 'No orphan orders: every order has a known customer',
         '0', CAST(orphan_orders AS STRING) FROM n
  UNION ALL
  SELECT 5, 'Revenue reconciliation: gold = silver',
         CAST(silver_revenue AS STRING), CAST(gold_revenue AS STRING) FROM n
  UNION ALL
  SELECT 6, 'Order count reconciliation: gold = silver',
         CAST(silver_rows AS STRING), CAST(gold_orders AS STRING) FROM n
  UNION ALL
  SELECT 7, 'Clean status codes: no Unknown statuses',
         '0', CAST(unknown_status AS STRING) FROM n
)
ORDER BY check_order;

-- COMMAND ----------

SELECT check_name, expected, actual, result FROM audit_validation_results;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Step 7 · Documentation
-- MAGIC Table and column comments are stored in Unity Catalog and surface in Catalog Explorer, search and Genie. Lineage and table history are available in Catalog Explorer for `gold_monthly_sales`.

-- COMMAND ----------

COMMENT ON TABLE bronze_orders          IS 'Raw legacy Orders extract, landed unchanged (includes duplicates and bad rows). One row per extracted record.';
COMMENT ON TABLE silver_orders          IS 'Clean orders: one row per order_id, standard status codes, only valid rows.';
COMMENT ON TABLE silver_orders_rejected IS 'Orders that failed business rules, kept for review. See reject_reason.';
COMMENT ON TABLE silver_customers       IS 'Clean customer list with market segment, country and region.';
COMMENT ON TABLE gold_monthly_sales     IS 'Monthly sales summary by region, country and market segment. Built from silver_orders and silver_customers. Use for dashboards and Genie.';
COMMENT ON TABLE audit_validation_results IS 'Reconciliation and data quality checks for the migration. Every row should be PASS.';

-- COMMAND ----------

ALTER TABLE gold_monthly_sales ALTER COLUMN order_month      COMMENT 'First day of the month the order was placed.';
ALTER TABLE gold_monthly_sales ALTER COLUMN region           COMMENT 'Customer sales region (Africa, America, Asia, Europe, Middle East).';
ALTER TABLE gold_monthly_sales ALTER COLUMN country          COMMENT 'Customer country.';
ALTER TABLE gold_monthly_sales ALTER COLUMN market_segment   COMMENT 'Customer market segment (Automobile, Building, Furniture, Household, Machinery).';
ALTER TABLE gold_monthly_sales ALTER COLUMN order_count      COMMENT 'Number of valid orders placed in the month.';
ALTER TABLE gold_monthly_sales ALTER COLUMN active_customers COMMENT 'Number of distinct customers who ordered in the month.';
ALTER TABLE gold_monthly_sales ALTER COLUMN total_revenue    COMMENT 'Sum of order value in the month, including open orders.';
ALTER TABLE gold_monthly_sales ALTER COLUMN avg_order_value  COMMENT 'Average order value in the month (total_revenue / order_count).';
ALTER TABLE gold_monthly_sales ALTER COLUMN open_orders      COMMENT 'Orders still Open (not yet fulfilled) at the time of the extract.';

ALTER TABLE silver_orders_rejected ALTER COLUMN reject_reason COMMENT 'Business rule the row failed: Missing customer_id or Negative total_price.';

-- COMMAND ----------

-- Data dictionary from Unity Catalog
SELECT table_name, column_name, data_type, comment
FROM information_schema.columns
WHERE table_schema = 'bsa_mini_project'
  AND table_name IN ('gold_monthly_sales', 'silver_orders_rejected')
ORDER BY table_name, ordinal_position;

-- COMMAND ----------

-- Table history
DESCRIBE HISTORY gold_monthly_sales;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Step 8 · Reporting queries
-- MAGIC Datasets for an AI/BI dashboard or a Genie space over `gold_monthly_sales` and `audit_validation_results`.

-- COMMAND ----------

-- Query A · Monthly revenue trend by region (line chart)
SELECT order_month, region, sum(total_revenue) AS revenue
FROM workspace.bsa_mini_project.gold_monthly_sales
GROUP BY order_month, region
ORDER BY order_month, region;

-- COMMAND ----------

-- Query B · Revenue and average order value by market segment (bar chart)
SELECT market_segment,
       sum(order_count)                                  AS orders,
       sum(total_revenue)                                AS revenue,
       round(sum(total_revenue) / sum(order_count), 2)   AS avg_order_value
FROM workspace.bsa_mini_project.gold_monthly_sales
GROUP BY market_segment
ORDER BY revenue DESC;

-- COMMAND ----------

-- Query C · Top 10 countries by revenue (bar chart)
SELECT country, region, sum(total_revenue) AS revenue, sum(active_customers) AS customer_months
FROM workspace.bsa_mini_project.gold_monthly_sales
GROUP BY country, region
ORDER BY revenue DESC
LIMIT 10;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Summary
-- MAGIC - Bronze → silver (with quarantine) → gold for the Orders subject area
-- MAGIC - Reconciliation evidence stored in `audit_validation_results`
-- MAGIC - Table and column documentation in Unity Catalog
-- MAGIC
-- MAGIC Open items for the business:
-- MAGIC - Ownership and review process for rejected rows
-- MAGIC - Agreed tolerances for Synapse vs Unity Catalog reconciliation
-- MAGIC - Ownership of table and column descriptions
-- MAGIC
-- MAGIC Cleanup: uncomment and run the next cell to drop the schema.

-- COMMAND ----------

-- DROP SCHEMA IF EXISTS workspace.bsa_mini_project CASCADE;
