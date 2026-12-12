[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$ProjectName,

    [string]$EnvFile = ".env"
)

$ErrorActionPreference = "Stop"

$runId = [guid]::NewGuid().ToString("N")
$restoreDatabase = "physio_restore_$runId"
$dumpFileName = "physio-backup-$runId.dump"
$containerDumpPath = "/tmp/$dumpFileName"
$hostDumpPath = Join-Path $env:TEMP $dumpFileName
$restoreDatabaseCreated = $false

function Invoke-Compose {
    param([Parameter(Mandatory = $true)][string[]]$CommandArgs)

    & docker compose --project-name $ProjectName --env-file $EnvFile @CommandArgs
    if ($LASTEXITCODE -ne 0) {
        throw "docker compose $($CommandArgs -join ' ') failed with exit code $LASTEXITCODE."
    }
}

function Get-AppointmentCount {
    param([Parameter(Mandatory = $true)][string]$DatabaseName)

    if ($DatabaseName -eq "source") {
        $query = 'psql --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" --tuples-only --no-align --command "SELECT COUNT(*) FROM appointments"'
    }
    else {
        $query = 'psql --username "$POSTGRES_USER" --dbname ' + $DatabaseName + ' --tuples-only --no-align --command "SELECT COUNT(*) FROM appointments"'
    }

    $output = & docker compose --project-name $ProjectName --env-file $EnvFile exec -T db sh -c $query
    if ($LASTEXITCODE -ne 0) {
        throw "Could not count appointments in database '$DatabaseName'."
    }

    return [long](($output -join "").Trim())
}

if (Test-Path -LiteralPath $hostDumpPath) {
    throw "Refusing to overwrite existing backup file '$hostDumpPath'."
}

try {
    $sourceCount = Get-AppointmentCount -DatabaseName "source"
    if ($sourceCount -lt 1) {
        throw "The source database has no appointments. Add at least one synthetic appointment before running this rehearsal."
    }

    $dumpCommand = 'pg_dump --format=custom --no-owner --no-privileges --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" --file ' + $containerDumpPath
    Invoke-Compose @("exec", "-T", "db", "sh", "-c", $dumpCommand)
    Invoke-Compose @("cp", "db:$containerDumpPath", $hostDumpPath)

    if (!(Test-Path -LiteralPath $hostDumpPath) -or (Get-Item -LiteralPath $hostDumpPath).Length -eq 0) {
        throw "The PostgreSQL dump was not created or is empty."
    }

    $createCommand = 'createdb --username "$POSTGRES_USER" ' + $restoreDatabase
    Invoke-Compose @("exec", "-T", "db", "sh", "-c", $createCommand)
    $restoreDatabaseCreated = $true

    Invoke-Compose @("cp", $hostDumpPath, "db:$containerDumpPath")
    $restoreCommand = 'pg_restore --username "$POSTGRES_USER" --dbname ' + $restoreDatabase + ' --no-owner --no-privileges ' + $containerDumpPath
    Invoke-Compose @("exec", "-T", "db", "sh", "-c", $restoreCommand)

    $restoredCount = Get-AppointmentCount -DatabaseName $restoreDatabase
    if ($restoredCount -ne $sourceCount) {
        throw "Restore verification failed: source has $sourceCount appointment(s), restored database has $restoredCount."
    }

    Write-Host "Backup and restore verified: $restoredCount appointment(s) restored to a disposable database."
}
finally {
    if ($restoreDatabaseCreated) {
        $dropCommand = 'dropdb --if-exists --username "$POSTGRES_USER" ' + $restoreDatabase
        Invoke-Compose @("exec", "-T", "db", "sh", "-c", $dropCommand)
    }

    Invoke-Compose @("exec", "-T", "db", "sh", "-c", ("rm -f " + $containerDumpPath))
    if (Test-Path -LiteralPath $hostDumpPath) {
        Remove-Item -LiteralPath $hostDumpPath
    }
}
