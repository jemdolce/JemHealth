# Metric definitions

Each metric is written so two analysts would get the same number. Every definition gives the **grain**, the **numerator and denominator**, the **inclusions and exclusions**, and **where it is calculated**.

Rules live in SQL ([`sql/12_etl_caboodle.sql`](../sql/12_etl_caboodle.sql)); the reporting views expose them. DAX only adds up the flags SQL sets, so the logic exists in one place and can be tested. Measures described as "inspired by" a national measure follow that measure's general idea; they are **not** certified implementations of the official specifications.

## Area 1 · Patient access (clinic scheduling)

Source: `caboodle.fact_appointment` (one row per appointment).

| Metric | Definition |
|---|---|
| **Appointments scheduled** | Count of appointments with an appointment date in the period, any status |
| **Completed visits** | Status = COMPLETED |
| **No-show rate** | NO_SHOW ÷ (NO_SHOW + COMPLETED). Cancellations are excluded from both parts: a cancelled slot can be rebooked, but a no-show is lost capacity. Future (SCHEDULED) appointments are excluded |
| **Cancellation rate** | CANCELLED ÷ all appointments that are no longer SCHEDULED |
| **Late-cancellation rate** | Cancellations made less than 24 h before the slot ÷ all non-future appointments |
| **Average lead time (days)** | Mean of (appointment date − date booked), for completed **NEW** patient visits |
| **Same-day access %** | Completed visits booked on the day of the visit ÷ completed visits |

## Area 2 · Emergency department operations

Source: `caboodle.fact_ed_visit` (one row per ED visit).

| Metric | Definition |
|---|---|
| **ED visits** | Count of ED encounters by arrival date |
| **Median door-to-provider (min)** | Median minutes from arrival to first provider contact. Visits where the patient left without being seen are excluded, because they have no provider time. The median is used because waits are right-skewed: a few very long waits would distort a mean |
| **Median ED length of stay, discharged (min)** | Median minutes from arrival to departure, for patients discharged home |
| **Median ED length of stay, admitted (min)** | Same, for patients admitted. Includes boarding time while waiting for a bed |
| **LWBS rate** | Left without being seen ÷ ED visits |
| **Admission rate** | Admitted ÷ ED visits |
| **72-hour return rate** | Discharged visits followed by another ED arrival within 72 h ÷ discharged visits |

## Area 3 · Inpatient quality and throughput

Source: `caboodle.fact_inpatient_stay` (one row per admission).

| Metric | Definition |
|---|---|
| **Discharges** | Stays by discharge date |
| **Average length of stay (days)** | Mean of midnights between admission and discharge, with a minimum of 1 |
| **30-day all-cause unplanned readmission rate** | See below |
| **Inpatient mortality rate** | Discharge disposition EXPIRED ÷ discharges. Not risk-adjusted |
| **Discharge-before-noon %** | Live discharges before 12:00 ÷ live discharges |

### 30-day readmission (inspired by the hospital-wide readmission concept)

- **Denominator (index stays):** inpatient discharges where the patient was aged 18+ at admission; discharged alive, not transferred to another hospital, and not left against medical advice; not on the obstetric unit; not admitted for chemotherapy (Z51.11); and discharged on or before **1 Dec 2025**, so the full 30-day follow-up window falls inside the data.
- **Numerator:** index stays followed by an **unplanned** admission (`is_planned = 0`) to any unit, with an admit date 0–30 days after the discharge date.
- **Flag placement:** `is_readmit_30d` is set on the **index** stay; `is_readmission` is set on the stay that **is** the readmission. Reports use the first flag, so the rate is "% of discharges that came back".
- Not risk-adjusted, so it is for comparing trends over time, not against national benchmarks.

## Area 4 · Population health (chronic disease management)

Source: `caboodle.fact_quality_measure`. One row per patient, per measure, per year, for patients in that measure's denominator. Every row is in the denominator, and `in_numerator` marks the numerator.

**Shared eligibility:** at least one completed outpatient visit in the measurement year, and alive through 31 December of that year. Attribution goes to the patient's PCP as of 31 December.

