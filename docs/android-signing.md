# Sunvine Scanner Android signing

| Item | Value |
| --- | --- |
| Keystore on the release workstation | `%USERPROFILE%\sunvine-release.jks` |
| Keystore format | PKCS12 |
| Key alias | `sunvine` |
| Password manager entry | `Sunvine Scanner Android release signing` |
| Signing certificate SHA-256 | `92:FF:7D:85:86:F0:B3:03:14:AD:60:79:F8:C0:D8:54:51:65:36:B3:86:7E:C1:FE:28:AF:6D:B5:D7:25:C4:07` |

Create the password manager entry and store an encrypted copy of the keystore outside the repository. Keep a second encrypted backup in a separate location. Store any backup recovery instructions in the password manager.

## Verify a restored keystore

```powershell
keytool -list -keystore "$env:USERPROFILE\sunvine-release.jks" -storetype PKCS12 -alias sunvine
```

Enter the password when prompted. Check that the entry is a `PrivateKeyEntry` and its fingerprint matches the one above. Use this same key for future APK updates.

## Sign and verify a fresh release APK

Run from the repository root after a successful release build.

```powershell
$signer = "$env:LOCALAPPDATA\Android\Sdk\build-tools\36.0.0\apksigner.bat"
$apkDir = "build\app\outputs\flutter-apk"
& $signer sign --ks "$env:USERPROFILE\sunvine-release.jks" --ks-key-alias sunvine --out "$apkDir\Sunvine-Scanner.apk" "$apkDir\app-release.apk"
if ($LASTEXITCODE -ne 0) { throw "APK signing failed" }
& $signer verify --verbose --print-certs "$apkDir\Sunvine-Scanner.apk"
if ($LASTEXITCODE -ne 0) { throw "APK verification failed" }
```

Check the certificate fingerprint and validate 16 KB compatibility before distributing the signed APK. Publish the verified APK as a GitHub Release asset.

## Publish an update

Use a release commit pushed to the private repository with all application changes committed. Local edits to the release launcher and signing guide are allowed. Ensure the local .env targets the intended Supabase project and sign in to GitHub CLI with an account that can publish releases.

```powershell
npm run app:push
```

The command uses the version name from pubspec.yaml and adds one to the highest build number from pubspec.yaml or previously uploaded versioned APKs. It builds the APK, prompts for the release keystore password, verifies the signed APK, and publishes it as the latest release. The asset name uses the format Sunvine-Scanner-<versionCode>.apk. Run one release at a time.
