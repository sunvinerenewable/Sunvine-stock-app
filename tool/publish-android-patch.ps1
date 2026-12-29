# Run on the release workstation to push an OTA patch to Sunvine Scanner devices.
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$shorebird = Get-Command 'shorebird' -ErrorAction SilentlyContinue
if (-not $shorebird) {
    $shorebirdPath = Join-Path $env:USERPROFILE '.shorebird\bin\shorebird.ps1'
    if (Test-Path -LiteralPath $shorebirdPath -PathType Leaf) {
        $shorebird = $shorebirdPath
    } else {
        throw 'Shorebird CLI not found. Run the Shorebird installer or add it to PATH.'
    }
} else {
    $shorebird = $shorebird.Source
}

Push-Location (Join-Path $PSScriptRoot '..')
try {
    if (-not (Test-Path -LiteralPath '.env' -PathType Leaf)) {
        throw 'Missing .env configuration file.'
    }

    $version = Select-String -Path pubspec.yaml -Pattern '^version:\s*([^+\s]+)\+(\d+)\s*$'
    if (-not $version) { throw 'Expected version: NAME+BUILD in pubspec.yaml.' }
    $versionName = $version.Matches[0].Groups[1].Value
    $buildNumber = $version.Matches[0].Groups[2].Value
    $fullVersion = "$versionName+$buildNumber"

    Write-Host "Target application version: $fullVersion"

    if ($DryRun) {
        Write-Host "Dry-run mode: verifying Shorebird doctor..."
        & $shorebird doctor
        return
    }

    if (-not $PSCmdlet.ShouldProcess("Sunvine Scanner $fullVersion", 'Push Shorebird OTA Patch')) {
        return
    }

    Write-Host "Publishing Shorebird OTA patch for Android ($fullVersion)..."
    & $shorebird patch android --release-version $fullVersion --allow-build-flag-diffs -- --no-tree-shake-icons --dart-define-from-file=.env
    if ($LASTEXITCODE -ne 0) {
        throw 'Shorebird patch command failed.'
    }

    Write-Host "Shorebird patch successfully published for $fullVersion!"
} finally {
    Pop-Location
}