| Measure | Denominator | Numerator | Direction |
|---|---|---|---|
| **DM_A1C_TEST** · Diabetes HbA1c testing | Age 18–75 on 31 Dec; diabetes (E11.9) on the problem list by year end | ≥1 HbA1c result (LOINC 4548-4) in the year | Higher is better (target 90%) |
| **DM_A1C_POOR** · Diabetes HbA1c poor control | Same as above | Most recent HbA1c in the year **> 9.0%**, **or no test in the year** (a missing test counts as poor control) | **Lower is better** (target ≤ 20%) |
| **HTN_CONTROL** · Controlling high blood pressure | Age 18–85 on 31 Dec; hypertension (I10) recorded by 30 June | On the most recent day with a BP reading in the year, the **lowest** systolic is < 140 **and** the lowest diastolic is < 90. No reading = not controlled | Higher is better (target 70%) |

These follow the general logic of widely used ambulatory quality measures, simplified. The real specifications also exclude, for example, hospice and palliative-care patients.

## Data quality and freshness (supporting page)

| Metric | Definition |
|---|---|
| **Data as of** | `extract_dttm` from the most recent successful ETL run |
| **Issues by rule** | Count of `dq.issue_log` rows for the latest run, by rule and action |

## The map: question → measure → decision

| Area (page) | The question | Measures | Who decides |
|---|---|---|---|
| **Patient access** | Can patients get seen, and do they show up? | Appointments, no-show rate, late-cancellation rate, same-day access %, new-patient wait | Clinic managers, practice operations |
| **ED operations** | How fast is the ED, and when is it busy? | ED visits, median wait to provider, left without being seen, median stay (discharged, admitted), admission rate, 72-hour return | ED director, nurse managers |
| **Inpatient quality** | Do patients stay a sensible time, come back, or die? | Discharges, average stay, 30-day readmission rate, in-hospital mortality, discharge before noon | Quality team, bed management |
| **Population health** | Are chronic conditions well controlled? | HbA1c testing, HbA1c poor control, blood-pressure control | Primary-care leads |
| **Data quality** | Can we trust the numbers? | DQ issues, rules fired, data as of | Data team |

The pages form one patient journey:

```
Patient visits clinic  ->  may be sent to ED  ->  may be admitted  ->  discharged  ->  may be readmitted
 (Patient access)           (ED operations)        (Inpatient quality)             (Inpatient quality)
              \________ long-term chronic care (Population health) ________/
                         All of it rests on checked data (Data quality)
```

The ED admission rate (about 18%) is the inflow to the inpatient page; the readmission rate is the loop back to it.

## Abbreviations

| Short | Long | Plain meaning |
|---|---|---|
| **ED** | Emergency department | The emergency room |
| **ESI** | Emergency Severity Index | 5-level urgency scale, 1 = most urgent |
| **LWBS** | Left without being seen | Left the ED before a clinician saw them |
| **LOS / ALOS** | Length of stay / average length of stay | Days (or minutes in the ED) from arrival to departure |
| **AMA** | Against medical advice | Patient chose to leave against the team's advice |
| **SNF** | Skilled nursing facility | A care home with nursing, often after a hospital stay |
| **PCP** | Primary care provider | The patient's usual doctor or nurse practitioner |
| **HbA1c** | Hemoglobin A1c | A blood test showing average blood sugar over about 3 months |
| **HTN** | Hypertension | High blood pressure |
| **BP** | Blood pressure | Systolic over diastolic, in mm Hg |
| **HEDIS** | Healthcare Effectiveness Data and Information Set | A widely used set of quality measures, maintained by NCQA |
| **NCQA** | National Committee for Quality Assurance | The group that maintains HEDIS |
| **CMS** | Centers for Medicare & Medicaid Services | The US agency that runs Medicare and Medicaid |
| **HWR** | Hospital-wide readmission | The CMS 30-day readmission measure that inspired this one |
| **KPI** | Key performance indicator | A headline number |
| **PY / YoY** | Prior year / year-over-year | Comparison with the year before |
| **DQ** | Data quality | Checks and logs of data problems |
| **ETL** | Extract, transform, load | The pipeline that moves source data into the warehouse |
| **DAX** | Data Analysis Expressions | Power BI's formula language |
| **pts** | Percentage points | The plain difference between two percentages |
