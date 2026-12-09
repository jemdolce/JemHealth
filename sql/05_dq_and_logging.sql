/*
Data-quality rule catalogue, issue log and ETL run logging.
Rule actions: REJECT (not loaded, logged), CLEANSE (corrected, loaded), DEDUPE (extra copy dropped),
EXCLUDE (valid row deliberately left out, for example test patients).
*/
USE JemHealth;
GO
CREATE TABLE dq.rule_catalog (
    table_name   VARCHAR(30)   NOT NULL,
    rule_code    VARCHAR(30)   NOT NULL,
    action       VARCHAR(7)    NOT NULL CONSTRAINT ck_rule_action CHECK (action IN ('REJECT', 'CLEANSE', 'DEDUPE', 'EXCLUDE')),
    description  NVARCHAR(300) NOT NULL,
    CONSTRAINT pk_rule_catalog PRIMARY KEY (table_name, rule_code)
);

INSERT dq.rule_catalog (table_name, rule_code, action, description) VALUES
 ('patients',           'DUPLICATE_ROW',             'DEDUPE',  N'Same patient_id appears more than once in the extract.'),
 ('patients',           'TEST_PATIENT',              'EXCLUDE', N'Test record (MRN starts with ZZTEST); never reported.'),
 ('patients',           'MISSING_BIRTH_DATE',        'REJECT',  N'Birth date is blank or not a valid date. Age-based measures cannot be calculated.'),
 ('patients',           'FUTURE_BIRTH_DATE',         'REJECT',  N'Birth date is after the extract date.'),
 ('patients',           'INVALID_SEX_CODE',          'REJECT',  N'Sex is not one of F, M, X, U.'),
 ('patients',           'UNKNOWN_PCP',               'CLEANSE', N'PCP id not in provider table; PCP set to NULL (unattributed).'),
 ('patient_conditions', 'PARENT_REJECTED',           'REJECT',  N'Patient was not loaded, so the condition cannot be.'),
 ('patient_conditions', 'UNKNOWN_DX_CODE',           'REJECT',  N'ICD-10 code not in the code table.'),
 ('encounters',         'PARENT_REJECTED',           'REJECT',  N'Patient exists in the extract but was rejected.'),
 ('encounters',         'ORPHAN_PATIENT',            'REJECT',  N'Patient id does not exist anywhere in the extract.'),
 ('encounters',         'UNKNOWN_DEPARTMENT',        'REJECT',  N'Department id not in department table.'),
 ('encounters',         'UNKNOWN_PROVIDER',          'REJECT',  N'Provider id not in provider table.'),
 ('encounters',         'END_BEFORE_START',          'REJECT',  N'End time is earlier than start time.'),
 ('encounters',         'INVALID_DATETIME',          'REJECT',  N'Start or end is blank or not a valid date-time.'),
 ('encounters',         'SOURCE_ENCOUNTER_REJECTED', 'REJECT',  N'Inpatient stay points to an ED visit that was rejected.'),
 ('appointments',       'DUPLICATE_ROW',             'DEDUPE',  N'Same appointment_id appears more than once.'),
 ('appointments',       'NONSTANDARD_STATUS',        'CLEANSE', N'Status text standardised (case, spaces, spelling).'),
 ('appointments',       'INVALID_STATUS',            'REJECT',  N'Status cannot be mapped to a known value.'),
 ('appointments',       'PARENT_REJECTED',           'REJECT',  N'Patient was not loaded.'),
 ('appointments',       'LINKED_ENCOUNTER_REJECTED', 'CLEANSE', N'Visit encounter was rejected; appointment kept, link set to NULL.'),
 ('diagnoses',          'PARENT_REJECTED',           'REJECT',  N'Encounter was not loaded.'),
 ('diagnoses',          'UNKNOWN_DX_CODE',           'REJECT',  N'ICD-10 code not in the code table.'),
 ('vitals',             'PARENT_REJECTED',           'REJECT',  N'Encounter was not loaded.'),
 ('vitals',             'IMPLAUSIBLE_BP',            'REJECT',  N'Systolic outside 50-300 or diastolic outside 20-200 mmHg.'),
 ('lab_results',        'PARENT_REJECTED',           'REJECT',  N'Encounter was not loaded.'),
 ('lab_results',        'NON_NUMERIC_RESULT',        'REJECT',  N'Result is not a number.'),
 ('lab_results',        'IFCC_UNIT',                 'CLEANSE', N'HbA1c sent in mmol/mol (IFCC); converted to % (NGSP): % = 0.09148 x mmol/mol + 2.152.'),
 ('lab_results',        'IMPLAUSIBLE_RESULT',        'REJECT',  N'HbA1c outside 3-20 % after any conversion.');

CREATE TABLE etl.run_log (
    run_id        INT IDENTITY  NOT NULL CONSTRAINT pk_run_log PRIMARY KEY,
    started_at    DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    finished_at   DATETIME2(0)  NULL,
    status        VARCHAR(10)   NOT NULL DEFAULT 'RUNNING',
    data_path     NVARCHAR(400) NOT NULL,
    extract_dttm  DATETIME2(0)  NULL,
    seed          INT           NULL,
    error_message NVARCHAR(4000) NULL,
    run_by        SYSNAME       NOT NULL DEFAULT ORIGINAL_LOGIN()
);

CREATE TABLE etl.step_log (
    step_id       INT IDENTITY  NOT NULL CONSTRAINT pk_step_log PRIMARY KEY,
    run_id        INT           NOT NULL CONSTRAINT fk_step_run REFERENCES etl.run_log (run_id),
    step_name     VARCHAR(60)   NOT NULL,
    rows_in       INT           NULL,
    rows_loaded   INT           NULL,
    rows_rejected INT           NULL,
    logged_at     DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME()
);

CREATE TABLE dq.issue_log (
    issue_id      INT IDENTITY  NOT NULL CONSTRAINT pk_issue_log PRIMARY KEY,
    run_id        INT           NOT NULL CONSTRAINT fk_issue_run REFERENCES etl.run_log (run_id),
    table_name    VARCHAR(30)   NOT NULL,
    rule_code     VARCHAR(30)   NOT NULL,
    record_key    NVARCHAR(200) NULL,
    bad_value     NVARCHAR(200) NULL,
    logged_at     DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT fk_issue_rule FOREIGN KEY (table_name, rule_code) REFERENCES dq.rule_catalog (table_name, rule_code)
);
CREATE INDEX ix_issue_run ON dq.issue_log (run_id, table_name, rule_code);
GO

CREATE OR ALTER PROCEDURE etl.usp_log_step
    @run_id INT, @step_name VARCHAR(60), @rows_in INT, @rows_loaded INT, @rows_rejected INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    -- EXEC arguments cannot be expressions, so callers may omit the difference and it is worked out here.
    SET @rows_rejected = COALESCE(@rows_rejected, @rows_in - @rows_loaded);
    INSERT etl.step_log (run_id, step_name, rows_in, rows_loaded, rows_rejected)
    VALUES (@run_id, @step_name, @rows_in, @rows_loaded, @rows_rejected);
END;
GO
