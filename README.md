# databricks-synapse-to-unity-catalog-migrationSynapse → Databricks Unity Catalog: migration lab with an AI/BI dashboard
A hands-on practice project that simulates migrating a sales data warehouse from Azure Synapse to Databricks with Unity Catalog, then proves the migration with a two-page AI/BI dashboard: one page for business KPIs, one for migration health.

Built on Databricks Free Edition using only the synthetic samples.tpch dataset. No real company data.

Sales overview

Why I built this
I'm preparing to work as a Business Systems Analyst on a Synapse to Unity Catalog migration. I wanted to understand the platform end to end, not just on paper: how legacy tables map to a lakehouse, how you prove nothing was lost, and what the business sees at the end.

Architecture
 Legacy "Synapse" warehouse (mock)          Databricks + Unity Catalog
 ┌──────────────────────────┐   export   ┌────────┐   ┌────────┐   ┌──────────┐   ┌──────────────────────┐
 │ dbo_DimCustomer          │──Parquet──▶│ Bronze │──▶│ Silver │──▶│   Gold   │──▶│ AI/BI dashboard      │
 │ dbo_DimNation/Region     │  (Volume)  │  raw   │   │ clean, │   │ facts,   │   │  • Sales overview    │
 │ dbo_FactOrders           │            │ + load │   │ typed, │   │ dims,    │   │  • Migration health  │
 │ dbo_FactOrderLines       │            │ meta   │   │ dedup  │   │ aggs     │   └──────────────────────┘
 └──────────────────────────┘            └────────┘   └────────┘   └──────────┘
                │                                                        ▲
                └──────────── audit.validation_results ─────────────────┘
                     (row counts, sums, orphans, duplicates: PASS / FAIL)

 Governed by Unity Catalog: grants · column masks · row filters · tags · automatic lineage
The dashboard
Page	For	What's on it
Sales overview	Business users	Revenue, orders, customers, average order value · monthly revenue by region · revenue by segment · orders by status and priority · top 10 customers · year-over-year growth · region, segment and date filters
Migration health	Project team, sponsors	Checks passing / failing · reconciliation table (source vs target, colour-coded) · legacy vs migrated row counts · check results over time
Migration health

More screenshots
Filter in action Lineage graph

What's in this repo
Path	What it is
notebooks/00–06	The migration: Unity Catalog setup, mock Synapse, bronze, silver, gold, validation, governance
dashboard/dashboard_datasets.sql	The 7 SQL datasets behind the dashboard
dashboard/BUILD_GUIDE.md	Click-by-click guide to rebuild the dashboard
dashboard/sales_migration_health.lvdash.json	Exported dashboard: import it into any Databricks workspace
bsa/	Analyst artefacts: source-to-target mapping, requirements, validation checklist, UAT and cutover templates, glossary
Skills shown
Unity Catalog: three-level namespace, volumes, grants, column masking, row filters, tags, lineage
Medallion architecture: bronze / silver / gold with Delta Lake, constraints and liquid clustering
SQL: joins, CTEs, window functions (LAG, ROW_NUMBER, QUALIFY), aggregation
Data validation: source-to-target reconciliation with tolerance rules, tracked over time
BI design: KPI-first layout, cross-dataset filters, conditional formatting, separate audiences per page
Business analysis: mapping Synapse concepts (dedicated pools, RLS, dynamic data masking, Purview) to their Databricks equivalents
Things I learned
Validation deserves its own dashboard page. Business users will only trust the new platform if they can see the numbers match the old one.
Metadata quality pays off. Column comments added in the gold layer show up in Catalog Explorer and make Genie's answers noticeably better.
Lineage for free. Unity Catalog traced every chart back to the legacy tables without anyone documenting it.
Read the data, not just the schema. The year-over-year table shows a drop in 1998, which turns out to be a partial year in the source, not a real decline.
Run it yourself
Sign up for Databricks Free Edition.
Import notebooks/ and run 00 → 05 on serverless compute.
Dashboards → Create → Import dashboard from file → pick dashboard/sales_migration_health.lvdash.json. Or build it from scratch with dashboard/BUILD_GUIDE.md.
Data: TPC-H benchmark sample shipped with Databricks (synthetic). This is a personal learning project and is not affiliated with any employer or client.
