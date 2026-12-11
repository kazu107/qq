$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'QueueQuestMonitor'
New-Item -ItemType Directory -Path $root -Force | Out-Null
$secret = Read-Host 'Paste the QueueQuest Discord webhook URL (hidden)' -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
try {
    if ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) -cnotmatch '^https://discord(?:app)?\.com/api/webhooks/[0-9]{15,25}/[A-Za-z0-9_.-]{20,150}$') {
        throw 'Expected a Discord webhook URL, without query parameters.'
    }
    $secret | ConvertFrom-SecureString | Set-Content -LiteralPath (Join-Path $root 'discord.dpapi')
} finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
Write-Output 'QueueQuest Discord webhook saved for this Windows user.'
