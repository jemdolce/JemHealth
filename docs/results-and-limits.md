# Results and honest limits

*All numbers were checked against SQL or the dashboards; sources are named. The data is synthetic, so "results" means what the pipeline and dashboards show, not facts about any real hospital.*

## What was built, in numbers

| Area | Result |
|---|---|
| Synthetic data | About 30,000 patients, 13 CSV files plus a JSON manifest, 1 Jan 2024 to 31 Dec 2025, seed 20260101 |
| Full load | About 650,000 source rows through staging, clarity and the star schema in 11 seconds |
| Database objects | 43 tables, 16 reporting views, 18 procedures, 3 functions, 87 constraints, 9 schemas |
| Rows reaching the warehouse | 29,995 patients, 144,714 appointments, 18,286 ED visits, 4,290 inpatient stays, 17,993 quality-measure rows |
| Data quality | 28 rules; 258 issues logged from 19 rules; 9 rules found nothing |
| Planted defects | 56 planted across 13 types; 56 caught, 0 missed; no false alarms |
| Acceptance tests | 22 of 22 passing in the recorded validation runs (kept per run in `qa.test_result`) |
| Security | 4 roles, dynamic masking on 4 patient columns, 1 row-level-security policy, deny by default |
| Backup | Verified full backup (46.3 MB compressed); a separate restore-drill script checks a restored copy |
| Power BI | 16 relationships, 51 DAX measures in one measure table, 5 report pages plus a Checks page |

## What the dashboards show

All figures are from the dashboards, checked against SQL. "Built in" means the generator was designed to contain that effect, so finding it shows the pipeline and measures work; it is not a discovery.

| Page | Finding | How to read it |
|---|---|---|
| Patient access | No-show rate 14.8% in 2024, 10.3% in 2025. The drop begins in January 2025, when text reminders started | Consistent with an effect of the reminders. Misses also rise with the wait and are highest for Medicaid and Self-Pay patients in 2025 |
| ED operations | Median wait to see a provider 32 minutes (Jan 2024 to Mar 2025) then 20 minutes (Apr to Dec 2025). Patients leaving unseen 2.8% (2024) to 1.4% (2025) | Consistent with provider-in-triage starting in April 2025 |
| Inpatient quality | 4,270 discharges (2024 to 2025); average stay 3.62 days; 30-day readmission 9.69% overall, 10.6% before July 2025 and 6.1% from July 2025; 2.15% died in hospital; 20.9% discharged before noon | Consistent with transition-of-care calls starting in July 2025, but not a controlled trial and not risk-adjusted |
| Population health | HbA1c testing 91.2% against a 90% target; poor diabetes control 23.2% against a 20% ceiling; blood-pressure control 53.7% against 70%, identical in 2024 and 2025 | The blood-pressure gap is the biggest and appears in every payer group, age band and provider panel, so it points to something system-wide |
| Data quality | 258 issues, 19 of 28 rules fired, 56 of 56 planted defects found, 22 of 22 tests passing. 195 of the 258 are refused dependants | The page describes the pipeline, so it tells you whether to trust the other four |

## How the numbers were proven

| Technique | What it shows |
|---|---|
| Reconciliation | For each table, rows received = rows loaded + refused or merged (test T03) |
| Answer key | 56 planted defects, T04 (no misses) and T05 (no false alarms) |
| Independent recompute | The 30-day readmission rate and the no-show rate are calculated a second way and must match (T14, T15) |
| Checks page in Power BI | The 27 core measures recomputed and matched against SQL |
| Impersonation | Each role runs the same query and sees what its permissions allow (T18 to T22) |
| Restore drill | Restores a backup into a separate database, runs a consistency check and compares row counts on the 22 clarity and caboodle tables |

![Measure validation](screenshots/implementation/measure-validation.png)
*The Checks page, where each core measure is recomputed against SQL and compared.*

## Problems found and what they taught

| What happened | Lesson |
|---|---|
| A no-show check averaged over all appointments and gave 13.3% instead of 14.8% (cancellations were in the denominator) | A rate is its written numerator and denominator. A query that runs can still answer the wrong question |
| The same SQL error (Msg 130, an aggregate over a subquery) happened twice: in the first reconciliation query, and again in the `qa_summary` view | Test the exact code you ship, not a different form of the same query |
| Test results accumulate (22 rows per run), so counting all rows gave 44 | Count the newest run only |
| An instruction to switch off "grand total" on the Population health matrix was wrong for this Power BI version; the control is Row and Column subtotals | Check the real screen before giving click-by-click steps |
| The first load showed 177 clinic visits on 1 Jan 2026 (a public holiday, outside the activity period) | The generator has no holiday calendar; sanity-check against the calendar, not only tests |
| The first rebuild script for the Data quality views stopped at the fourth view | No data was affected, because each view is its own batch. The script is safe to rerun |
| Two generated patients shared the same medical record number | Random identifiers can collide; the generator redraws on a clash, and a test checks that no two patients share one |
| The readmission drop after July 2025 did not show at first | A designed effect has to be larger than the noise. With a few hundred stays a 20% cut was invisible, so the generator's effect was sized to be detectable |

## Honest limits

**About the data**

- Everything is synthetic. Rates are set to be plausible, not taken from a real hospital.
- The patient panel is a sample, not a full census, so bed occupancy is not reported.
- The generator has no holiday calendar, so a few visits fall on public holidays.
- Provider differences were not designed into the data, so the small spread among larger provider panels should not be over-read. Three providers have 2 or fewer patients, so their rates are meaningless (the page says so).

**About the findings**

- The three improvement projects were built into the data. The dashboards show effects consistent with them, which shows the measures behave as designed, not that reminders, provider-in-triage or transition calls work in real life.
- The readmission rate is not risk-adjusted and is not a controlled comparison.
- Targets (90%, 20%, 70%) are project assumptions. The measures are simplified from public quality-measure ideas, not official specifications.

**About the engineering**

- The SQL host is not domain-joined. Roles are designed for Active Directory groups and demonstrated with database-only demo users.
- Each load rebuilds everything, so past loads are not kept (only their log entries). That is right at 650,000 rows; scaling to millions of rows is untested.
- The build reloads a frozen extract, so it proves the pipeline is repeatable, not that new data arrives.
- Scheduled loads are not implemented; the build is run by hand.
- Power BI Desktop does not refresh itself. A scheduled refresh needs the Power BI service and a gateway, which this project does not have.
- Planted defects validate the rules against the seeded scenarios, not that the data has no other problems. Nine rules were not exercised by the seeded defect scenarios.
- Epic-inspired layering only: no Epic software, data or documentation is used.

## Possible next directions

These are honest extensions, not a development plan for this repository:

1. Add a "next day" mode to the generator so reloads show changing data.
2. Make the load incremental and keep history across loads.
3. Add a risk-adjusted readmission comparison with a stated method.
4. Publish to the Power BI service with a gateway so refresh needs no manual step.
5. Join the host to a domain and bind the roles to real Active Directory groups.
