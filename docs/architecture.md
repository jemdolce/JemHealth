# Architecture

This document covers the fictional organization, the data flow, and the infrastructure decisions behind JemHealth.

## The fictional organization

**Jem Valley Health** is an invented regional health system with one hospital and four outpatient clinics.

| ID | Location | Type | Services |
|---|---|---|---|
| L01 | Jem Valley Medical Center | Hospital, 150 staffed beds | ED, Med-Surg (60), Cardiac Telemetry (30), ICU (16), Labor & Delivery (24), Pediatrics (20), Endocrinology clinic |
| L02 | Northgate Family Medicine Clinic | Clinic | Family medicine (primary care) |
| L03 | Eastbrook Pediatrics Clinic | Clinic | Pediatric primary care |
| L04 | Southfield Heart & Internal Medicine Clinic | Clinic | Cardiology, internal medicine |
| L05 | Westmere Women's Health Clinic | Clinic | Obstetrics & gynecology, prenatal care |

There are 32 providers (MD, DO, NP, PA, CNM) across nine specialties. The data covers about 30,000 attributed patients, with activity from **1 Jan 2024 to 31 Dec 2025** and appointments booked into early 2026. The extract ran on **2 Jan 2026 02:00**.

> **Scope note.** The patient panel is a sample, not the hospital's full census, so bed occupancy is not reported. A real 150-bed hospital would have several times more admissions.

### Story built into the data

Three fictional improvement projects give the dashboards something to find:

| Date | Initiative | Expected effect |
|---|---|---|
| 1 Jan 2025 | Text-message appointment reminders | No-show rate falls |
| 1 Apr 2025 | Provider-in-triage in the ED | Door-to-provider time falls |
| 1 Jul 2025 | Post-discharge transition-of-care calls | 30-day readmissions fall |

## Data flow

![Architecture diagram: pipeline and logbook](architecture.svg)

```mermaid
flowchart LR
    G["Python generator<br/>(seeded, synthetic)"] -->|CSV extract + manifest| S["stg<br/>raw text"]
    S -->|"etl procedures<br/>validate · type · cleanse"| C["clarity<br/>normalised, constrained"]
    S -.->|rejected rows| DQ["dq.issue_log"]
    C -->|"dimensional build<br/>business rules"| K["caboodle<br/>star schema"]
    K --> R["rpt views<br/>(no identifiers)"]
    R --> PBI["Power BI<br/>5 report pages"]
    K --> QA["qa tests"]
```

| Layer | Purpose | Who can read it |
|---|---|---|
| `stg` | Exact copy of the CSV files as text. Bad values cannot crash the load. | ETL only |
| `clarity` | Typed, normalised source copy with PKs, FKs and CHECK constraints. Identifiers are masked. | Analysts (masked), PHI readers |
| `caboodle` | Star schema: dimensions and facts. All metric rules are calculated here. | Analysts |
| `rpt` | 16 views that Power BI reads, with only the columns reports need (12 over the star schema, 4 over the logbook for the Data quality page). | Report readers |
| `dq`, `etl`, `qa`, `ops`, `sec` | Rules and issues, run logs, tests, backups, row-level security. | Admins and analysts |

## Research: separating operations from reporting

When planning JemHealth I wanted to understand how healthcare organizations separate operational systems from analytical reporting environments. [Vanderbilt University Medical Center's Epic Data Resources](https://www.vumc.org/vclic/node/194) helped inform my understanding of that distinction, and [Penn Medicine's description of Epic Clarity](https://www.med.upenn.edu/dac/epic-clarity-data-warehousing.html) helped inform the reporting-extract concept.

Epic has publicly described a two-tier reporting design:

- **Clarity:** a relational reporting copy refreshed nightly from the live system.
- **Caboodle:** a dimensional data warehouse built for analytics.

I applied that general pattern to JemHealth by building separate staging, relational integration, dimensional and reporting layers. The names "Clarity-style" and "Caboodle-style" acknowledge the architectural inspiration, but the system is independently implemented and does not reproduce Epic's proprietary architecture.

This project **does not use, copy or connect to any Epic Systems software, data or documentation.** It is not an Epic deployment, a training environment, or an implementation based on proprietary Epic documentation.

## Synthetic data

[Synthea](https://synthetichealth.github.io/synthea/) informed my understanding of how synthetic patient histories can support healthcare technology development without real patient records (see the [JAMIA paper](https://academic.oup.com/jamia/article/25/3/230/4098271)). JemHealth uses a custom Python generator instead, tailored to its analytical questions, reproducible operational scenarios and data-quality validation needs.

The generator produces related, longitudinal records (patients, appointments, encounters, conditions, diagnoses, vitals and labs) rather than isolated random rows, because a reporting pipeline and its measures depend on those relationships. Controlling the scenario dates, the known defects and the random seed is what makes the system reproducible and testable.

## Infrastructure decisions

| Decision | Choice | Why |
|---|---|---|
| Memory cap | `max server memory` = **4096 MB** | SQL Server otherwise grows to use most free RAM. 4 GB is plenty for this dataset of about 650,000 rows. |
| Edition | SQL Server 2025 **Developer** (free) | Full Enterprise features (RLS, masking, compression) for non-production use. Scripts need 2022 or later (`GENERATE_SERIES`, granular `UNMASK`). |
| One database, many schemas | `JemHealth` with 9 schemas | Simpler permissions and backups than separate databases. Schemas still separate the layers. |
| Recovery model | SIMPLE | The warehouse can be rebuilt from the extract, so point-in-time log backups add cost without benefit. |
| Active Directory | Documented mapping, not live | The machine is not domain-joined. Roles are designed for AD groups (see [security-and-recovery.md](security-and-recovery.md)). Demo users show that the rules work. |

## Tools

| Tool | Version | Used for |
|---|---|---|
| SQL Server 2025 Developer | 17.x | Database engine |
| SQL Server Management Studio | 22 | Browsing, running scripts, screenshots |
| sqlcmd (go-sqlcmd) | 1.x | Running scripts from PowerShell |
| Python | 3.10+ (no extra packages) | Synthetic data generator and its tests |
| Power BI Desktop | current | Semantic model, DAX, dashboards |
| Git + GitHub | | Version control and portfolio |
| PowerShell 7 | | One-command build |

## How it was built, in order

The automated build ([`scripts/Build-JemHealth.ps1`](../scripts/Build-JemHealth.ps1)) runs four stages: generate, create objects, load, test. That is the execution order. The development order was different, and the two are worth keeping apart.

The work started with the tooling and the generator: installing SQL Server Developer, sqlcmd and Power BI Desktop, writing the seeded Python generator and its tests, then the SQL scripts and a one-command build. A private test build surfaced the first lessons, including a random medical-record-number collision and a readmission effect that was too small to see until the designed effect was made larger than the noise.

From there the database was built bottom-up: the database and its nine schemas, then the staging, clarity and caboodle tables, then the load procedures, the reporting views, security, the backup routine and the 22 acceptance tests. Only after the warehouse loaded cleanly did the reporting layer begin: the Power BI model, the DAX measures and the Checks page that recomputed the core measures against SQL, then the report pages one at a time, with the Patient access page turned into the template the others reused.

The corrections along the way, each caught by comparing against something independent, are recorded in [results-and-limits.md](results-and-limits.md) and [design-decisions.md](design-decisions.md).
