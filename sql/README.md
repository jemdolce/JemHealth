# SQL scripts

These scripts build the whole warehouse. `scripts/Build-JemHealth.ps1` runs them in the order below (plus the generator and the tests). Each filename prefix is its execution order.

| File | What it creates |
|---|---|
| `00_instance_config.sql` | Caps `max server memory` at 4096 MB (run with `-ConfigureInstance`) |
| `01_create_database.sql` | Creates the `JemHealth` database |
| `01b_create_schemas.sql` | Creates the nine schemas |
| `02_staging.sql` | The `stg` landing tables (all text) |
| `03_clarity.sql` | The typed `clarity` tables with keys and CHECK constraints |
| `04_caboodle.sql` | The `caboodle` dimensions and facts |
| `05_dq_and_logging.sql` | The `dq` rule catalogue, issue log, and `etl`/`qa`/`ops` log tables |
| `10_etl_staging.sql` | The staging load procedures |
| `11_etl_clarity.sql` | The clarity load procedures (validation, cleansing, dedupe) |
| `12_etl_caboodle.sql` | The dimensional build and metric rules |
| `13_etl_master.sql` | The `usp_run_full_load` orchestrator |
| `20_reporting_views.sql` | The first 12 `rpt` views over the star schema |
| `21_reporting_views_dq.sql` | The four logbook views for the Data quality page |
| `30_security.sql` | Roles, masking, row-level security, demo users |
| `40_backup.sql` | The verified backup procedure |
| `41_restore_drill.sql` | The restore drill into `JemHealth_RestoreTest` |
| `50_tests.sql` | The 22 acceptance tests |

The generator writes the extract to `data/raw/`, which the build then loads. The build drops and recreates the `JemHealth` database; read `scripts/Build-JemHealth.ps1` before running it.
