[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$CompareWith,
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Read-Package([string]$PackagePath) {
    $file = Get-Item -LiteralPath $PackagePath
    $zip = [IO.Compression.ZipFile]::OpenRead($file.FullName)
    try {
        $entries = foreach ($entry in $zip.Entries) {
            if ($entry.FullName.EndsWith('/')) { continue }
            $stream = $entry.Open()
            $sha = [Security.Cryptography.SHA256]::Create()
            try {
                $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '').ToLowerInvariant()
            } finally {
                $sha.Dispose()
                $stream.Dispose()
            }
            [pscustomobject]@{
                name = $entry.FullName
                bytes = $entry.Length
                zipBytes = $entry.CompressedLength
                sha256 = $hash
            }
        }
        [pscustomobject]@{
            path = $file.FullName
            bytes = $file.Length
            mb = [Math]::Round($file.Length / 1000000, 6)
            mib = [Math]::Round($file.Length / 1MB, 6)
            sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            entries = @($entries)
        }
    } finally { $zip.Dispose() }
}

$package = Read-Package $Path
$result = [ordered]@{ package = $package }
if ($CompareWith) {
    $before = Read-Package $CompareWith
    $old = @{}
    foreach ($entry in $before.entries) { $old[$entry.name] = $entry }
    $new = @{}
    foreach ($entry in $package.entries) { $new[$entry.name] = $entry }
    $result.comparison = [ordered]@{
        beforeBytes = $before.bytes
        savedBytes = $before.bytes - $package.bytes
        reductionPercent = [Math]::Round(100 * ($before.bytes - $package.bytes) / $before.bytes, 4)
        added = @($new.Keys | Where-Object { -not $old.ContainsKey($_) } | Sort-Object)
        removed = @($old.Keys | Where-Object { -not $new.ContainsKey($_) } | Sort-Object)
        changed = @($new.Keys | Where-Object { $old.ContainsKey($_) -and $new[$_].sha256 -ne $old[$_].sha256 } | Sort-Object)
        nativeLibraries = @($package.entries | Where-Object { $_.name -match '(^|/)lib/[^/]+/[^/]+\.so$' } | ForEach-Object {
            [pscustomobject]@{
                name = $_.name
                bytes = $_.bytes
                zipBytes = $_.zipBytes
                identical = $old.ContainsKey($_.name) -and $old[$_.name].sha256 -eq $_.sha256
            }
        })
    }
}
$json = $result | ConvertTo-Json -Depth 8
if ($OutputPath) {
    [IO.File]::WriteAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath), $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
} else { $json }
