# Sunvine Scanner Bridge command reference

Run these blocks in normal Windows PowerShell. Paths assume the checkout is at `D:\Repo\sunvine-scanner-bridge`.

## Development and build shortcuts

Run from the repository root. Flutter output streams live to the terminal, and the dev run supports hot reload and hot restart.

| Command | Action |
| --- | --- |
| `node tool/android-app.mjs dev` | In an interactive terminal, launch the only authorized Android device or choose among several with Up/Down and Enter. Samsung `RZGYA0LA25E` is highlighted when connected and is the default in non-interactive runs. The debug build installs alongside the release app with the `com.sunvine.scanner.dev` package ID. |
| `node tool/android-app.mjs dev -- -d <device-id>` | Launch on the selected device. Get its ID with `flutter devices`. |
| `node tool/android-app.mjs prod` | Build the production-mode APK at `build/app/outputs/flutter-apk/app-release.apk`. |
| `node tool/android-app.mjs sign` | Sign the last release build with the original Sunvine key, verify the signature, and check ZIP alignment. |
| `node tool/android-app.mjs install` | Install the signed APK for the current version on the connected Android device, retaining existing app data. |
| `node tool/android-app.mjs logs` | Stream logs from the running production app. Open it on the device first. Use Ctrl+C to stop and rerun after an app restart. |

Add `-- -d <device-id>` to the install or logs command if multiple devices are connected.

### Test a production build on your phone

Run these from the repository root. Each command must succeed before you continue.

```powershell
node tool/android-app.mjs prod
if ($LASTEXITCODE -ne 0) { throw "Release build failed" }
node tool/android-app.mjs sign
if ($LASTEXITCODE -ne 0) { throw "Signing or verification failed" }
node tool/android-app.mjs install
if ($LASTEXITCODE -ne 0) { throw "APK installation failed" }
```

Open the production app on the phone, then start the live log stream:

```powershell
node tool/android-app.mjs logs
```

Build and signing output appear live in their respective commands. Press Ctrl+C to stop viewing the app logs.

From any other folder, run the tool script directly:

```powershell
node 'D:\Repo\sunvine-scanner-bridge\tool\android-app.mjs' dev
node 'D:\Repo\sunvine-scanner-bridge\tool\android-app.mjs' prod
node 'D:\Repo\sunvine-scanner-bridge\tool\android-app.mjs' sign
node 'D:\Repo\sunvine-scanner-bridge\tool\android-app.mjs' install
node 'D:\Repo\sunvine-scanner-bridge\tool\android-app.mjs' logs
```

Use the intended Supabase project in `.env` before starting the development app or building a release. For a release, run `node tool/android-app.mjs prod` successfully before `node tool/android-app.mjs sign`. Signing prompts for the existing keystore password. The manual commands below cover phone testing, native ELF checks, and publishing.

## Development logs

Interactive `node tool/android-app.mjs dev` uses the Pretty view. Redirected output uses Compact by default. The Flutter launch and hot-reload messages are still available in the human-readable views.

```powershell
node tool/android-app.mjs dev -- --log=compact -d RZGYA0LA25E
node tool/android-app.mjs logs -- --debug --log=json -d RZGYA0LA25E
node tool/android-app.mjs logs -- --debug --log=raw -d RZGYA0LA25E
```

`node tool/android-app.mjs logs` attaches to a running process. It targets the release app unless `--debug` is supplied. Reattach after a process restart. Raw mode shows the Android process log, including native vendor messages. Set `NO_COLOR` to disable ANSI or `SUNVINE_ASCII=1` to use ASCII icons. JSONL and redirected output are ANSI-free.

Debug builds enable detailed events by default. Profile and release builds emit warnings and errors unless built with `--dart-define=SUNVINE_VERBOSE_LOGS=true`. A successful Supabase stock lookup taking at least 2,000 ms emits a slow warning with measured client request timing.

## Flutter development

Set `.env` using `.env.example`. Use the development Supabase URL and its public client key for local testing. Flutter embeds values passed through `--dart-define-from-file` into the app.

```powershell
Set-Location 'D:\Repo\sunvine-scanner-bridge'
flutter pub get
flutter devices
flutter run --dart-define-from-file=.env
```

