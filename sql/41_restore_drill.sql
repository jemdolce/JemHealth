/*
Restores the newest JemHealth backup under another name, runs DBCC CHECKDB, compares row counts
with the live database, then drops the copy. Run after ops.usp_backup_full.

Sources:
  https://learn.microsoft.com/en-us/sql/t-sql/statements/restore-statements-verifyonly-transact-sql?view=sql-server-ver17
*/
USE master;
GO
SET NOCOUNT ON;
DECLARE @file NVARCHAR(400) = (
    SELECT TOP (1) mf.physical_device_name
    FROM msdb.dbo.backupset bs
    JOIN msdb.dbo.backupmediafamily mf ON mf.media_set_id = bs.media_set_id
    WHERE bs.database_name = N'JemHealth' AND bs.type = 'D'
    ORDER BY bs.backup_finish_date DESC);
IF @file IS NULL THROW 50010, 'No full backup of JemHealth found. Run ops.usp_backup_full first.', 1;
PRINT CONCAT('Restoring from ', @file);

DECLARE @data_dir NVARCHAR(300) = CAST(SERVERPROPERTY('InstanceDefaultDataPath') AS NVARCHAR(300));
DECLARE @log_dir  NVARCHAR(300) = CAST(SERVERPROPERTY('InstanceDefaultLogPath') AS NVARCHAR(300));

IF DB_ID(N'JemHealth_RestoreTest') IS NOT NULL
BEGIN
    ALTER DATABASE JemHealth_RestoreTest SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE JemHealth_RestoreTest;
END;

DECLARE @data_file NVARCHAR(400) = @data_dir + N'JemHealth_RestoreTest.mdf';
DECLARE @log_file  NVARCHAR(400) = @log_dir  + N'JemHealth_RestoreTest_log.ldf';

-- MOVE gives the copy its own files so it cannot overwrite the live database.
RESTORE DATABASE JemHealth_RestoreTest FROM DISK = @file
WITH MOVE N'JemHealth' TO @data_file,
     MOVE N'JemHealth_log' TO @log_file,
     CHECKSUM, RECOVERY, STATS = 25;

DBCC CHECKDB (N'JemHealth_RestoreTest') WITH NO_INFOMSGS, ALL_ERRORMSGS;

-- Compare row counts table by table.
SELECT p.table_name, p.live_rows, r.restored_rows,
       IIF(p.live_rows = r.restored_rows, 'MATCH', 'DIFFERENT') AS result
FROM (
    SELECT CONCAT(s.name, '.', t.name) AS table_name, SUM(ps.rows) AS live_rows
    FROM JemHealth.sys.tables t
    JOIN JemHealth.sys.schemas s ON s.schema_id = t.schema_id
    JOIN JemHealth.sys.partitions ps ON ps.object_id = t.object_id AND ps.index_id IN (0, 1)
    WHERE s.name IN ('clarity', 'caboodle')
    GROUP BY s.name, t.name
) p
JOIN (
    SELECT CONCAT(s.name, '.', t.name) AS table_name, SUM(ps.rows) AS restored_rows
    FROM JemHealth_RestoreTest.sys.tables t
    JOIN JemHealth_RestoreTest.sys.schemas s ON s.schema_id = t.schema_id
    JOIN JemHealth_RestoreTest.sys.partitions ps ON ps.object_id = t.object_id AND ps.index_id IN (0, 1)
    WHERE s.name IN ('clarity', 'caboodle')
    GROUP BY s.name, t.name
) r ON r.table_name = p.table_name
ORDER BY p.table_name;

ALTER DATABASE JemHealth_RestoreTest SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
DROP DATABASE JemHealth_RestoreTest;
PRINT 'Restore drill complete; test copy dropped.';
GO
