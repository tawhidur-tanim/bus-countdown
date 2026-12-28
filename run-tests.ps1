# Runs the SQL tests on simulated data in a database called BusTest. Uses your Windows login.
param([string]$Server = 'localhost')
$ErrorActionPreference = 'Stop'

foreach ($script in 'sql/01_tables.sql', 'sql/02_visits.sql', 'tests/check_rules.sql',
                    'tests/simulate.sql', 'tests/check_visits.sql', 'sql/03_accuracy.sql') {
    Write-Host "== $script"
    sqlcmd -S $Server -E -C -I -b -W -v db=BusTest -i (Join-Path $PSScriptRoot $script)
    if ($LASTEXITCODE -ne 0) { throw "$script failed." }
}
