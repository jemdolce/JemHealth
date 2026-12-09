# Glossary

Plain-English definitions for the words on the JemHealth pages, so a reader does not have to guess.

## Emergency department terms

| Term | Meaning |
|---|---|
| **Acuity** | How sick or urgent a patient is when they arrive. Higher acuity means a more urgent need |
| **ESI (Emergency Severity Index)** | A five-level triage scale used in US emergency departments. A triage nurse assigns a level on arrival, and it decides who is seen first: 1 needs immediate life-saving treatment, 2 is high-risk and should not wait, 3 is stable but needs several resources, 4 needs one resource, 5 needs none |
| **Triage** | The first quick assessment that decides how urgent a patient is |
| **Provider-in-triage** | A process where a clinician sees patients at triage instead of after they wait for a room. In this project it begins in April 2025 and shortens the wait |
| **Median wait to provider** | The middle patient's time, in minutes, from arrival to first contact with a clinician (door-to-provider time). Patients who left without being seen are excluded |
| **Left without being seen (LWBS)** | A patient who leaves the ED before a provider sees them |
| **Median stay (discharged / admitted)** | Minutes from arrival to departure, shown separately because admitted patients include time waiting for an inpatient bed (boarding) |
| **Disposition** | What happens to the patient at the end of the visit: discharged home, admitted, left without being seen, left against medical advice, transferred, or died |
| **Admission rate** | The share of ED visits that end in a hospital admission |

## Clinic access terms

| Term | Meaning |
|---|---|
| **No-show** | A scheduled appointment where the patient does not come and did not cancel |
| **No-show rate** | No-shows ÷ (no-shows + completed visits). Cancellations are excluded, because a cancelled slot can be rebooked; a no-show is lost capacity |
| **Late cancellation** | A cancellation less than 24 hours before the appointment, which is hard to refill |
| **Booking lead time / new-patient wait** | Days between booking an appointment and the visit. "New-patient wait" is the average for completed first visits |
| **Same-day access** | The share of completed visits that were booked on the day they happened |
| **Payer** | Who pays for the care: Commercial, Medicare, Medicaid or Self-Pay |

## Inpatient terms

| Term | Meaning |
|---|---|
| **Inpatient / admission** | A patient who is admitted and stays in a hospital bed, usually overnight or longer |
| **Discharge** | The end of a hospital stay, counted by discharge date |
| **Length of stay (LOS)** | Days from admission to discharge; the page shows the average (ALOS) |
| **30-day readmission** | A patient discharged alive who comes back unplanned within 30 days, for any reason |
| **Index stay** | A discharge eligible for the readmission count: an adult, discharged alive, not transferred, not left against advice, not obstetric, with a full 30 days of follow-up in the data |
| **Unplanned vs planned** | A planned return (for example scheduled chemotherapy) does not count as a readmission |
| **Transition-of-care call** | A nurse phones the patient soon after discharge to check medicines, symptoms and follow-up. Starts July 2025 in this project |
| **Risk adjustment** | A statistical correction so hospitals with sicker patients are compared fairly. This project does not do it |
| **In-hospital mortality** | The share of discharges that ended in death. Not risk-adjusted |
| **Discharge before noon** | The share of live discharges before 12:00, a patient-flow measure |
| **Unit** | A ward, such as the ICU, Pediatric Unit or Cardiac Telemetry |

## Population health and data quality terms

| Term | Meaning |
|---|---|
| **Chronic disease** | A long-term condition such as diabetes or high blood pressure |
| **Population health** | How well a whole group of patients is doing, not one patient at a time |
| **Measure, numerator, denominator** | A measure is a rate. The denominator is the patients who qualify; the numerator is those who meet the goal |
| **HbA1c** | A blood test showing average blood sugar over about 3 months |
| **HbA1c testing** | The share of patients with diabetes who had the test in the year |
| **Poor diabetes control** | The share whose latest HbA1c is above 9.0%, or who had no test |
| **Blood-pressure control** | The share of patients with high blood pressure whose latest reading is below 140/90 |
| **Target** | The goal a measure is compared with (90%, a 20% ceiling and 70% here). Project assumptions |
| **PCP** | Primary care provider |
| **Planted defect** | A deliberate data error added to validate that the quality rules catch it |
| **REJECT / CLEANSE / DEDUPE / EXCLUDE** | Refuse the row / fix and keep it / merge a duplicate / leave out on purpose |
| **PARENT_REJECTED** | A dependent row refused because the patient or encounter it belongs to was refused |

## Reading the numbers

| Term | Meaning |
|---|---|
| **Percentage point (pts)** | The difference between two percentages. The no-show rate went from 14.8% to 10.3%, a change of -4.5 points |
| **Percent vs percentage point** | The same change is about -30% in relative terms. Saying "points" for the plain difference and "percent" for the relative change avoids confusion |
| **Median** | The middle value when all values are lined up. A few extreme values do not move it, which suits waits that have a long tail |
| **Year-over-year (YoY) and PY** | Comparing a measure for the selected year with the year before. With 2024 selected there is no comparison, because there is no 2023 data |
| **Sample size (n) and denominator** | How many records a rate is based on. Tooltips show it, so a rate from a small group is not over-read |

## Report terms

| Term | Meaning |
|---|---|
| **KPI** | Key performance indicator, a headline number shown as a tile |
| **Slicer** | A control (such as Year or Clinic) that filters the page |
| **Synthetic data** | Artificial data generated by a program, with no real patients |
