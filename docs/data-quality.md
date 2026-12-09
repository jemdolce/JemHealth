# Data quality and planted defects

Real hospital extracts contain errors. The pipeline is built to **catch, log and explain** every problem instead of crashing or silently dropping data. This document covers how the rules work and the 56 planted defects that validate them.

## The approach

1. **Land as text.** Staging columns are all `NVARCHAR`, so a value like `"see note"` in a number column cannot stop the load.
2. **Convert safely.** `TRY_CONVERT` returns NULL instead of an error. A NULL where a value was expected becomes a rule failure.
3. **Stamp, don't delete.** Each rule is an `UPDATE` that writes its `rule_code` onto failing rows in a work table. A row keeps the first rule it fails. Value checks run before parent checks, so the logged reason is the row's own problem.
4. **Log everything.** Every stamped row goes to `dq.issue_log` with the run id, the key and the bad value.
5. **Load the clean rows.** Only unstamped rows reach `clarity`.
6. **Reconcile.** For every table, staged rows = loaded rows + rejected + deduplicated + excluded (test T03).

## Rule actions

| Action | Meaning | Example |
|---|---|---|
| REJECT | Row not loaded | Birth date missing, so age-based measures are impossible |
| CLEANSE | Value fixed in a documented, reversible way; row loaded | `"no show"` → `NO_SHOW`; HbA1c 64 mmol/mol → 8.0 % |
| DEDUPE | Extra copies of an identical row dropped | Patient sent twice |
| EXCLUDE | Valid row deliberately left out | Test patients (`ZZTEST…`) |

The full catalogue is in `dq.rule_catalog` ([`sql/05_dq_and_logging.sql`](../sql/05_dq_and_logging.sql)). On the load that produced the dashboards, **19 of 28 rules fired** and 9 found nothing; the 258 issues break down as **213 REJECT, 35 CLEANSE, 5 DEDUPE, 5 EXCLUDE**.

## Planted defects: proving the rules work

A data-quality rule that has never seen bad data has not been tested. Real data is full of genuine mistakes, but you do not know where they are, so you cannot check that your rules found all of them. The solution is the same one used in software and security testing: **introduce a known fault and see whether the system notices.**

The generator plants **56 defects** and writes an answer key, `_defect_manifest.csv`. After every load two tests check both directions:

- **T04**, every planted defect was caught by the right rule (zero misses = no false negatives).
- **T05**, no rule fired on an unplanted row, apart from the expected knock-on rules (zero = no false positives).

### The answer key

Four columns, 56 rows: `table_name`, `record_key`, `defect_type`, `expected_action`. The manifest lands in `stg.defect_manifest` like every other file.

### All 56, by type

| Table | Defect (rule name) | Count | What was done | Expected action |
|---|---|---|---|---|
| patients | `TEST_PATIENT` | 5 | Five fake test patients added (`ZZTEST` MRNs) | EXCLUDE |
| patients | `DUPLICATE_ROW` | 3 | Three real patients copied | DEDUPE |
| patients | `MISSING_BIRTH_DATE` | 2 | Birth date blanked | REJECT |
| patients | `FUTURE_BIRTH_DATE` | 1 | Birth date set after the extract | REJECT |
| patients | `INVALID_SEX_CODE` | 2 | Sex set to `Q`, not F/M/X/U | REJECT |
| encounters | `END_BEFORE_START` | 3 | Visit ends before it starts | REJECT |
| encounters | `ORPHAN_PATIENT` | 2 | Patient id changed to one that does not exist | REJECT |
| encounters | `UNKNOWN_DEPARTMENT` | 2 | Department set to `D999` | REJECT |
| appointments | `NONSTANDARD_STATUS` | 25 | Status text made messy (`" Completed "`, `"no show"`, `"NOSHOW"`…) | CLEANSE |
| appointments | `DUPLICATE_ROW` | 2 | Two appointments copied | DEDUPE |
| lab_results | `IFCC_UNIT` | 3 | HbA1c value expressed in mmol/mol | CLEANSE (convert back) |
| lab_results | `NON_NUMERIC_RESULT` | 2 | Result replaced with the words "see note" | REJECT |
| vitals | `IMPLAUSIBLE_BP` | 4 | Systolic pressure set to 0, 0, 400 and 410 | REJECT |
| **Total** | | **56** | | |

