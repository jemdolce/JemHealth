# Data pipeline

This document follows one load of the extract end to end: what runs, what changes at each boundary, how validation decisions are recorded, and how the report receives its data. The scripts are in [`sql/`](../sql/README.md) and [`generator/`](../generator/), orchestrated by [`scripts/Build-JemHealth.ps1`](../scripts/Build-JemHealth.ps1).

## The layers in one table

| Layer | What happens there | What changes |
|---|---|---|
| Generator | Produces 13 CSV files plus a JSON manifest and a defect answer key | Files on disk |
| `stg` | `BULK INSERT` reads each CSV exactly as received, every column as text | Nothing is judged or converted |
| `clarity` | Type conversion, cleansing, deduplication, exclusions and constraint enforcement | Rows are refused, fixed, merged or excluded |
| `caboodle` | Dimensions and facts are built; metric rules are calculated | Event rows become dimensional keys and flags |
| `rpt` | Views expose the star schema with friendly bands; identifiers are dropped | A read-only contract for Power BI |
| Power BI | Import mode reads the `rpt` views | A refreshed copy of the data |

## Execution order

`scripts/Build-JemHealth.ps1` runs four stages, then `sqlcmd` applies each SQL file in a fixed order:

1. **Generate.** `python generator/generate.py --seed 20260101 --patients 30000` writes the extract.
2. **Create objects.** `sql/01_create_database.sql` through `sql/50_tests.sql` create the schemas, tables, constraints, procedures, views, roles and tests.
3. **Load.** `EXEC etl.usp_run_full_load` runs the whole ETL and logs every step.
4. **Test.** `EXEC qa.usp_run_tests` runs 22 acceptance tests and fails if any fail.

![Generator unit tests](screenshots/implementation/generator-tests.png)
*The generator's Python unit tests check the seeded output, the manifest row counts, and that every planted defect is listed.*

![Generated extract summary](screenshots/implementation/synthetic-extract.png)
*The extract summary lists each CSV file with its row count and SHA-256 hash, as recorded in the JSON manifest.*

The load itself is one stored procedure, `etl.usp_run_full_load`, which runs a set of smaller procedures in order and records each one in `etl.step_log`:

1. `usp_load_staging`, BULK INSERT the 13 CSVs into `stg` as text, plus the JSON manifest.
2. `usp_clear_warehouse`, empty `clarity` and `caboodle` so every load is a full rebuild.
3. `usp_load_reference`, locations, departments, providers, provider history, ICD-10 codes.
4. `usp_load_patients`, validate, deduplicate, exclude test patients, then load.
5. `usp_load_conditions`, chronic-condition problem list.
6. `usp_load_encounters`, outpatient, ED and inpatient visits.
7. `usp_load_appointments`, appointments, with status cleansing.
8. `usp_load_diagnoses`, diagnosis lines.
9. `usp_load_vitals`, blood-pressure readings.
10. `usp_load_labs`, HbA1c results, including unit conversion.
11. `usp_build_dimensions`, the six dimensions, including Type 2 provider history.
12. `usp_build_facts`, the appointment, ED and inpatient facts.
13. `usp_build_quality_measures`, patient × measure × year rows.

## Why staging keeps raw text

Staging columns are all `NVARCHAR`, so a value like `"see note"` in a numeric field cannot stop the load. Judgement is deliberately postponed to `clarity`, where `TRY_CONVERT` returns NULL instead of raising an error, and a NULL where a value was expected becomes a rule failure. This separation means a single bad value is logged and explained instead of crashing the whole load or silently disappearing.

## How validation decisions are recorded

Each quality rule is an `UPDATE` that writes its `rule_code` onto failing rows in a work table. A row keeps the first rule it fails; value checks run before parent checks, so the logged reason is the row's own problem. Four actions are possible:

| Action | Meaning | Example |
|---|---|---|
| `REJECT` | Row not loaded | Missing birth date, so age-based measures are impossible |
| `CLEANSE` | Value fixed in a documented, reversible way; row loaded | `"no show"` → `NO_SHOW`; HbA1c 64 mmol/mol → 8.0 % |
| `DEDUPE` | Extra copies of an identical row dropped | Patient sent twice |
| `EXCLUDE` | Valid row deliberately left out | Test patients (`ZZTEST…`) |

