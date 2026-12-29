# Run on the release workstation to build and publish a Shorebird base release for Android.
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

    Write-Host "Target Shorebird base release: $fullVersion"

    if ($DryRun) {
        Write-Host "Dry-run mode: verifying Shorebird doctor..."
        & $shorebird doctor
        return
    }

    if (-not $PSCmdlet.ShouldProcess("Sunvine Scanner $fullVersion", 'Build & Register Shorebird Base Release')) {
        return
    }

    Write-Host "Building and registering Shorebird base release for Android ($fullVersion)..."
    & $shorebird release android --artifact=apk --flutter-version=3.50.1 -- --no-tree-shake-icons --dart-define-from-file=.env
    if ($LASTEXITCODE -ne 0) {
        throw 'Shorebird release command failed.'
    }

    Write-Host "Shorebird base release created successfully for $fullVersion!"
    Write-Host "Release APK location: build/app/outputs/flutter-apk/app-release.apk"
} finally {
    Pop-Location
}
