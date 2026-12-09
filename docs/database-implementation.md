# Database implementation

This document decodes the naming convention, catalogues the constraints, keys and procedures, and explains the 22 acceptance tests. It is the companion to [data-model.md](data-model.md) for anyone reading the SQL scripts or the SSMS screenshots.

## Naming convention

Every object name starts with a short code saying what kind of object it is. It is a team habit, not a SQL Server rule, so a reader can tell what broke from a name alone.

| Name | Prefix | Kind |
|---|---|---|
| `pk_lab_result` | `pk_` | Primary key |
| `fk_lab_encounter` | `fk_` | Foreign key |
| `ck_lab_a1c_range` | `ck_` | Check constraint |
| `uq_patient_mrn` | `uq_` | Unique constraint |
| `ux_diagnosis_one_primary` | `ux_` | Unique index (filtered) |
| `DF__lab_resul__was_c__236943A5` | `DF__` | Default constraint (SQL Server generated the name) |
| `etl.usp_load_patients` | `usp_` | Stored procedure |
| `etl.fn_age` | `fn_` | Function |
| `caboodle.fact_ed_visit` | `fact_` | Fact table |
| `caboodle.dim_patient` | `dim_` | Dimension table |
| `rpt.dq_rule_status` | `rpt.` | View in the reporting schema |

The part before the dot is the schema (the folder: `stg`, `clarity`, `caboodle`, `rpt`, `dq`, `etl`, `qa`, `ops`, `sec`); the part after is the object's own name.

## `ck_lab_a1c_range`, explained

This check constraint on `clarity.lab_result` is the best single picture of defence in depth. Its definition is:

```sql
([loinc_code] <> '4548-4' OR [result_value] >= 3.0 AND [result_value] <= 20.0)
```

In plain words: either this is not an HbA1c result, or its value must be between 3.0 and 20.0 percent.

- `4548-4` is the LOINC code for HbA1c, so the code identifies the test no matter what a lab calls it.
- The constraint applies only to HbA1c rows: any other test passes the first half and is never tested against the range.
- 3.0 to 20.0 is the plausible range chosen for an HbA1c percentage (a project assumption; the 11,178 loaded values run from 4.5 to 12.6).
- Some labs report HbA1c in mmol/mol. The ETL converts those (the `IFCC_UNIT` rule). If the conversion were ever skipped, the value 53 would fail this constraint and be refused instead of quietly wrecking the averages. The ETL checks first, and the database checks again.
- `was_converted`, `source_value` and `source_unit` record whether and from what a value was converted, so the conversion can always be traced.

## The constraint catalogue

87 constraints in total: 29 primary keys, 23 foreign keys, 19 check constraints, 3 unique constraints, 13 default constraints, and 9 other indexes.

### The 19 check constraints

| Table | Constraint | Rule |
|---|---|---|
| `clarity.lab_result` | `ck_lab_a1c_range` | HbA1c result between 3.0 and 20.0 |
| `clarity.vital` | `ck_vital_sbp` | Systolic BP between 50 and 300 |
| `clarity.vital` | `ck_vital_dbp` | Diastolic BP between 20 and 200 |
| `clarity.vital` | `ck_vital_hr` | Heart rate between 20 and 250 |
| `clarity.encounter` | `ck_encounter_times` | A visit cannot end before it starts |
| `clarity.encounter` | `ck_encounter_type` | Type is INPATIENT, EMERGENCY or OUTPATIENT |
| `clarity.encounter` | `ck_encounter_acuity` | ED acuity (ESI) is 1 to 5 |
| `clarity.appointment` | `ck_appointment_made` | Not booked after its own date |
| `clarity.appointment` | `ck_appointment_status` | Status is SCHEDULED, CANCELLED, NO_SHOW or COMPLETED |
| `clarity.patient` | `ck_patient_sex` | Sex code is F, M, X or U |
| `clarity.patient` | `ck_patient_payer` | Payer is Self-Pay, Medicaid, Medicare or Commercial |
| `clarity.provider` | `ck_provider_dates` | Leaving date is not before hire date |
| `clarity.provider_department_history` | `ck_pdh_dates` | Assignment end is not before its start |
| `clarity.department` | `ck_department_beds` | Staffed beds are not negative |
| `clarity.department` | `ck_department_type` | Type is OUTPATIENT, INPATIENT or EMERGENCY |
| `clarity.location` | `ck_location_beds` | Staffed beds are not negative |
| `clarity.location` | `ck_location_type` | Type is CLINIC or HOSPITAL |
| `dq.rule_catalog` | `ck_rule_action` | Action is REJECT, CLEANSE, DEDUPE or EXCLUDE |
| `stg.extract_manifest` | (auto-named) | The manifest column is valid JSON |

Each of these mirrors a data-quality rule. `ck_encounter_times` is the safety net for `END_BEFORE_START`, and `ck_vital_sbp` for `IMPLAUSIBLE_BP` (the planted values 0, 0, 400 and 410 all fall outside 50 to 300).

### Default constraints, the filtered unique index, and the three functions

