# ED operations

**Purpose:** show how quickly emergency patients see a clinician, how long they stay, and when the department is busiest, so the ED director can staff to demand and see whether the provider-in-triage change worked.

![ED operations dashboard](../screenshots/dashboards/ed-operations.png)

**Audience:** the ED medical director, nurse managers and operations leads. The page supports staffing by hour, whether the April 2025 provider-in-triage process reduced waits and walk-outs, whether the sickest patients are seen first, and how much inpatient bed demand the ED creates.

## The questions it answers

| # | Question | Where on the page |
|---|---|---|
| 1 | How many patients come, and is it changing? | KPI: ED visits |
| 2 | How long until a patient sees a provider, and is it improving? | KPI: median wait; trend chart |
| 3 | Are patients leaving before being seen? | KPI: left without being seen |
| 4 | How long do patients stay, discharged versus admitted? | KPIs: median stay |
| 5 | When are we busiest? | Arrivals by hour |
| 6 | Are the sickest patients seen first? | Acuity table |
| 7 | Where do patients go afterwards? | Disposition chart |

## Visual by visual

| Visual | Why this form | What to notice |
|---|---|---|
| **KPI strip** | Headline numbers first | Median wait 23 min, down 9 minutes; left-without-being-seen 1.4%, down 1.4 points |
| **Insight banner** | States the conclusion | The step-down from 32 to 20 minutes at April 2025 |
| **Line chart: median wait by month** | Change over time is a line's job; the axis starts at zero | About 30-37 minutes through March 2025, then 19-24 |
| **Column chart: arrivals by hour** | Hours are ordered categories, so columns show the daily curve | Peak 17:00 (556 visits in 2025), trough 04:00 (103) |
| **Acuity table** | Precise comparison of five triage levels across four measures | ESI 1 seen in a median of 3 minutes; ESI 2 in 15; ESI 3-5 in 24-25 |
| **Bar chart: disposition** | Named categories read best as sorted horizontal bars | 79% discharged, 18% admitted, 1.4% left without being seen |

**Why medians, not averages:** waits are lopsided. Most patients wait 15-40 minutes, but a few wait hours, which would drag an average up. The median is the experience of the middle patient.

## What the page says

1. About 9,000 patients a year come to the ED; the median wait to see a provider was 32 minutes (Jan 2024 to Mar 2025) and 20 minutes (Apr to Dec 2025).
2. The drop begins in April 2025, when provider-in-triage started, consistent with an effect of the change.
3. Patients leaving without being seen halved (2.8% in 2024, 1.4% in 2025).
4. Waits are longest in winter, and the department is busiest between about 10:00 and 19:00.
5. The most urgent patients (ESI 1) are seen within about 3 minutes; ESI 2 within about 15.
6. About 18% of ED patients are admitted, who then stay much longer (median 394 minutes) than those discharged (152 minutes), reflecting the wait for an inpatient bed.

## Why this data

The page reads `fact_ed_visit`, one row per ED visit, with times in minutes and flags (left without being seen, admitted, returned within 72 hours) calculated in SQL, plus `dim_date` for arrival date. Definitions are in [../metric-definitions.md](../metric-definitions.md), area 2.

## How the numbers were checked

Every figure was recomputed in SQL before the page was built. With Year = 2025 the page should show ED visits 8,913; median wait 23; wait vs last year -9 min; left without being seen 1.4%, -1.4 pts; median stay discharged 152, admitted 394; admission rate 17.8%. With 2024 selected: 9,373, 32, 2.8%, and the "vs last year" tiles blank (no 2023 data).

| Acuity (2025) | Visits | Median wait | Left w/o seen | Admitted |
|---|---|---|---|---|
| ESI 1 | 132 | 3 | 0.0% | 80.3% |
| ESI 2 | 1,144 | 15 | 0.0% | 50.8% |
| ESI 3 | 4,118 | 24 | 1.6% | 19.6% |
| ESI 4 | 2,809 | 25 | 1.7% | 3.0% |
| ESI 5 | 710 | 24 | 2.1% | 1.1% |

Disposition (2025): discharged 7,017, admitted 1,585, left without being seen 128, left against advice 94, transferred 88, expired 1.

## Limits

The data is synthetic; the provider-in-triage effect, the winter pattern and the hourly curve were designed into the generator. The fall in walk-outs follows from the generator, because the chance of leaving rises with the wait, so shorter waits mechanically reduce it. Triage separation is limited in this data: only ESI 1 and 2 are seen faster. Medians hide the long tail; a 90th-percentile measure would be a useful addition. Association is not proof of cause.
