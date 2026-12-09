/*
Creates the nine schemas; safe to re-run.
  stg       text as it arrived in the CSV extract
  clarity   typed, constrained copy of the source
  caboodle  star schema for analytics
  rpt       views Power BI reads; the only schema report users can see
  dq        data-quality rules and the issues each load found
  etl       load procedures and run logs
  sec       row-level security objects
  ops       backup procedures and logs
  qa        acceptance tests and results
*/
USE JemHealth;
GO
DECLARE @schemas TABLE (name SYSNAME);
INSERT @schemas VALUES ('stg'), ('clarity'), ('caboodle'), ('rpt'), ('dq'), ('etl'), ('sec'), ('ops'), ('qa');

DECLARE @name SYSNAME, @sql NVARCHAR(200);
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT name FROM @schemas WHERE SCHEMA_ID(name) IS NULL;
OPEN c;
FETCH NEXT FROM c INTO @name;
WHILE @@FETCH_STATUS = 0
BEGIN
    -- CREATE SCHEMA must be the only statement in its batch, so it runs through EXEC.
    SET @sql = N'CREATE SCHEMA ' + QUOTENAME(@name);
    EXEC (@sql);
    PRINT 'created schema ' + @name;
    FETCH NEXT FROM c INTO @name;
END;
CLOSE c;
DEALLOCATE c;

SELECT name AS schema_name FROM sys.schemas
WHERE name IN ('stg', 'clarity', 'caboodle', 'rpt', 'dq', 'etl', 'sec', 'ops', 'qa')
ORDER BY schema_id;
GO
