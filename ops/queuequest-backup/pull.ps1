# Compatible with Windows PowerShell 5.1 for Task Scheduler.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'retention.ps1')
$homePath = Join-Path $env:LOCALAPPDATA 'QueueQuestBackup'
$archives = Join-Path $homePath 'archives'
$hostName = '158.220.74.232'
$ssh = Join-Path $env:WINDIR 'System32\OpenSSH\ssh.exe'
$hostfile = Join-Path $homePath 'known_hosts'
$key = Join-Path $homePath 'reader_ed25519'
$server = "queuequest-backup-reader@$hostName"
$options = @('-n', '-T', '-o', 'BatchMode=yes', '-o', 'IdentitiesOnly=yes', '-o', 'ConnectTimeout=12', '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=2', '-o', 'StrictHostKeyChecking=yes', '-o', "UserKnownHostsFile=$hostfile", '-i', $key, $server)
$format = '^([0-9a-f]{64})  (qq-db-\d{8}T\d{6}Z-[0-9a-f]{8}\.cms)$'
$latest = $null
New-Item -ItemType Directory -Force -Path $archives | Out-Null
if ((Get-Item -LiteralPath $archives).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'Expected a regular QueueQuest archive directory.'
}
$lockPath = Join-Path $homePath 'pull.lock'
$lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
try {
    $list = @(& $ssh @options list)
    if ($LASTEXITCODE -ne 0 -or $list.Count -eq 0) { throw 'Could not obtain the encrypted backup inventory.' }
    foreach ($line in $list) {
        if ($line -cnotmatch $format) { throw 'Unexpected inventory format.' }
        $hash = $Matches[1]
        $name = $Matches[2]
        $latest = $name
        $archive = Join-Path $archives $name
        if ((Test-Path -LiteralPath $archive) -and (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -eq $hash) { continue }
        $partial = Join-Path $archives "$name.part"
        $errfile = Join-Path $homePath 'ssh-error.tmp'
        try {
            # Start-Process redirects raw bytes even on PowerShell 5.1.
            $args = ($options | ForEach-Object { '"' + $_ + '"' }) -join ' '
            $p = Start-Process -FilePath $ssh -ArgumentList "$args `"fetch $name`"" -WindowStyle Hidden `
                -Wait -PassThru -RedirectStandardOutput $partial -RedirectStandardError $errfile
            if ($p.ExitCode -ne 0 -or (Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash -ne $hash) {
                throw "Transfer or SHA-256 verification failed for $name."
            }
            Move-Item -LiteralPath $partial -Destination $archive -Force
        } finally {
            foreach ($temp in @($partial, $errfile)) {
                if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
            }
        }
    }
    $timestamp = [DateTime]::ParseExact($latest.Substring(6, 16), 'yyyyMMddTHHmmssZ', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal)
    if (([DateTime]::UtcNow - $timestamp).TotalHours -gt 36) { throw 'No backup newer than 36 hours; check the VPS backup timer.' }
    $retention = Remove-ExpiredQueueQuestArchives -ArchiveDirectory $archives
    $log = Join-Path $homePath 'last-pull.txt'
    "QUEUEQUEST_PC_COPY_OK at=$([DateTime]::UtcNow.ToString('o')) latest=$latest retained=$($retention.retained) removed=$($retention.removed)" | Set-Content -LiteralPath $log
    Get-Content -LiteralPath $log
} catch {
    "QUEUEQUEST_PC_COPY_FAILED at=$([DateTime]::UtcNow.ToString('o')) $($_.Exception.Message)" |
        Set-Content -LiteralPath (Join-Path $homePath 'last-error.txt')
    throw
} finally { $lock.Dispose() }
