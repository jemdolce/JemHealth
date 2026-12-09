/*
Moves data from stg (text) to clarity (typed). Each procedure:
  1. copies staging rows to a #temp table, converting types with TRY_CONVERT;
  2. stamps rule_code with an UPDATE per rule; a row keeps the first rule it fails,
     and value checks run before parent checks so the logged reason is the row's own problem;
  3. writes every stamped row to dq.issue_log;
  4. inserts only clean rows (rule_code IS NULL);
  5. logs rows in, loaded and rejected for reconciliation.

Sources:
  https://www.kimballgroup.com/2007/10/subsystems-of-etl-revisited/ (quality screens, issue log)
  https://ngsp.org/ifccngsp.asp (HbA1c mmol/mol to % conversion)
*/
USE JemHealth;
GO

/*
   Reference data. Small, hand-maintained tables: any bad value should stop
   the load loudly rather than be quietly skipped, so no rules here; the
   table constraints do the checking.
*/
CREATE OR ALTER PROCEDURE etl.usp_load_reference @run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT clarity.location (location_id, location_name, location_type, city, staffed_beds)
    SELECT TRIM(location_id), TRIM(location_name), TRIM(location_type), TRIM(city), CAST(staffed_beds AS SMALLINT)
    FROM stg.locations;

    INSERT clarity.department (department_id, department_name, location_id, specialty, department_type, staffed_beds)
    SELECT TRIM(department_id), TRIM(department_name), TRIM(location_id), TRIM(specialty),
           TRIM(department_type), CAST(staffed_beds AS SMALLINT)
    FROM stg.departments;

    INSERT clarity.provider (provider_id, first_name, last_name, credential, specialty, hire_date, term_date)
    SELECT TRIM(provider_id), TRIM(first_name), TRIM(last_name), TRIM(credential), TRIM(specialty),
           CAST(hire_date AS DATE), TRY_CONVERT(DATE, NULLIF(term_date, ''))
    FROM stg.providers;

    INSERT clarity.provider_department_history (provider_id, department_id, effective_from, effective_to)
    SELECT TRIM(provider_id), TRIM(department_id), CAST(effective_from AS DATE),
           TRY_CONVERT(DATE, NULLIF(effective_to, ''))
    FROM stg.provider_department_history;

    INSERT clarity.icd10_code (icd10_code, description, category)
    SELECT TRIM(icd10_code), TRIM(description), TRIM(category)
    FROM stg.icd10_codes;

    DECLARE @n INT = (SELECT COUNT(*) FROM clarity.location) + (SELECT COUNT(*) FROM clarity.department)
                   + (SELECT COUNT(*) FROM clarity.provider) + (SELECT COUNT(*) FROM clarity.icd10_code);
    EXEC etl.usp_log_step @run_id, 'clarity reference tables', @n, @n, 0;
END;
GO

