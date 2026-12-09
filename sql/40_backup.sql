/*
Backup procedure and log. SIMPLE recovery: full backups only (WITH CHECKSUM, then RESTORE VERIFYONLY),
written to the instance's default backup folder. 41_restore_drill.sql proves a backup restores.
See docs/security-and-recovery.md.

Sources:
  https://learn.microsoft.com/en-us/sql/relational-databases/backup-restore/back-up-and-restore-of-sql-server-databases
  https://learn.microsoft.com/en-us/sql/t-sql/statements/restore-statements-verifyonly-transact-sql?view=sql-server-ver17
*/
USE JemHealth;
GO
CREATE TABLE ops.backup_log (
    backup_id     INT IDENTITY NOT NULL CONSTRAINT pk_backup_log PRIMARY KEY,
    backup_file   NVARCHAR(400) NOT NULL,
    started_at    DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    finished_at   DATETIME2(0)  NULL,
    verified      BIT           NOT NULL DEFAULT 0,
    size_mb       DECIMAL(10,1) NULL,
    run_by        SYSNAME       NOT NULL DEFAULT ORIGINAL_LOGIN()
);
GO
CREATE OR ALTER PROCEDURE ops.usp_backup_full
    @BackupDir NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @BackupDir = ISNULL(@BackupDir, CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS NVARCHAR(300)));
    DECLARE @file NVARCHAR(400) =
        @BackupDir + N'\JemHealth_FULL_' + FORMAT(SYSDATETIME(), 'yyyyMMdd_HHmmss') + N'.bak';

    INSERT ops.backup_log (backup_file) VALUES (@file);
    DECLARE @id INT = SCOPE_IDENTITY();

    BACKUP DATABASE JemHealth TO DISK = @file
        WITH INIT, CHECKSUM, COMPRESSION, NAME = N'JemHealth full backup', STATS = 25;

    RESTORE VERIFYONLY FROM DISK = @file WITH CHECKSUM;

    UPDATE ops.backup_log
    SET finished_at = SYSDATETIME(), verified = 1,
        size_mb = (SELECT TOP (1) CAST(compressed_backup_size / 1048576.0 AS DECIMAL(10,1))
                   FROM msdb.dbo.backupset
                   WHERE database_name = N'JemHealth' ORDER BY backup_finish_date DESC)
    WHERE backup_id = @id;

    SELECT backup_id, backup_file, verified, size_mb FROM ops.backup_log WHERE backup_id = @id;
END;
GO
