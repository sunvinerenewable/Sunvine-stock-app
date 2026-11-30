# Optional Android App Updates

Date: 2026-11-27
Baseline: `main` at `fa16bff`
Status: Proposed implementation. Owner approval pending.

## Goal

Allow operators to continue using Sunvine Scanner on their installed build whenever an update is available. Updating is an operator choice. Preserve the existing authenticated release discovery, in-app APK download, verification, and Android installation flow.

## Current behavior

- `lib/features/home/main_navigation_screen.dart` checks on startup and resume, with a five-minute automatic check throttle. It compares the installed Android build with the latest release or the cached `requiredBuild`.
- `_showUpdateDialog` uses the title `Update required`, disables normal dismissal and back navigation, and offers only download or installation retry outside debug preview. A failed download or cancelled installation can therefore keep an operator blocked.
- `android/app/src/main/kotlin/com/sunvine/scanner/AppUpdate.kt` stores the required build in the existing `app_update` preferences and handles download progress, cached APK reuse, verification, and installer handoff.
- The navigation drawer already contains `Check for Updates`. The `scanner-update` Edge Function provides authenticated release metadata and temporary download URLs. It has no mandatory-update policy field.

## Proposed operator experience

| Situation | Expected behavior |
| --- | --- |
| A newer build is available | Display a small, dismissible `Update available` dialog with the build/version and `Later` / `Update Now` actions. |
| Later, Android back, or outside tap | Close the idle dialog immediately and remember the deferral for that build for 24 hours. Continue using the existing app. |
| Same build during the deferral | Suppress automatic prompts across launches and resumes. |
| A newer build replaces the deferred build | Offer the new build at the next eligible automatic check. |
| Manual check | Bypass the reminder delay and the automatic check throttle. Show the latest available build, or an accurate up-to-date/error message. |
| Offline or unsuccessful automatic check | Continue normal app activity silently. A cached build alone does not trigger an automatic prompt. |
| Update Now | Start the existing download within the app, show percentage progress and verification status, then open the Android installer. |
| Download failed, installer cancelled, or permission denied | Show the appropriate recovery message and allow `Later` or retry. Reuse a verified cached APK when possible. |
| Successful installation | Android upgrades the existing package. Subsequent checks compare against the new installed version and clear obsolete deferral state. |

The proposed reminder interval is 24 hours per build. Keep the existing five-minute automatic network-check throttle. Manual checks remain available at all times when no conflicting update operation is active.

## Implementation steps

### 1. Change the dialog and lifecycle behavior

In `MainNavigationScreen`, change the production title and copy to communicate optional availability. Add `Later` and `Update Now`. Return a typed dismissal outcome so the caller can record deferral consistently. Treat idle back navigation and barrier dismissal as Later. Keep the existing debug preview available without recording deferral or attempting a download.

During an explicitly initiated transfer, retain the existing progress indicator and prevent accidental dismissal or duplicate installation while its native method call is active. Restore dismissal as soon as the operation returns, including after installer handoff, denial, or failure. The existing native updater does not expose cancellation; avoid adding a misleading cancellation control. Ensure asynchronous completion updates only the current mounted dialog and authenticated session.

### 2. Make discovery advisory

Use a valid, fresh release version from `scanner-update` to decide whether to offer an update. Keep the installed build comparison and single-flight guard. A network timeout, malformed response, missing release or stale cache must never gate the dashboard or scanner. Keep manual feedback accurate.

Avoid opening automatic prompts over active scanner work, particularly an active camera route, serial verification, an inventory save, or an existing modal. Defer the prompt until a subsequent safe check. Before accepting an update, ensure the existing draft persistence has completed and any active stock submission is resolved; let the operator postpone installation without altering journal IDs or inventory state. Do not introduce an update dependency into any inventory RPC or account authorization checks.

### 3. Persist per-build deferral

Extend `AppUpdate.kt` using the existing private preferences and `sunvine/app-update` channel to read and remember a deferred version and reminder expiry. Use a single atomic preference write for the pair. Clear obsolete state after installation and guard against invalid timestamps or build numbers. A persistence failure should still allow the dialog to close, with an in-memory deferral for the current session.

Stop using the legacy `requiredBuild` value as an access decision. Preserve compatible native cache cleanup for installed or obsolete APKs; treat any legacy `required` preference as advisory metadata only. Keep reminder state independent of download cache state so selecting Later does not delete a verified APK.

### 4. Preserve the download contract

Retain the fresh metadata check before requesting the download URL, exact version pinning, temporary HTTPS URL validation, byte length, SHA-256, package ID, version code, pinned signing certificate, private FileProvider, installer permission handling, progress callbacks, and verified APK reuse. If the release changes during the check/download sequence, refresh the offer or present a retryable error and keep Later available. Never silently install a different build than the operator accepted.

Reuse the existing drawer action and native bridge. The expected production edits are `main_navigation_screen.dart` and `AppUpdate.kt`, with focused feature-local code only if needed for testability. No database migration, new dependency, Edge Function deployment, or publishing script change is expected. Preserve the existing authenticated account checks and release asset format.

## Verification matrix

| Test | Acceptance criteria |
| --- | --- |
| New update and Later | Dialog closes, dashboard and scanner remain fully usable, no download or installer is launched. |
| Back and outside dismissal | Same behavior as Later when idle. |
| Restart/resume after Later | Same build does not prompt before the reminder expires. |
| New build / expired deferral | Eligible automatic check offers the update again. |
| Manual check after Later | Latest update can be opened immediately. |
| Offline, timeout, invalid metadata, no release, legacy cached required build | Normal app access; no misleading automatic prompt or forced update. |
| Installed build equal to or above latest | No offer; manual check shows current status when lookup succeeds. |
| Rapid resume and repeated taps | At most one check, dialog, and download operation. |
| Active scanner / draft / submission | No automatic interruption and no loss of drafts or pending event IDs. |
| Download progress and installer | Existing progress, verification, permission and install flow succeeds in a signed in-place upgrade. |
| Permission denied, cancelled installer, failed download or verification | Retry and Later available; no access lockout; unverified APK never reaches installer. |
| Account change, widget disposal, unsupported platform | No stale prompt or callback. Debug preview has no persistent side effects. |

Add focused Flutter regression tests for optional dismissal, deferral and lifecycle behavior. Run `flutter analyze`, `flutter test`, `node --test tool/scanner-update.test.mjs`, and an Android release build. Test on the physical Samsung S24 with correctly signed, monotonically higher build numbers and an isolated update release source. Verify installation retains app data, operator session and pending stock drafts without writing production inventory.

## Rollout

1. Implement and validate locally, including the debug preview and failure paths.
2. Build and sign an APK using the existing production identity and a versionCode above every installed test build. Install it in place on the owner's phone and verify the optional dialog.
3. Validate a further higher signed build through the actual in-app updater in a controlled environment.
4. Publish after owner approval using the existing release process. Older installed clients still contain the mandatory dialog and must receive the new optional-update build once, either through the existing updater or an in-place signed APK install. Once that build is installed, future updates are optional.

## Definition of done

An operator can dismiss every idle update offer and recover from update failures without losing access to legitimate existing app features. The same release is not repeatedly prompted during its reminder interval, manual update discovery works, and the signed in-app upgrade preserves data and existing verification safeguards.
