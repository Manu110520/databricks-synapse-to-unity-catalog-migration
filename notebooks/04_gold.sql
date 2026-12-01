-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 04 · Gold: business-ready tables
-- MAGIC Business-ready dimensions, facts and aggregates for reporting (replaces the Synapse views feeding Power BI).

-- COMMAND ----------

USE CATALOG migration_lab;
USE SCHEMA gold;

-- COMMAND ----------

CREATE OR REPLACE TABLE dim_customer
COMMENT 'Customer dimension with geography'
AS
SELECT c.customer_id, c.customer_name, c.market_segment, c.account_balance,
       g.nation_name, g.region_name
FROM silver.customer c
LEFT JOIN silver.geography g ON c.nation_id = g.nation_id;

-- COMMAND ----------

CREATE OR REPLACE TABLE fact_orders
CLUSTER BY (order_date)
COMMENT 'One row per order'
AS
SELECT order_id, customer_id, order_date, order_status, order_priority, total_price
FROM silver.orders;

-- COMMAND ----------

CREATE OR REPLACE TABLE agg_monthly_sales_by_region
COMMENT 'Monthly revenue and order counts by region and segment. Feeds the sales dashboard.'
AS
SELECT date_trunc('MONTH', o.order_date) AS order_month,
       c.region_name,
       c.market_segment,
       count(DISTINCT o.order_id)  AS order_count,
       count(DISTINCT o.customer_id) AS customer_count,
       sum(o.total_price)          AS revenue
FROM fact_orders o
JOIN dim_customer c ON o.customer_id = c.customer_id
GROUP BY ALL;

-- COMMAND ----------

-- Public view without financial fields
CREATE OR REPLACE VIEW v_customer_public
COMMENT 'Customer list without financial fields'
AS SELECT customer_id, customer_name, market_segment, nation_name, region_name FROM dim_customer;

-- COMMAND ----------

-- Column documentation (surfaced in Catalog Explorer and Genie)
ALTER TABLE agg_monthly_sales_by_region ALTER COLUMN revenue COMMENT 'Sum of order total_price in USD, including tax';
ALTER TABLE agg_monthly_sales_by_region ALTER COLUMN order_month COMMENT 'First day of the month the order was placed';

-- COMMAND ----------

SELECT region_name, sum(revenue) AS revenue
FROM agg_monthly_sales_by_region
GROUP BY region_name ORDER BY revenue DESC;
