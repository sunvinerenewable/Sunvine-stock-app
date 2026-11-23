import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/app_logger.dart';
import '../../services/supabase_service.dart';
import '../../services/sound_feedback_service.dart';
import '../../services/excel_export_service.dart';
import '../../models/dispatch_session_model.dart';
import 'continuous_scanner_state.dart';

class _ScanFeedback {
  bool successPlayed = false;
}

class _VerificationTask {
  final String norm;
  final String raw;
  final String? replaceId;
  final ScanMode mode;
  final int generation;
  final _ScanFeedback feedback;
  final LogOperation trace = AppLogger.operation();

  _VerificationTask({
    required this.norm,
    required this.raw,
    this.replaceId,
    required this.mode,
    required this.generation,
    _ScanFeedback? feedback,
  }) : feedback = feedback ?? _ScanFeedback();
}

class ContinuousScannerCubit extends Cubit<ContinuousScannerState> {
  final SupabaseService _supabaseService;
  final SoundFeedbackService _soundService = SoundFeedbackService();
  final Map<String, int> _lastScannedTime = {};
  final Set<String> _pendingSerials = {};
  int _activeReads = 0;
  Future<bool> _draftWrite = Future.value(true);

  // Bounded verification queue parameters
  static const int _maxQueueDepth = 20;
  static const int _maxConcurrentVerifications = 3;
  final List<_VerificationTask> _verificationQueue = [];
  final Set<String> _inFlightVerifications = {};
  int _activeVerifications = 0;
  int _batchGeneration = 0;

  int get _totalInFlightVerification =>
      _verificationQueue.length + _activeVerifications;

  bool get _locked => state.isSaving || state.showMergeDialog;
  bool get _canEditTray =>
      !_locked && !state.isReading && !_supabaseService.hasPendingSubmission;
  bool get _canSave =>
      !_locked &&
      !state.isReading &&
      !state.hasVerifyingItems &&
      state.stagingItems.isNotEmpty &&
      (state.scanMode == ScanMode.inward || !state.hasProvisionalItems);

  ContinuousScannerCubit(this._supabaseService, {ContinuousScannerState? draft})
      : super(draft ?? const ContinuousScannerState());

  Timer? _alertDismissTimer;

  void clearAlert() {
    _alertDismissTimer?.cancel();
    if (!isClosed && state.lastAlert != null) {
      emit(state.copyWith(clearAlert: true));
    }
  }

  @override
  void onChange(Change<ContinuousScannerState> change) {
    super.onChange(change);

    // Auto-dismiss scan alerts after 4 seconds once read
    if (change.nextState.lastAlert != null &&
        change.nextState.lastAlert != change.currentState.lastAlert) {
      _alertDismissTimer?.cancel();
      _alertDismissTimer = Timer(const Duration(seconds: 4), () {
        if (!isClosed && state.lastAlert != null) {
          emit(state.copyWith(clearAlert: true));
        }
      });
    }

    if (change.nextState.hasSameDraftAs(change.currentState)) return;
    final draft = change.nextState.toDraft();
    _draftWrite = _draftWrite.then((_) async {
      try {
        await _supabaseService.saveDraft(draft);
        return true;
      } catch (_) {
        _alert(AlertType.error,
            'Local storage failed. Keep the app open and retry saving.');
        return false;
      }
    });
  }

  @override
  Future<void> close() {
    _alertDismissTimer?.cancel();
    return super.close();
  }

  void setScanMode(ScanMode mode) {
    if (!_canEditTray || mode == state.scanMode) return;
    if (state.stagingItems.isNotEmpty) {
      final modeName = state.scanMode == ScanMode.inward ? 'Inward' : 'Outward';
      _alert(AlertType.warning,
          'Pending $modeName items (${state.stagingItems.length}) in tray! Save batch or clear tray to switch modes.');
      return;
    }
    _batchGeneration++;
    _verificationQueue.clear();
    _inFlightVerifications.clear();
    _lastScannedTime.clear();
    emit(state.copyWith(
        scanMode: mode, challanNo: '', vehicleNo: '', clearAlert: true));
  }

