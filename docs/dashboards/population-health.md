# Population health

**Purpose:** show whether chronic disease is well managed (diabetes testing and control, blood-pressure control) against targets, and whether any gap is concentrated in one group or spread across the whole system.

![Population health dashboard](../screenshots/dashboards/population-health.png)

**Audience:** primary-care medical leads, quality managers and care-management teams. The page supports where to put effort (the biggest gap against target is blood-pressure control) and whether to target a payer, age or provider group, or change something system-wide.

## The questions it answers

| # | Question | Where on the page |
|---|---|---|
| 1 | Are we meeting our targets? | Measure rate vs target; matrix |
| 2 | Is it improving year over year? | Year slicer; matrix (both years) |
| 3 | Is the gap in one payer group? | Blood-pressure control by payer |
| 4 | In one age group? | Blood-pressure control by age band |
| 5 | In one primary care provider's patients? | Provider table |

## Visual by visual

| Visual | Why this type |
|---|---|
| **Measure rate vs target (clustered columns)** | A rate means little without its goal, so rate and target sit side by side. Targets are neutral grey so they read as a reference, not a result |
| **Matrix (measure by year)** | Exact values for both years at once; not affected by the year slicer, so both years always show |
| **Payer, age band, provider** | Each splits the same blood-pressure measure by a different group. If one stood out, there would be a target group; none does, which is the finding |
| **Year slicer (tile buttons)** | Two choices, so buttons are quicker than a dropdown |

## What the page says (2025 unless stated)

- HbA1c testing meets target: 91.2% vs 90% (92.2% in 2024).
- Poor diabetes control is slightly above its ceiling: 23.2% vs 20% (22.4% in 2024). Lower is better.
- Blood-pressure control is the biggest gap: 53.7% vs 70%, identical in 2024.
- It is system-wide: by payer 53.4% to 54.8%; by age band 53.1% to 55.8%; among the larger provider panels 51.2% to 57.3%.

## Why this data

Every row is one patient, one measure, one year, for patients in that measure's denominator. A patient with no test counts as not meeting a testing measure and as poorly controlled (a missing test counts against the measure). Targets come from the `dim_measure` table. See [../metric-definitions.md](../metric-definitions.md), area 4.

## How the numbers were checked

Recomputed in SQL from the reporting views: rates by measure and year; blood-pressure control by payer, age band and provider for 2025. All match the values above. Note: Medicaid is 53.4%, not the 53.5% an earlier step card said.

## Limits

Three providers have 2 or fewer patients, so their rates (0% to 100%) mean nothing; the table sorts by patient count and a note on the page says so. Provider differences were not designed into the data, so a 6-point spread among larger panels should not be over-read. Targets are project assumptions, and the measures are simplified from public quality-measure ideas. The matrix has no Total row or column, because a total would add up different measures and pooled years.
