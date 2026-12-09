/*
Loads each CSV into its stg table with BULK INSERT and the JSON manifest with OPENROWSET.
BULK INSERT does not accept a variable file name, so the statement is built as dynamic SQL;
single quotes in the path are doubled so a malformed path cannot break out of the string.

Sources:
  https://learn.microsoft.com/en-us/sql/t-sql/statements/bulk-insert-transact-sql (BULK INSERT options; page not re-checked in the last review)
*/
USE JemHealth;
GO
CREATE OR ALTER PROCEDURE etl.usp_load_staging
    @run_id   INT,
    @DataPath NVARCHAR(400)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @files TABLE (seq INT IDENTITY, table_name SYSNAME, file_name NVARCHAR(100));
    INSERT @files (table_name, file_name) VALUES
        ('locations', 'locations.csv'),
        ('departments', 'departments.csv'),
        ('providers', 'providers.csv'),
        ('provider_department_history', 'provider_department_history.csv'),
        ('icd10_codes', 'icd10_codes.csv'),
        ('patients', 'patients.csv'),
        ('patient_conditions', 'patient_conditions.csv'),
        ('appointments', 'appointments.csv'),
        ('encounters', 'encounters.csv'),
        ('diagnoses', 'diagnoses.csv'),
        ('vitals', 'vitals.csv'),
        ('lab_results', 'lab_results.csv'),
        ('defect_manifest', '_defect_manifest.csv');

    DECLARE @i INT = 1, @n INT = (SELECT COUNT(*) FROM @files);
    DECLARE @table SYSNAME, @file NVARCHAR(100), @sql NVARCHAR(MAX), @full NVARCHAR(600), @rows INT;

    WHILE @i <= @n
    BEGIN
        SELECT @table = table_name, @file = file_name FROM @files WHERE seq = @i;
        SET @full = REPLACE(@DataPath + N'\' + @file, N'''', N'''''');

        SET @sql = N'TRUNCATE TABLE stg.' + QUOTENAME(@table) + N';
            BULK INSERT stg.' + QUOTENAME(@table) + N'
            FROM ''' + @full + N'''
            WITH (FORMAT = ''CSV'', FIRSTROW = 2, FIELDQUOTE = ''"'',
                  CODEPAGE = ''65001'', ROWTERMINATOR = ''0x0a'', TABLOCK);
            SELECT @rows = COUNT(*) FROM stg.' + QUOTENAME(@table) + N';';
        EXEC sys.sp_executesql @sql, N'@rows INT OUTPUT', @rows = @rows OUTPUT;

        DECLARE @step VARCHAR(60) = 'stage ' + @table;
        EXEC etl.usp_log_step @run_id, @step, @rows, @rows, 0;
        SET @i += 1;
    END;

    -- Manifest: read the whole JSON file as one value.
    TRUNCATE TABLE stg.extract_manifest;
    SET @full = REPLACE(@DataPath + N'\_extract_manifest.json', N'''', N'''''');
    SET @sql = N'INSERT stg.extract_manifest (manifest_json)
                 SELECT BulkColumn FROM OPENROWSET(BULK ''' + @full + N''', SINGLE_CLOB) AS j;';
    EXEC sys.sp_executesql @sql;
END;
GO
