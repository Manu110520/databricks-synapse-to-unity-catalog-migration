# UAT, access matrix, cut-over and RAID templates

Each template includes one worked example row.

---

## 1. Defect / finding log

| Field | Example |
|---|---|
| ID | DEF-001 |
| Title | Order line net amount total differs from Synapse |
| Found in | Validation check `orderlines_net_amount_sum`, run of <date> |
| Expected | Silver total equals Synapse total to the cent |
| Actual | Differs by $X; N of M lines affected |
| Root cause | Silver rounds each line to 2 dp before summing; Synapse sums unrounded values |
| Impact | Finance month-end reconciliation; potential audit query |
| Severity | High (blocks Finance sign-off) |
| Options | (a) store unrounded net amount in silver, round only in reports; (b) keep per-line rounding and document as accepted difference |
| Recommendation | (a): matches source behaviour and preserves precision |
| Decision owner | Finance Controller |
| Status | Open, awaiting decision |

---

## 2. UAT test cases

| ID | Requirement | Pre-conditions | Steps | Expected result | Actual | Pass/Fail | Tester | Date |
|---|---|---|---|---|---|---|---|---|
| UAT-01 | BR-01 | Job ran successfully today | Run Monthly Sales report for Mar 1997 in both Synapse and Databricks; compare each region × segment | All values equal within $1 | | | Sales Ops | |
| UAT-02 | | | | | | | | |
| UAT-03 | | | | | | | | |
| UAT-04 | | | | | | | | |
| UAT-05 | | | | | | | | |

Each test case traces to a requirement, has a clear expected result, and can be executed independently by a business tester.

---

## 3. Access matrix

| Persona / group | Synapse today (role, masks) | UC group | Catalog / schema / object | Privileges | Mask / row filter | Approved by |
|---|---|---|---|---|---|---|
| Sales analyst | db_SalesReader; balance masked | sales_readers | migration_lab.gold | USE CATALOG, USE SCHEMA, SELECT | mask_balance applies | Sales Ops head |
| Finance | | | | | | |
| Regional manager | | | | | | |
| ETL service | | | | | | |
| BI developer | | | | | | |
| Data engineer | | | | | | |

---

## 4. Cut-over checklist

| # | When | Task | Owner | Done |
|---|---|---|---|---|
| 1 | T-10 days | Parallel run complete; all validation checks PASS or accepted | BSA | |
| 2 | T-7 | UAT signed off by business owner and Finance | BSA | |
| 3 | T-7 | Access groups populated and access review done | Security | |
| 4 | T-5 | Power BI report repointed in test workspace and verified | BI | |
| 5 | T-3 | Communication to users: date, what changes, where to get help | BSA / PM | |
| 6 | T-1 | Final Synapse load; freeze changes to Synapse | Data Eng | |
| 7 | T-0 | Final incremental load to Databricks; run validation | Data Eng / BSA | |
| 8 | T-0 | Publish repointed report; disable old refresh | BI | |
| 9 | T-0 | Go / No-go call with criteria: all checks pass, sign-offs present | PM | |
| 10 | T+1 | Hypercare: monitor job, answer user questions daily | All | |
| 11 | T+30 | Decommission Synapse objects after agreed retention | Data Eng | |
| — | — | **Rollback plan:** re-enable Synapse refresh and old report; criteria and owner named | PM | |

---

## 5. RAID log (Risks, Assumptions, Issues, Dependencies)

| ID | Type | Description | Impact | Likelihood | Mitigation / action | Owner | Status |
|---|---|---|---|---|---|---|---|
| R-01 | Risk | Power BI visuals break due to column renames | High | High | Compatibility view with old names during transition | BI | Open |
| A-01 | Assumption | Historical data loaded once; daily increments thereafter | | | Confirm with Data Eng | BSA | Open |
| I-01 | Issue | Net amount rounding difference (DEF-001) | High | — | Finance decision needed | Finance | Open |
| D-01 | Dependency | Entra ID groups created and synced to Databricks | High | — | Request raised with IAM team | Security | Open |