/*
   Patients
*/
CREATE OR ALTER PROCEDURE etl.usp_load_patients @run_id INT, @extract_dttm DATETIME2(0)
AS
BEGIN
    SET NOCOUNT ON;
    DROP TABLE IF EXISTS #p;

    SELECT TRIM(patient_id)                          AS patient_id,
           TRIM(mrn)                                 AS mrn,
           TRIM(first_name)                          AS first_name,
           TRIM(last_name)                           AS last_name,
           UPPER(TRIM(sex))                          AS sex,
           birth_date                                AS birth_date_raw,
           TRY_CONVERT(DATE, birth_date)             AS birth_date,
           TRIM(race)                                AS race,
           TRIM(ethnicity)                           AS ethnicity,
           TRIM(payer_class)                         AS payer_class,
           TRIM(postal_code)                         AS postal_code,
           NULLIF(TRIM(pcp_provider_id), '')         AS pcp_provider_id,
           TRY_CONVERT(DATETIME2(0), NULLIF(deceased_dttm, '')) AS deceased_dttm,
           ROW_NUMBER() OVER (PARTITION BY TRIM(patient_id) ORDER BY (SELECT NULL)) AS copy_no,  -- copies are identical, so which one is kept does not matter
           CAST(NULL AS VARCHAR(30))                 AS rule_code,
           CAST(NULL AS NVARCHAR(200))               AS bad_value
    INTO #p
    FROM stg.patients;
    DECLARE @rows_in INT = @@ROWCOUNT;

    UPDATE #p SET rule_code = 'DUPLICATE_ROW', bad_value = CONCAT('copy ', copy_no)
    WHERE copy_no > 1;

    UPDATE #p SET rule_code = 'TEST_PATIENT', bad_value = mrn
    WHERE rule_code IS NULL AND mrn LIKE 'ZZTEST%';

    UPDATE #p SET rule_code = 'MISSING_BIRTH_DATE', bad_value = birth_date_raw
    WHERE rule_code IS NULL AND birth_date IS NULL;

    UPDATE #p SET rule_code = 'FUTURE_BIRTH_DATE', bad_value = birth_date_raw
    WHERE rule_code IS NULL AND birth_date > CAST(@extract_dttm AS DATE);

    UPDATE #p SET rule_code = 'INVALID_SEX_CODE', bad_value = sex
    WHERE rule_code IS NULL AND (sex IS NULL OR sex NOT IN ('F', 'M', 'X', 'U'));

    -- CLEANSE: unknown PCP becomes "unattributed" instead of losing the patient.
    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'patients', 'UNKNOWN_PCP', patient_id, pcp_provider_id
    FROM #p
    WHERE rule_code IS NULL AND pcp_provider_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.provider pr WHERE pr.provider_id = #p.pcp_provider_id);

    UPDATE #p SET pcp_provider_id = NULL
    WHERE rule_code IS NULL AND pcp_provider_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.provider pr WHERE pr.provider_id = #p.pcp_provider_id);

    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'patients', rule_code, patient_id, bad_value
    FROM #p WHERE rule_code IS NOT NULL;

    INSERT clarity.patient (patient_id, mrn, first_name, last_name, sex, birth_date, race, ethnicity,
                            payer_class, postal_code, pcp_provider_id, deceased_dttm)
    SELECT patient_id, mrn, first_name, last_name, sex, birth_date, race, ethnicity,
           payer_class, postal_code, pcp_provider_id, deceased_dttm
    FROM #p WHERE rule_code IS NULL;
    DECLARE @loaded INT = @@ROWCOUNT;

    EXEC etl.usp_log_step @run_id, 'clarity patient', @rows_in, @loaded;
END;
GO

