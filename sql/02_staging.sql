/*
Landing tables. Every column is NVARCHAR so a bad value (for example a date of "see note")
is logged by the ETL instead of stopping the load. Column order must match the CSV header,
because BULK INSERT maps by position.
*/
USE JemHealth;
GO
CREATE TABLE stg.locations (
    location_id NVARCHAR(200), location_name NVARCHAR(200), location_type NVARCHAR(200),
    city NVARCHAR(200), staffed_beds NVARCHAR(200));

CREATE TABLE stg.departments (
    department_id NVARCHAR(200), department_name NVARCHAR(200), location_id NVARCHAR(200),
    specialty NVARCHAR(200), department_type NVARCHAR(200), staffed_beds NVARCHAR(200));

CREATE TABLE stg.providers (
    provider_id NVARCHAR(200), first_name NVARCHAR(200), last_name NVARCHAR(200),
    credential NVARCHAR(200), specialty NVARCHAR(200), hire_date NVARCHAR(200),
    term_date NVARCHAR(200));

CREATE TABLE stg.provider_department_history (
    provider_id NVARCHAR(200), department_id NVARCHAR(200), effective_from NVARCHAR(200),
    effective_to NVARCHAR(200));

CREATE TABLE stg.icd10_codes (
    icd10_code NVARCHAR(200), description NVARCHAR(200), category NVARCHAR(200));

CREATE TABLE stg.patients (
    patient_id NVARCHAR(200), mrn NVARCHAR(200), first_name NVARCHAR(200),
    last_name NVARCHAR(200), sex NVARCHAR(200), birth_date NVARCHAR(200), race NVARCHAR(200),
    ethnicity NVARCHAR(200), payer_class NVARCHAR(200), postal_code NVARCHAR(200),
    pcp_provider_id NVARCHAR(200), deceased_dttm NVARCHAR(200));

CREATE TABLE stg.patient_conditions (
    patient_id NVARCHAR(200), icd10_code NVARCHAR(200), onset_date NVARCHAR(200));

CREATE TABLE stg.appointments (
    appointment_id NVARCHAR(200), patient_id NVARCHAR(200), provider_id NVARCHAR(200),
    department_id NVARCHAR(200), visit_type NVARCHAR(200), made_dttm NVARCHAR(200),
    appt_dttm NVARCHAR(200), appt_status NVARCHAR(200), cancel_dttm NVARCHAR(200),
    cancel_reason NVARCHAR(200), checkin_dttm NVARCHAR(200), encounter_id NVARCHAR(200));

CREATE TABLE stg.encounters (
    encounter_id NVARCHAR(200), patient_id NVARCHAR(200), encounter_type NVARCHAR(200),
    department_id NVARCHAR(200), provider_id NVARCHAR(200), start_dttm NVARCHAR(200),
    end_dttm NVARCHAR(200), provider_seen_dttm NVARCHAR(200), acuity_level NVARCHAR(200),
    admit_source NVARCHAR(200), disposition NVARCHAR(200), is_planned NVARCHAR(200),
    source_encounter_id NVARCHAR(200), payer_class NVARCHAR(200));

CREATE TABLE stg.diagnoses (
    encounter_id NVARCHAR(200), dx_line NVARCHAR(200), icd10_code NVARCHAR(200),
    is_primary NVARCHAR(200));

CREATE TABLE stg.vitals (
    vital_id NVARCHAR(200), encounter_id NVARCHAR(200), patient_id NVARCHAR(200),
    taken_dttm NVARCHAR(200), systolic_bp NVARCHAR(200), diastolic_bp NVARCHAR(200),
    heart_rate NVARCHAR(200));

CREATE TABLE stg.lab_results (
    lab_result_id NVARCHAR(200), encounter_id NVARCHAR(200), patient_id NVARCHAR(200),
    loinc_code NVARCHAR(200), test_name NVARCHAR(200), result_value NVARCHAR(200),
    result_unit NVARCHAR(200), result_dttm NVARCHAR(200));

-- Answer key written by the generator: which defects were planted on purpose.
CREATE TABLE stg.defect_manifest (
    table_name NVARCHAR(200), record_key NVARCHAR(200), defect_type NVARCHAR(200),
    expected_action NVARCHAR(200));

-- The extract's JSON manifest (seed, extract time, row counts, file hashes).
CREATE TABLE stg.extract_manifest (
    loaded_at DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    manifest_json NVARCHAR(MAX) NOT NULL CHECK (ISJSON(manifest_json) = 1));
GO
