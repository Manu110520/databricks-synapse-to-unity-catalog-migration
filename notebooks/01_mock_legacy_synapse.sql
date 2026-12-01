-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 01 · Mock legacy Synapse warehouse
-- MAGIC Recreates a typical Synapse star schema (`Dim*` / `Fact*` tables, PascalCase columns, surrogate keys) with known data quality issues.
-- MAGIC This is the source side of the source-to-target mapping.
-- MAGIC
-- MAGIC Reference Synapse DDL (T-SQL, not executed):
-- MAGIC ```sql
-- MAGIC CREATE TABLE dbo.FactOrders (
-- MAGIC   OrderKey BIGINT NOT NULL, CustomerKey INT NOT NULL, OrderDateKey INT,
-- MAGIC   OrderStatus CHAR(1), TotalPrice DECIMAL(18,2), OrderPriority VARCHAR(15)
-- MAGIC )
-- MAGIC WITH ( DISTRIBUTION = HASH(CustomerKey), CLUSTERED COLUMNSTORE INDEX );
-- MAGIC ```
-- MAGIC Delta Lake has no DISTRIBUTION or index clause; liquid clustering (`CLUSTER BY`) is used instead.

-- COMMAND ----------

USE CATALOG migration_lab;
USE SCHEMA legacy_synapse;

-- COMMAND ----------

CREATE OR REPLACE TABLE dbo_DimRegion AS
SELECT r_regionkey AS RegionKey, r_name AS RegionName FROM samples.tpch.region;

CREATE OR REPLACE TABLE dbo_DimNation AS
SELECT n_nationkey AS NationKey, n_name AS NationName, n_regionkey AS RegionKey FROM samples.tpch.nation;

-- COMMAND ----------

-- Customers, with injected data quality issues:
--   * ~0.5% duplicate rows (re-loaded records)
--   * some blank market segments
--   * phone numbers with inconsistent formatting
CREATE OR REPLACE TABLE dbo_DimCustomer AS
WITH base AS (
  SELECT c_custkey   AS CustomerKey,
         c_name      AS CustomerName,
         c_address   AS Address,
         c_nationkey AS NationKey,
         CASE WHEN c_custkey % 7 = 0 THEN replace(c_phone, '-', ' ') ELSE c_phone END AS Phone,
         c_acctbal   AS AccountBalance,
         CASE WHEN c_custkey % 50 = 0 THEN '' ELSE c_mktsegment END AS MarketSegment,
         current_timestamp() AS ModifiedDate
  FROM samples.tpch.customer
)
SELECT * FROM base
UNION ALL
SELECT * FROM base WHERE CustomerKey % 200 = 0;   -- duplicates

-- COMMAND ----------

CREATE OR REPLACE TABLE dbo_FactOrders AS
SELECT o_orderkey                                  AS OrderKey,
       o_custkey                                   AS CustomerKey,
       CAST(date_format(o_orderdate, 'yyyyMMdd') AS INT) AS OrderDateKey,   -- Synapse-style integer date key
       o_orderstatus                               AS OrderStatus,           -- F / O / P codes
       CAST(o_totalprice AS DECIMAL(18,2))         AS TotalPrice,
       o_orderpriority                             AS OrderPriority,
       o_clerk                                     AS Clerk
FROM samples.tpch.orders;

-- COMMAND ----------

CREATE OR REPLACE TABLE dbo_FactOrderLines AS
SELECT l_orderkey      AS OrderKey,
       l_linenumber    AS LineNumber,
       l_partkey       AS PartKey,
       l_quantity      AS Quantity,
       l_extendedprice AS ExtendedPrice,
       l_discount      AS Discount,
       l_tax           AS Tax,
       l_returnflag    AS ReturnFlag,
       l_shipdate      AS ShipDate
FROM samples.tpch.lineitem
WHERE l_orderkey % 10 = 0;      -- 10% sample to limit compute

-- COMMAND ----------

-- Source inventory
SELECT table_name, comment
FROM migration_lab.information_schema.tables
WHERE table_schema = 'legacy_synapse';

-- COMMAND ----------

SELECT 'dbo_DimCustomer' AS tbl, count(*) AS row_count FROM dbo_DimCustomer
UNION ALL SELECT 'dbo_FactOrders',     count(*) FROM dbo_FactOrders
UNION ALL SELECT 'dbo_FactOrderLines', count(*) FROM dbo_FactOrderLines
UNION ALL SELECT 'dbo_DimNation',      count(*) FROM dbo_DimNation
UNION ALL SELECT 'dbo_DimRegion',      count(*) FROM dbo_DimRegion;