Every stamped row is written to `dq.issue_log` with the run id, the record key and the bad value, then only unstamped rows reach `clarity`.

### Why one rejected row produces many issues

When a patient is rejected, their encounters, appointments and conditions cannot load either. When an encounter is rejected, its diagnoses and vitals go with it. These dependent rows are logged as `PARENT_REJECTED`, so every missing row still has a reason, but they are consequences of one defect, not independent problems. That is why 258 issue rows are not 258 independent planted defects.

## A record traced from file to log

Patient **P0011517** has an invalid sex code (`Q`), planted as one of the 56 defects:

| Stage | What shows |
|---|---|
| Answer key (`_defect_manifest.csv`) | `patients,P0011517,INVALID_SEX_CODE,REJECT` |
| Staging file (`patients.csv`) | `sex = Q` |
| `dq.issue_log` | `INVALID_SEX_CODE` with the bad value `Q` |
| `clarity.patient` | 0 rows, the patient was refused |
| Dependants | 17 appointments and 13 encounters refused as `PARENT_REJECTED` |

The same trace exists for the other defects: `A00058535` (appointment status whitespace, cleansed), `V000013798` (impossible systolic pressure, rejected), `P0009529` (duplicate patient, deduplicated), `P0023941` (future birth date, rejected) and `R000006792` (HbA1c in mmol/mol, converted).

## Reconciliation

For every table, staged rows = loaded rows + rejected + deduplicated + excluded. Test T03 checks this across all tables. The load that produced the dashboards recorded:

| Subject | Extract rows | Clarity rows | Why the number changes |
|---|---|---|---|
| Patients | 30,008 | 29,995 | 13 removed: 3 duplicates merged, 5 test patients excluded, 5 rejected |
| Appointments | 144,761 | 144,714 | 47 refused (25 status cleanses keep the row; the refusal count is separate) |
| Encounters | 133,761 | 133,717 | 44 refused |
| Diagnoses | 213,468 | 213,398 | 70 refused, mostly children of refused encounters |
| Vitals | 94,616 | 94,573 | 43 refused |
| Labs | 11,180 | 11,178 | 2 refused |
| Conditions | 19,848 | 19,844 | 4 refused |

The star schema then keeps `dim_patient` 29,995, `fact_appointment` 144,714, `fact_ed_visit` 18,286, `fact_inpatient_stay` 4,290 and `fact_quality_measure` 17,993. Outpatient encounters stay in `clarity`; only ED and inpatient get their own facts.

![Full-load results](screenshots/implementation/etl-results.png)
*The run log and step log for two successful loads, showing per-table rows in, loaded and rejected (reconciliation, test T03).*

## Repeatable, not incremental

Every load is a **full rebuild**: `usp_clear_warehouse` empties the warehouse first, then everything is loaded again. Because the extract is a frozen snapshot with a fixed seed, each run reproduces the same numbers, the sameness is the evidence of repeatability. This is not an incremental load, and no past load is kept except its log entries. The load takes about 11 seconds for roughly 650,000 rows, so a full rebuild is the right trade-off at this scale and would not be at millions of rows.

## How the report receives its data

Power BI uses **Import mode** and reads only the `rpt` views. One number follows this chain:

| Stage | Where | What happens |
|---|---|---|
| Tests run | `qa.usp_run_tests` | 22 rows are written to `qa.test_result` |
| View | `rpt.qa_summary` | Counts the newest run's rows and passes |
| Model | `qa_summary.tmdl` | Imports that row as a table |
| Measure | `Tests Passing (display)` | Turns two numbers into the text "22 of 22" |
| Visual | The tile on the Data quality page | Displays the measure |

Import mode has two consequences. First, Power BI holds a copy of the data, so a new load does not change the report until you press **Refresh**. Second, because the source is a view, logic can change in SQL and reach the report on the next refresh without editing the report file.