The 13 default constraints supply sensible automatic values: `was_converted` defaults to 0, readmission and eligibility flags default to 0, log tables default their timestamps to now, and `ops.backup_log` defaults `verified` to 0 until proven.

- `ux_diagnosis_one_primary` is unique only `WHERE is_primary = 1`, so an encounter may have many diagnoses but exactly one primary.
- `etl.fn_age` returns age from a birth date and a reference date; `etl.fn_date_key` turns a date into the `yyyymmdd` key the star schema uses.
- `sec.fn_department_access` is the inline table-valued function that row-level security uses to decide which rows a user may see.

## The 18 stored procedures

The whole load is a set of small procedures so each has one job, is easy to test, and can be secured on its own.

| Procedure | Job |
|---|---|
| `etl.usp_run_full_load` | The entry point. Runs everything below in order, logs it, and marks the run SUCCEEDED or FAILED |
| `etl.usp_load_staging` | BULK INSERT each CSV into its text-only `stg` table |
| `etl.usp_clear_warehouse` | Empties clarity and caboodle so the load is a full rebuild |
| `etl.usp_load_reference` | Locations, departments, providers, provider history, ICD-10 codes |
| `etl.usp_load_patients` | Validate, de-duplicate, exclude test patients, then load |
| `etl.usp_load_conditions` | Chronic conditions |
| `etl.usp_load_encounters` | Outpatient, ED and inpatient visits |
| `etl.usp_load_appointments` | Appointments, with status cleansing |
| `etl.usp_load_diagnoses` | Diagnosis lines |
| `etl.usp_load_vitals` | Blood-pressure readings |
| `etl.usp_load_labs` | HbA1c results, including unit conversion |
| `etl.usp_build_dimensions` | The six dimensions, including Type 2 provider history |
| `etl.usp_build_facts` | The appointment, ED and inpatient facts |
| `etl.usp_build_quality_measures` | Patient × measure × year rows |
| `etl.usp_log_step` | One row in the step log (rows in, loaded, refused) |
| `ops.usp_backup_full` | Take and verify a full backup, and log it |
| `qa.usp_run_tests` | Run the 22 acceptance tests |
| `qa.usp_record` | Record one test result |

## The 22 acceptance tests

| Test | What it proves |
|---|---|
| T01 | The latest load SUCCEEDED |
| T02 | Staged row counts match the extract manifest |
| T03 | Staged rows = loaded + refused/merged/excluded, for every table |
| T04 | No planted defect was missed |
| T05 | No rule fired on a row that was not planted |
| T06, T08 | The appointment, ED and inpatient facts have exactly as many rows as the clarity events (144,714; 18,286; 4,290) |
| T09, T10 | Each provider has exactly one current Type 2 row, and date ranges never overlap |
| T11 | No fact row fell back to the "Unknown" dimension member |
| T12 | The date table has one row per day, no gaps (1,461) |
| T13 | The Type 2 "as was" test: PRV020's visits link to the right department row |
| T14 | 30-day readmission rate: ETL and an independent query both give 9.69% |
| T15 | No-show rate: ETL and an independent recompute both give 12.5% |
| T16, T17 | No ED visit with impossible times; no completed appointment without a visit |
| T18 | No identifier columns are exposed in any `rpt` view |
| T19, T20 | Row-level security: Northgate manager sees only Northgate; a reader with no mapping sees none |
| T21 | Masking: the analyst sees masked names and MRNs on all patients |
| T22 | The report-reader role cannot query the clarity tables |

![The 22 acceptance tests](screenshots/implementation/acceptance-tests.png)
*The 22 acceptance tests, each with expected and actual values, all passing in the recorded run.*

## Looking inside it yourself

```sql
-- every table with its row count
SELECT s.name + '.' + t.name AS table_name, SUM(p.rows) AS row_count
FROM sys.tables t
JOIN sys.schemas s ON s.schema_id = t.schema_id
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE s.name IN ('clarity', 'caboodle')
GROUP BY s.name, t.name
ORDER BY 1;

-- what the last load did, step by step
SELECT step_name, rows_in, rows_loaded, rows_rejected
FROM etl.step_log
WHERE run_id = (SELECT MAX(run_id) FROM etl.run_log)
ORDER BY step_id;

-- planted vs caught, by type
SELECT m.table_name, m.defect_type, COUNT(*) AS planted,
       SUM(CASE WHEN a.hit IS NOT NULL THEN 1 ELSE 0 END) AS detected
FROM stg.defect_manifest m
OUTER APPLY (SELECT TOP (1) 1 AS hit
             FROM dq.issue_log i
             WHERE i.run_id = (SELECT MAX(run_id) FROM etl.run_log WHERE status = 'SUCCEEDED')
               AND i.table_name = m.table_name
               AND i.record_key = m.record_key
               AND i.rule_code  = m.defect_type) a
GROUP BY m.table_name, m.defect_type
ORDER BY m.table_name, m.defect_type;
```

The last query returns 13 rows with `planted` equal to `detected` in every row, adding to 56.
