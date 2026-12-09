/*
Acceptance tests. Run after every load: EXEC qa.usp_run_tests;
Each test records expected and actual values in qa.test_result; the procedure raises an error if any
test fails. Several metrics are recomputed from clarity with a different query than the ETL uses.
*/
USE JemHealth;
GO
CREATE TABLE qa.test_result (
    result_id    INT IDENTITY NOT NULL CONSTRAINT pk_test_result PRIMARY KEY,
    run_at       DATETIME2(0) NOT NULL,
    test_code    VARCHAR(10)  NOT NULL,
    description  NVARCHAR(200) NOT NULL,
    expected     NVARCHAR(100) NOT NULL,
    actual       NVARCHAR(100) NOT NULL,
    passed       BIT          NOT NULL
);
GO
CREATE OR ALTER PROCEDURE qa.usp_record
    @run_at DATETIME2(0), @code VARCHAR(10), @description NVARCHAR(200),
    @expected SQL_VARIANT, @actual SQL_VARIANT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT qa.test_result (run_at, test_code, description, expected, actual, passed)
    VALUES (@run_at, @code, @description,
            ISNULL(CONVERT(NVARCHAR(100), @expected), N'NULL'),
            ISNULL(CONVERT(NVARCHAR(100), @actual), N'NULL'),
            IIF(ISNULL(CONVERT(NVARCHAR(100), @expected), N'NULL') = ISNULL(CONVERT(NVARCHAR(100), @actual), N'NULL'), 1, 0));
