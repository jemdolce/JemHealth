/*
Four reporting views for the Data quality page. They read only logbook tables (dq, etl, qa and
the stg manifest), never patient data. Safe to re-run (CREATE OR ALTER); changes no tables or data.
*/
USE JemHealth;
GO

/* 1. Every rule in the catalogue with how many problems it found in the latest
      successful load. A rule that found nothing shows 0 and fired = 'No'. */
CREATE OR ALTER VIEW rpt.dq_rule_status AS
SELECT c.table_name,
       c.rule_code,
       c.action,
       c.description,
       COALESCE(x.n, 0) AS issue_count,
       CASE WHEN x.n > 0 THEN 'Yes' ELSE 'No' END AS fired
FROM dq.rule_catalog c
LEFT JOIN (SELECT table_name, rule_code, COUNT(*) AS n
           FROM dq.issue_log
           WHERE run_id = (SELECT MAX(run_id) FROM etl.run_log WHERE status = 'SUCCEEDED')
           GROUP BY table_name, rule_code) x
       ON x.table_name = c.table_name AND x.rule_code = c.rule_code;
GO

/* 2. Rows received vs rows kept, per table, from the latest successful load.
      rows_refused includes rows refused, duplicates merged and test records left out. */
CREATE OR ALTER VIEW rpt.etl_reconciliation AS
SELECT REPLACE(s.step_name, 'clarity ', '') AS table_name,
       s.rows_in       AS rows_received,
       s.rows_loaded   AS rows_kept,
       s.rows_rejected AS rows_refused
FROM etl.step_log s
WHERE s.run_id = (SELECT MAX(run_id) FROM etl.run_log WHERE status = 'SUCCEEDED')
  AND s.step_name LIKE 'clarity %'
  AND s.step_name <> 'clarity reference tables';
GO

/* 3. One row per load: when, how long, did it work, and who started it.
      The person's account name is deliberately not exposed. */
CREATE OR ALTER VIEW rpt.etl_run_history AS
SELECT r.run_id,
       r.started_at,
       r.finished_at,
       DATEDIFF(SECOND, r.started_at, r.finished_at) AS duration_seconds,
       r.status AS run_status,
       CASE WHEN r.run_by LIKE 'NT SERVICE%' THEN 'Scheduled job' ELSE 'Manual run' END AS started_by
FROM etl.run_log r;
GO

/* 4. One row: the newest test run and the planted-defect check. Tests are
      counted for the latest run only (qa.test_result keeps every run). */
CREATE OR ALTER VIEW rpt.qa_summary AS
SELECT t.tests_total,
       t.tests_passed,
       t.tests_run_at,
       d.defects_planted,
       d.defects_detected
FROM (SELECT COUNT(*) AS tests_total,
             SUM(CAST(passed AS int)) AS tests_passed,
             MAX(run_at) AS tests_run_at
      FROM qa.test_result
      WHERE run_at = (SELECT MAX(run_at) FROM qa.test_result)) t
CROSS JOIN
     (SELECT COUNT(*) AS defects_planted,
             SUM(CASE WHEN a.hit IS NOT NULL THEN 1 ELSE 0 END) AS defects_detected
      FROM stg.defect_manifest m
      OUTER APPLY (SELECT TOP (1) 1 AS hit
                   FROM dq.issue_log i
                   WHERE i.run_id = (SELECT MAX(run_id) FROM etl.run_log WHERE status = 'SUCCEEDED')
                     AND i.table_name = m.table_name
                     AND i.record_key = m.record_key
                     AND i.rule_code  = m.defect_type) a) d;
GO

/* Quick check after running: each should return rows. */
SELECT 'dq_rule_status' AS view_name, COUNT(*) AS row_count FROM rpt.dq_rule_status
UNION ALL SELECT 'etl_reconciliation', COUNT(*) FROM rpt.etl_reconciliation
UNION ALL SELECT 'etl_run_history', COUNT(*) FROM rpt.etl_run_history
UNION ALL SELECT 'qa_summary', COUNT(*) FROM rpt.qa_summary;
GO
