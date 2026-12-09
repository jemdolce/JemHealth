# Data quality

**Purpose:** show what the data pipeline did to the raw extract (what it refused, fixed or merged) so a reader can judge how far to trust the other pages.

![Data quality dashboard](../screenshots/dashboards/data-quality.png)

**Audience:** the data team, and anyone asked "can I trust this number?". The page supports whether the volume and kind of problems is acceptable, and which source tables need attention upstream.

## The questions it answers

| # | Question | Where on the page |
|---|---|---|
| 1 | How many problems were found, and by how many rules? | Tiles: issues logged, rules that fired |
| 2 | What did the pipeline do about them? | Problems found, by check |
| 3 | Which tables had the most problems? | Issues by table |
| 4 | Exactly which rules fired? | Problems found, by check (table) |
| 5 | Do the rules work on known errors? | Tiles: 56 of 56 planted defects found, 22 of 22 tests passing |

## Visual by visual

| Visual | Why this type |
|---|---|
| **Tiles** | Four headline numbers: 258 issues, 19 of 28 rules fired, 22 of 22 tests, 56 of 56 defects |
| **Column chart by action** | Four categories, sorted largest first, with labels |
| **Bar chart by table** | Seven table names read better on a horizontal axis |
| **Two rule tables** | The audit trail: problems found by check, and checks that found nothing, each with table, rule, action and count |
| **Rows received vs kept** | Reconciliation, one row per table |

## What the page says

- 258 issues from 19 rules: REJECT 213, CLEANSE 35, DEDUPE 5, EXCLUDE 5.
- By table: appointments 79, diagnoses 70, encounters 44, vitals 43, patients 13, lab_results 5, patient_conditions 4.
- 195 of the 258 are PARENT_REJECTED: when a patient or encounter is refused, the rows that depend on it are refused too, so nothing is left without a parent. That is why the child tables lead.
- 9 of the 28 catalogue rules found nothing. They sit ready for a future extract.

## Why this data

The page reads the logbook views (`dq_rule_status`, `etl_reconciliation`, `etl_run_history`, `qa_summary` and `dq_issue_summary`), not row-level details, so no patient identifiers appear. The "56 of 56" and "22 of 22" figures come from the database through `rpt.qa_summary`, not typed text, so they change when the data does. The full rebuild story is in [../data-quality.md](../data-quality.md).

## How the numbers were checked

Totals, counts by action and by table, and the 195 PARENT_REJECTED rows were recomputed from `rpt.dq_issue_summary`. The proof figures use the same matching rule as test T04, so the page and the test cannot disagree.

## Limits

A rule that never fires does not appear among the 19, so 9 of 28 rules found nothing. Counts are of log rows, not distinct records (one record can break more than one rule). Planted defects validate the rules against the seeded scenarios, not that the data has no other problems.
