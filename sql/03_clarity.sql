/*
Typed, constrained copy of the source system. The ETL validates first; these constraints
refuse any bad row that slips through. Names are this project's own.

Sources:
  https://learn.microsoft.com/en-us/sql/relational-databases/tables/unique-constraints-and-check-constraints?view=sql-server-ver17 (CHECK, UNIQUE)
  https://learn.microsoft.com/en-us/sql/relational-databases/tables/primary-and-foreign-key-constraints?view=sql-server-ver17 (keys)
  Constraint names (pk_, fk_, ck_, uq_, ux_) are this project's convention.
*/
USE JemHealth;
GO
CREATE TABLE clarity.location (
    location_id     CHAR(3)       NOT NULL CONSTRAINT pk_location PRIMARY KEY,
    location_name   NVARCHAR(100) NOT NULL,
    location_type   VARCHAR(10)   NOT NULL CONSTRAINT ck_location_type CHECK (location_type IN ('HOSPITAL', 'CLINIC')),
    city            NVARCHAR(50)  NOT NULL,
    staffed_beds    SMALLINT      NOT NULL CONSTRAINT ck_location_beds CHECK (staffed_beds >= 0)
);

CREATE TABLE clarity.department (
    department_id   VARCHAR(4)    NOT NULL CONSTRAINT pk_department PRIMARY KEY,
    department_name NVARCHAR(100) NOT NULL,
    location_id     CHAR(3)       NOT NULL CONSTRAINT fk_department_location REFERENCES clarity.location (location_id),
    specialty       NVARCHAR(50)  NOT NULL,
    department_type VARCHAR(12)   NOT NULL CONSTRAINT ck_department_type
                                  CHECK (department_type IN ('EMERGENCY', 'INPATIENT', 'OUTPATIENT')),
    staffed_beds    SMALLINT      NOT NULL CONSTRAINT ck_department_beds CHECK (staffed_beds >= 0)
);

CREATE TABLE clarity.provider (
    provider_id     VARCHAR(6)    NOT NULL CONSTRAINT pk_provider PRIMARY KEY,
    first_name      NVARCHAR(50)  NOT NULL,
    last_name       NVARCHAR(50)  NOT NULL,
    credential      VARCHAR(5)    NOT NULL,
    specialty       NVARCHAR(50)  NOT NULL,
    hire_date       DATE          NOT NULL,
    term_date       DATE          NULL,
    CONSTRAINT ck_provider_dates CHECK (term_date IS NULL OR term_date >= hire_date)
);

CREATE TABLE clarity.provider_department_history (
    provider_id     VARCHAR(6)    NOT NULL CONSTRAINT fk_pdh_provider REFERENCES clarity.provider (provider_id),
    department_id   VARCHAR(4)    NOT NULL CONSTRAINT fk_pdh_department REFERENCES clarity.department (department_id),
    effective_from  DATE          NOT NULL,
    effective_to    DATE          NULL,          -- NULL = current assignment
    CONSTRAINT pk_provider_department_history PRIMARY KEY (provider_id, effective_from),
    CONSTRAINT ck_pdh_dates CHECK (effective_to IS NULL OR effective_to >= effective_from)
);

CREATE TABLE clarity.icd10_code (
    icd10_code      VARCHAR(8)    NOT NULL CONSTRAINT pk_icd10_code PRIMARY KEY,
    description     NVARCHAR(150) NOT NULL,
    category        NVARCHAR(30)  NOT NULL
);

