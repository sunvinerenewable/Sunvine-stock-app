import 'dart:async';
import 'package:shorebird_code_push/shorebird_code_push.dart';

class ShorebirdService {
  ShorebirdService({ShorebirdUpdater? updater})
      : _updater = updater ?? ShorebirdUpdater();

  final ShorebirdUpdater _updater;
  int? _currentPatch;
  bool _checked = false;

  bool get isAvailable => _updater.isAvailable;
  int? get currentPatch => _currentPatch;
  bool get hasChecked => _checked;

  Future<void> init() async {
    if (!_updater.isAvailable) return;
    try {
      final patch = await _updater.readCurrentPatch();
      _currentPatch = patch?.number;
    } catch (_) {
      // Non-fatal if patch info read fails
    }
  }

  /// Silently checks for and downloads any available patch in the background.
  Future<void> checkForUpdatesInBackground() async {
    if (!_updater.isAvailable) return;
    try {
      final status = await _updater.checkForUpdate();
      _checked = true;
      if (status == UpdateStatus.outdated) {
        await _updater.update();
      }
    } catch (_) {
      // Non-fatal: retry next time without interrupting the operator
    }
  }

  String get patchLabel {
    if (!_updater.isAvailable) return 'Standard Build';
    if (_currentPatch != null) {
      return 'Patch $_currentPatch (OTA)';
    }
    return 'Base Build (OTA Ready)';
  }
}