/*
   Patient conditions (problem list)
*/
CREATE OR ALTER PROCEDURE etl.usp_load_conditions @run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DROP TABLE IF EXISTS #c;

    SELECT TRIM(patient_id) AS patient_id, TRIM(icd10_code) AS icd10_code,
           TRY_CONVERT(DATE, onset_date) AS onset_date,
           CAST(NULL AS VARCHAR(30)) AS rule_code
    INTO #c FROM stg.patient_conditions;
    DECLARE @rows_in INT = @@ROWCOUNT;

    UPDATE #c SET rule_code = 'UNKNOWN_DX_CODE'
    WHERE NOT EXISTS (SELECT 1 FROM clarity.icd10_code x WHERE x.icd10_code = #c.icd10_code);

    UPDATE #c SET rule_code = 'PARENT_REJECTED'
    WHERE rule_code IS NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.patient p WHERE p.patient_id = #c.patient_id);

    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'patient_conditions', rule_code, CONCAT(patient_id, '|', icd10_code), NULL
    FROM #c WHERE rule_code IS NOT NULL;

    INSERT clarity.patient_condition (patient_id, icd10_code, onset_date)
    SELECT patient_id, icd10_code, onset_date FROM #c WHERE rule_code IS NULL;
    DECLARE @loaded INT = @@ROWCOUNT;

    EXEC etl.usp_log_step @run_id, 'clarity patient_condition', @rows_in, @loaded;
END;
GO

/*
   Encounters (outpatient visits, ED visits, inpatient stays)
*/
CREATE OR ALTER PROCEDURE etl.usp_load_encounters @run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DROP TABLE IF EXISTS #e;

    SELECT TRIM(encounter_id)                                   AS encounter_id,
           TRIM(patient_id)                                     AS patient_id,
           UPPER(TRIM(encounter_type))                          AS encounter_type,
           TRIM(department_id)                                  AS department_id,
           NULLIF(TRIM(provider_id), '')                        AS provider_id,
           CONCAT(start_dttm, ' -> ', end_dttm)                 AS times_raw,
           TRY_CONVERT(DATETIME2(0), start_dttm)                AS start_dttm,
           TRY_CONVERT(DATETIME2(0), end_dttm)                  AS end_dttm,
           TRY_CONVERT(DATETIME2(0), NULLIF(provider_seen_dttm, '')) AS provider_seen_dttm,
           TRY_CONVERT(TINYINT, NULLIF(acuity_level, ''))       AS acuity_level,
           NULLIF(TRIM(admit_source), '')                       AS admit_source,
           NULLIF(TRIM(disposition), '')                        AS disposition,
           TRY_CONVERT(BIT, NULLIF(is_planned, ''))             AS is_planned,
           NULLIF(TRIM(source_encounter_id), '')                AS source_encounter_id,
           TRIM(payer_class)                                    AS payer_class,
           CAST(NULL AS VARCHAR(30))                            AS rule_code,
           CAST(NULL AS NVARCHAR(200))                          AS bad_value
    INTO #e FROM stg.encounters;
    DECLARE @rows_in INT = @@ROWCOUNT;

    -- Value checks first.
    UPDATE #e SET rule_code = 'INVALID_DATETIME', bad_value = times_raw
    WHERE start_dttm IS NULL OR end_dttm IS NULL;

    UPDATE #e SET rule_code = 'END_BEFORE_START', bad_value = times_raw
    WHERE rule_code IS NULL AND end_dttm < start_dttm;

    UPDATE #e SET rule_code = 'UNKNOWN_DEPARTMENT', bad_value = department_id
    WHERE rule_code IS NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.department d WHERE d.department_id = #e.department_id);

    UPDATE #e SET rule_code = 'UNKNOWN_PROVIDER', bad_value = provider_id
    WHERE rule_code IS NULL AND provider_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.provider pr WHERE pr.provider_id = #e.provider_id);

    -- Then parent checks: a patient that was in the extract but rejected is a
    -- different problem from a patient id that never existed.
    UPDATE #e SET rule_code = 'PARENT_REJECTED', bad_value = patient_id
    WHERE rule_code IS NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.patient p WHERE p.patient_id = #e.patient_id)
      AND EXISTS (SELECT 1 FROM stg.patients s WHERE TRIM(s.patient_id) = #e.patient_id);

    UPDATE #e SET rule_code = 'ORPHAN_PATIENT', bad_value = patient_id
    WHERE rule_code IS NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.patient p WHERE p.patient_id = #e.patient_id);

    -- An inpatient stay that came through the ED needs that ED visit.
    UPDATE ip SET rule_code = 'SOURCE_ENCOUNTER_REJECTED', bad_value = ip.source_encounter_id
    FROM #e ip
    JOIN #e ed ON ed.encounter_id = ip.source_encounter_id
    WHERE ip.rule_code IS NULL AND ed.rule_code IS NOT NULL;

    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'encounters', rule_code, encounter_id, bad_value
    FROM #e WHERE rule_code IS NOT NULL;

    -- ED and outpatient first, so inpatient rows can reference their ED visit.
    INSERT clarity.encounter (encounter_id, patient_id, encounter_type, department_id, provider_id,
                              start_dttm, end_dttm, provider_seen_dttm, acuity_level, admit_source,
                              disposition, is_planned, source_encounter_id, payer_class)
    SELECT encounter_id, patient_id, encounter_type, department_id, provider_id, start_dttm, end_dttm,
           provider_seen_dttm, acuity_level, admit_source, disposition, is_planned,
           source_encounter_id, payer_class
    FROM #e WHERE rule_code IS NULL AND encounter_type <> 'INPATIENT';
    DECLARE @loaded INT = @@ROWCOUNT;

    INSERT clarity.encounter (encounter_id, patient_id, encounter_type, department_id, provider_id,
                              start_dttm, end_dttm, provider_seen_dttm, acuity_level, admit_source,
                              disposition, is_planned, source_encounter_id, payer_class)
    SELECT encounter_id, patient_id, encounter_type, department_id, provider_id, start_dttm, end_dttm,
           provider_seen_dttm, acuity_level, admit_source, disposition, is_planned,
           source_encounter_id, payer_class
    FROM #e WHERE rule_code IS NULL AND encounter_type = 'INPATIENT';
    SET @loaded += @@ROWCOUNT;

    EXEC etl.usp_log_step @run_id, 'clarity encounter', @rows_in, @loaded;
END;
GO

/*
   Appointments
*/
CREATE OR ALTER PROCEDURE etl.usp_load_appointments @run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DROP TABLE IF EXISTS #a;

    SELECT TRIM(appointment_id)                                AS appointment_id,
           TRIM(patient_id)                                    AS patient_id,
           TRIM(provider_id)                                   AS provider_id,
           TRIM(department_id)                                 AS department_id,
           TRIM(visit_type)                                    AS visit_type,
           TRY_CONVERT(DATETIME2(0), made_dttm)                AS made_dttm,
           TRY_CONVERT(DATETIME2(0), appt_dttm)                AS appt_dttm,
           appt_status                                         AS status_raw,
           -- Standardise: upper case, trim, spaces/hyphens to underscores, fix spellings.
           CASE REPLACE(REPLACE(UPPER(TRIM(appt_status)), '-', '_'), ' ', '_')
                WHEN 'NOSHOW'   THEN 'NO_SHOW'
                WHEN 'CANCELED' THEN 'CANCELLED'
                ELSE REPLACE(REPLACE(UPPER(TRIM(appt_status)), '-', '_'), ' ', '_')
           END                                                 AS appt_status,
           TRY_CONVERT(DATETIME2(0), NULLIF(cancel_dttm, ''))  AS cancel_dttm,
           NULLIF(TRIM(cancel_reason), '')                     AS cancel_reason,
           TRY_CONVERT(DATETIME2(0), NULLIF(checkin_dttm, '')) AS checkin_dttm,
           NULLIF(TRIM(encounter_id), '')                      AS encounter_id,
           ROW_NUMBER() OVER (PARTITION BY TRIM(appointment_id) ORDER BY (SELECT NULL)) AS copy_no,
           CAST(NULL AS VARCHAR(30))                           AS rule_code,
           CAST(NULL AS NVARCHAR(200))                         AS bad_value
    INTO #a FROM stg.appointments;
    DECLARE @rows_in INT = @@ROWCOUNT;

    UPDATE #a SET rule_code = 'DUPLICATE_ROW', bad_value = CONCAT('copy ', copy_no)
    WHERE copy_no > 1;

    UPDATE #a SET rule_code = 'INVALID_STATUS', bad_value = status_raw
    WHERE rule_code IS NULL
      AND (appt_status IS NULL OR appt_status NOT IN ('COMPLETED', 'NO_SHOW', 'CANCELLED', 'SCHEDULED'));

    UPDATE #a SET rule_code = 'PARENT_REJECTED', bad_value = patient_id
    WHERE rule_code IS NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.patient p WHERE p.patient_id = #a.patient_id);

    -- CLEANSE log: compare with a binary collation. The database default
    -- collation is case-insensitive, so 'completed' = 'COMPLETED' would be TRUE.
    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'appointments', 'NONSTANDARD_STATUS', appointment_id, status_raw
    FROM #a
    WHERE rule_code IS NULL AND status_raw COLLATE Latin1_General_BIN2 <> appt_status;

    -- CLEANSE: keep the appointment, drop a link to an encounter that was rejected.
    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'appointments', 'LINKED_ENCOUNTER_REJECTED', appointment_id, encounter_id
    FROM #a
    WHERE rule_code IS NULL AND encounter_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.encounter e WHERE e.encounter_id = #a.encounter_id);

    UPDATE #a SET encounter_id = NULL
    WHERE rule_code IS NULL AND encounter_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.encounter e WHERE e.encounter_id = #a.encounter_id);

    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'appointments', rule_code, appointment_id, bad_value
    FROM #a WHERE rule_code IS NOT NULL;

    INSERT clarity.appointment (appointment_id, patient_id, provider_id, department_id, visit_type,
                                made_dttm, appt_dttm, appt_status, cancel_dttm, cancel_reason,
                                checkin_dttm, encounter_id)
    SELECT appointment_id, patient_id, provider_id, department_id, visit_type, made_dttm, appt_dttm,
           appt_status, cancel_dttm, cancel_reason, checkin_dttm, encounter_id
    FROM #a WHERE rule_code IS NULL;
    DECLARE @loaded INT = @@ROWCOUNT;

    EXEC etl.usp_log_step @run_id, 'clarity appointment', @rows_in, @loaded;
END;
GO

/*
   Diagnoses
*/
CREATE OR ALTER PROCEDURE etl.usp_load_diagnoses @run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DROP TABLE IF EXISTS #d;

    SELECT TRIM(encounter_id) AS encounter_id, TRY_CONVERT(TINYINT, dx_line) AS dx_line,
           TRIM(icd10_code) AS icd10_code, TRY_CONVERT(BIT, is_primary) AS is_primary,
           CAST(NULL AS VARCHAR(30)) AS rule_code
    INTO #d FROM stg.diagnoses;
    DECLARE @rows_in INT = @@ROWCOUNT;

    UPDATE #d SET rule_code = 'UNKNOWN_DX_CODE'
    WHERE NOT EXISTS (SELECT 1 FROM clarity.icd10_code x WHERE x.icd10_code = #d.icd10_code);

    UPDATE #d SET rule_code = 'PARENT_REJECTED'
    WHERE rule_code IS NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.encounter e WHERE e.encounter_id = #d.encounter_id);

    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'diagnoses', rule_code, CONCAT(encounter_id, '|', dx_line), icd10_code
    FROM #d WHERE rule_code IS NOT NULL;

    INSERT clarity.diagnosis (encounter_id, dx_line, icd10_code, is_primary)
    SELECT encounter_id, dx_line, icd10_code, is_primary FROM #d WHERE rule_code IS NULL;
    DECLARE @loaded INT = @@ROWCOUNT;

    EXEC etl.usp_log_step @run_id, 'clarity diagnosis', @rows_in, @loaded;
END;
GO

/*
   Vitals
*/
CREATE OR ALTER PROCEDURE etl.usp_load_vitals @run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DROP TABLE IF EXISTS #v;

    SELECT TRIM(vital_id) AS vital_id, TRIM(encounter_id) AS encounter_id, TRIM(patient_id) AS patient_id,
           TRY_CONVERT(DATETIME2(0), taken_dttm) AS taken_dttm,
           TRY_CONVERT(SMALLINT, systolic_bp) AS systolic_bp,
           TRY_CONVERT(SMALLINT, diastolic_bp) AS diastolic_bp,
           TRY_CONVERT(SMALLINT, NULLIF(heart_rate, '')) AS heart_rate,
           CONCAT(systolic_bp, '/', diastolic_bp) AS bp_raw,
           CAST(NULL AS VARCHAR(30)) AS rule_code
    INTO #v FROM stg.vitals;
    DECLARE @rows_in INT = @@ROWCOUNT;

    UPDATE #v SET rule_code = 'IMPLAUSIBLE_BP'
    WHERE systolic_bp IS NULL OR diastolic_bp IS NULL
       OR systolic_bp NOT BETWEEN 50 AND 300 OR diastolic_bp NOT BETWEEN 20 AND 200;

    UPDATE #v SET rule_code = 'PARENT_REJECTED'
    WHERE rule_code IS NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.encounter e WHERE e.encounter_id = #v.encounter_id);

    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'vitals', rule_code, vital_id, bp_raw FROM #v WHERE rule_code IS NOT NULL;

    INSERT clarity.vital (vital_id, encounter_id, patient_id, taken_dttm, systolic_bp, diastolic_bp, heart_rate)
    SELECT vital_id, encounter_id, patient_id, taken_dttm, systolic_bp, diastolic_bp, heart_rate
    FROM #v WHERE rule_code IS NULL;
    DECLARE @loaded INT = @@ROWCOUNT;

    EXEC etl.usp_log_step @run_id, 'clarity vital', @rows_in, @loaded;
END;
GO

/*
   Lab results (HbA1c)
*/
CREATE OR ALTER PROCEDURE etl.usp_load_labs @run_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DROP TABLE IF EXISTS #l;

    SELECT TRIM(lab_result_id) AS lab_result_id, TRIM(encounter_id) AS encounter_id,
           TRIM(patient_id) AS patient_id, TRIM(loinc_code) AS loinc_code, TRIM(test_name) AS test_name,
           TRIM(result_value) AS source_value, TRIM(result_unit) AS source_unit,
           TRY_CONVERT(DECIMAL(6,2), TRIM(result_value)) AS numeric_value,
           TRY_CONVERT(DATETIME2(0), result_dttm) AS result_dttm,
           CAST(NULL AS DECIMAL(4,1)) AS result_value,
           CAST(0 AS BIT) AS was_converted,
           CAST(NULL AS VARCHAR(30)) AS rule_code
    INTO #l FROM stg.lab_results;
    DECLARE @rows_in INT = @@ROWCOUNT;

    UPDATE #l SET rule_code = 'NON_NUMERIC_RESULT' WHERE numeric_value IS NULL;

    -- Convert IFCC (mmol/mol) to NGSP (%), the unit the measures use.
    UPDATE #l
    SET result_value  = ROUND(0.09148 * numeric_value + 2.152, 1),
        was_converted = 1
    WHERE rule_code IS NULL AND loinc_code = '4548-4' AND source_unit = 'mmol/mol';

    UPDATE #l SET result_value = ROUND(numeric_value, 1)
    WHERE rule_code IS NULL AND was_converted = 0;

    UPDATE #l SET rule_code = 'IMPLAUSIBLE_RESULT'
    WHERE rule_code IS NULL AND loinc_code = '4548-4' AND result_value NOT BETWEEN 3.0 AND 20.0;

    UPDATE #l SET rule_code = 'PARENT_REJECTED'
    WHERE rule_code IS NULL
      AND NOT EXISTS (SELECT 1 FROM clarity.encounter e WHERE e.encounter_id = #l.encounter_id);

    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'lab_results', 'IFCC_UNIT', lab_result_id, CONCAT(source_value, ' ', source_unit)
    FROM #l WHERE rule_code IS NULL AND was_converted = 1;

    INSERT dq.issue_log (run_id, table_name, rule_code, record_key, bad_value)
    SELECT @run_id, 'lab_results', rule_code, lab_result_id, CONCAT(source_value, ' ', source_unit)
    FROM #l WHERE rule_code IS NOT NULL;

    INSERT clarity.lab_result (lab_result_id, encounter_id, patient_id, loinc_code, test_name, result_value,
                               result_unit, result_dttm, source_value, source_unit, was_converted)
    SELECT lab_result_id, encounter_id, patient_id, loinc_code, test_name, result_value,
           '%', result_dttm, source_value, source_unit, was_converted
    FROM #l WHERE rule_code IS NULL;
    DECLARE @loaded INT = @@ROWCOUNT;

    EXEC etl.usp_log_step @run_id, 'clarity lab_result', @rows_in, @loaded;
END;
GO
