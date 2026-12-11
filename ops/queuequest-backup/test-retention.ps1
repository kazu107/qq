$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'retention.ps1')

$root = Join-Path ([IO.Path]::GetTempPath()) ('qq-retention-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
$outsideNames = @('qq-db-20261201T000000Z-ffffffff.cms.part', 'rehearsal.cms', 'qq-final.dump')
$date = [DateTime]::new(2026, 12, 1)
try {
    foreach ($name in $outsideNames) { New-Item -ItemType File -Path (Join-Path $root $name) | Out-Null }
    foreach ($i in (35..1)) {
        $stamp = $date.AddHours($i).ToString('yyyyMMddTHHmmssZ')
        New-Item -ItemType File -Path (Join-Path $root "qq-db-$stamp-abcd1234.cms") | Out-Null
    }
    $result = Remove-ExpiredQueueQuestArchives -ArchiveDirectory $root
    if ($result.retained -ne 30 -or $result.removed -ne 5) { throw 'Expected 30 retained and 5 removed.' }
    foreach ($i in 1..35) {
        $stamp = $date.AddHours($i).ToString('yyyyMMddTHHmmssZ')
        if ((Test-Path -LiteralPath (Join-Path $root "qq-db-$stamp-abcd1234.cms")) -ne ($i -gt 5)) {
            throw 'Retention did not use generation timestamps.'
        }
    }
    foreach ($name in $outsideNames) {
        if (!(Test-Path -LiteralPath (Join-Path $root $name))) { throw "Unrelated file removed: $name" }
    }
    $repeat = Remove-ExpiredQueueQuestArchives -ArchiveDirectory $root
    if ($repeat.retained -ne 30 -or $repeat.removed -ne 0) { throw 'Retention was not idempotent.' }
    'QUEUEQUEST_RETENTION_TEST_OK'
} finally {
    Get-ChildItem -LiteralPath $root -File | ForEach-Object { Remove-Item -LiteralPath $_.FullName }
    Remove-Item -LiteralPath $root
}
