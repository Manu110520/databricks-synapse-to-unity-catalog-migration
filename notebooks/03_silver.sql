-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 03 · Silver: clean, conform, rename
-- MAGIC Applies the business rules from the source-to-target mapping:
-- MAGIC - snake_case column names (Databricks convention) instead of Synapse PascalCase
-- MAGIC - deduplicate customers
-- MAGIC - standardise phone format, replace blank segments with `UNKNOWN`
-- MAGIC - decode status codes, convert integer date keys to real `DATE`s
-- MAGIC - enforce data quality with `CHECK` constraints

-- COMMAND ----------

USE CATALOG migration_lab;
USE SCHEMA silver;

-- COMMAND ----------

CREATE OR REPLACE TABLE customer
CLUSTER BY (customer_id)                              -- liquid clustering replaces HASH distribution / indexes
COMMENT 'Deduplicated customers. Source: legacy dbo.DimCustomer'
AS
SELECT customer_id, customer_name, address, nation_id, phone, account_balance, market_segment
FROM (
  SELECT CustomerKey                                  AS customer_id,
         trim(CustomerName)                           AS customer_name,
         Address                                      AS address,
         NationKey                                    AS nation_id,
         regexp_replace(Phone, '[^0-9]', '')          AS phone,
         CAST(AccountBalance AS DECIMAL(18,2))        AS account_balance,
         coalesce(nullif(trim(MarketSegment), ''), 'UNKNOWN') AS market_segment,
         row_number() OVER (PARTITION BY CustomerKey ORDER BY _ingested_at DESC) AS rn
  FROM bronze.dimcustomer
)
WHERE rn = 1;

ALTER TABLE customer ALTER COLUMN customer_id SET NOT NULL;
ALTER TABLE customer ADD CONSTRAINT valid_segment CHECK (market_segment IN ('AUTOMOBILE','BUILDING','FURNITURE','HOUSEHOLD','MACHINERY','UNKNOWN'));

-- COMMAND ----------

CREATE OR REPLACE TABLE geography
COMMENT 'Nation joined to region. Source: dbo.DimNation + dbo.DimRegion'
AS
SELECT n.NationKey AS nation_id, initcap(n.NationName) AS nation_name,
       r.RegionKey AS region_id, initcap(r.RegionName) AS region_name
FROM bronze.dimnation n
JOIN bronze.dimregion r ON n.RegionKey = r.RegionKey;

-- COMMAND ----------

CREATE OR REPLACE TABLE orders
CLUSTER BY (order_date)
COMMENT 'Orders with decoded status and real dates. Source: dbo.FactOrders'
AS
SELECT OrderKey                                           AS order_id,
       CustomerKey                                        AS customer_id,
       to_date(CAST(OrderDateKey AS STRING), 'yyyyMMdd')   AS order_date,
       CASE OrderStatus WHEN 'F' THEN 'Fulfilled' WHEN 'O' THEN 'Open' WHEN 'P' THEN 'Partial' ELSE 'Unknown' END AS order_status,
       TotalPrice                                         AS total_price,
       substring(OrderPriority, 3)                        AS order_priority,   -- '1-URGENT' -> 'URGENT'
       Clerk                                              AS clerk
FROM bronze.factorders;

ALTER TABLE orders ADD CONSTRAINT positive_price CHECK (total_price >= 0);

-- COMMAND ----------

CREATE OR REPLACE TABLE order_lines
COMMENT 'Order lines with net amount. Source: dbo.FactOrderLines'
AS
SELECT OrderKey AS order_id, LineNumber AS line_number, PartKey AS part_id,
       Quantity AS quantity, ExtendedPrice AS extended_price, Discount AS discount, Tax AS tax,
       CAST(ExtendedPrice * (1 - Discount) AS DECIMAL(18,2)) AS net_amount,
       ReturnFlag = 'R' AS is_returned,
       ShipDate AS ship_date
FROM bronze.factorderlines;

-- COMMAND ----------

-- Constraint test (expected to fail):
-- INSERT INTO orders VALUES (-1, 1, current_date(), 'Open', -50.00, 'URGENT', 'test');

-- COMMAND ----------

-- Delta table history
DESCRIBE HISTORY customer;
