<#
.SYNOPSIS
    Rebuilds the Jem Valley Health analytics database from scratch.

.DESCRIPTION
    1. Generates the synthetic extract with a fixed seed (Python).
    2. Creates every database object by running sql\*.sql in order.
    3. Runs the ETL (etl.usp_run_full_load).
    4. Runs the acceptance tests (qa.usp_run_tests). Stops if any fail.

    Requires: Python 3.10+, SQL Server 2022 or later (default instance), sqlcmd.
    Run from a normal (non-admin) PowerShell window as a sysadmin on the instance.
    Warning: step 2 drops and recreates the JemHealth database. If one already exists, the
    script asks you to type the database name to continue; pass -Rebuild to skip the prompt
    (needed when running without a console).

    sqlcmd options used (https://learn.microsoft.com/en-us/sql/tools/sqlcmd/sqlcmd-utility):
    -E Windows authentication, -C trust the server certificate, -b stop on error,
    -I quoted identifiers on, -r1 send error messages to the error stream,
    -W trim trailing spaces, -h -1 no column headers, -i input file, -Q run a query.

.EXAMPLE
    .\scripts\Build-JemHealth.ps1
.EXAMPLE
    .\scripts\Build-JemHealth.ps1 -Rebuild              # skip the confirmation prompt
.EXAMPLE
    .\scripts\Build-JemHealth.ps1 -ConfigureInstance     # first time only: caps SQL Server at 4 GB
.EXAMPLE
    .\scripts\Build-JemHealth.ps1 -SkipGenerate -Seed 7
#>
[CmdletBinding()]
param(
    [string]$Server = 'localhost',
    [int]$Seed = 20260101,
    [int]$Patients = 30000,
    [switch]$SkipGenerate,
    [switch]$Rebuild,
    [switch]$ConfigureInstance
)

$ErrorActionPreference = 'Stop'
$InformationPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$dataPath = Join-Path $root 'data\raw'
$sqlDir = Join-Path $root 'sql'

$sqlcmd = (Get-Command sqlcmd -ErrorAction SilentlyContinue).Source
if (-not $sqlcmd) {
    $candidate = 'C:\Program Files\SqlCmd\sqlcmd.exe'
    if (Test-Path $candidate) { $sqlcmd = $candidate } else { throw 'sqlcmd was not found. Install it with: winget install Microsoft.Sqlcmd' }
}

function Invoke-SqlFile {
    param([Parameter(Mandatory)][string]$Path)
    Write-Information "  running $(Split-Path $Path -Leaf)"
    # 2>&1 merges the error stream into $output, so a failure shows its real cause.
    $output = & $sqlcmd -S $Server -E -C -b -I -r1 -i $Path 2>&1
    if ($LASTEXITCODE -ne 0) {
        $output | ForEach-Object { Write-Information "    $_" }
        throw "SQL script failed: $Path"
    }
}

function Invoke-SqlQuery {
    param([Parameter(Mandatory)][string]$Query)
    $output = & $sqlcmd -S $Server -E -C -b -I -r1 -d JemHealth -W -Q $Query 2>&1
    $failed = $LASTEXITCODE -ne 0
    $output | ForEach-Object { Write-Information "    $_" }
    if ($failed) { throw "SQL query failed: $Query" }
}

$existing = & $sqlcmd -S $Server -E -C -b -h -1 -W -Q "SET NOCOUNT ON; SELECT DB_ID(N'JemHealth');" 2>&1
if ($LASTEXITCODE -ne 0) { throw "Could not query $Server : $existing" }
if ("$existing".Trim() -ne 'NULL' -and -not $Rebuild) {
    Write-Warning "Database JemHealth already exists on $Server and will be dropped and recreated."
    try { $answer = Read-Host 'Type JemHealth to continue' } catch { $answer = '' }
    if ($answer -ne 'JemHealth') { throw 'Cancelled. Re-run with -Rebuild to confirm without a prompt.' }
}

$timer = [Diagnostics.Stopwatch]::StartNew()

if (-not $SkipGenerate) {
    Write-Information "[1/4] Generating synthetic extract (seed $Seed, $Patients patients)"
    python (Join-Path $root 'generator\generate.py') --out $dataPath --seed $Seed --patients $Patients
    if ($LASTEXITCODE -ne 0) { throw 'Generator failed.' }
}

Write-Information '[2/4] Creating database objects'
if ($ConfigureInstance) { Invoke-SqlFile (Join-Path $sqlDir '00_instance_config.sql') }
# 50_tests.sql comes before 21_reporting_views_dq.sql because that view reads qa.test_result.
$scripts = '01_create_database.sql', '01b_create_schemas.sql', '02_staging.sql', '03_clarity.sql', '04_caboodle.sql',
           '05_dq_and_logging.sql', '10_etl_staging.sql', '11_etl_clarity.sql', '12_etl_caboodle.sql',
           '13_etl_master.sql', '20_reporting_views.sql', '30_security.sql', '40_backup.sql',
           '50_tests.sql', '21_reporting_views_dq.sql'

foreach ($s in $scripts) { Invoke-SqlFile (Join-Path $sqlDir $s) }

Write-Information '[3/4] Running ETL'
Invoke-SqlQuery "EXEC etl.usp_run_full_load @DataPath = N'$dataPath';"

Write-Information '[4/4] Running acceptance tests'
Invoke-SqlQuery 'EXEC qa.usp_run_tests;'

Write-Information ("Build complete in {0:n0} s." -f $timer.Elapsed.TotalSeconds)