CREATE TABLE clarity.patient (
    patient_id      VARCHAR(8)    NOT NULL CONSTRAINT pk_patient PRIMARY KEY,
    mrn             VARCHAR(12)   NOT NULL CONSTRAINT uq_patient_mrn UNIQUE,
    first_name      NVARCHAR(50)  NOT NULL,
    last_name       NVARCHAR(50)  NOT NULL,
    sex             CHAR(1)       NOT NULL CONSTRAINT ck_patient_sex CHECK (sex IN ('F', 'M', 'X', 'U')),
    birth_date      DATE          NOT NULL,
    race            NVARCHAR(50)  NOT NULL,
    ethnicity       NVARCHAR(30)  NOT NULL,
    payer_class     VARCHAR(12)   NOT NULL CONSTRAINT ck_patient_payer
                                  CHECK (payer_class IN ('Commercial', 'Medicare', 'Medicaid', 'Self-Pay')),
    postal_code     CHAR(5)       NOT NULL,
    pcp_provider_id VARCHAR(6)    NULL CONSTRAINT fk_patient_pcp REFERENCES clarity.provider (provider_id),
    deceased_dttm   DATETIME2(0)  NULL
);

CREATE TABLE clarity.patient_condition (
    patient_id      VARCHAR(8)    NOT NULL CONSTRAINT fk_condition_patient REFERENCES clarity.patient (patient_id),
    icd10_code      VARCHAR(8)    NOT NULL CONSTRAINT fk_condition_code REFERENCES clarity.icd10_code (icd10_code),
    onset_date      DATE          NOT NULL,
    CONSTRAINT pk_patient_condition PRIMARY KEY (patient_id, icd10_code)
);

CREATE TABLE clarity.encounter (
    encounter_id        VARCHAR(9)   NOT NULL CONSTRAINT pk_encounter PRIMARY KEY,
    patient_id          VARCHAR(8)   NOT NULL CONSTRAINT fk_encounter_patient REFERENCES clarity.patient (patient_id),
    encounter_type      VARCHAR(10)  NOT NULL CONSTRAINT ck_encounter_type
                                     CHECK (encounter_type IN ('OUTPATIENT', 'EMERGENCY', 'INPATIENT')),
    department_id       VARCHAR(4)   NOT NULL CONSTRAINT fk_encounter_department REFERENCES clarity.department (department_id),
    provider_id         VARCHAR(6)   NULL CONSTRAINT fk_encounter_provider REFERENCES clarity.provider (provider_id),
    start_dttm          DATETIME2(0) NOT NULL,
    end_dttm            DATETIME2(0) NOT NULL,
    provider_seen_dttm  DATETIME2(0) NULL,
    acuity_level        TINYINT      NULL CONSTRAINT ck_encounter_acuity CHECK (acuity_level BETWEEN 1 AND 5),
    admit_source        VARCHAR(12)  NULL,
    disposition         VARCHAR(12)  NULL,
    is_planned          BIT          NULL,
    source_encounter_id VARCHAR(9)   NULL CONSTRAINT fk_encounter_source REFERENCES clarity.encounter (encounter_id),
    payer_class         VARCHAR(12)  NOT NULL,
    CONSTRAINT ck_encounter_times CHECK (end_dttm >= start_dttm)
);
CREATE INDEX ix_encounter_patient_start ON clarity.encounter (patient_id, start_dttm) INCLUDE (encounter_type, end_dttm);
CREATE INDEX ix_encounter_type_start ON clarity.encounter (encounter_type, start_dttm);

CREATE TABLE clarity.appointment (
    appointment_id  VARCHAR(9)   NOT NULL CONSTRAINT pk_appointment PRIMARY KEY,
    patient_id      VARCHAR(8)   NOT NULL CONSTRAINT fk_appointment_patient REFERENCES clarity.patient (patient_id),
    provider_id     VARCHAR(6)   NOT NULL CONSTRAINT fk_appointment_provider REFERENCES clarity.provider (provider_id),
    department_id   VARCHAR(4)   NOT NULL CONSTRAINT fk_appointment_department REFERENCES clarity.department (department_id),
    visit_type      VARCHAR(12)  NOT NULL,
    made_dttm       DATETIME2(0) NOT NULL,
    appt_dttm       DATETIME2(0) NOT NULL,
    appt_status     VARCHAR(10)  NOT NULL CONSTRAINT ck_appointment_status
                                 CHECK (appt_status IN ('COMPLETED', 'NO_SHOW', 'CANCELLED', 'SCHEDULED')),
    cancel_dttm     DATETIME2(0) NULL,
    cancel_reason   VARCHAR(25)  NULL,
    checkin_dttm    DATETIME2(0) NULL,
    encounter_id    VARCHAR(9)   NULL CONSTRAINT fk_appointment_encounter REFERENCES clarity.encounter (encounter_id),
    CONSTRAINT ck_appointment_made CHECK (made_dttm <= appt_dttm)
);
CREATE INDEX ix_appointment_date ON clarity.appointment (appt_dttm) INCLUDE (appt_status, department_id);