  void setInwardSubBatch(InwardSubBatch sub) {
    if (!_canEditTray || sub == state.inwardSubBatch) return;
    String brand = 'Sunvine Solar';
    String watt = '550W';
    int cap = 36;
    String pType = 'PANEL';
    String dcr = 'DCR';

    if (sub == InwardSubBatch.nonDcrPallet) {
      brand = 'Waaree';
      watt = '540W';
      cap = 36;
      dcr = 'NON_DCR';
    } else if (sub == InwardSubBatch.inverter) {
      brand = 'Sunvine Power';
      watt = '5kW';
      cap = 50;
      pType = 'INVERTER';
    }

    emit(state.copyWith(
      inwardSubBatch: sub,
      productType: pType,
      dcrType: dcr,
      brand: brand,
      wattageOrCap: watt,
      palletCapacity: cap,
    ));
  }

  void setProductType(String type) {
    if (_locked || _supabaseService.hasPendingSubmission) return;
    final isInv = type == 'INVERTER';
    emit(state.copyWith(
      productType: type,
      inwardSubBatch: isInv
          ? InwardSubBatch.inverter
          : (state.dcrType == 'DCR'
              ? InwardSubBatch.dcrPallet
              : InwardSubBatch.nonDcrPallet),
      wattageOrCap: isInv
          ? '5kW'
          : (state.wattageOrCap.contains('kW') ? '550W' : state.wattageOrCap),
    ));
  }

  void setDcrType(String dcr) {
    if (_locked || _supabaseService.hasPendingSubmission) return;
    emit(state.copyWith(
      dcrType: dcr,
      inwardSubBatch: state.productType == 'INVERTER'
          ? InwardSubBatch.inverter
          : (dcr == 'DCR'
              ? InwardSubBatch.dcrPallet
              : InwardSubBatch.nonDcrPallet),
    ));
  }

