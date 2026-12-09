# Data model

The warehouse is one SQL Server database, `JemHealth`, split into nine schemas. This document describes the source extract, the two data layers, and the star schema. The keys, constraints and procedures are catalogued separately in [database-implementation.md](database-implementation.md); the load behaviour is in [data-pipeline.md](data-pipeline.md).

## Source extract (CSV files from the generator)

| File | Grain (one row per…) | Rows |
|---|---|---|
| `locations.csv` | hospital or clinic site | 5 |
| `departments.csv` | department or unit | 12 |
| `providers.csv` | provider | 32 |
| `provider_department_history.csv` | provider department assignment period | 33 |
| `icd10_codes.csv` | diagnosis code used | 32 |
| `patients.csv` | patient (plus planted duplicates and test patients) | 30,008 |
| `patient_conditions.csv` | patient × chronic condition (problem list) | 19,848 |
| `appointments.csv` | clinic appointment | 144,761 |
| `encounters.csv` | outpatient visit, ED visit or inpatient stay | 133,761 |
| `diagnoses.csv` | diagnosis line on an encounter | 213,468 |
| `vitals.csv` | blood-pressure reading | 94,616 |
| `lab_results.csv` | HbA1c result | 11,180 |
| `_defect_manifest.csv` | defect planted on purpose (the answer key) | 56 |
| `_extract_manifest.json` | seed, extract time, row counts, SHA-256 per file | 1 |

![Schemas created](screenshots/implementation/database-schemas.png)
*The nine schemas created in SSMS, one per layer, which keep the layers apart and let permissions be granted per layer.*

![Warehouse tables](screenshots/implementation/warehouse-tables.png)
*The warehouse tables in Object Explorer, grouped by schema: the caboodle dimensions and facts, the clarity tables, and the logbook.*

## Clarity-style layer (normalised)

```mermaid
erDiagram
    location ||--o{ department : has
    department ||--o{ provider_department_history : "staffed by"
    provider ||--o{ provider_department_history : "assigned"
    provider ||--o{ patient : "is PCP of"
    patient ||--o{ patient_condition : has
    icd10_code ||--o{ patient_condition : codes
    patient ||--o{ encounter : has
    department ||--o{ encounter : "takes place in"
    provider ||--o{ encounter : "attends"
    encounter ||--o| encounter : "ED visit led to stay"
    patient ||--o{ appointment : books
    appointment |o--o| encounter : "completed as"
    encounter ||--o{ diagnosis : has
    icd10_code ||--o{ diagnosis : codes
    encounter ||--o{ vital : records
    encounter ||--o{ lab_result : orders
```

Design points:

- **Constraints are part of the design.** Primary keys, foreign keys and CHECKs (for example `end_dttm >= start_dttm` or `systolic_bp BETWEEN 50 AND 300`) reject bad data even if a future ETL change forgets a rule.
- **One encounter table, three types.** Outpatient, ED and inpatient share most attributes. Type-specific columns (`acuity_level`, `provider_seen_dttm`, `is_planned`) are NULL where they don't apply.
- **`source_encounter_id`** links an inpatient stay to the ED visit that led to the admission (a self-referencing foreign key).
- **A filtered unique index** (`ux_diagnosis_one_primary`) enforces exactly one primary diagnosis per encounter.
- **A lab audit trail:** `lab_result` keeps `source_value` and `source_unit` exactly as received, plus `was_converted`, so unit conversions can always be traced.

## Caboodle-style layer (star schema)

```mermaid
erDiagram
    dim_date ||--o{ fact_appointment : "appt_date_key"
    dim_patient ||--o{ fact_appointment : ""
    dim_provider ||--o{ fact_appointment : "as-was"
    dim_department ||--o{ fact_appointment : ""
    dim_date ||--o{ fact_ed_visit : "arrival_date_key"
    dim_patient ||--o{ fact_ed_visit : ""
    dim_provider ||--o{ fact_ed_visit : ""
    dim_diagnosis ||--o{ fact_ed_visit : "primary dx"
    dim_date ||--o{ fact_inpatient_stay : "discharge_date_key"
    dim_patient ||--o{ fact_inpatient_stay : ""
    dim_provider ||--o{ fact_inpatient_stay : "attending"
    dim_department ||--o{ fact_inpatient_stay : "unit"
    dim_diagnosis ||--o{ fact_inpatient_stay : "primary dx"
    dim_patient ||--o{ fact_quality_measure : ""
    dim_provider ||--o{ fact_quality_measure : "PCP"
    dim_measure ||--o{ fact_quality_measure : ""
```

