# Sales & Migration Health dashboard

A two-page Databricks AI/BI dashboard built on the gold and audit tables.

| Page | Audience | Content |
|---|---|---|
| Sales overview | Business users | Revenue, orders, customers and average order value KPIs; monthly revenue by region; revenue by segment; orders by status and priority; top 10 customers; year-over-year growth; region, segment and date filters |
| Migration health | Project team, sponsors | Checks passing / failing; reconciliation table (source vs target); legacy vs migrated row counts; check results over time |

## Datasets

All queries are in [`dashboard_datasets.sql`](dashboard_datasets.sql).

| Dataset | Source | Used for |
|---|---|---|
| `ds_orders` | `gold.fact_orders`, `gold.dim_customer` | KPI counters, status and priority charts, page filters |
| `ds_monthly_sales` | `gold.agg_monthly_sales_by_region` | Revenue trend, segment breakdown |
| `ds_yearly_growth` | `gold.agg_monthly_sales_by_region` | Year-over-year table |
| `ds_top_customers` | `gold.fact_orders`, `gold.v_customer_public` | Top 10 customers |
| `ds_validation_latest` | `audit.validation_results` | Latest result per reconciliation check |
| `ds_validation_history` | `audit.validation_results` | Pass / fail over time |
| `ds_row_counts` | `legacy_synapse.*`, `silver.*` | Legacy vs migrated row counts |

## Build

1. Run notebooks `00`–`05` (and the cleanup cell at the end of `06`, if `06` was run).
2. In Databricks: **Dashboards → Create dashboard → Data → Create from SQL**.
3. Add each block from `dashboard_datasets.sql` as a dataset, named as in the table above.
4. Build the two pages on the Canvas using the layout described above.

## Notes

- 1998 is a partial year in the TPC-H sample, so year-over-year growth for 1998 is negative. This is a property of the data, not a migration issue.
- The top customers widget reads from `v_customer_public`, so the confidential `account_balance` column is never exposed.
