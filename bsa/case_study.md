# Case study: "Riverbend Wholesale" Sales wave migration

Fictional scenario used to frame the business analysis for this project: stakeholder interviews, requirements, mapping decisions, security design, report migration and status reporting.

---

## 1. Scenario and stakeholder interviews

Riverbend Wholesale runs its sales reporting on an **Azure Synapse dedicated SQL pool** called `SalesDW`. It costs a lot to keep running, nightly loads sometimes miss the 7 AM deadline, and nobody can say where some numbers come from. The company has chosen **Azure Databricks with Unity Catalog**. Wave 1 is the **Sales subject area**: customers, nations/regions, orders and order lines, plus the Sales Power BI report. The BSA owns requirements, mapping, validation and sign-off.

**Interview notes: Maria, Head of Sales Operations (business owner)**
> "The Monday sales pack is everything. Regional managers look at monthly revenue by region and segment. If the numbers move by even a little, I get calls. We have duplicate customers in the old system, everyone knows, we just live with it. Some customers have no segment and show as blank, which is ugly. I'd love to just ask questions without waiting for the BI team. Go-live can't be in the last week of the quarter."

**Interview notes: Tom, Finance Controller**
> "Month-end close uses order line net amounts. Those have to match to the cent or I'm not signing anything. Account balances are confidential; only Finance should see them, which is how it works today with masking. I need to be able to show auditors who accessed what."

**Interview notes: Priya, Data Engineering Lead**
> "We have about 40 tables in the Sales schema, 12 stored procs and 3 Synapse pipelines. The nightly load proc `usp_LoadOrders` is 900 lines of T-SQL with cursors, so we'll rewrite it rather than convert it. We want snake_case column names and proper dates instead of int date keys. We'd like to run both systems in parallel for 2 weeks."

**Interview notes: Sam, BI Developer (Power BI)**
> "The Sales report has 14 visuals on one dataset in DirectQuery mode against `dbo.vw_MonthlySales`. If column names change, every visual breaks and I have to rebuild. Row-level security in Power BI is by region; regional managers only see their region. Refresh is 6:30 AM."

### Stakeholder analysis
| Stakeholder | Needs | Concerns | Sign-off criteria |
|---|---|---|---|
| Maria | Monday pack, revenue by region/segment | Numbers change, go-live at quarter end | Parallel-run pack matches for 2 consecutive Mondays |
| Tom | Net amounts exact, balances confidential, audit trail | Month-end breaks, data exposure | Penny-level reconciliation of a closed month; access review passed |
| Priya | Clean modern design, rewrite not convert | Scope creep, unclear rules | Mapping signed off before build; clear DQ rules |
| Sam | Stable field names, RLS by region, 6:30 refresh | Rebuilding 14 visuals | Repointed report shows identical numbers; RLS tested per region |

### Requirements
| ID | Requirement | Acceptance criteria |
|---|---|---|
| BR-01 | Monthly revenue by region and segment matches Synapse | For the last 24 months, every region×segment×month total equals Synapse within $1 |
| BR-02 | Order line net amount matches Synapse for month-end | Monthly sum of net amount equals Synapse to the cent (tolerance 0.00) for the last 3 closed months |
| BR-03 | Duplicate customers removed | 0 duplicate customer IDs in silver; list of removed records reviewed by Sales Ops |
| BR-04 | Blank segments displayed as "UNKNOWN" | No blank segment values in gold; count of UNKNOWN reported |
| BR-05 | Account balance visible only to Finance | Non-Finance test user sees NULL; Finance test user sees value |
| BR-06 | Regional managers see only their region | Test user per region sees only that region's rows |
| NFR-01 | Gold refreshed by 06:00 daily | Job completion before 06:00 on 10 consecutive business days |
| NFR-02 | Access auditable | Query of audit logs shows who read `dim_customer` in a given week |
| NFR-03 | Lineage available report → source | Lineage graph for each gold table reaches the source |
| NFR-04 | Go-live outside quarter-end | Cut-over date not in final 10 business days of a quarter |

### Follow-up questions
- *Maria:* Which exact report pages are in the Monday pack? What's an acceptable difference, if any? Who decides which duplicate customer record wins? Should "UNKNOWN" be shown or should those customers be fixed at source? Who else consumes the pack?
- *Tom:* Is "to the cent" per line, per month or per account? Which months should we reconcile? Who besides Finance currently sees balances, e.g. support? What audit reports do auditors request today? Any regulatory retention rules?
- *Priya:* Can you share the list of 40 tables and 12 procs with row counts and last-used dates? Which tables are actually used by reports? What's the target naming standard? How will historical data be loaded vs daily increments? What's the rollback plan?
- *Sam:* Can the report move from DirectQuery to the Databricks SQL warehouse connector? Would a view with the old column names avoid the rebuild? How is regional RLS defined today, and where does the user-to-region list live? Who tests each visual? What's the acceptable refresh time?

### Stakeholder conflicts
- Priya wants snake_case names; Sam's report breaks if names change. *Option:* keep snake_case in silver/gold, add a compatibility view with the old names for the report during transition.
- Silver rounds net amount per line; Tom needs cents to match. *Must be decided by Tom.*
- Maria wants self-service (Genie); Tom wants balances locked down. Genie must respect UC masks, which it does, but this must be tested.
- RLS today is in Power BI; in UC it could be row filters. Decide where it lives so it isn't done twice inconsistently.