### The six dimensions

| Dimension | Rows | Describes | Notes |
|---|---|---|---|
| `dim_date` | 1,461 | Every day 2023–2026 (`yyyymmdd`) | Built with `GENERATE_SERIES`; weeks start Monday |
| `dim_patient` | 29,995 | One row per patient | **No name, MRN or birth date.** Age band, payer and condition flags only |
| `dim_provider` | 34 | One row per provider per assignment period | **Type 2** slowly changing dimension |
| `dim_department` | 13 | Departments and units with their site | Includes one Unknown member |
| `dim_diagnosis` | 33 | ICD-10 codes used | 32 real codes plus Unknown |
| `dim_measure` | 3 | The quality measures | Target and direction |

Every dimension has a **−1 "Unknown" row**. If a lookup fails, the fact still appears in totals under "Unknown" instead of disappearing; test T11 checks that nothing actually falls back to it.

### The four facts

| Fact | Rows | One row is | Main measures stored | Page it feeds |
|---|---|---|---|---|
| `fact_appointment` | 144,714 | A booked clinic appointment | completed, no-show, cancelled and late-cancel flags; `lead_time_days` | Patient access |
| `fact_ed_visit` | 18,286 | An emergency department visit | `door_to_provider_min`, `ed_los_min`, `is_lwbs`, `is_admitted`, `is_return_72h`, acuity | Emergency department |
| `fact_inpatient_stay` | 4,290 | A hospital admission | `los_days`, `discharged_before_noon`, `is_index_eligible`, `is_readmit_30d` | Inpatient quality |
| `fact_quality_measure` | 17,993 | A patient, a measure and a year (denominator members only) | `in_numerator`, latest value and date | Population health |

Facts carry flags (0 or 1) and numbers, never free text, so a measure is a simple sum or ratio and is easy to check. The Data quality page reads `rpt.dq_issue_summary` instead of a fact.

### Type 2 slowly changing dimension, worked example

Provider **PRV020 (Mateo Rinaldi, NP)** moved from Northgate Family Medicine to Southfield Internal Medicine on **1 Jul 2025**:

| provider_key | provider_id | department_name | effective_from | effective_to | is_current |
|---|---|---|---|---|---|
| 20 | PRV020 | Northgate Family Medicine | 2020-01-06 | 2025-06-30 | 0 |
| 21 | PRV020 | Southfield Internal Medicine | 2025-07-01 | 9999-12-31 | 1 |

Appointments join to the row valid **on the appointment date**. March 2025 visits therefore count for Northgate and August 2025 visits for Southfield, the "as was" view, so history is not rewritten. Test T13 checks this.

## Reporting views (`rpt`)

Power BI reads only these views. They expose the star schema with friendly bands added (`age_band_at_visit`, `lead_time_band`, `acuity_label`) plus four logbook views that feed the Data quality page (`dq_rule_status`, `etl_reconciliation`, `etl_run_history`, `qa_summary`) and one helper (`data_freshness`).

The views are the contract with Power BI: the star can be reorganised without breaking reports, and report users never receive rights to the underlying tables.

![Power BI model](screenshots/implementation/powerbi-model.png)
*The Power BI semantic model: fact and dimension tables with their relationships, which the checks page reads.*

## What the model deliberately excludes

- **No real people or real events.** All data is synthetic.
- **No outpatient facts.** Outpatient encounters live in `clarity`; the star models appointments, ED and inpatient only.
- **No billing, medications, procedures or notes.**
- **No incremental history.** Each load rebuilds everything; only log entries are kept.
- **No identifiers in the star.** `dim_patient` has no name, MRN or birth date by design.
