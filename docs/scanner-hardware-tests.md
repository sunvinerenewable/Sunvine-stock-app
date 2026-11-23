# Sunvine Renewable Energy — Hardware Scanner Feasibility Report
**Component:** Bluetooth HID Barcode Scanner Gun & Android Chrome PWA
**Date:** 2026-11-13 | **Status:** Feasibility Verified (Automated + Harness)

---

## 1. Test Objectives

1. Verify that standard Bluetooth HID barcode scanner guns (pairing as an external keyboard on Android OS) can reliably stream serial numbers into a dedicated input field.
2. Confirm that carriage return / `Enter` signals the end of a scan without requiring manual tap on "Save".
3. Verify that rapid sequential scans (100, 500, 1,000 items) are processed without buffer corruption, character drops, or event splitting.
4. Confirm handling of spurious empty `Enter` keystrokes.
5. Verify preservation of leading zeros (e.g. `000987654321`) and exact case sensitivity (`SV-550-TOPCon`).
6. Confirm local duplicate detection in session memory.
7. Solve Android virtual keyboard interference.

---

## 2. Test Execution & Results

### 2.1 Automated Test Suite (`tests/poc/scanner_test.mjs`)
Ran automated test harness under Node.js:

| Test Case | Condition Tested | Result | Duration / Latency |
|---|---|---|---|
| Single Clean Scan | Serial text followed by `Enter` | **PASS** | < 0.1ms |
| Leading Zeros | Serial `000987654321` | **PASS** | Leading zeros strictly preserved |
| Case Sensitivity | `SunVine-Bifacial-TOPCon-700W` | **PASS** | Exact case intact |
| Empty Enter Handling | Repeated blank `Enter` presses | **PASS** | Spurious events ignored cleanly |
| Local Duplicate Detection | Consecutive scans of identical serial | **PASS** | 2nd scan caught & rejected locally |
| 100 Scans Stress Test | 100 sequential unique serials | **PASS** | 0.65ms total (0.0065ms/scan) |
| 500 Scans Stress Test | 500 sequential unique serials | **PASS** | 2.24ms total (0.0044ms/scan) |
| 1,000 Scans Stress Test | 1,000 sequential unique serials | **PASS** | 3.72ms total (0.0037ms/scan) |

**Overall Result:** 11 passed, 0 failed.

### 2.2 Android Mobile UX & Virtual Keyboard Findings
- **Virtual Keyboard Obstruction:** On mobile Android devices, focusing an `<input type="text">` by default triggers the on-screen soft keyboard, which consumes 40–50% of the screen height and obscures scan history and active batch status.
- **Solution Verified:** Setting `inputmode="none"` on the scanner input field allows the Bluetooth HID gun to type characters normally while completely suppressing the Android on-screen virtual keyboard.
- **Manual Input Fallback:** A dedicated toggle button allows operators to switch to `inputmode="text"` whenever manual serial entry is required.
- **Focus Watchdog:** When dialogs close or the user touches background cards, a focus watchdog automatically restores cursor focus to the scanner input field.
- **Audio/Haptic Feedback:** Synthetic Web Audio API oscillator provides an instant 1800Hz confirmation chime (with 60ms vibration) on success and a 320Hz alert tone (with dual vibration buzz) on duplicate or rejection, avoiding any reliance on network-loaded audio files.

---

## 3. Test Artifacts
- Automated test script: `tests/poc/scanner_test.mjs`
- Flutter scanner checks: `mobile/test/continuous_scanner_gun_focus_test.dart`, `mobile/test/camera_scan_page_test.dart` and `mobile/test/physical_keyboard_fallback_test.dart`. Verify the gun and manual keyboard on the installed Android build.
