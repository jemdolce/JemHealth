/*
Builds the star schema from clarity. Full rebuild on each run: the data is small and a full
rebuild is easy to test. Metric business rules live here so Power BI only counts and divides
(see docs/metric-definitions.md). Measure cohorts are simplified project definitions.

Sources:
  https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/type-2/ (provider history)
  https://ecqi.healthit.gov/sites/default/files/ecqm/measures/CMS122v13.html and https://www.ncqa.org/report-cards/health-plans/state-of-health-care-quality-report/controlling-high-blood-pressure-cbp/ inform the measure concepts; the cohorts here are simplified project definitions.
*/
USE JemHealth;
GO
/* Age in whole years on a given date (birthday not yet reached = one less). */
CREATE OR ALTER FUNCTION etl.fn_age (@birth_date DATE, @on_date DATE)
RETURNS INT
AS
BEGIN
    RETURN DATEDIFF(YEAR, @birth_date, @on_date)
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, @birth_date, @on_date), @birth_date) > @on_date
                THEN 1 ELSE 0 END;
END;
GO
/* yyyymmdd integer key for any date or date-time. */
CREATE OR ALTER FUNCTION etl.fn_date_key (@value DATETIME2(0))
RETURNS INT
AS
BEGIN
    RETURN CONVERT(INT, CONVERT(CHAR(8), @value, 112));
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_build_dimensions @run_id INT, @extract_dttm DATETIME2(0)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @extract_date DATE = CAST(@extract_dttm AS DATE);

    -- dim_date: every day 2023-2026
    TRUNCATE TABLE caboodle.dim_date;
    DECLARE @first DATE = '2023-01-01', @last DATE = '2026-12-31';
    INSERT caboodle.dim_date (date_key, calendar_date, calendar_year, calendar_quarter, month_number,
                              month_name, month_start, year_month, week_start, day_of_week_number,
                              day_name, is_weekend)
    SELECT YEAR(d) * 10000 + MONTH(d) * 100 + DAY(d),
           d, YEAR(d), DATEPART(QUARTER, d), MONTH(d), DATENAME(MONTH, d),
           DATEFROMPARTS(YEAR(d), MONTH(d), 1),
           CONVERT(CHAR(7), d, 126),
           DATEADD(DAY, -dow, d),
           dow + 1,
           DATENAME(WEEKDAY, d),
           CASE WHEN dow >= 5 THEN 1 ELSE 0 END
    FROM (
        SELECT d = DATEADD(DAY, s.value, @first),
               -- 0 = Monday ... 6 = Sunday, whatever the server's DATEFIRST setting
               dow = (DATEPART(WEEKDAY, DATEADD(DAY, s.value, @first)) + @@DATEFIRST - 2) % 7
        FROM GENERATE_SERIES(0, DATEDIFF(DAY, @first, @last)) AS s
    ) AS days;

    -- dim_department
    TRUNCATE TABLE caboodle.dim_department;
    SET IDENTITY_INSERT caboodle.dim_department ON;
    INSERT caboodle.dim_department (department_key, department_id, department_name, department_type,
                                    specialty, location_id, location_name, location_type)
    VALUES (-1, '?', N'Unknown', 'UNKNOWN', N'Unknown', '?', N'Unknown', 'UNKNOWN');
    SET IDENTITY_INSERT caboodle.dim_department OFF;

    INSERT caboodle.dim_department (department_id, department_name, department_type, specialty,
                                    location_id, location_name, location_type)
    SELECT d.department_id, d.department_name, d.department_type, d.specialty,
           l.location_id, l.location_name, l.location_type
    FROM clarity.department d
    JOIN clarity.location l ON l.location_id = d.location_id
    ORDER BY d.department_id;

    -- dim_provider (type 2)
    TRUNCATE TABLE caboodle.dim_provider;
    SET IDENTITY_INSERT caboodle.dim_provider ON;
    INSERT caboodle.dim_provider (provider_key, provider_id, provider_name, credential, specialty,
                                  department_id, department_name, location_name, effective_from,
                                  effective_to, is_current)
    VALUES (-1, '?', N'Not assigned', '?', N'Unknown', '?', N'Unknown', N'Unknown',
            '1900-01-01', '9999-12-31', 1);
    SET IDENTITY_INSERT caboodle.dim_provider OFF;

    INSERT caboodle.dim_provider (provider_id, provider_name, credential, specialty, department_id,
                                  department_name, location_name, effective_from, effective_to, is_current)
    SELECT p.provider_id,
           CONCAT(p.last_name, N', ', p.first_name, N' ', p.credential),
           p.credential, p.specialty, h.department_id, d.department_name, l.location_name,
           h.effective_from,
           ISNULL(h.effective_to, '9999-12-31'),
           CASE WHEN h.effective_to IS NULL THEN 1 ELSE 0 END
    FROM clarity.provider_department_history h
    JOIN clarity.provider p   ON p.provider_id = h.provider_id
    JOIN clarity.department d ON d.department_id = h.department_id
    JOIN clarity.location l   ON l.location_id = d.location_id
    ORDER BY h.provider_id, h.effective_from;

    -- dim_patient (no direct identifiers)
    TRUNCATE TABLE caboodle.dim_patient;
    INSERT caboodle.dim_patient (patient_id, sex, age_at_extract, age_band, race, ethnicity, payer_class,
                                 postal_code, pcp_provider_id, pcp_name, is_deceased, has_diabetes,
                                 has_hypertension, has_heart_failure, has_copd)
    SELECT p.patient_id, p.sex, a.age,
           CASE WHEN a.age < 18 THEN '0-17' WHEN a.age < 35 THEN '18-34' WHEN a.age < 50 THEN '35-49'
                WHEN a.age < 65 THEN '50-64' WHEN a.age < 75 THEN '65-74' ELSE '75+' END,
           p.race, p.ethnicity, p.payer_class, p.postal_code, p.pcp_provider_id,
           ISNULL(CONCAT(pr.last_name, N', ', pr.first_name, N' ', pr.credential), N'Unattributed'),
           CASE WHEN p.deceased_dttm IS NULL THEN 0 ELSE 1 END,
           CASE WHEN EXISTS (SELECT 1 FROM clarity.patient_condition c WHERE c.patient_id = p.patient_id AND c.icd10_code = 'E11.9') THEN 1 ELSE 0 END,
           CASE WHEN EXISTS (SELECT 1 FROM clarity.patient_condition c WHERE c.patient_id = p.patient_id AND c.icd10_code = 'I10')   THEN 1 ELSE 0 END,
           CASE WHEN EXISTS (SELECT 1 FROM clarity.patient_condition c WHERE c.patient_id = p.patient_id AND c.icd10_code = 'I50.9') THEN 1 ELSE 0 END,
           CASE WHEN EXISTS (SELECT 1 FROM clarity.patient_condition c WHERE c.patient_id = p.patient_id AND c.icd10_code = 'J44.9') THEN 1 ELSE 0 END
    FROM clarity.patient p
    CROSS APPLY (SELECT etl.fn_age(p.birth_date, @extract_date) AS age) a
    LEFT JOIN clarity.provider pr ON pr.provider_id = p.pcp_provider_id
    ORDER BY p.patient_id;

    -- dim_diagnosis
    TRUNCATE TABLE caboodle.dim_diagnosis;
    SET IDENTITY_INSERT caboodle.dim_diagnosis ON;
    INSERT caboodle.dim_diagnosis (diagnosis_key, icd10_code, description, category)
    VALUES (-1, '?', N'Unknown', N'Unknown');
    SET IDENTITY_INSERT caboodle.dim_diagnosis OFF;
    INSERT caboodle.dim_diagnosis (icd10_code, description, category)
    SELECT icd10_code, description, category FROM clarity.icd10_code ORDER BY icd10_code;

    DECLARE @n INT = (SELECT COUNT(*) FROM caboodle.dim_patient);
    EXEC etl.usp_log_step @run_id, 'caboodle dimensions (patients)', @n, @n, 0;
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_build_facts @run_id INT, @period_end DATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @n INT, @loaded INT;
    DECLARE @data_through DATE = DATEADD(DAY, -1, @period_end);   -- last day with activity

    -- fact_appointment
    TRUNCATE TABLE caboodle.fact_appointment;
    INSERT caboodle.fact_appointment (appointment_id, patient_key, provider_key, department_key,
                                      appt_date_key, made_date_key, appt_hour, visit_type, appt_status,
                                      cancel_reason, lead_time_days, patient_age, payer_class,
                                      is_completed, is_no_show, is_cancelled, is_late_cancel, is_future)
    SELECT a.appointment_id,
           pt.patient_key,
           ISNULL(dp.provider_key, -1),
           ISNULL(dd.department_key, -1),
           etl.fn_date_key(a.appt_dttm),
           etl.fn_date_key(a.made_dttm),
           DATEPART(HOUR, a.appt_dttm),
           a.visit_type, a.appt_status, a.cancel_reason,
           DATEDIFF(DAY, a.made_dttm, a.appt_dttm),
           etl.fn_age(p.birth_date, CAST(a.appt_dttm AS DATE)),
           p.payer_class,
           IIF(a.appt_status = 'COMPLETED', 1, 0),
           IIF(a.appt_status = 'NO_SHOW', 1, 0),
           IIF(a.appt_status = 'CANCELLED', 1, 0),
           IIF(a.appt_status = 'CANCELLED' AND DATEDIFF(MINUTE, a.cancel_dttm, a.appt_dttm) < 1440, 1, 0),
           IIF(a.appt_status = 'SCHEDULED', 1, 0)
    FROM clarity.appointment a
    JOIN clarity.patient p         ON p.patient_id = a.patient_id
    JOIN caboodle.dim_patient pt   ON pt.patient_id = a.patient_id
    LEFT JOIN caboodle.dim_department dd ON dd.department_id = a.department_id
    -- "As was": the provider row that was valid on the appointment date.
    LEFT JOIN caboodle.dim_provider dp ON dp.provider_id = a.provider_id
         AND CAST(a.appt_dttm AS DATE) BETWEEN dp.effective_from AND dp.effective_to;
    SET @loaded = @@ROWCOUNT;
    SET @n = (SELECT COUNT(*) FROM clarity.appointment);
    EXEC etl.usp_log_step @run_id, 'caboodle fact_appointment', @n, @loaded;

    -- fact_ed_visit
    TRUNCATE TABLE caboodle.fact_ed_visit;
    INSERT caboodle.fact_ed_visit (encounter_id, patient_key, provider_key, arrival_date_key, arrival_dttm,
                                   departure_dttm, arrival_hour, acuity_level, arrival_mode, disposition,
                                   primary_diagnosis_key, patient_age, payer_class, door_to_provider_min,
                                   ed_los_min, is_lwbs, is_admitted, is_return_72h)
    SELECT e.encounter_id,
           pt.patient_key,
           ISNULL(dp.provider_key, -1),
           etl.fn_date_key(e.start_dttm),
           e.start_dttm, e.end_dttm,
           DATEPART(HOUR, e.start_dttm),
           e.acuity_level, e.admit_source, e.disposition,
           ISNULL(dx.diagnosis_key, -1),
           etl.fn_age(p.birth_date, CAST(e.start_dttm AS DATE)),
           e.payer_class,
           DATEDIFF(SECOND, e.start_dttm, e.provider_seen_dttm) / 60,
           DATEDIFF(SECOND, e.start_dttm, e.end_dttm) / 60,
           IIF(e.disposition = 'LWBS', 1, 0),
           IIF(e.disposition = 'ADMITTED', 1, 0),
           0
    FROM clarity.encounter e
    JOIN clarity.patient p       ON p.patient_id = e.patient_id
    JOIN caboodle.dim_patient pt ON pt.patient_id = e.patient_id
    LEFT JOIN caboodle.dim_provider dp ON dp.provider_id = e.provider_id
         AND CAST(e.start_dttm AS DATE) BETWEEN dp.effective_from AND dp.effective_to
    LEFT JOIN clarity.diagnosis d ON d.encounter_id = e.encounter_id AND d.is_primary = 1
    LEFT JOIN caboodle.dim_diagnosis dx ON dx.icd10_code = d.icd10_code
    WHERE e.encounter_type = 'EMERGENCY';
    SET @loaded = @@ROWCOUNT;

    -- 72-hour return: a discharged patient arrives at the ED again within 72 h.
    UPDATE f SET is_return_72h = 1
    FROM caboodle.fact_ed_visit f
    WHERE f.disposition = 'DISCHARGED'
      AND EXISTS (SELECT 1 FROM caboodle.fact_ed_visit n
                  WHERE n.patient_key = f.patient_key
                    AND n.arrival_dttm > f.departure_dttm
                    AND n.arrival_dttm <= DATEADD(HOUR, 72, f.departure_dttm));

    SET @n = (SELECT COUNT(*) FROM clarity.encounter WHERE encounter_type = 'EMERGENCY');
    EXEC etl.usp_log_step @run_id, 'caboodle fact_ed_visit', @n, @loaded;

    -- fact_inpatient_stay
    TRUNCATE TABLE caboodle.fact_inpatient_stay;
    INSERT caboodle.fact_inpatient_stay (encounter_id, patient_key, attending_provider_key, department_key,
                                         admit_date_key, discharge_date_key, admit_dttm, discharge_dttm,
                                         admit_source, discharge_disposition, primary_diagnosis_key,
                                         patient_age, payer_class, los_days, los_hours, is_planned,
                                         is_expired, discharged_before_noon)
    SELECT e.encounter_id,
           pt.patient_key,
           ISNULL(dp.provider_key, -1),
           ISNULL(dd.department_key, -1),
           etl.fn_date_key(e.start_dttm),
           etl.fn_date_key(e.end_dttm),
           e.start_dttm, e.end_dttm,
           e.admit_source, e.disposition,
           ISNULL(dx.diagnosis_key, -1),
           etl.fn_age(p.birth_date, CAST(e.start_dttm AS DATE)),
           e.payer_class,
           -- Length of stay counts midnights; a same-day stay counts as 1 day.
           IIF(DATEDIFF(DAY, e.start_dttm, e.end_dttm) < 1, 1, DATEDIFF(DAY, e.start_dttm, e.end_dttm)),
           CAST(DATEDIFF(MINUTE, e.start_dttm, e.end_dttm) / 60.0 AS DECIMAL(7,1)),
           ISNULL(e.is_planned, 0),
           IIF(e.disposition = 'EXPIRED', 1, 0),
           IIF(e.disposition <> 'EXPIRED' AND DATEPART(HOUR, e.end_dttm) < 12, 1, 0)
    FROM clarity.encounter e
    JOIN clarity.patient p       ON p.patient_id = e.patient_id
    JOIN caboodle.dim_patient pt ON pt.patient_id = e.patient_id
    LEFT JOIN caboodle.dim_department dd ON dd.department_id = e.department_id
    LEFT JOIN caboodle.dim_provider dp ON dp.provider_id = e.provider_id
         AND CAST(e.start_dttm AS DATE) BETWEEN dp.effective_from AND dp.effective_to
    LEFT JOIN clarity.diagnosis d ON d.encounter_id = e.encounter_id AND d.is_primary = 1
    LEFT JOIN caboodle.dim_diagnosis dx ON dx.icd10_code = d.icd10_code
    WHERE e.encounter_type = 'INPATIENT';
    SET @loaded = @@ROWCOUNT;

    /* Readmission denominator (index stays). Exclusions, each with a reason:
         - under 18 at admission             adult measure
         - died, transferred out, left AMA   no normal discharge to follow up
         - obstetric unit (D140)             deliveries are not comparable
         - chemotherapy admission (Z51.11)   planned, scheduled cancer care
         - discharged in the last 30 days    follow-up window not complete yet */
    UPDATE f SET is_index_eligible = 1
    FROM caboodle.fact_inpatient_stay f
    JOIN caboodle.dim_department d ON d.department_key = f.department_key
    JOIN caboodle.dim_diagnosis x  ON x.diagnosis_key = f.primary_diagnosis_key
    WHERE f.patient_age >= 18
      AND f.discharge_disposition NOT IN ('EXPIRED', 'TRANSFERRED', 'LEFT_AMA')
      AND d.department_id <> 'D140'
      AND x.icd10_code <> 'Z51.11'
      AND CAST(f.discharge_dttm AS DATE) <= DATEADD(DAY, -30, @data_through);

    /* Numerator: the FIRST unplanned admission within 30 days of discharge. */
    UPDATE i
    SET is_readmit_30d       = 1,
        readmit_encounter_id = r.encounter_id,
        days_to_readmit      = DATEDIFF(DAY, CAST(i.discharge_dttm AS DATE), CAST(r.admit_dttm AS DATE))
    FROM caboodle.fact_inpatient_stay i
    CROSS APPLY (
        SELECT TOP (1) n.encounter_id, n.admit_dttm
        FROM caboodle.fact_inpatient_stay n
        WHERE n.patient_key = i.patient_key
          AND n.encounter_id <> i.encounter_id
          AND n.admit_dttm >= i.discharge_dttm
          AND DATEDIFF(DAY, CAST(i.discharge_dttm AS DATE), CAST(n.admit_dttm AS DATE)) <= 30
          AND n.is_planned = 0
        ORDER BY n.admit_dttm
    ) r
    WHERE i.is_index_eligible = 1;

    UPDATE r SET is_readmission = 1
    FROM caboodle.fact_inpatient_stay r
    WHERE EXISTS (SELECT 1 FROM caboodle.fact_inpatient_stay i WHERE i.readmit_encounter_id = r.encounter_id);

    SET @n = (SELECT COUNT(*) FROM clarity.encounter WHERE encounter_type = 'INPATIENT');
    EXEC etl.usp_log_step @run_id, 'caboodle fact_inpatient_stay', @n, @loaded;
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_build_quality_measures @run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    TRUNCATE TABLE caboodle.fact_quality_measure;

    /* People seen in clinic each measurement year (completed visit). */
    DROP TABLE IF EXISTS #seen;
    SELECT DISTINCT e.patient_id, CAST(YEAR(e.start_dttm) AS SMALLINT) AS y
    INTO #seen
    FROM clarity.encounter e
    WHERE e.encounter_type = 'OUTPATIENT' AND YEAR(e.start_dttm) IN (2024, 2025);

    /* Shared eligibility: alive for the whole year; PCP as of 31 December. */
    DROP TABLE IF EXISTS #base;
    SELECT s.patient_id, s.y, pt.patient_key, p.birth_date,
           etl.fn_age(p.birth_date, DATEFROMPARTS(s.y, 12, 31)) AS age_dec31,
           ISNULL(pcp.provider_key, -1) AS pcp_provider_key
    INTO #base
    FROM #seen s
    JOIN clarity.patient p       ON p.patient_id = s.patient_id
    JOIN caboodle.dim_patient pt ON pt.patient_id = s.patient_id
    LEFT JOIN caboodle.dim_provider pcp ON pcp.provider_id = p.pcp_provider_id
         AND DATEFROMPARTS(s.y, 12, 31) BETWEEN pcp.effective_from AND pcp.effective_to
    WHERE p.deceased_dttm IS NULL OR p.deceased_dttm >= DATEFROMPARTS(s.y + 1, 1, 1);

    -- Diabetes measures
    WITH dm AS (
        SELECT b.*
        FROM #base b
        JOIN clarity.patient_condition c ON c.patient_id = b.patient_id
             AND c.icd10_code = 'E11.9' AND c.onset_date <= DATEFROMPARTS(b.y, 12, 31)
        WHERE b.age_dec31 BETWEEN 18 AND 75
    ),
    latest_a1c AS (
        SELECT l.patient_id, YEAR(l.result_dttm) AS y, l.result_value, CAST(l.result_dttm AS DATE) AS result_date,
               ROW_NUMBER() OVER (PARTITION BY l.patient_id, YEAR(l.result_dttm) ORDER BY l.result_dttm DESC) AS rn
        FROM clarity.lab_result l
        WHERE l.loinc_code = '4548-4'
    )
    INSERT caboodle.fact_quality_measure (patient_key, measure_code, measurement_year, pcp_provider_key,
                                          in_numerator, latest_value, latest_value_2, latest_value_date)
    SELECT dm.patient_key, m.measure_code, dm.y, dm.pcp_provider_key,
           CASE m.measure_code
                WHEN 'DM_A1C_TEST' THEN IIF(a.patient_id IS NOT NULL, 1, 0)
                WHEN 'DM_A1C_POOR' THEN IIF(a.patient_id IS NULL OR a.result_value > 9.0, 1, 0)
           END,
           a.result_value, NULL, a.result_date
    FROM dm
    CROSS JOIN (VALUES ('DM_A1C_TEST'), ('DM_A1C_POOR')) AS m (measure_code)
    LEFT JOIN latest_a1c a ON a.patient_id = dm.patient_id AND a.y = dm.y AND a.rn = 1;

    -- Hypertension control
    WITH htn AS (
        SELECT b.*
        FROM #base b
        JOIN clarity.patient_condition c ON c.patient_id = b.patient_id
             AND c.icd10_code = 'I10' AND c.onset_date <= DATEFROMPARTS(b.y, 6, 30)
        WHERE b.age_dec31 BETWEEN 18 AND 85
    ),
    bp_day AS (   -- several readings on one day: use the lowest of each
        SELECT v.patient_id, YEAR(v.taken_dttm) AS y, CAST(v.taken_dttm AS DATE) AS reading_date,
               MIN(v.systolic_bp) AS sbp, MIN(v.diastolic_bp) AS dbp
        FROM clarity.vital v
        GROUP BY v.patient_id, YEAR(v.taken_dttm), CAST(v.taken_dttm AS DATE)
    ),
    latest_bp AS (
        SELECT bp_day.*, ROW_NUMBER() OVER (PARTITION BY patient_id, y ORDER BY reading_date DESC) AS rn
        FROM bp_day
    )
    INSERT caboodle.fact_quality_measure (patient_key, measure_code, measurement_year, pcp_provider_key,
                                          in_numerator, latest_value, latest_value_2, latest_value_date)
    SELECT h.patient_key, 'HTN_CONTROL', h.y, h.pcp_provider_key,
           IIF(bp.sbp < 140 AND bp.dbp < 90, 1, 0),
           bp.sbp, bp.dbp, bp.reading_date
    FROM htn h
    LEFT JOIN latest_bp bp ON bp.patient_id = h.patient_id AND bp.y = h.y AND bp.rn = 1;

    DECLARE @n INT = (SELECT COUNT(*) FROM caboodle.fact_quality_measure);
    EXEC etl.usp_log_step @run_id, 'caboodle fact_quality_measure', @n, @n, 0;
END;
GO
