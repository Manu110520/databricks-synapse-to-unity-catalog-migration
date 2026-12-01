# Synapse ↔ Databricks glossary

| Azure Synapse term | Databricks / Unity Catalog term | Notes |
|---|---|---|
| Synapse workspace | Databricks workspace | UC metastore can span many workspaces in a region |
| Dedicated SQL pool | SQL warehouse (serverless or pro) | Warehouse is compute only; data lives in Delta tables |
| Serverless SQL pool | Serverless SQL warehouse / `read_files()` | Querying files directly |
| Apache Spark pool | Compute (all-purpose / job / serverless) | |
| Database | Catalog | `catalog.schema.table` |
| Schema (`dbo`) | Schema | |
| Table (columnstore) | Delta table (managed) | Open format: Parquet + transaction log |
| External table (PolyBase) | External table / Volume | Governed through external locations + storage credentials |
| `DISTRIBUTION = HASH/ROUND_ROBIN/REPLICATE` | Not needed; use liquid clustering (`CLUSTER BY`) | |
| Clustered columnstore index | Delta + Parquet columnar storage | |
| Partitioning | Liquid clustering (preferred) or partitioning | |
| Statistics (`CREATE STATISTICS`) | `ANALYZE TABLE`, predictive optimization | |
| `CETAS` / `COPY INTO` | `COPY INTO`, Auto Loader, `CREATE TABLE AS SELECT` | |
| Stored procedure (T-SQL) | SQL / Python notebook, SQL stored procedure, or Lakeflow pipeline | Usually needs re-writing |
| Synapse Pipelines / ADF | Lakeflow Jobs (orchestration), Lakeflow Connect (ingestion) | ADF can also keep orchestrating Databricks |
| Mapping data flows | Lakeflow Declarative Pipelines / notebooks | |
| Linked service | Connection / external location / secret scope | |
| Integration runtime | Compute (serverless or classic) | |
| SQL login / database user | User, group or service principal (from Entra ID) | Managed at account level |
| Database role | Group | Grant to groups, not users |
| `GRANT SELECT ON …` | `GRANT SELECT ON …` (+ `USE CATALOG`, `USE SCHEMA`) | Privileges inherit downward |
| Dynamic Data Masking | Column mask (SQL UDF) | |
| Row-Level Security | Row filter (SQL UDF) | |
| Microsoft Purview (catalog, lineage) | Unity Catalog Catalog Explorer, lineage, tags | Built-in, automatic lineage |
| Workload management / resource classes | Warehouse sizing, scaling, query queues | |
| Pause/resume pool | Auto-stop | |
| Power BI DirectQuery to Synapse | Power BI connector to SQL warehouse | Or AI/BI dashboards |
| — | Medallion architecture | Bronze (raw) → Silver (clean) → Gold (business) |
| — | Delta Lake | ACID transactions, time travel, schema enforcement on files |
| — | Time travel | `VERSION AS OF`, `RESTORE` |
| — | Genie | Natural-language Q&A on governed tables |
| — | `hive_metastore` | The legacy, pre-UC metastore. "UC migration" often also means moving off this |

**Other terms**
- **Lakehouse:** data lake storage + warehouse features (transactions, SQL, governance).
- **Metastore:** the top-level UC container, one per region, holding catalogs.
- **Managed vs external table:** managed = UC controls the storage and lifecycle; external = you point at a path you manage.
- **Service principal:** a non-human identity that jobs run as.
- **DBU:** Databricks Unit, the billing measure for compute.
- **System tables:** `system.*` catalog with audit logs, billing, lineage you can query in SQL.
