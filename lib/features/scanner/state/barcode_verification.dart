import 'dart:async';

import 'package:sunvine_scanner/core/feedback/sound_feedback_service.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/features/scanner/state/serial_format_validator.dart';

class ScanFeedback {
  bool successPlayed = false;
}

class VerificationTask {
  final String norm;
  final String raw;
  final String? replaceId;
  final ScanMode mode;
  final int generation;
  final ScanFeedback feedback;
  final LogOperation trace = AppLogger.operation();

  VerificationTask({
    required this.norm,
    required this.raw,
    this.replaceId,
    required this.mode,
    required this.generation,
    ScanFeedback? feedback,
  }) : feedback = feedback ?? ScanFeedback();
}

abstract class BarcodeVerificationHost {
  ContinuousScannerState get state;
  void emit(ContinuousScannerState state);
  bool get isClosed;
  bool get isLocked;
  SupabaseService get supabaseService;
  SoundFeedbackService get soundService;
  Map<String, int> get lastScannedTime;
  Set<String> get pendingSerials;
  List<VerificationTask> get verificationQueue;
  Set<String> get inFlightVerifications;
  int get activeVerifications;
  set activeVerifications(int value);
  int get batchGeneration;
  int get activeReads;
  set activeReads(int value);
  int get totalInFlightVerification;
  void alert(AlertType type, String message);
}

class BarcodeVerification {
  static const int maxQueueDepth = 60;
  static const int maxConcurrentVerifications = 3;

  final BarcodeVerificationHost _host;

  BarcodeVerification(this._host);

  String _traySerialKey(String serial) =>
      _host.state.scanMode == ScanMode.inward
          ? SupabaseService.canonicalSerialKey(serial)
          : serial;

  static bool isWebLink(String value) {
    final serial = value.trim().toLowerCase();
    return serial.startsWith('https://') || serial.startsWith('http://');
  }

  Future<void> processBarcode(
    String rawCode, {
    String? replaceId,
    bool allowFormatWarning = false,
    Map<String, String> formatWarnings = const {},
  }) async {
    final scan = AppLogger.current ?? AppLogger.operation();
    await scan.run(() => _processBarcode(
          rawCode,
          replaceId,
          allowFormatWarning: allowFormatWarning,
          formatWarnings: formatWarnings,
        ));
  }