END;
GO
CREATE OR ALTER PROCEDURE qa.usp_run_tests
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @now DATETIME2(0) = SYSDATETIME();
    DECLARE @run INT = (SELECT MAX(run_id) FROM etl.run_log WHERE status = 'SUCCEEDED');
    DECLARE @e SQL_VARIANT, @a SQL_VARIANT;
    DECLARE @json NVARCHAR(MAX) = (SELECT TOP (1) manifest_json FROM stg.extract_manifest);

    -- T01-T02: the load ran and staged every row the extract promised
    SET @a = (SELECT status FROM etl.run_log WHERE run_id = (SELECT MAX(run_id) FROM etl.run_log));
    EXEC qa.usp_record @now, 'T01', N'Latest ETL run succeeded', N'SUCCEEDED', @a;

    SET @a = (SELECT COUNT(*)
              FROM OPENJSON(@json, '$.files') f
              CROSS APPLY (SELECT CAST(JSON_VALUE(f.value, '$.rows') AS INT) AS expected_rows) x
              WHERE x.expected_rows <> CASE f.[key]
                    WHEN 'patients.csv'     THEN (SELECT COUNT(*) FROM stg.patients)
                    WHEN 'encounters.csv'   THEN (SELECT COUNT(*) FROM stg.encounters)
                    WHEN 'appointments.csv' THEN (SELECT COUNT(*) FROM stg.appointments)
                    WHEN 'diagnoses.csv'    THEN (SELECT COUNT(*) FROM stg.diagnoses)
                    WHEN 'vitals.csv'       THEN (SELECT COUNT(*) FROM stg.vitals)
                    WHEN 'lab_results.csv'  THEN (SELECT COUNT(*) FROM stg.lab_results)
                    ELSE x.expected_rows END);
    EXEC qa.usp_record @now, 'T02', N'Staged row counts match the extract manifest (files with mismatches)', 0, @a;

    -- T03: reconciliation. Every staged row is either loaded or logged
    WITH recon AS (
        SELECT 'patients' AS t, (SELECT COUNT(*) FROM stg.patients) AS staged, (SELECT COUNT(*) FROM clarity.patient) AS loaded
        UNION ALL SELECT 'encounters', (SELECT COUNT(*) FROM stg.encounters), (SELECT COUNT(*) FROM clarity.encounter)
        UNION ALL SELECT 'appointments', (SELECT COUNT(*) FROM stg.appointments), (SELECT COUNT(*) FROM clarity.appointment)
        UNION ALL SELECT 'diagnoses', (SELECT COUNT(*) FROM stg.diagnoses), (SELECT COUNT(*) FROM clarity.diagnosis)
        UNION ALL SELECT 'vitals', (SELECT COUNT(*) FROM stg.vitals), (SELECT COUNT(*) FROM clarity.vital)
        UNION ALL SELECT 'lab_results', (SELECT COUNT(*) FROM stg.lab_results), (SELECT COUNT(*) FROM clarity.lab_result)
        UNION ALL SELECT 'patient_conditions', (SELECT COUNT(*) FROM stg.patient_conditions), (SELECT COUNT(*) FROM clarity.patient_condition)
    ),
    dropped AS (   -- rows removed: every issue whose action is not CLEANSE
        SELECT i.table_name, COUNT(*) AS n
        FROM dq.issue_log i
        JOIN dq.rule_catalog c ON c.table_name = i.table_name AND c.rule_code = i.rule_code
        WHERE i.run_id = @run AND c.action <> 'CLEANSE'
        GROUP BY i.table_name
    )
    SELECT @a = COUNT(*) FROM recon r LEFT JOIN dropped d ON d.table_name = r.t
    WHERE r.staged <> r.loaded + ISNULL(d.n, 0);
    EXEC qa.usp_record @now, 'T03', N'Staged = loaded + rejected/deduped/excluded, per table (tables out of balance)', 0, @a;

    -- T04-T05: every planted defect was caught, nothing unexplained
    SET @a = (SELECT COUNT(*) FROM stg.defect_manifest m
              WHERE NOT EXISTS (SELECT 1 FROM dq.issue_log i
                                WHERE i.run_id = @run AND i.table_name = m.table_name
                                  AND i.record_key = m.record_key AND i.rule_code = m.defect_type));
    EXEC qa.usp_record @now, 'T04', N'Planted defects not detected by any rule', 0, @a;

    SET @a = (SELECT COUNT(*) FROM dq.issue_log i
              WHERE i.run_id = @run
                AND i.rule_code NOT IN ('PARENT_REJECTED', 'LINKED_ENCOUNTER_REJECTED', 'SOURCE_ENCOUNTER_REJECTED')
                AND NOT EXISTS (SELECT 1 FROM stg.defect_manifest m
                                WHERE m.table_name = i.table_name AND m.record_key = i.record_key
                                  AND m.defect_type = i.rule_code));
    EXEC qa.usp_record @now, 'T05', N'Issues raised on rows that were not planted (false positives)', 0, @a;

    -- T06-T08: facts have exactly one row per source event
    SET @e = (SELECT COUNT(*) FROM clarity.appointment);
    SET @a = (SELECT COUNT(*) FROM caboodle.fact_appointment);
    EXEC qa.usp_record @now, 'T06', N'fact_appointment rows = clarity appointments', @e, @a;

    SET @e = (SELECT COUNT(*) FROM clarity.encounter WHERE encounter_type = 'EMERGENCY');
    SET @a = (SELECT COUNT(*) FROM caboodle.fact_ed_visit);
    EXEC qa.usp_record @now, 'T07', N'fact_ed_visit rows = clarity ED encounters', @e, @a;

    SET @e = (SELECT COUNT(*) FROM clarity.encounter WHERE encounter_type = 'INPATIENT');
    SET @a = (SELECT COUNT(*) FROM caboodle.fact_inpatient_stay);
    EXEC qa.usp_record @now, 'T08', N'fact_inpatient_stay rows = clarity inpatient encounters', @e, @a;

    -- T09-T11: dimensions are well formed
    SET @a = (SELECT COUNT(*) FROM (SELECT provider_id FROM caboodle.dim_provider WHERE provider_key > 0
                                    GROUP BY provider_id HAVING SUM(CAST(is_current AS INT)) <> 1) x);
    EXEC qa.usp_record @now, 'T09', N'Providers without exactly one current SCD2 row', 0, @a;

    SET @a = (SELECT COUNT(*) FROM caboodle.dim_provider a JOIN caboodle.dim_provider b
                ON a.provider_id = b.provider_id AND a.provider_key < b.provider_key
               AND a.effective_from <= b.effective_to AND b.effective_from <= a.effective_to
              WHERE a.provider_key > 0);
    EXEC qa.usp_record @now, 'T10', N'Overlapping SCD2 date ranges', 0, @a;

    SET @a = (SELECT COUNT(*) FROM caboodle.fact_appointment WHERE provider_key = -1 OR department_key = -1)
           + (SELECT COUNT(*) FROM caboodle.fact_inpatient_stay WHERE attending_provider_key = -1 OR department_key = -1 OR primary_diagnosis_key = -1)
           + (SELECT COUNT(*) FROM caboodle.fact_ed_visit WHERE primary_diagnosis_key = -1
                                                           OR (provider_key = -1 AND is_lwbs = 0));
    EXEC qa.usp_record @now, 'T11', N'Fact rows that fell back to the Unknown member', 0, @a;

    SET @e = DATEDIFF(DAY, '2023-01-01', '2026-12-31') + 1;
    SET @a = (SELECT COUNT(DISTINCT calendar_date) FROM caboodle.dim_date);
    EXEC qa.usp_record @now, 'T12', N'dim_date has one row per day, no gaps', @e, @a;

    -- T13: PRV020 moved clinics on 2025-07-01; facts must follow
    SET @a = (SELECT COUNT(*) FROM caboodle.fact_appointment f
              JOIN caboodle.dim_provider p ON p.provider_key = f.provider_key
              JOIN caboodle.dim_date d ON d.date_key = f.appt_date_key
              WHERE p.provider_id = 'PRV020'
                AND ((d.calendar_date < '2025-07-01' AND p.department_id <> 'D200')
                  OR (d.calendar_date >= '2025-07-01' AND p.department_id <> 'D410')));
    EXEC qa.usp_record @now, 'T13', N'SCD2 "as was": PRV020 visits linked to the wrong department row', 0, @a;

    -- T14: readmission rate, recomputed independently
    DECLARE @etl_rate DECIMAL(9,6) = (SELECT CAST(SUM(CAST(is_readmit_30d AS INT)) AS DECIMAL(18,6)) / COUNT(*)
                                      FROM caboodle.fact_inpatient_stay WHERE is_index_eligible = 1);
    DECLARE @check_rate DECIMAL(9,6);
    WITH ip AS (
        SELECT e.encounter_id, e.patient_id, e.start_dttm, e.end_dttm, e.disposition, e.department_id,
               ISNULL(e.is_planned, 0) AS is_planned, d.icd10_code,
               etl.fn_age(p.birth_date, CAST(e.start_dttm AS DATE)) AS age
        FROM clarity.encounter e
        JOIN clarity.patient p ON p.patient_id = e.patient_id
        JOIN clarity.diagnosis d ON d.encounter_id = e.encounter_id AND d.is_primary = 1
        WHERE e.encounter_type = 'INPATIENT'
    ),
    idx AS (
        SELECT * FROM ip
        WHERE age >= 18 AND disposition NOT IN ('EXPIRED', 'TRANSFERRED', 'LEFT_AMA')
          AND department_id <> 'D140' AND icd10_code <> 'Z51.11'
          AND CAST(end_dttm AS DATE) <= '2025-12-01'
    )
    -- SUM cannot wrap a subquery, so the readmitted flag is worked out per row first (CROSS APPLY), then summed.
    SELECT @check_rate = CAST(SUM(f.readmitted) AS DECIMAL(18,6)) / COUNT(*)
    FROM idx
    CROSS APPLY (SELECT CASE WHEN EXISTS (
                SELECT 1 FROM ip r
                WHERE r.patient_id = idx.patient_id AND r.encounter_id <> idx.encounter_id
                  AND r.is_planned = 0 AND r.start_dttm >= idx.end_dttm
                  AND CAST(r.start_dttm AS DATE) <= DATEADD(DAY, 30, CAST(idx.end_dttm AS DATE)))
             THEN 1 ELSE 0 END AS readmitted) f;
    EXEC qa.usp_record @now, 'T14', N'30-day readmission rate: ETL vs independent recompute', @check_rate, @etl_rate;

    -- T15: no-show rate, recomputed from clarity
    DECLARE @ns_etl DECIMAL(9,6) = (SELECT CAST(SUM(CAST(is_no_show AS INT)) AS DECIMAL(18,6))
                                           / SUM(CAST(is_no_show AS INT) + CAST(is_completed AS INT))
                                    FROM caboodle.fact_appointment);
    DECLARE @ns_chk DECIMAL(9,6) = (SELECT CAST(SUM(IIF(appt_status = 'NO_SHOW', 1, 0)) AS DECIMAL(18,6))
                                           / SUM(IIF(appt_status IN ('NO_SHOW', 'COMPLETED'), 1, 0))
                                    FROM clarity.appointment);
    EXEC qa.usp_record @now, 'T15', N'No-show rate: ETL vs clarity recompute', @ns_chk, @ns_etl;

    -- T16: rule sanity checks on the data
    SET @a = (SELECT COUNT(*) FROM caboodle.fact_ed_visit
              WHERE door_to_provider_min < 0 OR ed_los_min < 0 OR door_to_provider_min > ed_los_min);
    EXEC qa.usp_record @now, 'T16', N'ED visits with impossible time intervals', 0, @a;

    SET @a = (SELECT COUNT(*) FROM clarity.appointment
              WHERE appt_status = 'COMPLETED' AND encounter_id IS NULL
                AND appointment_id NOT IN (SELECT record_key FROM dq.issue_log
                                           WHERE run_id = @run AND rule_code = 'LINKED_ENCOUNTER_REJECTED'));
    EXEC qa.usp_record @now, 'T17', N'Completed appointments without a visit encounter (unexplained)', 0, @a;

    -- T18: privacy. No direct identifiers exposed to report users
    SET @a = (SELECT COUNT(*) FROM sys.columns c
              JOIN sys.views v ON v.object_id = c.object_id
              WHERE SCHEMA_NAME(v.schema_id) = 'rpt'
                AND c.name IN ('first_name', 'last_name', 'mrn', 'birth_date', 'patient_id'));
    EXEC qa.usp_record @now, 'T18', N'Identifier columns exposed in rpt views', 0, @a;

    -- T19-T22: security behaves as designed
    DECLARE @l02 INT = (SELECT COUNT(*) FROM caboodle.fact_appointment f
                        JOIN caboodle.dim_department d ON d.department_key = f.department_key
                        WHERE d.location_id = 'L02');
    EXECUTE AS USER = 'demo_mgr_northgate';
        SET @a = (SELECT COUNT(*) FROM rpt.fact_appointment);
    REVERT;
    EXEC qa.usp_record @now, 'T19', N'RLS: Northgate manager sees only Northgate appointments', @l02, @a;

    EXECUTE AS USER = 'demo_report_reader';
        SET @a = (SELECT COUNT(*) FROM rpt.fact_appointment);
    REVERT;
    EXEC qa.usp_record @now, 'T20', N'RLS: reader with no location mapping sees no appointments', 0, @a;

    -- Masking changes what is RETURNED, not what a WHERE clause compares, so
    -- the analyst's view of the data is captured first and checked afterwards.
    DECLARE @seen_by_analyst TABLE (first_name NVARCHAR(50), mrn VARCHAR(12));
    EXECUTE AS USER = 'demo_analyst';
        INSERT @seen_by_analyst SELECT first_name, mrn FROM clarity.patient;
    REVERT;
    SET @a = (SELECT COUNT(*) FROM @seen_by_analyst WHERE first_name LIKE '_xxxx' AND mrn = 'xxxx');
    SET @e = (SELECT COUNT(*) FROM clarity.patient);
    EXEC qa.usp_record @now, 'T21', N'Masking: analyst sees masked names and MRNs on every patient', @e, @a;

    EXECUTE AS USER = 'demo_report_reader';
        SET @a = HAS_PERMS_BY_NAME('clarity.patient', 'OBJECT', 'SELECT');
    REVERT;
    EXEC qa.usp_record @now, 'T22', N'Report reader cannot query clarity tables', 0, @a;

    -- Summary
    SELECT test_code, description, expected, actual,
           CASE passed WHEN 1 THEN 'PASS' ELSE 'FAIL' END AS result
    FROM qa.test_result WHERE run_at = @now ORDER BY test_code;

    DECLARE @failed INT = (SELECT COUNT(*) FROM qa.test_result WHERE run_at = @now AND passed = 0);
    IF @failed > 0
    BEGIN
        DECLARE @msg NVARCHAR(200) = CONCAT(@failed, ' test(s) failed. See qa.test_result.');
        THROW 50100, @msg, 1;
    END;
END;
GO
