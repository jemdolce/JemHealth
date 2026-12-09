# Inpatient quality

**Purpose:** show how long patients stay in hospital, how many come back within 30 days, and how efficiently they are discharged, so quality and bed-flow leads can see whether the July 2025 transition-of-care calls made a difference.

![Inpatient quality dashboard](../screenshots/dashboards/inpatient-quality.png)

**Audience:** the chief medical officer's quality team, unit nurse managers and the patient-flow lead. The page supports whether to continue the transition-of-care calls, which unit or age group needs a closer look for readmissions, and whether discharges happen early enough to free beds.

## The questions it answers

| # | Question | Where on the page |
|---|---|---|
| 1 | How many patients are we discharging? | KPI: Discharges; discharges by month |
| 2 | How long do they stay? | KPI: Average stay; unit comparison |
| 3 | How many come back within 30 days, and is that changing? | KPIs: readmission rate and readmissions; hero chart |
| 4 | Who is most likely to come back? | Readmission rate by age band; unit comparison |
| 5 | Where do patients go after discharge? | Disposition chart |
| 6 | How many die in hospital? | KPI: died in hospital |
| 7 | Are discharges early enough to free beds? | KPI: discharged before noon |

## Visual by visual

| Visual | Why this type |
|---|---|
| **KPI strip** | The headline numbers before any detail; counts and rates are mixed because a rate alone hides volume and a count alone hides risk |
| **Readmission rate by quarter, one line per year (hero)** | The story is change over time, so a line. One line per year puts 2024 and 2025 on the same Q1-to-Q4 axis, so the 2025 line falls away after Q2 |
| **Discharges by month** | Volume context for the rate: a falling rate means little if the denominator collapsed |
| **Unit comparison (table)** | Five units, six measures: exact values matter more than shape |
| **Readmission rate by age band** | Shows who is at risk |
| **Where patients go after discharge** | A ranked bar chart of a category, sorted largest first |

## What the page says

- The 30-day readmission rate fell from 10.6% to 6.1%: 225 readmissions among 2,115 stays before July 2025, versus 34 among 559 from July 2025. By quarter, 2024 ran 10.7%, 11.0%, 10.7%, 10.9%; 2025 ran 9.7%, 10.7%, 6.1%, 6.0%.
- The wording is deliberately cautious: "consistent with an effect", not "caused". There is no control group, and the rate is not risk-adjusted.
- Older patients come back most: 13.5% for 75+, against 7.6% for 18 to 64 and 5.7% for 65 to 74. Children are blank because they are not in the readmission definition.
- The ICU is different: longest average stay (5.64 days) and highest in-hospital mortality (7.19%), which is expected for the sickest patients.

## Why this data

The page filters by discharge date, 2024 to 2025. A stay belongs to the period in which it ended, when its outcome starts counting, so totals differ slightly from the Checks page (which also includes 20 stays discharged in 2026). Readmission uses index stays only (2,674 of 4,270 discharges): the denominator excludes children, deaths, transfers, left-against-advice, obstetric, chemotherapy and stays too recent to have a full 30-day window. See [../metric-definitions.md](../metric-definitions.md), area 3.

## How the numbers were checked

Every value was recomputed with a read-only SQL query, filtered the same way as the page.

| Value | Page should show | SQL |
|---|---|---|
| Discharges | 4,270 | 4,270 |
| Average stay | 3.62 | 3.62 |
| 30-day readmission rate | 9.69% | 9.69% (259 of 2,674) |
| Died in hospital | 2.15% | 2.15% |
| Discharged before noon | 20.9% | 20.9% |
| Quarterly rates 2025 | 9.7, 10.7, 6.1, 6.0 | 9.7, 10.7, 6.105, 6.047 |
| Age band: 18-64, 65-74, 75+ | 7.6, 5.7, 13.5 | 7.601, 5.650, 13.529 |

The step card originally said Q4 2025 would be 6.1%; SQL gives 6.047%, which rounds to 6.0%, so the card was corrected.

## Limits

Not risk-adjusted: sicker or older patients return more, so the rate cannot be ranked against another hospital. Before/after is not an experiment, and other things may have changed in July 2025. Q4 2025 is partial (only stays discharged up to 1 December have a full window). November and December discharges are lower than other months; the cause is not confirmed, and a likely reason is that stays still in progress at the cut-off are not yet counted. The data is synthetic, so a clear step is expected.
