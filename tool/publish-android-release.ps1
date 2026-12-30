# Run on the release workstation with committed application sources.
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$AndroidSdk = $env:ANDROID_HOME
)

$ErrorActionPreference = 'Stop'
$repository = 'sunvinerenewable/Sunvine-stock-app'
$certificate = '92ff7d8586f0b30314ad6079f8c0d854516536b3867ec1fe28af6db5d725c407'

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
if (-not $AndroidSdk) { $AndroidSdk = Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
$buildTools = Join-Path $AndroidSdk 'build-tools/36.0.0'
$signer = Join-Path $buildTools 'apksigner.bat'
$aapt = Join-Path $buildTools 'aapt.exe'
$aligner = Join-Path $buildTools 'zipalign.exe'
$keystore = Join-Path $env:USERPROFILE 'sunvine-release.jks'

Push-Location (Join-Path $PSScriptRoot '..')
try {
    $version = Select-String -Path pubspec.yaml -Pattern '^version:\s*([^+\s]+)\+(\d+)\s*$'
    if (-not $version) { throw 'Expected version: NAME+BUILD in pubspec.yaml.' }
    $versionName = $version.Matches[0].Groups[1].Value
    $currentCode = [Math]::Max(4L, [long]$version.Matches[0].Groups[2].Value)
    if (-not $PSCmdlet.ShouldProcess($repository, 'Build, sign and publish an Android release')) { return }

    foreach ($path in @($signer, $aapt, $aligner, $keystore, '.env')) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing $path" }
    }
    $changes = git status --porcelain -- . ':(exclude)pubspec.yaml' ':(exclude)docs/android-signing.md' ':(exclude)package.json' ':(exclude)tool/publish-android-release.mjs' ':(exclude)tool/publish-android-release.ps1'
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect the Git checkout.' }
    if ($changes) { throw "Commit application changes before publishing:`n$($changes -join "`n")" }
    $commit = git rev-parse HEAD
    if ($LASTEXITCODE -ne 0) { throw 'Could not resolve the source commit.' }
    $remoteRepo = gh repo view $repository --json isPrivate | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0 -or $remoteRepo.isPrivate -ne $true) {
        throw 'GitHub access to the private release repository is required.'
    }
    gh api "repos/$repository/commits/$commit" --silent
    if ($LASTEXITCODE -ne 0) { throw 'Push the source commit before publishing a release.' }

$tagNames = gh api "repos/$repository/tags?per_page=100" --paginate --jq '.[].name'
    if ($LASTEXITCODE -ne 0) { throw 'Could not read previous GitHub tags.' }
    foreach ($name in $tagNames) {
        if ($name -match '^v.+-build\.([1-9]\d{0,9})$') {
            $currentCode = [Math]::Max($currentCode, [long]$Matches[1])
        }
    }
    $assetNames = gh api "repos/$repository/releases?per_page=100" --paginate --jq '.[].assets[].name'
    if ($LASTEXITCODE -ne 0) { throw 'Could not read previous GitHub releases.' }
    foreach ($name in $assetNames) {
        if ($name -match '^Sunvine-Scanner-([1-9]\d{0,9})\.apk$') {
            $currentCode = [Math]::Max($currentCode, [long]$Matches[1])
        }
    }
    $buildCode = $currentCode + 1
    if ($buildCode -gt 2100000000) { throw 'Android build number is out of range.' }
    $tag = "v$versionName-build.$buildCode"
    $apkDir = 'build/app/outputs/flutter-apk'
    $apk = Join-Path $apkDir "Sunvine-Scanner-$buildCode.apk"

    $originalPubspec = Get-Content pubspec.yaml -Raw
    $localPropsPath = 'android/local.properties'
    $hadLocalProps = Test-Path -LiteralPath $localPropsPath -PathType Leaf
    $originalLocalProps = if ($hadLocalProps) { Get-Content $localPropsPath -Raw } else { $null }
    $published = $false
    try {
        if ($hadLocalProps) {
            # Prevent Gradle from invoking stock D:\src\flutter instead of Shorebird's FLUTTER_ROOT.
            $filteredProps = ($originalLocalProps -split "`r?`n") | Where-Object { $_ -notmatch '^\s*flutter\.sdk\s*=' }
            Set-Content -Path $localPropsPath -Value ($filteredProps -join "`r`n")
        }
        Write-Host "Updating pubspec.yaml version to $versionName+$buildCode..."
        (Get-Content pubspec.yaml) -replace '^version:\s*.+$', "version: $versionName+$buildCode" | Set-Content pubspec.yaml

        Write-Host "Building Shorebird release APK ($versionName+$buildCode)..."
        & $shorebird release android --artifact=apk --flutter-version=3.50.1 -- --no-tree-shake-icons --dart-define-from-file=.env
        if ($LASTEXITCODE -ne 0) { throw 'Shorebird release build failed.' }
        & $signer sign --ks $keystore --ks-key-alias sunvine --out $apk (Join-Path $apkDir 'app-release.apk')
        if ($LASTEXITCODE -ne 0) { throw 'APK signing failed.' }
        $signature = & $signer verify --print-certs $apk
        if ($LASTEXITCODE -ne 0 -or -not ($signature -match "^Signer #1 certificate SHA-256 digest: $certificate$")) {
            throw 'APK signature or release certificate verification failed.'
        }
        & $aligner -c -P 16 4 $apk
        if ($LASTEXITCODE -ne 0) { throw 'APK alignment verification failed.' }
        $package = & $aapt dump badging $apk
        if ($LASTEXITCODE -ne 0 -or -not ($package -match "^package: name='com\.sunvine\.scanner' versionCode='$buildCode' ")) {
            throw 'APK package name or version code verification failed.'
        }

        gh release create $tag $apk --repo $repository --target $commit --title "Sunvine Scanner $versionName (build $buildCode)" --generate-notes --latest
        if ($LASTEXITCODE -ne 0) { throw 'GitHub release publication failed.' }
        $published = $true
        Write-Host "Published $apk with Android versionCode $buildCode."
    } finally {
        if ($hadLocalProps) {
            Set-Content -Path $localPropsPath -Value $originalLocalProps -NoNewline
        }
        if (-not $published) {
            Set-Content -Path pubspec.yaml -Value $originalPubspec -NoNewline
        }
    }
} finally {
    Pop-Location
}