With multiple devices, add `-d <device-id>` to `flutter run`. While it runs, press `r` for hot reload, `R` for hot restart, or `q` to quit. Native Android and Gradle changes require a fresh run or build.

## Historical Express API (Retired)

The Flutter app connects directly to Supabase authenticated RPC endpoints. The Express API (`apps/api`) and shared package (`packages/shared`) were retired during the Flutter-only refactor and archived at git tag `pre-flutter-only`. In the historical version, the server was run via:

```powershell
# Historical command (git checkout pre-flutter-only)
npm ci
npm run build --workspace=@sunvine/shared
npm run dev:api
```

## Build, sign, and verify the production APK

Check `pubspec.yaml` before building. Increase the number after `+` for each Android release. For example, `1.0.1+2` means version name `1.0.1` and Android version code `2`. Use the intended production Supabase URL and public client key in `.env`.

```powershell
Set-Location 'D:\Repo\sunvine-scanner-bridge'
flutter build apk --release --dart-define-from-file=.env
if ($LASTEXITCODE -ne 0) { throw "Release build failed" }

$buildTools = "$env:LOCALAPPDATA\Android\Sdk\build-tools\36.0.0"
$signer = Join-Path $buildTools 'apksigner.bat'
$keystore = "$env:USERPROFILE\sunvine-release.jks"
$apkDir = 'build\app\outputs\flutter-apk'
$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([^+\s]+)').Matches[0].Groups[1].Value
$signedApk = "$apkDir\Sunvine-Scanner-v$version.apk"

& $signer sign --ks $keystore --ks-key-alias sunvine --out $signedApk "$apkDir\app-release.apk"
if ($LASTEXITCODE -ne 0) { throw "APK signing failed" }

& $signer verify --verbose --print-certs $signedApk
if ($LASTEXITCODE -ne 0) { throw "APK signature verification failed" }

& (Join-Path $buildTools 'zipalign.exe') -c -P 16 4 $signedApk
if ($LASTEXITCODE -ne 0) { throw "APK ZIP alignment check failed" }

Get-FileHash $signedApk -Algorithm SHA256
```

Enter the keystore password when prompted. Compare the signer's certificate fingerprint with [Android signing and recovery](android-signing.md). The file hash at the end identifies this exact APK. ZIP alignment checks packaging. [Android's 16 KB compatibility guide](https://developer.android.com/guide/practices/page-sizes) also covers checking the ELF LOAD segments in native libraries.

## Test the signed release on a phone

Run this in the same PowerShell window used to sign the APK. Enable USB debugging and use a device with the existing release-signed app to test an in-place upgrade.

```powershell
adb devices
adb install -r $signedApk
if ($LASTEXITCODE -ne 0) { throw "APK installation failed" }
adb shell am start -W -n com.sunvine.scanner/.MainActivity
$appPid = adb shell pidof -s com.sunvine.scanner
if (-not $appPid) { throw "Open Sunvine Scanner on the phone and retry." }
adb logcat --pid=$appPid
```

If more than one device is connected, add `-s <device-id>` after `adb`. On the phone, open Scanner in both Inward and Outward, confirm the camera preview starts, scan a test barcode, then background and resume the app. Stop before saving or dispatching test stock against production. Press Ctrl+C in PowerShell to stop log capture.

## Publish the signed APK to GitHub Releases

Use the verified APK from the previous steps. Make sure the source for that APK is already committed and pushed. Run from the same PowerShell window.

```powershell
gh auth status
$releaseCommit = (git rev-parse HEAD).Trim()
gh release create "v$version" $signedApk --repo suryachauhan6985-pixel/sunvine-scanner-bridge --target $releaseCommit --title "Sunvine Scanner v$version" --notes "Signed internal Android release."
if ($LASTEXITCODE -ne 0) { throw "GitHub Release creation failed" }

gh release view "v$version" --repo suryachauhan6985-pixel/sunvine-scanner-bridge --json url,assets
```

Share the release link with users who have repo access. Keep the keystore and passwords out of Git.

## Quick checks

```powershell
Set-Location 'D:\Repo\sunvine-scanner-bridge'
flutter analyze

Set-Location 'D:\Repo\sunvine-scanner-bridge'
git status --short --branch
git diff --check
```
