#Requires -Version 7.0
param(
    [string]$Archive,
    [string]$AdminKey = "$env:USERPROFILE/.ssh/ojp-contabo-migration",
    [string]$OpenSsl = 'C:/msys64/ucrt64/bin/openssl.exe'
)
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'QueueQuestBackup'
if (!$Archive) {
    $Archive = Get-ChildItem -LiteralPath (Join-Path $root 'archives') -File -Filter 'qq-db-*.cms' |
        Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (!$Archive -or (Get-Item -LiteralPath $Archive).Length -gt 268435456) {
    throw 'Provide an encrypted backup smaller than 256 MiB for the memory-only restore test.'
}
$keyDir = Join-Path $root 'keys'
$known = Join-Path $root 'known_hosts'
$phrase = ConvertFrom-SecureString (ConvertTo-SecureString (Get-Content -LiteralPath (Join-Path $keyDir 'passphrase.dpapi') -Raw).Trim()) -AsPlainText
$env:OPENSSL_CONF = 'C:/msys64/ucrt64/etc/ssl/openssl.cnf'

function New-RedirectedProcess([string]$path, [string[]]$arguments, [bool]$capture) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $path
    $info.UseShellExecute = $false
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $capture
    $info.CreateNoWindow = $true
    foreach ($entry in $arguments) { $info.ArgumentList.Add($entry) }
    return [Diagnostics.Process]::Start($info)
}

$buffer = [IO.MemoryStream]::new()
try {
    $decrypt = New-RedirectedProcess $OpenSsl @('cms','-decrypt','-binary','-inform','DER','-in',$Archive,'-recip',
        (Join-Path $keyDir 'recipient.pem'),'-inkey',(Join-Path $keyDir 'private.pem'),'-passin','stdin') $true
    try {
        $read = $decrypt.StandardOutput.BaseStream.CopyToAsync($buffer)
        $decrypt.StandardInput.WriteLine($phrase)
        $decrypt.StandardInput.Close()
        Remove-Variable phrase
        $null = $read.GetAwaiter().GetResult()
        $decrypt.WaitForExit()
        if ($decrypt.ExitCode -ne 0 -or $buffer.Length -eq 0) { throw 'Decryption or authentication failed. No restore started.' }
    } finally { $decrypt.Dispose() }

    $ssh = Join-Path $env:WINDIR 'System32/OpenSSH/ssh.exe'
    $restore = New-RedirectedProcess $ssh @('-T','-o','BatchMode=yes','-o','IdentitiesOnly=yes','-o','StrictHostKeyChecking=yes','-o',
        "UserKnownHostsFile=$known",'-i',$AdminKey,'root@158.220.74.232','/opt/queuequest-backup/restore-test.sh') $false
    try {
        $buffer.Position = 0
        $buffer.CopyTo($restore.StandardInput.BaseStream)
        $restore.StandardInput.Close()
        $restore.WaitForExit()
        if ($restore.ExitCode -ne 0) { throw 'Isolated restore or snapshot verification failed.' }
    } finally { $restore.Dispose() }
} finally { $buffer.Dispose() }
