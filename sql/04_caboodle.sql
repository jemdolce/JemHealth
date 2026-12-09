/*
Star schema for analysis. Facts hold one row per event at a stated grain; dimensions describe them.
Key -1 is the "Unknown" member, so a fact is not dropped when a lookup fails.
dim_patient carries no names, MRN or birth date (minimum necessary). Names are this project's own.

Sources:
  https://learn.microsoft.com/en-us/power-bi/guidance/star-schema (fact and dimension tables)
  https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/type-2/ (Type 2 history)
  Layer names clarity and caboodle are local names inspired by https://www.vumc.org/vclic/node/194
*/
USE JemHealth;
GO
CREATE TABLE caboodle.dim_date (
    date_key            INT          NOT NULL CONSTRAINT pk_dim_date PRIMARY KEY,   -- yyyymmdd
    calendar_date       DATE         NOT NULL CONSTRAINT uq_dim_date UNIQUE,
    calendar_year       SMALLINT     NOT NULL,
    calendar_quarter    TINYINT      NOT NULL,
    month_number        TINYINT      NOT NULL,
    month_name          VARCHAR(9)   NOT NULL,
    month_start         DATE         NOT NULL,
    year_month          CHAR(7)      NOT NULL,       -- '2025-03' sorts correctly as text
    week_start          DATE         NOT NULL,       -- Monday
    day_of_week_number  TINYINT      NOT NULL,       -- 1 = Monday
    day_name            VARCHAR(9)   NOT NULL,
    is_weekend          BIT          NOT NULL
);

CREATE TABLE caboodle.dim_department (
    department_key      INT IDENTITY NOT NULL CONSTRAINT pk_dim_department PRIMARY KEY,
    department_id       VARCHAR(4)   NOT NULL,
    department_name     NVARCHAR(100) NOT NULL,
    department_type     VARCHAR(12)  NOT NULL,
    specialty           NVARCHAR(50) NOT NULL,
    location_id         CHAR(3)      NOT NULL,
    location_name       NVARCHAR(100) NOT NULL,
    location_type       VARCHAR(10)  NOT NULL
);

-- Type 2 slowly changing dimension: one row per provider per department
-- assignment. Facts link to the row that was valid on the event date
-- ("as was"), so history is not rewritten when a provider moves.
CREATE TABLE caboodle.dim_provider (
    provider_key        INT IDENTITY NOT NULL CONSTRAINT pk_dim_provider PRIMARY KEY,
    provider_id         VARCHAR(6)   NOT NULL,
    provider_name       NVARCHAR(120) NOT NULL,
    credential          VARCHAR(5)   NOT NULL,
    specialty           NVARCHAR(50) NOT NULL,
    department_id       VARCHAR(4)   NOT NULL,
    department_name     NVARCHAR(100) NOT NULL,
    location_name       NVARCHAR(100) NOT NULL,
    effective_from      DATE         NOT NULL,
    effective_to        DATE         NOT NULL,       -- 9999-12-31 for the current row
    is_current          BIT          NOT NULL
);
CREATE INDEX ix_dim_provider_lookup ON caboodle.dim_provider (provider_id, effective_from, effective_to);

CREATE TABLE caboodle.dim_patient (
    patient_key         INT IDENTITY NOT NULL CONSTRAINT pk_dim_patient PRIMARY KEY,
    patient_id          VARCHAR(8)   NOT NULL CONSTRAINT uq_dim_patient UNIQUE,
    sex                 CHAR(1)      NOT NULL,
    age_at_extract      TINYINT      NULL,
    age_band            VARCHAR(5)   NOT NULL,
    race                NVARCHAR(50) NOT NULL,
    ethnicity           NVARCHAR(30) NOT NULL,
    payer_class         VARCHAR(12)  NOT NULL,
    postal_code         CHAR(5)      NOT NULL,
    pcp_provider_id     VARCHAR(6)   NULL,
    pcp_name            NVARCHAR(120) NOT NULL,
    is_deceased         BIT          NOT NULL,
    has_diabetes        BIT          NOT NULL,
    has_hypertension    BIT          NOT NULL,
    has_heart_failure   BIT          NOT NULL,
    has_copd            BIT          NOT NULL
);

CREATE TABLE caboodle.dim_diagnosis (
    diagnosis_key       INT IDENTITY NOT NULL CONSTRAINT pk_dim_diagnosis PRIMARY KEY,
    icd10_code          VARCHAR(8)   NOT NULL,
    description         NVARCHAR(150) NOT NULL,
    category            NVARCHAR(30) NOT NULL
);

CREATE TABLE caboodle.dim_measure (
    measure_code        VARCHAR(12)  NOT NULL CONSTRAINT pk_dim_measure PRIMARY KEY,
    measure_name        NVARCHAR(80) NOT NULL,
    description         NVARCHAR(400) NOT NULL,
    higher_is_better    BIT          NOT NULL,
    target_rate         DECIMAL(5,4) NULL
);

