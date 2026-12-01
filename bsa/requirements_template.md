# Migration requirements template

One per subject area. Populated for the Sales subject area.

## 1. Context
| Field | Example |
|---|---|
| Subject area | Sales orders |
| Business owner | Head of Sales Ops |
| Technical owner | Data Engineering lead |
| Source system | Azure Synapse dedicated SQL pool `SalesDW`, schema `dbo` |
| Target | Unity Catalog `migration_lab` → `bronze` / `silver` / `gold` |
| Migration approach | Lift-and-improve (rename to standards, fix known DQ issues) vs lift-and-shift (1:1) |

## 2. In-scope objects
List tables, views, stored procedures, pipelines, reports. See the *Inventory* tab in `source_to_target_mapping.xlsx`.

## 3. Business requirements
| ID | Requirement | Acceptance criteria | Priority |
|---|---|---|---|
| BR-01 | Monthly revenue by region must match Synapse. | Gold aggregate equals Synapse report within $1 for every month/region. | Must |
| BR-02 | Duplicate customers must be removed. | 0 duplicate `customer_id` in silver; removed rows logged. | Must |
| BR-03 | Customer account balance visible only to Finance. | Non-finance users see NULL (column mask). | Must |
| BR-04 | Business users can ask questions in plain English. | Genie space answers the 10 agreed test questions correctly. | Should |
| BR-05 | Lineage from report back to source is available. | UC lineage graph shows gold → silver → bronze → source. | Should |

## 4. Non-functional requirements
| ID | Area | Requirement |
|---|---|---|
| NFR-01 | Freshness | Gold refreshed daily by 06:00 local time. |
| NFR-02 | Performance | Dashboard tiles load in < 5 s on the shared SQL warehouse. |
| NFR-03 | Security | Access only via groups; no direct user grants. PII columns tagged. |
| NFR-04 | Audit | Each run writes reconciliation results to `audit.validation_results`. |
| NFR-05 | Recoverability | Delta time travel retained for 7 days; restore tested. |
| NFR-06 | Cost | Job runs on serverless; warehouse auto-stops after 10 min idle. |

## 5. Reports and consumers
| Report / consumer | Current source (Synapse object) | New source (UC object) | Change for user? |
|---|---|---|---|
| Sales Power BI dashboard | `dbo.vw_MonthlySales` | `gold.agg_monthly_sales_by_region` | Repoint dataset; field names change to snake_case |

## 6. Assumptions, risks, open questions
- **Assumption:** historical data is migrated once; increments flow via the daily job.
- **Risk:** stored procedures with complex T-SQL may need rewriting in Spark SQL/Python. Each needs an estimate.
- **Risk:** rounding differences (DECIMAL handling) can cause small reconciliation mismatches. Agree tolerances up front.
- **Open question:** parallel run period. How long do Synapse and Databricks run side by side before cut-over?

## 7. Sign-off
| Role | Name | Date | Decision |
|---|---|---|---|
| Business owner | | | |
| Data owner | | | |
| QA / BSA | | | |