  void setBrand(String brand) {
    if (!_locked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(brand: brand));
    }
  }

  void setWattageOrCap(String watt) {
    if (!_locked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(wattageOrCap: watt));
    }
  }

  void setRemarks(String remarks) {
    if (!_locked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(remarks: remarks));
    }
  }

  void setSupplierName(String name) {
    if (!_locked && !_supabaseService.hasPendingSubmission)
      emit(state.copyWith(supplierName: name));
  }

  void setCustomerName(String name) {
    if (!_locked && !_supabaseService.hasPendingSubmission)
      emit(state.copyWith(customerName: name));
  }

  void setChallanNo(String challan) {
    if (!_locked && !_supabaseService.hasPendingSubmission)
      emit(state.copyWith(challanNo: challan));
  }

  void setVehicleNo(String vehicle) {
    if (!_locked && !_supabaseService.hasPendingSubmission)
      emit(state.copyWith(vehicleNo: vehicle));
  }

  static bool _isWebLink(String value) {
    final serial = value.trim().toLowerCase();
    return serial.startsWith('https://') || serial.startsWith('http://');
  }

  // Process Scanned Code / Multiple serials
  Future<void> processBarcode(String rawCode, {String? replaceId}) async {
    final scan = AppLogger.current ?? AppLogger.operation();
    await scan.run(() => _processBarcode(rawCode, replaceId));
  }

  Future<void> _processBarcode(String rawCode, String? replaceId) async {
    final clean = rawCode.trim();
    if (clean.isEmpty ||
        _locked ||
        isClosed ||
        _supabaseService.hasPendingSubmission) {
      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.ignored);
      return;
    }

    // Master Pallet multi-serial unpack
    final lines = clean
        .split(RegExp(r'[\r\n,;|]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    if (lines.isEmpty) return;
    if (replaceId != null &&
        (lines.length != 1 ||
            !state.stagingItems.any((item) => item["id"] == replaceId))) {
      _alert(AlertType.warning, "Enter one serial to correct this scan.");
      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      return;
    }
    if (state.scanMode == ScanMode.inward && lines.any(_isWebLink)) {
      _alert(AlertType.warning,
          'This QR code contains a web link. Scan the stock serial barcode.');
      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      return;
    }
    _activeReads++;
    if (!state.isReading) emit(state.copyWith(isReading: true));
    try {
      if (lines.length > 1) {
        await _processBatchSerials(lines);
      } else {
        await _processSingleSerial(lines.first, replaceId);
      }
    } finally {
      _activeReads--;
      if (!isClosed && _activeReads == 0)
        emit(state.copyWith(isReading: false));
    }
  }

  Future<void> _processBatchSerials(List<String> lines) async {
    final uniqueRaws = <String>[];
    final seen = <String>{};
    for (final raw in lines) {
      final norm = _supabaseService.normalizeSerial(raw);
      if (norm.isNotEmpty && seen.add(norm)) {
        uniqueRaws.add(raw);
      }
    }

    if (uniqueRaws.isEmpty) return;

    final existingNorms = state.stagingItems
        .map((i) => i['serialNormalized'] as String)
        .toSet();

    final toCheck = <Map<String, String>>[];
    int duplicateCount = 0;
    for (final raw in uniqueRaws) {
      final norm = _supabaseService.normalizeSerial(raw);
      if (existingNorms.contains(norm) ||
          _pendingSerials.contains(norm) ||
          _inFlightVerifications.contains(norm)) {
        duplicateCount++;
      } else {
        toCheck.add({'raw': raw, 'norm': norm});
      }
    }

    if (toCheck.isEmpty) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      _lastScannedTime.removeWhere((_, time) => nowMs - time >= 500);
      final allRecent = uniqueRaws.every((raw) {
        final norm = _supabaseService.normalizeSerial(raw);
        final lastTime = _lastScannedTime[norm] ?? 0;
        return nowMs - lastTime < 500;
      });
      if (allRecent) {
        AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.ignored, cooldown: 1);
        return;
      }

      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.duplicate);
      await _soundService.playErrorWarning();
      if (!isClosed) {
        emit(state.copyWith(
          lastAlert: ScanAlert(
            type: AlertType.error,
            message: 'All $duplicateCount serials in QR are already in this batch.',
          ),
        ));
      }
      return;
    }

    // Check bounded verification queue capacity
    if (_totalInFlightVerification + toCheck.length > _maxQueueDepth) {
      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      await _soundService.playErrorWarning();
      if (!isClosed) {
        emit(state.copyWith(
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
    final feedback = _ScanFeedback();
    final isPanel = state.productType != 'INVERTER';
    final dcr = isPanel ? state.dcrType : 'NON_DCR';
    final capacity = int.tryParse(
      state.wattageOrCap.replaceAll(RegExp(r'[^0-9]'), ''),
    ) ?? 550;

    for (final e in toCheck) {
      final raw = e['raw']!;
      final norm = e['norm']!;
      _lastScannedTime[norm] = nowMs;
      _inFlightVerifications.add(norm);

      if (state.scanMode == ScanMode.inward) {
        validItems.add({
          'id': norm,
          'rawSerial': raw,
          'serialNormalized': norm,
          'itemType': isPanel ? 'PANEL' : 'INVERTER',
          'brand': state.brand,
          'wattageOrCapacity': state.wattageOrCap,
          'wattageWp': isPanel ? capacity : capacity * 1000,
          'dcrType': dcr,
          'scannedAt': DateTime.now().toIso8601String(),
          'status': 'VERIFYING',
        });
      } else {
        validItems.add({
          'id': norm,
          'rawSerial': raw,
          'serialNormalized': norm,
          'itemType': 'PANEL',
          'brand': 'Checking...',
          'wattageOrCapacity': '',
          'dcrType': 'DCR',
          'scannedAt': DateTime.now().toIso8601String(),
          'status': 'VERIFYING',
        });
      }

      _verificationQueue.add(_VerificationTask(
        norm: norm,
        raw: raw,
        mode: state.scanMode,
        generation: _batchGeneration,
        feedback: feedback,
      ));
    }

    emit(state.copyWith(
      stagingItems: [...validItems, ...state.stagingItems],
      clearAlert: true,
    ));
    AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.verifying, timed: true);
    _pumpVerificationQueue();
  }

  Future<void> _processSingleSerial(String raw, String? replaceId) async {
    final norm = _supabaseService.normalizeSerial(raw);
    if (norm.isEmpty) return;

    // Fast cooldown check (500ms debounce per same serial)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _lastScannedTime.removeWhere((_, time) => nowMs - time >= 500);
    final lastTime = _lastScannedTime[norm] ?? 0;
    if (replaceId == null && nowMs - lastTime < 500) {
      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner,
          LogOutcome.ignored, cooldown: 1);
      return;
    }
    _lastScannedTime[norm] = nowMs;

    // Duplicate check in staging tray or in-flight verification
    final exists = state.stagingItems
        .any((i) => i['id'] != replaceId && i['serialNormalized'] == norm);
    if (exists || (replaceId == null && _inFlightVerifications.contains(norm))) {
      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.duplicate);
      await _soundService.playErrorWarning();
      if (!isClosed) {
        emit(state.copyWith(
          lastAlert: ScanAlert(
            type: AlertType.error,
            message: 'Duplicate! Serial $norm is already in this batch.',
          ),
        ));
      }
      return;
    }

    // Bounded queue capacity check
    if (_totalInFlightVerification >= _maxQueueDepth) {
      AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.rejected);
      await _soundService.playErrorWarning();
      if (!isClosed) {
        emit(state.copyWith(
          lastAlert: const ScanAlert(
            type: AlertType.warning,
            message: 'Verification queue full. Wait a moment and rescan.',
          ),
        ));
      }
      return;
    }

    final isPanel = state.productType != 'INVERTER';
    final dcr = isPanel ? state.dcrType : 'NON_DCR';
    final capacity = int.tryParse(
      state.wattageOrCap.replaceAll(RegExp(r'[^0-9]'), ''),
    ) ?? 550;

    final item = state.scanMode == ScanMode.inward
        ? {
            'id': norm,
            'rawSerial': raw,
            'serialNormalized': norm,
            'itemType': isPanel ? 'PANEL' : 'INVERTER',
            'brand': state.brand,
            'wattageOrCapacity': state.wattageOrCap,
            'wattageWp': isPanel ? capacity : capacity * 1000,
            'dcrType': dcr,
            'scannedAt': DateTime.now().toIso8601String(),
            'status': 'VERIFYING',
          }
        : {
            'id': norm,
            'rawSerial': raw,
            'serialNormalized': norm,
            'itemType': 'PANEL',
            'brand': 'Checking...',
            'wattageOrCapacity': '',
            'dcrType': 'DCR',
            'scannedAt': DateTime.now().toIso8601String(),
            'status': 'VERIFYING',
          };

    _inFlightVerifications.add(norm);
    _verificationQueue.add(_VerificationTask(
      norm: norm,
      raw: raw,
      replaceId: replaceId,
      mode: state.scanMode,
      generation: _batchGeneration,
    ));

    final updated = [
      item,
      ...state.stagingItems.where((i) => i['id'] != replaceId),
    ];

    emit(state.copyWith(
      stagingItems: updated,
      clearAlert: true,
    ));
    AppLogger.record(LogEvent.scanIntake, LogCategory.scanner, LogOutcome.verifying, timed: true);
    _pumpVerificationQueue();
  }

  void _playVerifiedFeedback(_VerificationTask task) {
    if (task.feedback.successPlayed) return;
    task.feedback.successPlayed = true;
    unawaited(_soundService.playSuccessBeep());
  }

  void _pumpVerificationQueue() {
    if (isClosed) return;
    while (_activeVerifications < _maxConcurrentVerifications &&
        _verificationQueue.isNotEmpty) {
      final task = _verificationQueue.removeAt(0);

      // Discard stale task if batch generation or scan mode changed
      if (task.generation != _batchGeneration || task.mode != state.scanMode) {
        AppLogger.record(LogEvent.scanVerification, LogCategory.scanner,
            LogOutcome.stale, operation: task.trace, timed: true);
        _inFlightVerifications.remove(task.norm);
        continue;
      }

      _activeVerifications++;
      task.trace.run(() => _processVerificationTask(task)).whenComplete(() {
        _activeVerifications--;
        _inFlightVerifications.remove(task.norm);
        if (!isClosed) _pumpVerificationQueue();
      });
    }
  }

  Future<void> _processVerificationTask(_VerificationTask task) async {
    var outcome = LogOutcome.stale;
    var level = LogLevel.info;
    Object? error;
    AppLogger.record(LogEvent.scanVerification, LogCategory.scanner,
        LogOutcome.started, timed: true);
    try {
      final check = await _supabaseService.checkSerialStatus(task.norm);
      if (isClosed) return;

      // STALE CHECK 1: Generation or mode changed while lookup was pending
      if (task.generation != _batchGeneration || task.mode != state.scanMode) {
        return;
      }

      // STALE CHECK 2: Item was removed or replaced from tray while lookup was pending
      final itemIndex =
          state.stagingItems.indexWhere((i) => i['id'] == task.norm);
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
          final updated =
              state.stagingItems.where((i) => i['id'] != task.norm).toList();
          final statusDesc = check['status'] ?? 'EXISTING';
          emit(state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message:
                  'Duplicate! Serial ${task.norm} already exists in inventory ($statusDesc).',
            ),
          ));
          await _soundService.playErrorWarning();
        } else {
          outcome = check['status'] == 'LOOKUP_ERROR'
              ? LogOutcome.unavailable : LogOutcome.verified;
          // Unique verified! Settle status to AVAILABLE
          final updated = List<Map<String, dynamic>>.from(state.stagingItems);
          updated[itemIndex] = {
            ...updated[itemIndex],
            'status': 'AVAILABLE',
          };
          emit(state.copyWith(
            stagingItems: updated,
            lastAlert: outcome == LogOutcome.verified
                ? ScanAlert(type: AlertType.success, message: 'Added ${task.norm}')
                : ScanAlert(
                    type: AlertType.warning,
                    message: 'Added to tray. Inventory verification unavailable.',
                  ),
          ));
          if (outcome == LogOutcome.verified) _playVerifiedFeedback(task);
        }
      } else {
        // OUTWARD verification
        final itemObj = check['item'];
        if (check['status'] == 'AVAILABLE' && itemObj != null) {
          outcome = LogOutcome.verified;
          final updated = List<Map<String, dynamic>>.from(state.stagingItems);
          updated[itemIndex] = {
            ...updated[itemIndex],
            'status': 'AVAILABLE',
            'brand': itemObj.brand,
            'wattageOrCapacity': itemObj.wattageOrCapacity,
            'wattageWp': itemObj.wattageWp,
            'itemType': itemObj.itemType,
            'dcrType': itemObj.dcrType,
          };
          emit(state.copyWith(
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
          final updated =
              state.stagingItems.where((i) => i['id'] != task.norm).toList();
          emit(state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message:
                  '⚠️ ALREADY SOLD! Serial ${task.norm} dispatched to $party.',
            ),
          ));
          await _soundService.playErrorWarning();
        } else if (check['status'] == 'NOT_FOUND') {
          outcome = LogOutcome.notFound;
          final updated =
              state.stagingItems.where((i) => i['id'] != task.norm).toList();
          emit(state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message:
                  '⚠️ Product not in database! Serial ${task.norm} not found.',
            ),
          ));
          await _soundService.playErrorWarning();
        } else if (check['status'] == 'LOOKUP_ERROR') {
          outcome = LogOutcome.provisional;
          level = LogLevel.warning;
          // Offline outward -> PROVISIONAL
          final updated = List<Map<String, dynamic>>.from(state.stagingItems);
          updated[itemIndex] = {
            ...updated[itemIndex],
            'status': 'PROVISIONAL',
          };
          emit(state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.warning,
              message: '⚠️ Offline: Staged ${task.norm} as PROVISIONAL.',
            ),
          ));
        } else {
          outcome = LogOutcome.rejected;
          final updated =
              state.stagingItems.where((i) => i['id'] != task.norm).toList();
          emit(state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.error,
              message: 'Serial ${task.norm} is unavailable for dispatch.',
            ),
          ));
          await _soundService.playErrorWarning();
        }
      }
    } catch (e) {
      outcome = LogOutcome.failed;
      level = LogLevel.error;
      error = e;
    } finally {
      AppLogger.record(LogEvent.scanVerification, LogCategory.scanner, outcome,
          level: level, error: error, timed: true);
    }
  }

  void removeItem(String id) {
    if (!_canEditTray) return;
    _verificationQueue.removeWhere((t) => t.norm == id);
    _inFlightVerifications.remove(id);
    _lastScannedTime.remove(id);
    _soundService.playItemRemoved();
    final updated = state.stagingItems.where((i) => i['id'] != id).toList();
    emit(state.copyWith(stagingItems: updated));
  }

  void clearStaging() {
    if (!_canEditTray) return;
    _batchGeneration++;
    _verificationQueue.clear();
    _inFlightVerifications.clear();
    _lastScannedTime.clear();
    _soundService.playItemRemoved();
    emit(state.copyWith(stagingItems: [], clearAlert: true));
  }

  String _generateBatchCode(String supplier) {
    final now = DateTime.now();
    final dateStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final supClean = supplier.trim().isNotEmpty
        ? supplier
            .trim()
            .toUpperCase()
            .replaceAll(RegExp(r'[^A-Z0-9]'), '')
            .padRight(3, 'X')
            .substring(0, 3)
        : 'DIR';
    final randSuffix = (now.millisecondsSinceEpoch % 900 + 100).toString();
    return 'INW-$dateStr-$supClean-$randSuffix';
  }

  void openInwardSummaryModal() {
    if (!_canSave || state.scanMode != ScanMode.inward) return;
    final code = _generateBatchCode(state.supplierName);
    emit(state.copyWith(
      showInwardSummaryModal: true,
      inwardBatchCode: code,
    ));
  }

  void closeInwardSummaryModal() {
    if (!isClosed && state.showInwardSummaryModal) {
      emit(state.copyWith(showInwardSummaryModal: false));
    }
  }

  Future<bool> confirmAndSaveInwardBatch({
    bool exportExcel = true,
    String? remarks,
  }) async {
    if (state.stagingItems.isEmpty || state.scanMode != ScanMode.inward)
      return false;
    emit(state.copyWith(isSaving: true, showInwardSummaryModal: false));
    final batchCode = state.inwardBatchCode.isNotEmpty
        ? state.inwardBatchCode
        : _generateBatchCode(state.supplierName);
    final supplier = state.supplierName.trim().isEmpty
        ? 'Direct Inward'
        : state.supplierName.trim();
    final challan =
        state.challanNo.trim().isEmpty ? null : state.challanNo.trim();
    final vehicle =
        state.vehicleNo.trim().isEmpty ? null : state.vehicleNo.trim();
    final finalRemarks = (remarks ?? state.remarks).trim();

    try {
      if (!await _draftWrite) await _supabaseService.saveDraft(state.toDraft());
      await AppLogger.measure(LogEvent.inwardSave, LogCategory.database,
          () => _supabaseService.commitInwardBatch(
        items: state.stagingItems,
        supplierName: supplier,
        challanNo: challan,
        vehicleNo: vehicle,
        batchCode: batchCode,
        remarks: finalRemarks.isNotEmpty ? finalRemarks : null,
      ));

      final savedItems = List<Map<String, dynamic>>.from(state.stagingItems);
      _lastScannedTime.clear();
      unawaited(_soundService.playBatchSaved());

      // Instantly acknowledge successful inward save
      emit(state.copyWith(
        isSaving: false,
        stagingItems: [],
        challanNo: '',
        vehicleNo: '',
        remarks: '',
        showInwardSummaryModal: false,
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: '🎉 Inward batch $batchCode saved successfully!',
        ),
      ));

      // Asynchronously generate and share Excel without keeping UI locked
      if (exportExcel) {
        unawaited(() async {
          try {
            final file = await ExcelExportService.generateInwardExcel(
              batchCode: batchCode,
              supplierName: supplier,
              inwardDate: DateTime.now().toIso8601String().split('T').first,
              challanNo: challan,
              vehicleNo: vehicle,
              remarks: finalRemarks.isNotEmpty ? finalRemarks : null,
              items: savedItems,
            );
            await ExcelExportService.shareExcelFile(
                file, 'Sunvine Inward Manifest - $batchCode');
          } catch (excelErr) {
            AppLogger.record(LogEvent.inwardExport, LogCategory.ui, LogOutcome.failed, level: LogLevel.error, error: excelErr);
          }
        }());
      }

      return true;
    } catch (e) {
      AppLogger.record(LogEvent.inwardSave, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
      await _soundService.playSaveError();
      if (isClosed) return false;
      final msg = e is ScopedStockException
          ? e.message
          : e is ArgumentError
          ? e.message.toString()
          : (e is PostgrestException &&
                  e.code == '23505' &&
                  e.message.contains('inventory_stock_serial_normalized_key'))
              ? 'A serial in this tray already exists in database. Remove it and retry.'
              : 'Could not save the inward batch. Check connection and retry.';
      emit(state.copyWith(
        isSaving: false,
        lastAlert: ScanAlert(
          type: AlertType.error,
          message: msg,
        ),
      ));
      return false;
    }
  }

  // Save Inward Batch directly or open summary
  Future<bool> saveInwardBatch() async {
    if (!_canSave || state.scanMode != ScanMode.inward) return false;
    if (!_supabaseService.hasPendingSubmission &&
        state.stagingItems
            .any((item) => _isWebLink(item['rawSerial'] as String))) {
      _alert(AlertType.warning,
          'Remove the web link from the tray before saving.');
      return false;
    }
    openInwardSummaryModal();
    return true;
  }

  String _generateDispatchId(String party) {
    final now = DateTime.now();
    final dateStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final partyClean = party.trim().isNotEmpty
        ? party
            .trim()
            .toUpperCase()
            .replaceAll(RegExp(r'[^A-Z0-9]'), '')
            .padRight(3, 'X')
            .substring(0, 3)
        : 'CUS';
    final randSuffix = (now.millisecondsSinceEpoch % 900 + 100).toString();
    return 'DSP-$dateStr-$partyClean-$randSuffix';
  }

  Future<void> beginOutwardSave() async {
    if (state.stagingItems.isEmpty || state.scanMode != ScanMode.outward)
      return;
    if (state.hasProvisionalItems) {
      _alert(AlertType.error,
          'Cannot dispatch while offline or with provisional items. Connect to internet to verify stock.');
      await _soundService.playSaveError();
      return;
    }

    final code = _generateDispatchId(state.customerName);
    List<DispatchSessionModel> existingToday = [];
    if (state.customerName.trim().isNotEmpty) {
      try {
        final today = DateTime.now().toIso8601String().split('T').first;
        final list = await _supabaseService.getExistingDispatchesForPartyToday(
          state.customerName.trim(),
          today,
        );
        // Only keep sessions from today's date
        existingToday = list.where((s) => s.dispatchDate == today).toList();
      } catch (_) {}
    }

    emit(state.copyWith(
      showOutwardSummaryModal: true,
      outwardDispatchCode: code,
      existingTodayDispatches: existingToday,
    ));
  }

  void closeOutwardSummaryModal() {
    if (!isClosed && state.showOutwardSummaryModal) {
      emit(state.copyWith(showOutwardSummaryModal: false));
    }
  }

  Future<void> confirmAndExecuteOutwardDispatch({
    String? customerName,
    required bool exportExcel,
    required bool mergeWithPrevious,
    String? remarks,
  }) async {
    if (state.stagingItems.isEmpty || state.scanMode != ScanMode.outward)
      return;
    if (customerName != null && customerName.trim().isNotEmpty) {
      emit(state.copyWith(customerName: customerName.trim()));
    }
    emit(state.copyWith(isSaving: true, showOutwardSummaryModal: false));
    await _saveOutward(
      mergeWithPrevious: mergeWithPrevious,
      exportExcel: exportExcel,
      remarks: remarks,
    );
  }

  Future<void> executeOutwardSave({required bool mergeWithPrevious}) async {
    if (!state.showMergeDialog || state.isSaving) return;
    emit(state.copyWith(isSaving: true, showMergeDialog: false));
    await _saveOutward(mergeWithPrevious: mergeWithPrevious);
  }

  Future<void> _saveOutward({
    required bool mergeWithPrevious,
    bool exportExcel = true,
    String? remarks,
  }) async {
    final batch = state;
    var committed = false;
    final sessionId = batch.outwardDispatchCode.isNotEmpty
        ? batch.outwardDispatchCode
        : _generateDispatchId(batch.customerName);

    try {
      if (!await _draftWrite) await _supabaseService.saveDraft(batch.toDraft());
      final session = await AppLogger.measure(LogEvent.dispatchSave, LogCategory.database,
          () => _supabaseService.commitOutwardDispatch(
        partyName: batch.customerName.trim().isEmpty
            ? 'General Customer'
            : batch.customerName.trim(),
        challanNo:
            batch.challanNo.trim().isEmpty ? null : batch.challanNo.trim(),
        vehicleNo:
            batch.vehicleNo.trim().isEmpty ? null : batch.vehicleNo.trim(),
        sessionId: sessionId,
        items: batch.stagingItems,
      ));
      committed = true;
      _lastScannedTime.clear();
      unawaited(_soundService.playBatchSaved());

      // Instantly acknowledge successful dispatch
      emit(state.copyWith(
        isSaving: false,
        stagingItems: [],
        challanNo: '',
        vehicleNo: '',
        remarks: '',
        existingTodayDispatches: [],
        showOutwardSummaryModal: false,
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: '🎉 Dispatch $sessionId confirmed and saved!',
        ),
      ));

      // Asynchronously generate and share Excel without keeping UI locked
      if (exportExcel) {
        unawaited(() async {
          try {
            final previous = batch.existingTodayDispatches.take(
              mergeWithPrevious ? batch.existingTodayDispatches.length : 0,
            );
            final sessionIds = [
              for (final prior in previous) prior.id,
              session.id
            ];
            final items =
                await _supabaseService.getDispatchItemsForSessions(sessionIds);
            final expected = previous.fold<int>(batch.stagingItems.length,
                (sum, prior) => sum + prior.totalPanels + prior.totalInverters);
            if (items.length != expected) {
              throw StateError('Dispatch export is missing line items');
            }
            final file = await ExcelExportService.generateDispatchExcel(
              dispatchId: session.id,
              partyName: session.partyName,
              dispatchDate: session.dispatchDate,
              challanNo: session.challanNo,
              vehicleNo: session.vehicleNo,
              items: items,
              isMerged: mergeWithPrevious,
            );
            await ExcelExportService.shareExcelFile(file, 'Sunvine Dispatch');
          } catch (excelErr) {
            AppLogger.record(LogEvent.dispatchExport, LogCategory.ui, LogOutcome.failed, level: LogLevel.error, error: excelErr);
          }
        }());
      }
    } catch (e) {
      AppLogger.record(LogEvent.dispatchSave, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
      await _soundService.playSaveError();
      _alert(
        AlertType.error,
        committed
            ? 'Dispatch saved. The Excel export could not be completed.'
            : e is ScopedStockException
                ? e.message
                : 'Dispatch could not be confirmed. Check stock and connection before retrying.',
      );
    } finally {
      if (!isClosed) emit(state.copyWith(isSaving: false));
    }
  }

  void dismissMergeDialog() {
    if (!isClosed && state.showMergeDialog) {
      emit(state.copyWith(showMergeDialog: false, existingTodayDispatches: []));
    }
  }

  void _alert(AlertType type, String message) {
    if (type == AlertType.error) {
      AppLogger.record(LogEvent.scanAlert, LogCategory.scanner, LogOutcome.failed, level: LogLevel.error);
    }
    if (!isClosed) {
      emit(state.copyWith(lastAlert: ScanAlert(type: type, message: message)));
    }
  }
}