/* Grain: one row per appointment. */
CREATE TABLE caboodle.fact_appointment (
    appointment_id      VARCHAR(9)   NOT NULL CONSTRAINT pk_fact_appointment PRIMARY KEY,
    patient_key         INT          NOT NULL,
    provider_key        INT          NOT NULL,
    department_key      INT          NOT NULL,
    appt_date_key       INT          NOT NULL,
    made_date_key       INT          NOT NULL,
    appt_hour           TINYINT      NOT NULL,
    visit_type          VARCHAR(12)  NOT NULL,
    appt_status         VARCHAR(10)  NOT NULL,
    cancel_reason       VARCHAR(25)  NULL,
    lead_time_days      SMALLINT     NOT NULL,
    patient_age         TINYINT      NOT NULL,
    payer_class         VARCHAR(12)  NOT NULL,
    is_completed        BIT          NOT NULL,
    is_no_show          BIT          NOT NULL,
    is_cancelled        BIT          NOT NULL,
    is_late_cancel      BIT          NOT NULL,     -- cancelled < 24 h before the slot
    is_future           BIT          NOT NULL      -- still SCHEDULED at extract time
);

/* Grain: one row per ED visit. */
CREATE TABLE caboodle.fact_ed_visit (
    encounter_id          VARCHAR(9)   NOT NULL CONSTRAINT pk_fact_ed_visit PRIMARY KEY,
    patient_key           INT          NOT NULL,
    provider_key          INT          NOT NULL,
    arrival_date_key      INT          NOT NULL,
    arrival_dttm          DATETIME2(0) NOT NULL,
    departure_dttm        DATETIME2(0) NOT NULL,
    arrival_hour          TINYINT      NOT NULL,
    acuity_level          TINYINT      NOT NULL,
    arrival_mode          VARCHAR(12)  NOT NULL,
    disposition           VARCHAR(12)  NOT NULL,
    primary_diagnosis_key INT          NOT NULL,
    patient_age           TINYINT      NOT NULL,
    payer_class           VARCHAR(12)  NOT NULL,
    door_to_provider_min  INT          NULL,       -- NULL when never seen (LWBS)
    ed_los_min            INT          NOT NULL,
    is_lwbs               BIT          NOT NULL,
    is_admitted           BIT          NOT NULL,
    is_return_72h         BIT          NOT NULL    -- discharged, then back within 72 h
);

/* Grain: one row per inpatient stay (admission). */
CREATE TABLE caboodle.fact_inpatient_stay (
    encounter_id            VARCHAR(9)   NOT NULL CONSTRAINT pk_fact_inpatient_stay PRIMARY KEY,
    patient_key             INT          NOT NULL,
    attending_provider_key  INT          NOT NULL,
    department_key          INT          NOT NULL,
    admit_date_key          INT          NOT NULL,
    discharge_date_key      INT          NOT NULL,
    admit_dttm              DATETIME2(0) NOT NULL,
    discharge_dttm          DATETIME2(0) NOT NULL,
    admit_source            VARCHAR(12)  NOT NULL,
    discharge_disposition   VARCHAR(12)  NOT NULL,
    primary_diagnosis_key   INT          NOT NULL,
    patient_age             TINYINT      NOT NULL,
    payer_class             VARCHAR(12)  NOT NULL,
    los_days                SMALLINT     NOT NULL,   -- midnights between admit and discharge (min 1)
    los_hours               DECIMAL(7,1) NOT NULL,
    is_planned              BIT          NOT NULL,
    is_expired              BIT          NOT NULL,
    discharged_before_noon  BIT          NOT NULL,
    is_index_eligible       BIT          NOT NULL DEFAULT 0,  -- counts in readmission denominator
    is_readmit_30d          BIT          NOT NULL DEFAULT 0,  -- numerator flag on the INDEX stay
    readmit_encounter_id    VARCHAR(9)   NULL,
    days_to_readmit         SMALLINT     NULL,
    is_readmission          BIT          NOT NULL DEFAULT 0   -- this stay IS someone's readmission
);
CREATE INDEX ix_fact_ip_patient ON caboodle.fact_inpatient_stay (patient_key, admit_dttm);

/* Grain: one row per patient, per measure, per measurement year,
   for patients who are in the measure's denominator. */
CREATE TABLE caboodle.fact_quality_measure (
    patient_key         INT          NOT NULL,
    measure_code        VARCHAR(12)  NOT NULL,
    measurement_year    SMALLINT     NOT NULL,
    pcp_provider_key    INT          NOT NULL,
    in_numerator        BIT          NOT NULL,
    latest_value        DECIMAL(6,1) NULL,
    latest_value_2      DECIMAL(6,1) NULL,     -- diastolic for blood pressure
    latest_value_date   DATE         NULL,
    CONSTRAINT pk_fact_quality_measure PRIMARY KEY (patient_key, measure_code, measurement_year)
);
GO

INSERT caboodle.dim_measure (measure_code, measure_name, description, higher_is_better, target_rate) VALUES
 ('DM_A1C_TEST', N'Diabetes: HbA1c tested',
  N'Patients 18-75 with diabetes and a completed visit in the year who had at least one HbA1c result in the year.', 1, 0.9000),
 ('DM_A1C_POOR', N'Diabetes: HbA1c poor control (>9.0%)',
  N'Same denominator. Numerator: most recent HbA1c in the year is above 9.0%, OR no HbA1c in the year. Lower is better.', 0, 0.2000),
 ('HTN_CONTROL', N'Hypertension: blood pressure controlled (<140/90)',
  N'Patients 18-85 with hypertension diagnosed by 30 June and a completed visit in the year. Numerator: on the latest BP date in the year, lowest systolic <140 AND lowest diastolic <90.', 1, 0.7000);
GO