  Future<void> _processBarcode(
    String rawCode,
    String? replaceId, {
    bool allowFormatWarning = false,
    Map<String, String> formatWarnings = const {},
  }) async {
    final clean = SupabaseService.sanitizeBarcodePayload(rawCode);
    if (clean.isEmpty ||
        _host.isLocked ||
        _host.isClosed ||
        _host.supabaseService.hasPendingSubmission) {
      AppLogger.record(
          LogEvent.scanIntake, LogCategory.scanner, LogOutcome.ignored);
      return;
    }

    // Master Pallet multi-serial unpack (supports space, tab, newline, comma, semicolon, pipe)
    final lines = clean
        .split(RegExp(r'[\s,;|]+'))
        .map(SupabaseService.sanitizeScannedSerial)
        .where((s) => s.isNotEmpty)
        .toList();

    if (lines.isEmpty) return;
    if (replaceId != null &&
        (lines.length != 1 ||
            !_host.state.stagingItems.any((item) => item["id"] == replaceId))) {
      _host.alert(AlertType.warning, "Enter one serial to correct this scan.");
      AppLogger.record(
          LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      return;
    }
    if (lines.any(isWebLink)) {
      _host.alert(AlertType.warning,
          'This QR code contains a web link. Scan the stock serial barcode.');
      AppLogger.record(
          LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      return;
    }
    final invalidSerial =
        lines.where((s) => !SupabaseService.isValidSerial(s)).firstOrNull;
    if (invalidSerial != null) {
      await _host.soundService.playErrorWarning();
      _host.alert(
        AlertType.warning,
        'Invalid serial "$invalidSerial". Rescan the barcode cleanly.',
      );
      AppLogger.record(
          LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      return;
    }
    if (!allowFormatWarning && _host.state.scanMode == ScanMode.inward) {
      final warning = SerialFormatValidator.validateInward(
        rawCode: rawCode,
        lines: lines,
        state: _host.state,
        normalizeSerial: _host.supabaseService.normalizeSerial,
        replaceId: replaceId,
      );
      if (warning != null) {
        if (!_host.isClosed) {
          _host.emit(_host.state.copyWith(
            pendingFormatWarning: warning,
            clearAlert: true,
          ));
        }
        await _host.soundService.playErrorWarning();
        AppLogger.record(
            LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
        return;
      }
    }
    _host.activeReads++;
    if (!_host.state.isReading) {
      _host.emit(_host.state.copyWith(isReading: true));
    }
    try {
      if (lines.length > 1) {
        await _processBatchSerials(lines, formatWarnings: formatWarnings);
      } else {
        await _processSingleSerial(
          lines.first,
          replaceId,
          formatWarning:
              formatWarnings[_host.supabaseService.normalizeSerial(lines.first)],
        );
      }
    } finally {
      _host.activeReads--;
      if (!_host.isClosed && _host.activeReads == 0) {
        _host.emit(_host.state.copyWith(isReading: false));
      }
    }
  }

  Future<void> _processBatchSerials(
    List<String> lines, {
    Map<String, String> formatWarnings = const {},
  }) async {
    final uniqueRaws = <String>[];
    final seen = <String>{};
    for (final raw in lines) {
      final norm = _host.supabaseService.normalizeSerial(raw);
      final key = _traySerialKey(norm);
      if (key.isNotEmpty && seen.add(key)) {
        uniqueRaws.add(raw);
      }
    }

    if (uniqueRaws.isEmpty) return;

    final existingNorms = _host.state.stagingItems
        .map((i) => _traySerialKey(i['serialNormalized'] as String))
        .toSet();

    final toCheck = <Map<String, String>>[];
    int duplicateCount = 0;
    for (final raw in uniqueRaws) {
      final norm = _host.supabaseService.normalizeSerial(raw);
      final key = _traySerialKey(norm);
      if (existingNorms.contains(key) ||
          _host.pendingSerials.contains(norm) ||
          _host.inFlightVerifications.contains(key)) {
        duplicateCount++;
      } else {
        toCheck.add({'raw': raw, 'norm': norm});
      }
    }

    if (toCheck.isEmpty) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      _host.lastScannedTime.removeWhere((_, time) => nowMs - time >= 500);
      final allRecent = uniqueRaws.every((raw) {
        final norm = _host.supabaseService.normalizeSerial(raw);
        final lastTime = _host.lastScannedTime[norm] ?? 0;
        return nowMs - lastTime < 500;
      });
      if (allRecent) {
        AppLogger.record(LogEvent.scanIntake, LogCategory.scanner,
            LogOutcome.ignored, cooldown: 1);
        return;
      }

      AppLogger.record(
          LogEvent.scanIntake, LogCategory.scanner, LogOutcome.duplicate);
      await _host.soundService.playErrorWarning();
      if (!_host.isClosed) {
        _host.emit(_host.state.copyWith(
          lastAlert: ScanAlert(
            type: AlertType.error,
            message:
                'All $duplicateCount serials in QR are already in this batch.',
          ),
        ));
      }
      return;
    }

    // Check bounded verification queue capacity
    if (_host.totalInFlightVerification + toCheck.length > maxQueueDepth) {
      AppLogger.record(
          LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      await _host.soundService.playErrorWarning();
      if (!_host.isClosed) {
        _host.emit(_host.state.copyWith(
          lastAlert: const ScanAlert(
            type: AlertType.warning,
            message: 'Verification queue full. Wait a moment and rescan.',
          ),
        ));
      }
      return;
    }

    // Immediate local pending stage without waiting for remote Supabase lookup
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final validItems = <Map<String, dynamic>>[];
    final feedback = ScanFeedback();
    final isPanel = _host.state.productType != 'INVERTER';
    final dcr = isPanel ? _host.state.dcrType : 'NON_DCR';
    final watts = _host.state.inwardWatts ?? (isPanel ? 550 : 5000);

    for (final e in toCheck) {
      final raw = e['raw']!;
      final norm = e['norm']!;
      _host.lastScannedTime[norm] = nowMs;
      _host.inFlightVerifications.add(_traySerialKey(norm));

      if (_host.state.scanMode == ScanMode.inward) {
        final warningLabel = formatWarnings[norm];
        validItems.add({
          'id': norm,
          'rawSerial': raw,
          'serialNormalized': norm,
          'itemType': isPanel ? 'PANEL' : 'INVERTER',
          'brand': _host.state.brand,
          'wattageOrCapacity': _host.state.wattageOrCap,
          'wattageWp': watts,
          'dcrType': dcr,
          'scannedAt': DateTime.now().toIso8601String(),
          'status': 'VERIFYING',
          if (warningLabel != null) 'formatWarning': warningLabel,
        });
      } else {
        validItems.add({
          'id': norm,
          'rawSerial': raw,
          'serialNormalized': norm,
          'itemType': '',
          'brand': 'Checking...',
          'wattageOrCapacity': '',
          'dcrType': '',
          'scannedAt': DateTime.now().toIso8601String(),
          'status': 'VERIFYING',
        });
      }

      _host.verificationQueue.add(VerificationTask(
        norm: norm,
        raw: raw,
        mode: _host.state.scanMode,
        generation: _host.batchGeneration,
        feedback: feedback,
      ));
    }

    _host.emit(_host.state.copyWith(
      stagingItems: [...validItems, ..._host.state.stagingItems],
      clearAlert: true,
    ));
    AppLogger.record(
        LogEvent.scanIntake, LogCategory.scanner, LogOutcome.verifying,
        timed: true);
    pumpVerificationQueue();
  }

  Future<void> _processSingleSerial(
    String raw,
    String? replaceId, {
    String? formatWarning,
  }) async {
    final norm = _host.supabaseService.normalizeSerial(raw);
    if (_traySerialKey(norm).isEmpty) return;

    // Fast cooldown check (500ms debounce per same serial)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _host.lastScannedTime.removeWhere((_, time) => nowMs - time >= 500);
    final lastTime = _host.lastScannedTime[norm] ?? 0;
    if (replaceId == null && nowMs - lastTime < 500) {
      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner,
          LogOutcome.ignored, cooldown: 1);
      return;
    }
    _host.lastScannedTime[norm] = nowMs;

    // Duplicate check in staging tray or in-flight verification
    final trayKey = _traySerialKey(norm);
    final exists = _host.state.stagingItems.any((i) =>
        i['id'] != replaceId &&
        _traySerialKey(i['serialNormalized'] as String) == trayKey);
    if (exists ||
        (replaceId == null && _host.inFlightVerifications.contains(trayKey))) {
      AppLogger.record(
          LogEvent.scanIntake, LogCategory.scanner, LogOutcome.duplicate);
      await _host.soundService.playErrorWarning();
      if (!_host.isClosed) {
        _host.emit(_host.state.copyWith(
          lastAlert: ScanAlert(
            type: AlertType.error,
            message: 'Duplicate! Serial $norm is already in this batch.',
          ),
        ));
      }
      return;
    }

    // Bounded queue capacity check
    if (_host.totalInFlightVerification >= maxQueueDepth) {
      AppLogger.record(
          LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      await _host.soundService.playErrorWarning();
      if (!_host.isClosed) {
        _host.emit(_host.state.copyWith(
          lastAlert: const ScanAlert(
            type: AlertType.warning,
            message: 'Verification queue full. Wait a moment and rescan.',
          ),
        ));
      }
      return;
    }

    final isPanel = _host.state.productType != 'INVERTER';
    final dcr = isPanel ? _host.state.dcrType : 'NON_DCR';
    final watts = _host.state.inwardWatts ?? (isPanel ? 550 : 5000);

    final item = _host.state.scanMode == ScanMode.inward
        ? {
            'id': norm,
            'rawSerial': raw,
            'serialNormalized': norm,
            'itemType': isPanel ? 'PANEL' : 'INVERTER',
            'brand': _host.state.brand,
            'wattageOrCapacity': _host.state.wattageOrCap,
            'wattageWp': watts,
            'dcrType': dcr,
            'scannedAt': DateTime.now().toIso8601String(),
            'status': 'VERIFYING',
            if (formatWarning != null) 'formatWarning': formatWarning,
          }
        : {
            'id': norm,
            'rawSerial': raw,
            'serialNormalized': norm,
            'itemType': '',
            'brand': 'Checking...',
            'wattageOrCapacity': '',
            'dcrType': '',
            'scannedAt': DateTime.now().toIso8601String(),
            'status': 'VERIFYING',
          };

    if (replaceId != null) {
      _host.verificationQueue.removeWhere((t) => t.norm == replaceId);
      _host.inFlightVerifications.remove(_traySerialKey(replaceId));
    }
    _host.inFlightVerifications.add(trayKey);
    _host.verificationQueue.add(VerificationTask(
      norm: norm,
      raw: raw,
      replaceId: replaceId,
      mode: _host.state.scanMode,
      generation: _host.batchGeneration,
    ));

    final updated = [
      item,
      ..._host.state.stagingItems.where((i) => i['id'] != replaceId),
    ];

    _host.emit(_host.state.copyWith(
      stagingItems: updated,
      clearAlert: true,
    ));
    AppLogger.record(
        LogEvent.scanIntake, LogCategory.scanner, LogOutcome.verifying,
        timed: true);
    pumpVerificationQueue();
  }

  void _playVerifiedFeedback(VerificationTask task) {
    if (task.feedback.successPlayed) return;
    task.feedback.successPlayed = true;
    unawaited(_host.soundService.playSuccessBeep());
  }

  void pumpVerificationQueue() {
    if (_host.isClosed) return;
    while (_host.activeVerifications < maxConcurrentVerifications &&
        _host.verificationQueue.isNotEmpty) {
      final task = _host.verificationQueue.removeAt(0);

      // Discard stale task if batch generation or scan mode changed
      if (task.generation != _host.batchGeneration ||
          task.mode != _host.state.scanMode) {
        AppLogger.record(LogEvent.scanVerification, LogCategory.scanner,
            LogOutcome.stale,
            operation: task.trace, timed: true);
        _host.inFlightVerifications.remove(_traySerialKey(task.norm));
        continue;
      }

      _host.activeVerifications++;
      task.trace.run(() => _processVerificationTask(task)).whenComplete(() {
        _host.activeVerifications--;
        _host.inFlightVerifications.remove(_traySerialKey(task.norm));
        if (!_host.isClosed) pumpVerificationQueue();
      });
    }
  }

  Future<void> _processVerificationTask(VerificationTask task) async {
    var outcome = LogOutcome.stale;
    var level = LogLevel.info;
    Object? error;
    AppLogger.record(LogEvent.scanVerification, LogCategory.scanner,
        LogOutcome.started,
        timed: true);
    try {
      final check = await _host.supabaseService.checkSerialStatus(task.norm);
      if (_host.isClosed) return;

      // STALE CHECK 1: Generation or mode changed while lookup was pending
      if (task.generation != _host.batchGeneration ||
          task.mode != _host.state.scanMode) {
        return;
      }

      // STALE CHECK 2: Item was removed or replaced from tray while lookup was pending
      final itemIndex =
          _host.state.stagingItems.indexWhere((i) => i['id'] == task.norm);
      if (itemIndex == -1) {
        return; // Stale item was deleted or replaced, discard response!
      }

      if (task.mode == ScanMode.inward) {
        final alreadyInDb = check['item'] != null ||
            (check['status'] != 'NOT_FOUND' &&
                check['status'] != 'LOOKUP_ERROR');
        if (alreadyInDb) {
          outcome = LogOutcome.duplicate;
          // Reject duplicate: remove from tray
          final updated = _host.state.stagingItems
              .where((i) => i['id'] != task.norm)
              .toList();
          final statusDesc = check['status'] ?? 'EXISTING';
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message:
                  'Duplicate! Serial ${task.norm} already exists in inventory ($statusDesc).',
            ),
          ));
          await _host.soundService.playErrorWarning();
        } else {
          outcome = check['status'] == 'LOOKUP_ERROR'
              ? LogOutcome.unavailable
              : LogOutcome.verified;
          // Unique verified! Settle status to AVAILABLE
          final updated =
              List<Map<String, dynamic>>.from(_host.state.stagingItems);
          updated[itemIndex] = {
            ...updated[itemIndex],
            'status': 'AVAILABLE',
          };
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: outcome == LogOutcome.verified
                ? ScanAlert(
                    type: AlertType.success, message: 'Added ${task.norm}')
                : const ScanAlert(
                    type: AlertType.warning,
                    message:
                        'Added to tray. Inventory verification unavailable.',
                  ),
          ));
          if (outcome == LogOutcome.verified) _playVerifiedFeedback(task);
        }
      } else {
        // OUTWARD verification
        final itemObj = check['item'];
        if (check['status'] == 'AVAILABLE' && itemObj != null) {
          final alreadyStaged = _host.state.stagingItems.any((item) =>
              item['id'] != task.norm &&
              (item['verifiedStockSerial'] ?? item['rawSerial']) ==
                  itemObj.serialRaw &&
              item['brand'] == itemObj.brand);
          if (alreadyStaged) {
            outcome = LogOutcome.duplicate;
            _host.emit(_host.state.copyWith(
              stagingItems: _host.state.stagingItems
                  .where((item) => item['id'] != task.norm)
                  .toList(),
              lastAlert: const ScanAlert(
                type: AlertType.error,
                message: 'This stock item is already in the dispatch tray.',
              ),
            ));
            await _host.soundService.playErrorWarning();
            return;
          }
          outcome = LogOutcome.verified;
          final updated =
              List<Map<String, dynamic>>.from(_host.state.stagingItems);
          updated[itemIndex] = {
            ...updated[itemIndex],
            'status': 'AVAILABLE',
            'brand': itemObj.brand,
            'verifiedStockSerial': itemObj.serialRaw,
            'wattageOrCapacity': itemObj.wattageOrCapacity,
            'wattageWp': itemObj.wattageWp,
            'itemType': itemObj.itemType,
            'dcrType': itemObj.dcrType,
          };
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.success,
              message: 'Verified ${task.norm} (${itemObj.brand})',
            ),
          ));
          _playVerifiedFeedback(task);
        } else if (check['status'] == 'DISPATCHED') {
          outcome = LogOutcome.rejected;
          final party = check['item']?.outwardParty ?? 'Customer';
          final updated = _host.state.stagingItems
              .where((i) => i['id'] != task.norm)
              .toList();
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message:
                  '⚠️ ALREADY SOLD! Serial ${task.norm} dispatched to $party.',
            ),
          ));
          await _host.soundService.playErrorWarning();
        } else if (check['status'] == 'DAMAGED') {
          outcome = LogOutcome.rejected;
          final updated = _host.state.stagingItems
              .where((i) => i['id'] != task.norm)
              .toList();
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message: '⚠️ DAMAGED! Cannot dispatch serial ${task.norm}.',
            ),
          ));
          await _host.soundService.playErrorWarning();
        } else if (check['status'] == 'QUARANTINED') {
          outcome = LogOutcome.rejected;
          final updated = _host.state.stagingItems
              .where((i) => i['id'] != task.norm)
              .toList();
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message: '⚠️ QUARANTINED! Cannot dispatch serial ${task.norm}.',
            ),
          ));
          await _host.soundService.playErrorWarning();
        } else if (check['status'] == 'NOT_FOUND') {
          outcome = LogOutcome.notFound;
          final updated = _host.state.stagingItems
              .where((i) => i['id'] != task.norm)
              .toList();
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message:
                  '⚠️ Product not in database! Serial ${task.norm} not found.',
            ),
          ));
          await _host.soundService.playErrorWarning();
        } else if (check['status'] == 'LOOKUP_ERROR') {
          outcome = LogOutcome.provisional;
          level = LogLevel.warning;
          // Offline outward -> PROVISIONAL
          final updated =
              List<Map<String, dynamic>>.from(_host.state.stagingItems);
          updated[itemIndex] = {
            ...updated[itemIndex],
            'status': 'PROVISIONAL',
          };
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.warning,
              message: '⚠️ Offline: Staged ${task.norm} as PROVISIONAL.',
            ),
          ));
        } else if (check['status'] == 'AMBIGUOUS') {
          outcome = LogOutcome.rejected;
          final updated = _host.state.stagingItems
              .where((i) => i['id'] != task.norm)
              .toList();
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message:
                  'Multiple stock matches found for ${task.norm}. Verify the brand before dispatching.',
            ),
          ));
          await _host.soundService.playErrorWarning();
        } else {
          outcome = LogOutcome.rejected;
          final updated = _host.state.stagingItems
              .where((i) => i['id'] != task.norm)
              .toList();
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message: 'Serial ${task.norm} is unavailable for dispatch.',
            ),
          ));
          await _host.soundService.playErrorWarning();
        }
      }
    } catch (e) {
      outcome = LogOutcome.failed;
      level = LogLevel.error;
      error = e;
      if (!_host.isClosed &&
          task.generation == _host.batchGeneration &&
          task.mode == _host.state.scanMode) {
        final itemIndex =
            _host.state.stagingItems.indexWhere((i) => i['id'] == task.norm);
        if (itemIndex != -1 &&
            _host.state.stagingItems[itemIndex]['status'] == 'VERIFYING') {
          final updated =
              List<Map<String, dynamic>>.from(_host.state.stagingItems);
          final isOutward = task.mode == ScanMode.outward;
          updated[itemIndex] = {
            ...updated[itemIndex],
            'status': isOutward ? 'PROVISIONAL' : 'AVAILABLE',
          };
          _host.emit(_host.state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.warning,
              message: isOutward
                  ? 'Verification failed for ${task.norm}. Staged as PROVISIONAL.'
                  : 'Verification unavailable for ${task.norm}. Verify before saving.',
            ),
          ));
        }
      }
    } finally {
      AppLogger.record(LogEvent.scanVerification, LogCategory.scanner, outcome,
          level: level, error: error, timed: true);
    }
  }
}