There are **13 table-specific types** above. `DUPLICATE_ROW` appears twice because the rule catalogue is per table (patient and appointment duplicates are separate rules), which is why some material says "12 types" and this document says 13: 12 unique type names, 13 table-specific rule pairs.

By table: patients 13, encounters 7, appointments 27, lab results 5, vitals 4. By action: REJECT 18, CLEANSE 28, DEDUPE 5, EXCLUDE 5.

![Planted versus caught](screenshots/implementation/defect-validation.png)
*Planted versus caught: 56 defects planted, 56 caught, 0 missed, from the answer-key check.*

### How the defects were chosen

The generator does not damage rows at random; it protects the clinical measures from accidental distortion:

- **Distinct patients.** The patients chosen for duplicate, missing birth date, future birth date and invalid sex are all different, so no patient carries two defects.
- **Safe encounters.** Only outpatient visits with no attached lab results, not belonging to a rejected patient, were altered. Emergency and inpatient visits were left alone.
- **Rejected patients avoided.** Appointment, lab and vital defects sit on patients who are not rejected anyway, so each defect is tested on its own.
- **Reproducible.** A fixed seed means the same 56 defects appear every time.

## Knock-on rules and the 195 dependent rows

When a patient is rejected, their encounters, appointments and conditions cannot load either; when an encounter is rejected, its diagnoses and vitals go with it. These are logged as `PARENT_REJECTED`, so every missing row is still explained. Of the 258 issue rows, **195 are PARENT_REJECTED**: they are consequences of a planted rejection, not independent problems.

That is why **19 rules fired but only 13 defect types were planted**:

| Group | Rules | Why they fired |
|---|---|---|
| **Planted** (13) | the 13 types above | The generator planted them |
| **Knock-on** (6 appear) | `PARENT_REJECTED` on diagnoses, appointments, vitals, encounters and patient conditions, plus `LINKED_ENCOUNTER_REJECTED` | Caused by the planted rejections; T05 deliberately ignores them |
| **Protective** (9, never fired) | `INVALID_STATUS`, `INVALID_DATETIME`, `UNKNOWN_PROVIDER`, `UNKNOWN_PCP`, `UNKNOWN_DX_CODE` (two tables), `IMPLAUSIBLE_RESULT`, `SOURCE_ENCOUNTER_REJECTED`, lab `PARENT_REJECTED` | Safeguards against problems the generator did not plant |

13 + 6 = 19 fired rules.

## A trap worth knowing: case-insensitive comparison

SQL Server's default collation is **case-insensitive**, so `'completed' = 'COMPLETED'` is TRUE. The status-cleansing log compares with `COLLATE Latin1_General_BIN2`; without it, the lowercase defects would be "fixed" without being recorded.

## Unit conversion (HbA1c)

Labs report HbA1c in either NGSP percent (US) or IFCC mmol/mol (international). The measures use percent:

```
NGSP % = 0.09148 × IFCC mmol/mol + 2.152
```

The original value and unit are kept in `source_value` and `source_unit`, with `was_converted = 1`, so a conversion can always be traced (see [database-implementation.md](database-implementation.md), `ck_lab_a1c_range`).

## What planted defects do and do not prove

**They prove:**

- Each tested rule works on the damage it was built for.
- The pipeline's counts are explained: every refused or merged row is in the log.
- The rules do not misfire on the clean rows of the extract (T05).

**They do not prove:**

- That the data has no other problems. Only the 13 types that were thought of were planted; unknown kinds of error are, by definition, untested.
- That the rules would behave the same on real data, whose errors are messier and more varied.
- That the 9 protective rules work, since nothing triggered them.

The honest wording is: **"I planted 56 known defects across 13 types to validate that the rules catch what they were designed for, and they did. It does not prove the data is perfect."**

## Where the technique comes from

Fault injection and mutation testing are standard practice: introduce a known fault and check that the tests detect it. The specific idea of recording data-quality screens in an error-event table, the pattern behind `dq.issue_log`, comes from the Kimball ETL literature (see [references.md](references.md)).
