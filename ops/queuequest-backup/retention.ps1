# Compatible with Windows PowerShell 5.1.
function Remove-ExpiredQueueQuestArchives {
    param([Parameter(Mandatory)][string]$ArchiveDirectory)

    $directory = Get-Item -LiteralPath $ArchiveDirectory -ErrorAction Stop
    if (!$directory.PSIsContainer -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Expected a regular QueueQuest archive directory.'
    }

    # Names start with a UTC timestamp. Do not use download time or include partial files.
    $managed = @(Get-ChildItem -LiteralPath $directory.FullName -File | Where-Object {
        $_.Name -cmatch '^qq-db-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}\.cms$' -and
        !($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
    } | Sort-Object Name -Descending)
    $expired = @($managed | Select-Object -Skip 30)
    foreach ($archive in $expired) {
        Remove-Item -LiteralPath $archive.FullName -ErrorAction Stop
    }
    return @{ retained = $managed.Count - $expired.Count; removed = $expired.Count }
}
