<p align="center">
  <img src="docs/banner.svg" alt="JemHealth: A Synthetic Healthcare Analytics System" width="100%">
</p>

[Overview](#overview) · [Architecture](docs/architecture.md) · [Data quality](docs/data-quality.md) · [Dashboards](#explore-the-dashboards) · [Documentation](#technical-documentation)

---

## The story behind JemHealth

Working in hospital IT has given me a firsthand look at the technology that supports patient care. I wanted to explore another side of healthcare technology: the data behind the systems, how it moves, how it is validated, and how it eventually becomes information that people can use to make decisions. That's where JemHealth came from.

I named JemHealth after myself. Pink is my favorite color, so naturally a little of it found its way into JemHealth. A little pink never hurt anybody.

---

## Overview

JemHealth is an end-to-end healthcare data engineering and analytics project built around **Jem Valley Health**, a fictional health system with one hospital and four clinics. It follows synthetic patient data from generation, through a layered SQL Server warehouse that validates and cleans every row, into a dimensional model and a five-page Power BI report. Along the way, tests, logs and independent recomputation make the whole pipeline provable.

> **All data is synthetic.** No real patient, hospital or Epic data is used. The layering idea (a "Clarity-style" operational layer feeding a "Caboodle-style" star schema) is inspired by publicly described hospital reporting architecture; the organization, synthetic records and implementation are specific to JemHealth.

---

## What the project covers

**43 tables · 16 reporting views · 28 data-quality rules · 22 acceptance tests · 51 DAX measures · 56 planted defects**

The five report pages answer the questions a hospital operations or quality team actually asks. The findings below come from the synthetic data and reproduce three changes built into the generator. They show that the pipeline and measures work; they are not findings about real care.

| Question a hospital asks | Page | Result in the synthetic data |
|---|---|---|
| Can patients get appointments, and do they show up? | Patient access | No-show rate **14.8% (2024) to 10.3% (2025)**, with the drop starting when the text-reminder scenario begins |
| Are ED patients seen quickly? | ED operations | Median wait to see a provider **32 minutes before April 2025, 20 minutes after**; patients leaving unseen **2.8% to 1.4%** |
| Are inpatients coming back? | Inpatient quality | 30-day readmissions **10.6% before July 2025, 6.1% after** (not risk-adjusted) |
| Is chronic disease well managed? | Population health | Blood-pressure control **53.7% against a 70% project target**, nearly identical across payers, age bands and providers |
| Can we trust the numbers? | Data quality | **258** issues from **19 of 28** rules; **56 of 56** planted defects caught; **22 of 22** tests passing |

---

## How it is built

| Layer | What it does |
|---|---|
| **Generator** (`generator/`) | Python, standard library only. The same seed, generator version and Python give the same files: about 30,000 patients, activity from 1 Jan 2024 to 31 Dec 2025, three built-in scenario changes, and 56 deliberately planted data errors with an answer key. |
| **`stg`** | The CSV files exactly as received, every column as text, so a bad value is logged instead of stopping the load. |
| **`clarity`** | Typed, constrained tables. 28 data-quality rules refuse, fix, merge or exclude rows and log each one. |
| **`caboodle`** | A star schema: 6 dimensions (including a Type 2 slowly changing provider dimension) and 4 facts. Metric rules are calculated here, once. |
| **`rpt`** | 16 views, the only thing Power BI reads. No names, MRNs or birth dates. |
| **Logbook** (`dq`, `etl`, `qa`, `ops`, `sec`) | Quality rules and issues, run and step logs, 22 acceptance tests, verified backups, and clinic mapping for row-level security. |
| **Power BI** (`powerbi/`) | A Power BI project (version-controllable text files): a star-schema model with 16 relationships, DAX measures, five report pages and a Checks page that recomputes the 27 core measures against SQL. |

---

## Explore the dashboards

<table>
<tr>
<td width="50%" valign="top"><a href="docs/dashboards/patient-access.md"><img src="docs/screenshots/dashboards/patient-access.png" alt="Patient access dashboard"></a><br>Patient access</td>
<td width="50%" valign="top"><a href="docs/dashboards/ed-operations.md"><img src="docs/screenshots/dashboards/ed-operations.png" alt="ED operations dashboard"></a><br>ED operations</td>
</tr>
<tr>
<td width="50%" valign="top"><a href="docs/dashboards/inpatient-quality.md"><img src="docs/screenshots/dashboards/inpatient-quality.png" alt="Inpatient quality dashboard"></a><br>Inpatient quality</td>
<td width="50%" valign="top"><a href="docs/dashboards/population-health.md"><img src="docs/screenshots/dashboards/population-health.png" alt="Population health dashboard"></a><br>Population health</td>
</tr>
<tr>
<td width="50%" valign="top"><a href="docs/dashboards/data-quality.md"><img src="docs/screenshots/dashboards/data-quality.png" alt="Data quality dashboard"></a><br>Data quality</td>
<td width="50%"></td>
</tr>
</table>

---

## What makes it trustworthy

✓ **Every row is accounted for.** Rows received equal rows loaded plus rows refused, merged or excluded, per table, and the log says why.

✓ **Planted defects validate the rules.** 56 known errors across 13 types; test T04 confirms all were caught and T05 confirms nothing else was directly flagged.

✓ **Two ways to get the same number.** The 30-day readmission rate (9.69%) and the no-show rate are recomputed by an independent query and must match.

✓ **Security lives in the database.** Four roles, dynamic data masking on names, MRN and birth date, row-level security by clinic, deny by default, each demonstrated by impersonating a demo user.

✓ **Backups are tested.** A verified full backup, plus a restore script that restores a copy, runs a consistency check and compares row counts table by table.

✓ **The Checks page.** The 27 core measures are recomputed against SQL on their own page.

---

## Technical documentation

| Topic | Document |
|---|---|
| Architecture and infrastructure decisions | [`docs/architecture.md`](docs/architecture.md) |
| How data moves through the pipeline | [`docs/data-pipeline.md`](docs/data-pipeline.md) |
| Tables, layers, keys and constraints | [`docs/data-model.md`](docs/data-model.md) |
| Data quality and the planted defects | [`docs/data-quality.md`](docs/data-quality.md) |
| Measure definitions and abbreviations | [`docs/metric-definitions.md`](docs/metric-definitions.md) |
| Security and recovery | [`docs/security-and-recovery.md`](docs/security-and-recovery.md) |
| The five dashboards, page by page | [`docs/dashboards/`](docs/dashboards/README.md) |
| Design decisions and the rose theme | [`docs/design-decisions.md`](docs/design-decisions.md) |
| Database implementation (constraints, keys, procedures) | [`docs/database-implementation.md`](docs/database-implementation.md) |
| Results and honest limits | [`docs/results-and-limits.md`](docs/results-and-limits.md) |
| Sources and references | [`docs/references.md`](docs/references.md) |
| Glossary of terms | [`docs/glossary.md`](docs/glossary.md) |

---

## Run it yourself

Requirements: Windows, SQL Server 2022 or later (built on 2025 Developer), SSMS, Python 3.10+, Power BI Desktop, PowerShell, and [sqlcmd](https://learn.microsoft.com/sql/tools/sqlcmd/).

```powershell
# Rebuilds everything: generates the extract (same seed, same data), creates the
# database objects, loads the data and runs the 22 tests. It drops and recreates
# the JemHealth database.
.\scripts\Build-JemHealth.ps1

# Then open powerbi\JemHealth.pbip in Power BI Desktop and press Refresh.
```

Read `scripts\Build-JemHealth.ps1` before running it, the header lists the options, such as `-ConfigureInstance` for the first run (it caps SQL Server at 4 GB). The generator's own tests run with `python -m unittest discover -s tests/python -v`.

---

## Honest limits, in short

All data is synthetic and rates are set to be plausible, not taken from a real hospital. The three improvements are built into the generator, so the pages show effects consistent with them, evidence that the measures work, not that any intervention works in real life. The readmission rate is not risk-adjusted; targets are project assumptions; the build reloads a frozen extract, so it proves repeatability, not that new data arrives; and Power BI Desktop must be refreshed by hand. The SQL host is not domain-joined, so roles are designed for Active Directory groups but demonstrated with database-only demo users. Full list: [`docs/results-and-limits.md`](docs/results-and-limits.md).
