# Migration validation checklist

Applied to each migrated table. Checks 1–5 are automated in `notebooks/05_validation.sql`.

| # | Check | How | Pass rule | Automated check |
|---|---|---|---|---|
| 1 | Row count | `count(*)` source vs target | Equal, or difference explained (e.g. documented dedup) | `orders_row_count` |
| 2 | Distinct business keys | `count(DISTINCT key)` | Equal | `customer_distinct_keys` |
| 3 | Duplicate keys in target | `GROUP BY key HAVING count(*) > 1` | 0 | `customer_duplicate_keys_in_target` |
| 4 | Measure totals | `sum()` of every money/quantity column | Within agreed tolerance | `orders_total_price_sum`, `orderlines_net_amount_sum` |
| 5 | Referential integrity | anti-join fact → dim | 0 orphans | `orphan_orders_without_customer` |
| 6 | Nulls in mandatory columns | `count_if(col IS NULL)` | 0 | – |
| 7 | Allowed values | `GROUP BY col` compared to the agreed list | No unexpected values | enforced by `CHECK` in silver |
| 8 | Data types / precision | `DESCRIBE TABLE` vs mapping sheet | Matches mapping | – |
| 9 | Min/max dates | `min()`, `max()` on date columns | Same range as source | – |
| 10 | Sample row comparison | 20 random keys, every column side by side | Identical after documented transforms | – |
| 11 | Report-level reconciliation | Run the same business report on both systems | Identical numbers | – |
| 12 | Security | Test as each persona (or review grants, masks, filters) | Matches access matrix | notebook 06 |
| 13 | Freshness | Job finished before SLA | On time for N consecutive days | job run history |

**Notes**
- Agree tolerances (e.g. ±0.01 per row, ±$1 per total) with the business **before** testing, not after you find a difference.
- Every run's results are stored in a table to show stability over the parallel-run period.
- Common Synapse → Databricks differences to test for: `CHAR` padding and trailing spaces, case-sensitive string comparisons, `DATETIME` vs `TIMESTAMP` time zones, integer division, `NULL` handling in string concatenation, and `TOP` vs `LIMIT`.
