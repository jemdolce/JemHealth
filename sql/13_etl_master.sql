/*
Runs the whole pipeline in order and records the outcome.
  EXEC etl.usp_run_full_load @DataPath = N'<folder containing the extract CSV files>';
On failure the run is marked FAILED with the error message and the error is re-thrown.
*/
USE JemHealth;
GO
CREATE OR ALTER PROCEDURE etl.usp_clear_warehouse
AS
BEGIN
    SET NOCOUNT ON;
    -- Facts and dimensions (no foreign keys, so TRUNCATE is allowed).
    TRUNCATE TABLE caboodle.fact_quality_measure;
    TRUNCATE TABLE caboodle.fact_inpatient_stay;
    TRUNCATE TABLE caboodle.fact_ed_visit;
    TRUNCATE TABLE caboodle.fact_appointment;
    -- Clarity: children before parents, because of the foreign keys.
    DELETE clarity.lab_result;
    DELETE clarity.vital;
    DELETE clarity.diagnosis;
    DELETE clarity.appointment;
    UPDATE clarity.encounter SET source_encounter_id = NULL WHERE source_encounter_id IS NOT NULL;
    DELETE clarity.encounter;
    DELETE clarity.patient_condition;
    DELETE clarity.patient;
    DELETE clarity.icd10_code;
    DELETE clarity.provider_department_history;
    DELETE clarity.provider;
    DELETE clarity.department;
    DELETE clarity.location;
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_run_full_load
    @DataPath NVARCHAR(400)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    INSERT etl.run_log (data_path) VALUES (@DataPath);
    DECLARE @run_id INT = SCOPE_IDENTITY();

    BEGIN TRY
        EXEC etl.usp_load_staging @run_id, @DataPath;

        DECLARE @json NVARCHAR(MAX) = (SELECT TOP (1) manifest_json FROM stg.extract_manifest);
        DECLARE @extract_dttm DATETIME2(0) = JSON_VALUE(@json, '$.extract_dttm');
        DECLARE @period_end   DATE         = JSON_VALUE(@json, '$.activity_period[1]');
        DECLARE @seed         INT          = JSON_VALUE(@json, '$.seed');
        IF @extract_dttm IS NULL OR @period_end IS NULL
            THROW 50001, 'Extract manifest is missing extract_dttm or activity_period.', 1;

        UPDATE etl.run_log SET extract_dttm = @extract_dttm, seed = @seed WHERE run_id = @run_id;

        EXEC etl.usp_clear_warehouse;
        EXEC etl.usp_load_reference    @run_id;
        EXEC etl.usp_load_patients     @run_id, @extract_dttm;
        EXEC etl.usp_load_conditions   @run_id;
        EXEC etl.usp_load_encounters   @run_id;
        EXEC etl.usp_load_appointments @run_id;
        EXEC etl.usp_load_diagnoses    @run_id;
        EXEC etl.usp_load_vitals       @run_id;
        EXEC etl.usp_load_labs         @run_id;
        EXEC etl.usp_build_dimensions  @run_id, @extract_dttm;
        EXEC etl.usp_build_facts       @run_id, @period_end;
        EXEC etl.usp_build_quality_measures @run_id;

        UPDATE etl.run_log SET status = 'SUCCEEDED', finished_at = SYSDATETIME() WHERE run_id = @run_id;
    END TRY
    BEGIN CATCH
        UPDATE etl.run_log
        SET status = 'FAILED', finished_at = SYSDATETIME(),
            error_message = CONCAT(ERROR_PROCEDURE(), ' line ', ERROR_LINE(), ': ', ERROR_MESSAGE())
        WHERE run_id = @run_id;
        THROW;
    END CATCH;

    -- Summary for whoever ran it.
    SELECT r.run_id, r.status, r.seed, r.extract_dttm,
           DATEDIFF(SECOND, r.started_at, r.finished_at) AS seconds
    FROM etl.run_log r WHERE r.run_id = @run_id;

    SELECT step_name, rows_in, rows_loaded, rows_rejected
    FROM etl.step_log WHERE run_id = @run_id ORDER BY step_id;

    SELECT i.table_name, i.rule_code, c.action, COUNT(*) AS issues
    FROM dq.issue_log i
    JOIN dq.rule_catalog c ON c.table_name = i.table_name AND c.rule_code = i.rule_code
    WHERE i.run_id = @run_id
    GROUP BY i.table_name, i.rule_code, c.action
    ORDER BY i.table_name, i.rule_code;
END;
GO