---

## 2. Mapping `dbo.FactOrderLines`

| Source column | Type | Target column (silver.order_lines) | Type | Rule | DQ rule | Notes |
|---|---|---|---|---|---|---|
| OrderKey | BIGINT | order_id | BIGINT | Rename | Not null; must exist in orders | Part of PK |
| LineNumber | INT | line_number | INT | Rename | Not null; OrderKey+LineNumber unique | Part of PK |
| PartKey | BIGINT | part_id | BIGINT | Rename | Not null | Part dimension not in wave 1, record as dependency |
| Quantity | DECIMAL | quantity | DECIMAL(18,2) | Direct | > 0 | |
| ExtendedPrice | DECIMAL(18,2) | extended_price | DECIMAL(18,2) | Direct | ≥ 0 | |
| Discount | DECIMAL(18,2) | discount | DECIMAL(18,2) | Direct | Between 0 and 0.10 (per profile) | Fraction, not percent; confirm with Finance |
| Tax | DECIMAL(18,2) | tax | DECIMAL(18,2) | Direct | Between 0 and 0.08 | |
| ReturnFlag | CHAR(1) | is_returned | BOOLEAN | `ReturnFlag = 'R'` → true | Values only R/A/N | **Open question:** what do A and N mean? Converting to boolean loses A vs N, so confirm nobody reports on it |
| ShipDate | DATE | ship_date | DATE | Direct | Not null; ≥ order date | |
| *(derived)* | — | net_amount | DECIMAL(18,2) | `ExtendedPrice * (1 - Discount)` rounded to 2 dp | Monthly sum matches source | **Rounding rule must be agreed with Finance (Tom)** |

Items flagged for decision: ReturnFlag information loss, the net amount rounding rule, the missing Part dimension, and the 10% sample used in this project (scope note).

---

## 3. Current security model

Synapse `SalesDW` security today:
- Database role `db_SalesReader`: SELECT on all `dbo` tables and views. Members: Sales Ops, regional managers, BI team.
- Database role `db_FinanceReader`: SELECT on all `dbo`; unmasked access to `AccountBalance`.
- Database role `db_ETL`: INSERT/UPDATE/DELETE on `dbo`, EXECUTE on procs. Member: ETL service account.
- **Dynamic Data Masking** on `DimCustomer.AccountBalance` (default mask) and `DimCustomer.Phone` (partial mask `xxx-xxx-1234`).
- **Row-Level Security** is in Power BI (by region), not in Synapse.
- Two named individuals have `db_owner` "temporarily" since 2023.

### Access matrix
| Synapse | Unity Catalog equivalent | Grants | Notes |
|---|---|---|---|
| db_SalesReader | group `sales_readers` | USE CATALOG; USE SCHEMA + SELECT on `gold` | Not silver/bronze; principle of least privilege |
| db_FinanceReader | group `finance_readers` | as above + member of `finance` (unmasks balance) | |
| db_ETL | service principal `sp_sales_etl` | MODIFY + SELECT on bronze/silver/gold; runs the Job | No human members |
| DDM AccountBalance | column mask `mask_balance` | shows value only to `finance` | |
| DDM Phone partial | column mask showing last 4 digits | | Rule to be agreed |
| Power BI RLS | either keep in Power BI or UC row filter on region | | Decide one place; recommend UC so Genie/SQL users are also filtered |
| db_owner individuals | **not migrated** | | Raise as audit finding; owners should be groups |

---

## 4. Report migration checklist
- Inventory: 14 visuals, 1 dataset, source `dbo.vw_MonthlySales`, DirectQuery, 06:30 refresh.
- Target: `gold.agg_monthly_sales_by_region` via Databricks SQL warehouse connector.
- Field mapping: old name → new name for every field used; or compatibility view `gold.vw_monthly_sales_compat` with old names.
- Filters, slicers and measures re-checked (DAX measures referencing renamed columns).
- RLS: decision recorded; tested with one user per region.
- Performance: each page loads < 5 s on the warehouse; warehouse size and auto-stop agreed.
- Refresh/freshness: gold ready by 06:00 before 06:30 refresh.
- Parallel run: both reports side by side for 2 Mondays; differences logged.
- Sign-off: Maria (business), Sam (technical).
- Rollback: old report kept and unpublished, not deleted, for 30 days.

---

## 5. Steering committee status

**Sales wave · Status: Amber**
- **Progress:** 5 of 5 core tables migrated to gold. Job runs nightly in 18 min. Dashboard and Genie space built.
- **Validation:** 5 of 6 reconciliation checks pass. Order line net amount differs by $X across N lines because of per-line rounding.
- **Decision needed (Finance, by Fri):** round per line (matches invoices) or sum unrounded (matches Synapse)?
- **Risks:** Power BI field renames (mitigation: compatibility view); two legacy `db_owner` accounts (raised with Security).
- **Next 2 weeks:** parallel run starts Mon; UAT with Sales Ops and Finance; cut-over planned for the 2nd week of next month (outside quarter-end).
