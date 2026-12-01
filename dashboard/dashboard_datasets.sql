-- =====================================================================
-- Sales & Migration Health dashboard: dataset queries
-- =====================================================================
-- One block per dataset in the Databricks AI/BI dashboard. Dataset names
-- are given in each block header.
--
-- Prerequisite: notebooks 00-05 have run (gold and audit tables exist).
-- Data: samples.tpch (synthetic, order dates 1992-1998).
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. ds_orders  (page 1: KPI counters, status and priority charts)
-- One row per order, with customer segment and region attached.
-- Region / segment / date filters on the page all work off this dataset.
-- ---------------------------------------------------------------------
SELECT o.order_id,
       o.order_date,
       year(o.order_date)  AS order_year,
       o.order_status,
       o.order_priority,
       o.total_price,
       c.customer_id,
       c.market_segment,
       c.nation_name,
       c.region_name
FROM migration_lab.gold.fact_orders  o
JOIN migration_lab.gold.dim_customer c ON o.customer_id = c.customer_id;


-- ---------------------------------------------------------------------
-- 2. ds_monthly_sales  (page 1: revenue trend line, segment bar chart)
-- Reads the pre-aggregated gold table.
-- ---------------------------------------------------------------------
SELECT order_month,
       region_name,
       market_segment,
       order_count,
       customer_count,
       revenue
FROM migration_lab.gold.agg_monthly_sales_by_region;


-- ---------------------------------------------------------------------
-- 3. ds_yearly_growth  (page 1: year-over-year table)
-- LAG() compares each year with the previous one.
-- 1998 is a partial year in TPC-H, so its growth is negative.
-- ---------------------------------------------------------------------
WITH yearly AS (
  SELECT year(order_month) AS order_year,
         sum(revenue)      AS revenue,
         sum(order_count)  AS orders
  FROM migration_lab.gold.agg_monthly_sales_by_region
  GROUP BY ALL
)
SELECT order_year,
       revenue,
       orders,
       round(revenue / orders, 2)                                           AS avg_order_value,
       round(100 * (revenue - lag(revenue) OVER (ORDER BY order_year))
                 / lag(revenue) OVER (ORDER BY order_year), 1)              AS revenue_growth_pct
FROM yearly
ORDER BY order_year;


-- ---------------------------------------------------------------------
-- 4. ds_top_customers  (page 1: top 10 customers table)
-- Uses the public view so account_balance is not exposed on the dashboard.
-- ---------------------------------------------------------------------
SELECT c.customer_name,
       c.market_segment,
       c.region_name,
       count(*)           AS orders,
       sum(o.total_price) AS revenue
FROM migration_lab.gold.fact_orders      o
JOIN migration_lab.gold.v_customer_public c ON o.customer_id = c.customer_id
GROUP BY ALL
ORDER BY revenue DESC
LIMIT 10;


-- ---------------------------------------------------------------------
-- 5. ds_validation_latest  (page 2: migration health)
-- Latest result of every reconciliation check from notebook 05.
-- ---------------------------------------------------------------------
SELECT check_name,
       source_value,
       target_value,
       target_value - source_value AS difference,
       status,
       run_at
FROM migration_lab.audit.validation_results
QUALIFY row_number() OVER (PARTITION BY check_name ORDER BY run_at DESC) = 1;


-- ---------------------------------------------------------------------
-- 6. ds_validation_history  (page 2: pass/fail over time)
-- Populated by each run of notebook 05.
-- ---------------------------------------------------------------------
SELECT date_trunc('MINUTE', run_at) AS run_time,
       status,
       count(*)                     AS checks
FROM migration_lab.audit.validation_results
GROUP BY ALL;


-- ---------------------------------------------------------------------
-- 7. ds_row_counts  (page 2: legacy vs migrated row counts)
-- Side-by-side comparison of legacy and migrated row counts.
-- ---------------------------------------------------------------------
SELECT 'Customers' AS entity, 'Legacy (Synapse mock)' AS layer, count(DISTINCT CustomerKey) AS row_count FROM migration_lab.legacy_synapse.dbo_DimCustomer
UNION ALL SELECT 'Customers', 'Unity Catalog (silver)', count(*) FROM migration_lab.silver.customer
UNION ALL SELECT 'Orders',    'Legacy (Synapse mock)', count(*) FROM migration_lab.legacy_synapse.dbo_FactOrders
UNION ALL SELECT 'Orders',    'Unity Catalog (silver)', count(*) FROM migration_lab.silver.orders
UNION ALL SELECT 'Order lines','Legacy (Synapse mock)', count(*) FROM migration_lab.legacy_synapse.dbo_FactOrderLines
UNION ALL SELECT 'Order lines','Unity Catalog (silver)', count(*) FROM migration_lab.silver.order_lines;
