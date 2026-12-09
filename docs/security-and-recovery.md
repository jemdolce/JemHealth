# Security and recovery

Even though every record is synthetic, the database is secured **as if it held real protected health information**. The same controls apply to a real deployment.

## Principles

- **Minimum necessary:** reports get only the columns they need. `dim_patient` has no name, MRN or birth date, and the `rpt` views expose none (test T18).
- **Least privilege:** permissions are granted to roles, and roles to groups, never to individuals.
- **Deny by default:** a report reader who is not mapped to a clinic sees no appointment rows (test T20).
- **Prove it:** every control has an automated test (T18, T22).

## Roles

| Role | Can read | Identifiers | Intended members (AD group in a domain) |
|---|---|---|---|
| `role_report_reader` | `rpt` views only | none exposed | `GG-JVH-Report-Readers` (managers, Power BI users) |
| `role_analyst` | `rpt`, `caboodle`, `clarity`, `dq` | **masked** | `GG-JVH-Analysts` |
| `role_phi_reader` | `clarity` | unmasked (`UNMASK`) | `GG-JVH-PHI-Auditors` (small, reviewed list) |
| `role_etl` | executes `etl`; writes `stg`, `clarity`, `caboodle`, `dq` | | ETL service account |

### Mapping to Active Directory

On a domain-joined SQL Server the roles would be wired to AD groups like this (CONTOSO is an example domain; replace it with your own):

```sql
CREATE LOGIN [CONTOSO\GG-JVH-Analysts] FROM WINDOWS;
USE JemHealth;
CREATE USER [CONTOSO\GG-JVH-Analysts] FOR LOGIN [CONTOSO\GG-JVH-Analysts];
ALTER ROLE role_analyst ADD MEMBER [CONTOSO\GG-JVH-Analysts];
```

Adding a person to the AD group then grants access, and removing them revokes it. No SQL change is needed, and access reviews happen in AD.

In this project SQL Server runs on a standalone Windows machine that is not joined to a domain. The roles are therefore demonstrated with **database users without logins** (`demo_analyst`, `demo_mgr_northgate`, …). These users cannot sign in at all; an administrator impersonates them with `EXECUTE AS USER` to prove each rule.

## Dynamic data masking

`clarity.patient` masks direct identifiers for anyone without `UNMASK`:

| Column | Mask | Analyst sees |
|---|---|---|
| `first_name`, `last_name` | `partial(1,"xxxx",0)` | `Axxxx` |
| `mrn` | `default()` | `xxxx` |
| `birth_date` | `default()` | `1900-01-01` |

> **Limitation:** masking hides values in query *results*; it is not encryption. A user who can run ad-hoc queries can still infer values with `WHERE` clauses. That is why report users get no access to `clarity` at all (test T22), and masking is only a second layer for analysts.

![Dynamic data masking: the analyst sees masked names, MRNs and birth dates](screenshots/implementation/data-masking.png)

## Row-level security

`sec.policy_department_access` filters `caboodle.fact_appointment`. Clinic managers see only the appointments for locations listed against them in `sec.user_location`. Analysts, the ETL and `db_owner` see everything. The filter also applies through the `rpt` views, so Power BI users get the same restriction.

| User | Mapped location | Sees |
|---|---|---|
| `demo_mgr_northgate` | L02 Northgate | Northgate appointments only (T19) |
| `demo_mgr_eastbrook` | L03 Eastbrook | Eastbrook appointments only |
| `demo_report_reader` | none | nothing (T20) |

![Row-level security: the same count query returns different rows per user](screenshots/implementation/row-level-security.png)

## Backup and recovery

| Item | Setting |
|---|---|
| Recovery model | SIMPLE (the warehouse is rebuildable from the extract) |
| Backup type | Full, `WITH CHECKSUM, COMPRESSION` |
| Verification | `RESTORE VERIFYONLY` after every backup |
| Location | Instance default backup folder (the service account already has write access) |
| Log | `ops.backup_log` |
| **Recovery point objective** | Last backup, or a full rebuild from the extract |
| **Recovery time objective** | Minutes (restore, or run `Build-JemHealth.ps1`) |
| **Restore drill** | [`sql/41_restore_drill.sql`](../sql/41_restore_drill.sql): restores to `JemHealth_RestoreTest`, runs `DBCC CHECKDB`, compares row counts table by table, then drops the copy |

`RESTORE VERIFYONLY` proves the backup is readable and complete, but it does **not** check the data structure, that is why the drill also restores into a separate database and runs `DBCC CHECKDB`. Matching row counts across all 22 warehouse tables is the comparison the drill performs; it is not byte-for-byte equality. In production, backups would also be copied off the host (the 3-2-1 rule); here the host is a single machine, noted as an accepted limitation of a single-machine setup.

![Backup verification: one verified full backup, 46.3 MB compressed](screenshots/implementation/backup-verification.png)

## Other hardening on the host

- SQL Server listens only on the host. No firewall rule for TCP 1433 was added, so nothing on the network can reach it.
- Windows authentication only. No `sa` login is used.
- The SQL Server service runs as its default virtual account (`NT Service\MSSQLSERVER`), not as an administrator.
- `max server memory` is capped (see [architecture.md](architecture.md)).
