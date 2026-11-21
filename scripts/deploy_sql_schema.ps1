<#
.SYNOPSIS
    Deploys the 4-tier SQL Server architecture using settings from .env.
.DESCRIPTION
    Reads SQL_SERVER from the repository .env file and executes the 3 core SQL
    build scripts in dependency order using Windows Integrated Authentication (-E).
.NOTES
    Author: Richard Edwards (GitHub: RichieEdwardsIT)
    Date:   21-Nov-2026
#>

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$EnvFile  = Join-Path $RepoRoot ".env"

# Load SQL_SERVER dynamically from .env (defaulting to localhost if not set)
$SqlServer = "localhost"
if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        if ($_ -match "^\s*SQL_SERVER\s*=\s*(.+)$") {
            $SqlServer = $Matches[1].Trim()
        }
    }
}

Write-Host "Deploying 4-Tier SQL Server Schema to [$SqlServer] (Windows Auth)..." -ForegroundColor Cyan

$SqlFiles = @(
    "sql\01_create_staging_and_oltp.sql",
    "sql\02_create_dw_star_schema.sql",
    "sql\03_create_ods_lookup_views.sql"
)

foreach ($File in $SqlFiles) {
    $FullPath = Join-Path $RepoRoot $File
    Write-Host "[SQL] Executing $File..." -ForegroundColor Yellow
    sqlcmd -S $SqlServer -E -b -i $FullPath
}

Write-Host "[OK] All 3 SQL build scripts executed successfully!" -ForegroundColor Green
