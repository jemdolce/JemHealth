/*
Caps SQL Server memory at 4 GB on the shared lab host. Run once after installing SQL Server.
*/
EXEC sp_configure 'show advanced options', 1;
RECONFIGURE;

EXEC sp_configure 'max server memory (MB)', 4096;   -- hard ceiling for the buffer pool
EXEC sp_configure 'min server memory (MB)', 0;      -- give memory back when idle
EXEC sp_configure 'backup compression default', 1;  -- smaller .bak files
EXEC sp_configure 'backup checksum default', 1;     -- detect corruption at backup time
RECONFIGURE;

SELECT name, value_in_use
FROM sys.configurations
WHERE name IN ('max server memory (MB)', 'min server memory (MB)',
               'backup compression default', 'backup checksum default');
