/*
Recreates the JemHealth database from scratch.
WARNING: Existing JemHealth data will be deleted.

Uses SIMPLE recovery because the warehouse
can be rebuilt from the synthetic extract.
*/
USE master;
GO
IF DB_ID(N'JemHealth') IS NOT NULL
BEGIN
    ALTER DATABASE JemHealth SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE JemHealth;
END;
GO
-- https://learn.microsoft.com/en-us/sql/t-sql/statements/create-database-transact-sql?view=sql-server-ver17
CREATE DATABASE JemHealth;
GO
-- Recovery models: https://learn.microsoft.com/en-us/sql/relational-databases/backup-restore/recovery-models-sql-server?view=sql-server-ver17
-- File sizes are this project's choices, not Microsoft defaults.
ALTER DATABASE JemHealth SET RECOVERY SIMPLE;
ALTER DATABASE JemHealth MODIFY FILE (NAME = N'JemHealth', SIZE = 512MB, FILEGROWTH = 256MB);
ALTER DATABASE JemHealth MODIFY FILE (NAME = N'JemHealth_log', SIZE = 256MB, FILEGROWTH = 256MB);
GO
