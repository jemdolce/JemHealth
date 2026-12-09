# Patient access

**Purpose:** show whether patients can get into the clinics and whether they show up, so clinic managers know where to shorten waits and where to focus reminders.

![Patient access dashboard](../screenshots/dashboards/patient-access.png)

**Audience:** clinic operations managers and access leaders. The page supports three decisions: where to add appointment capacity, which patients to target with reminders, and whether the text-reminder programme that started in January 2025 worked.

## The questions it answers

| # | Question | Where on the page |
|---|---|---|
| 1 | How many appointments are booked, and how many actually happen? | KPI row |
| 2 | How often do patients miss appointments, and is it improving? | KPI and the monthly trend |
| 3 | Can a new patient get in quickly? | KPI: new-patient wait and same-day access |
| 4 | Do late cancellations waste capacity? | KPI: late-cancellation rate |
| 5 | Why do people miss appointments? | Charts by lead time and by payer |
| 6 | Which clinics need attention? | Clinic comparison table |

## Visual by visual

| Visual | Why this form | What to notice |
|---|---|---|
| **KPI row** | One headline number each, read first | 12.5% no-show, 23.1 days for a new patient, 5.3% same-day |
| **Insight banner** | Tells the viewer the conclusion so they do not have to infer it | The step-down after reminders; who misses most |
| **Line chart: no-show rate by month** | Change over time is a line's job; monthly gives 24 points, enough to see a step without noise. The axis starts at zero | About 15% through 2024, about 10% from January 2025 |
| **Column chart: no-show by booking lead time** | The bands are ordered, so columns show a staircase | 7.8% same day up to 19.2% at 31+ days |
| **Bar chart: no-show by payer** | Four named categories read best as sorted horizontal bars | Medicaid 16.9% and Self-Pay 15.8% vs Commercial 11.6% and Medicare 10.8% |
| **Clinic table** | Managers need exact figures for several measures at once | A narrow range (11.6% to 13.2%): the clinics are broadly similar |
| **Slicers (Clinic, Visit type)** | Every manager asks "what about my clinic?" | Pick a clinic and everything changes |

**Deliberately left out:** pie charts (hard to compare), a map (no geography), dual axes (misleading), and red or amber (reserved for live alerts).

## Year-over-year, added after review

- **Year selector** (single select, default 2025). The KPIs, lead-time and payer charts and the clinic table follow the selected year. The trend chart deliberately ignores it, so both years stay visible and the January 2025 step is never hidden.
- **Year-over-year tiles.** With 2025 selected the page shows no-show rate 10.3%, down 4.5 points from 14.8%, and new-patient wait 22.9 days, down 0.3 days. Differences between percentages are shown in percentage points, not percent.
- **Sample sizes in tooltips.** Hovering shows the no-shows and the visits counted, for example 721 no-shows out of 5,017 visits in November 2024.
- **Honest labelling.** The banner is static and system-wide; the wording is "consistent with an effect of the reminders", not causation; the header says "synthetic data".

## What the page says

1. About one in eight scheduled visits is missed (12.5%).
2. Missed visits fell from 14.8% in 2024 to 10.3% in 2025, and the drop starts in January 2025, when text reminders began.
3. Misses rise with the wait (7.8% same day to 19.2% at 31+ days) and are higher for Medicaid and Self-Pay patients.
4. New patients wait about 23 days, and only about 5% of visits are same-day.
5. The clinics look similar, so the levers are system-wide rather than one clinic's problem.

## Why this data

The page reads `fact_appointment`, one row per appointment, with status flags calculated in SQL, plus `dim_date` and `dim_department` for time and clinic. The definitions are in [../metric-definitions.md](../metric-definitions.md), area 1. Access is the entry point of the patient journey, the metrics are universal in healthcare operations, and the data is clean enough to validate end to end.

## Design reasoning

The reading order is top-left to bottom-right: *what* (KPIs) then *when* (trend) then *why* (lead time, payer) then *where* (clinics). A manager can stop after any row and still have the answer for that question. Colour is a soft blush page with white cards, navy text, navy-blue as the main data colour and rose as the accent; blue and rose stay distinguishable for colour-blind readers, and red and amber are not used because they are reserved for live alerts. The full design story is in [../design-decisions.md](../design-decisions.md).

## How the numbers were checked

Every figure was recomputed in SQL with a different query from the ETL and compared on the Checks page. The no-show rate is also verified by automated test T15. A first attempt at the no-show rate used the wrong denominator (11.0%); it was caught by this comparison and corrected to 12.5%.

## Limits

The data is synthetic, and the reminder effect was designed into the generator, so the page shows that the pipeline and dashboard can reveal an intervention effect, not that reminders work in a real hospital. Association is not proof of cause. Payer and clinic differences are not adjusted for age, visit type or complexity. The banner text is static. Very small groups (for example one small women's-health clinic) have little data, so their rates are noisy.
