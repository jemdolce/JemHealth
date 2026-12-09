/*
The rpt schema is the contract with Power BI. Report users get SELECT on rpt only; the views
expose no names, MRNs or birth dates. Ownership chaining lets the views read caboodle on the
users' behalf; row-level security still applies to the person querying.
*/
USE JemHealth;
GO
CREATE OR ALTER VIEW rpt.dim_date AS
SELECT date_key, calendar_date, calendar_year, calendar_quarter, month_number, month_name,
       month_start, year_month, week_start, day_of_week_number, day_name, is_weekend
FROM caboodle.dim_date;
GO
CREATE OR ALTER VIEW rpt.dim_department AS
SELECT department_key, department_id, department_name, department_type, specialty,
       location_id, location_name, location_type
FROM caboodle.dim_department;
GO
CREATE OR ALTER VIEW rpt.dim_provider AS
SELECT provider_key, provider_id, provider_name, credential, specialty, department_id,
       department_name, location_name, effective_from, effective_to, is_current
FROM caboodle.dim_provider;
GO
CREATE OR ALTER VIEW rpt.dim_patient AS
SELECT patient_key, sex, age_band, race, ethnicity, payer_class, postal_code, pcp_name,
       is_deceased, has_diabetes, has_hypertension, has_heart_failure, has_copd
FROM caboodle.dim_patient;
GO
CREATE OR ALTER VIEW rpt.dim_diagnosis AS
SELECT diagnosis_key, icd10_code, description, category,
       CONCAT(icd10_code, ' - ', description) AS diagnosis_label
FROM caboodle.dim_diagnosis;
GO
CREATE OR ALTER VIEW rpt.dim_measure AS
SELECT measure_code, measure_name, description, higher_is_better, target_rate
FROM caboodle.dim_measure;
GO
CREATE OR ALTER VIEW rpt.fact_appointment AS
SELECT appointment_id, patient_key, provider_key, department_key, appt_date_key, made_date_key,
       appt_hour, visit_type, appt_status, cancel_reason, lead_time_days, payer_class,
       CASE WHEN patient_age < 18 THEN '0-17' WHEN patient_age < 35 THEN '18-34'
            WHEN patient_age < 50 THEN '35-49' WHEN patient_age < 65 THEN '50-64'
            WHEN patient_age < 75 THEN '65-74' ELSE '75+' END AS age_band_at_visit,
       CASE WHEN lead_time_days = 0 THEN '0 Same day' WHEN lead_time_days <= 7 THEN '1 1-7 days'
            WHEN lead_time_days <= 14 THEN '2 8-14 days' WHEN lead_time_days <= 30 THEN '3 15-30 days'
            ELSE '4 31+ days' END AS lead_time_band,
       is_completed, is_no_show, is_cancelled, is_late_cancel, is_future
FROM caboodle.fact_appointment;
GO
CREATE OR ALTER VIEW rpt.fact_ed_visit AS
SELECT encounter_id, patient_key, provider_key, arrival_date_key, arrival_dttm, departure_dttm,
       arrival_hour, acuity_level, CONCAT('ESI ', acuity_level) AS acuity_label, arrival_mode,
       disposition, primary_diagnosis_key, payer_class, door_to_provider_min, ed_los_min,
       is_lwbs, is_admitted, is_return_72h,
       IIF(disposition = 'DISCHARGED', 1, 0) AS is_discharged
FROM caboodle.fact_ed_visit;
GO
CREATE OR ALTER VIEW rpt.fact_inpatient_stay AS
SELECT encounter_id, patient_key, attending_provider_key, department_key, admit_date_key,
       discharge_date_key, admit_dttm, discharge_dttm, admit_source, discharge_disposition,
       primary_diagnosis_key, payer_class, los_days, los_hours, is_planned, is_expired,
       discharged_before_noon, is_index_eligible, is_readmit_30d, days_to_readmit, is_readmission,
       CASE WHEN patient_age < 18 THEN '0-17' WHEN patient_age < 65 THEN '18-64'
            WHEN patient_age < 75 THEN '65-74' ELSE '75+' END AS age_band_at_admit
FROM caboodle.fact_inpatient_stay;
GO
CREATE OR ALTER VIEW rpt.fact_quality_measure AS
SELECT patient_key, measure_code, measurement_year, pcp_provider_key, in_numerator,
       latest_value, latest_value_2, latest_value_date
FROM caboodle.fact_quality_measure;
GO
/* Shown on every report page so readers know how fresh the data is. */
CREATE OR ALTER VIEW rpt.data_freshness AS
SELECT TOP (1) r.run_id, r.extract_dttm, r.finished_at AS loaded_at, r.seed
FROM etl.run_log r
WHERE r.status = 'SUCCEEDED'
ORDER BY r.run_id DESC;
GO
/* Data-quality results from the latest successful load. */
CREATE OR ALTER VIEW rpt.dq_issue_summary AS
SELECT i.table_name, i.rule_code, c.action, c.description, COUNT(*) AS issue_count
FROM dq.issue_log i
JOIN dq.rule_catalog c ON c.table_name = i.table_name AND c.rule_code = i.rule_code
WHERE i.run_id = (SELECT MAX(run_id) FROM etl.run_log WHERE status = 'SUCCEEDED')
GROUP BY i.table_name, i.rule_code, c.action, c.description;
GO
