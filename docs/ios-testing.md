# iPad device test builds

The iOS host targets iOS 15 and supports both iPhone and iPad orientations. The Android release workflow remains independent.

## GitHub Actions

The manual `ios-test.yml` workflow runs on macOS, analyzes and tests the Flutter app, builds an unsigned device application, and creates an IPA artifact with a Payload/Runner.app directory. The IPA expires from artifact storage after three days.

The Windows build command reads SUPABASE_URL and SUPABASE_ANON_KEY from the existing local .env file and sets the corresponding IOS_TEST_SUPABASE_URL and IOS_TEST_SUPABASE_ANON_KEY repository Actions variables. Only an anon or publishable client key is accepted. The local .env file remains excluded from Git.

Check the repository visibility, organization billing allowance and zero-spend budget before dispatching. A private repository requires explicit confirmation that the remaining included usage covers the macOS job and artifact storage.

From Windows, after the workflow and iOS source have been pushed:

```powershell
npm run app:ios:test
# For a private repository with verified included allowance:
npm run app:ios:test -- --confirmed-free-allowance
```

The command downloads the unsigned IPA to build/ipa-download/Sunvine-Scanner-iOS-Test.ipa after a successful build. For a test branch, set IOS_TEST_REF to the branch name after the manual workflow exists on the default branch.

## Install and test

Connect the unlocked iPad by USB, accept the computer trust prompt, and confirm Sideloadly detects the device. Load the unsigned IPA in Sideloadly, use a free Apple ID and enter credentials directly in the signing tool. Enable Developer Mode in Settings > Privacy & Security when prompted, restart and confirm on the device. Trust the development profile if required. Free provisioning expires after seven days.

With the existing production database, perform read-only testing and stop before stock submission. Inward, outward and return commits require explicit owner approval. Check login, stock dashboard, search, camera permission and barcode detection, Bluetooth keyboard input, manual keyboard, batch exports, Master Excel, Files sharing, portrait/landscape orientation, network interruption, and camera recovery after backgrounding. Verify Excel sheet order, styles, serial text, dates and totals. On iOS the master workbook uses the same bundled template as Android and opens the system share sheet, where the operator can save to Files.

No App Store submission or GitHub release is part of the test process.