CREATE TABLE clarity.diagnosis (
    encounter_id    VARCHAR(9)   NOT NULL CONSTRAINT fk_diagnosis_encounter REFERENCES clarity.encounter (encounter_id),
    dx_line         TINYINT      NOT NULL,
    icd10_code      VARCHAR(8)   NOT NULL CONSTRAINT fk_diagnosis_code REFERENCES clarity.icd10_code (icd10_code),
    is_primary      BIT          NOT NULL,
    CONSTRAINT pk_diagnosis PRIMARY KEY (encounter_id, dx_line)
);
-- Exactly one primary diagnosis per encounter.
CREATE UNIQUE INDEX ux_diagnosis_one_primary ON clarity.diagnosis (encounter_id) WHERE is_primary = 1;

CREATE TABLE clarity.vital (
    vital_id        VARCHAR(10)  NOT NULL CONSTRAINT pk_vital PRIMARY KEY,
    encounter_id    VARCHAR(9)   NOT NULL CONSTRAINT fk_vital_encounter REFERENCES clarity.encounter (encounter_id),
    patient_id      VARCHAR(8)   NOT NULL CONSTRAINT fk_vital_patient REFERENCES clarity.patient (patient_id),
    taken_dttm      DATETIME2(0) NOT NULL,
    systolic_bp     SMALLINT     NOT NULL CONSTRAINT ck_vital_sbp CHECK (systolic_bp BETWEEN 50 AND 300),
    diastolic_bp    SMALLINT     NOT NULL CONSTRAINT ck_vital_dbp CHECK (diastolic_bp BETWEEN 20 AND 200),
    heart_rate      SMALLINT     NULL CONSTRAINT ck_vital_hr CHECK (heart_rate BETWEEN 20 AND 250)
);
CREATE INDEX ix_vital_patient_taken ON clarity.vital (patient_id, taken_dttm);

CREATE TABLE clarity.lab_result (
    lab_result_id   VARCHAR(10)  NOT NULL CONSTRAINT pk_lab_result PRIMARY KEY,
    encounter_id    VARCHAR(9)   NOT NULL CONSTRAINT fk_lab_encounter REFERENCES clarity.encounter (encounter_id),
    patient_id      VARCHAR(8)   NOT NULL CONSTRAINT fk_lab_patient REFERENCES clarity.patient (patient_id),
    loinc_code      VARCHAR(10)  NOT NULL,
    test_name       NVARCHAR(60) NOT NULL,
    result_value    DECIMAL(4,1) NOT NULL,
    result_unit     VARCHAR(10)  NOT NULL,
    result_dttm     DATETIME2(0) NOT NULL,
    source_value    NVARCHAR(50) NOT NULL,   -- exactly what the source sent, for audit
    source_unit     NVARCHAR(20) NOT NULL,
    was_converted   BIT          NOT NULL DEFAULT 0,
    -- Table-level CHECK: it compares two columns, which a column-level CHECK cannot do.
    CONSTRAINT ck_lab_a1c_range CHECK (loinc_code <> '4548-4' OR result_value BETWEEN 3.0 AND 20.0)
);
CREATE INDEX ix_lab_patient_loinc ON clarity.lab_result (patient_id, loinc_code, result_dttm);
GO
