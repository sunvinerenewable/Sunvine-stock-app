import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/app_logger.dart';
import '../../services/supabase_service.dart';
import '../../services/sound_feedback_service.dart';
import '../../services/excel_export_service.dart';
import '../../models/dispatch_session_model.dart';
import 'continuous_scanner_state.dart';

class ContinuousScannerCubit extends Cubit<ContinuousScannerState> {
  final SupabaseService _supabaseService;
  final SoundFeedbackService _soundService = SoundFeedbackService();
  final Map<String, int> _lastScannedTime = {};
  final Set<String> _pendingSerials = {};
  int _activeReads = 0;
  Future<bool> _draftWrite = Future.value(true);

  bool get _locked => state.isSaving || state.showMergeDialog;
  bool get _canEditTray =>
      !_locked && !state.isReading && !_supabaseService.hasPendingSubmission;
  bool get _canSave =>
      !_locked &&
      !state.isReading &&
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
    final clean = rawCode.trim();
    if (clean.isEmpty ||
        _locked ||
        isClosed ||
        _supabaseService.hasPendingSubmission) return;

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
      return;
    }
    if (state.scanMode == ScanMode.inward && lines.any(_isWebLink)) {
      _alert(AlertType.warning,
          'This QR code contains a web link. Scan the stock serial barcode.');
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
      if (existingNorms.contains(norm) || _pendingSerials.contains(norm)) {
        duplicateCount++;
      } else {
        toCheck.add({'raw': raw, 'norm': norm});
      }
    }

    if (toCheck.isEmpty) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      _lastScannedTime.removeWhere((_, time) => nowMs - time >= 1500);
      final allRecent = uniqueRaws.every((raw) {
        final norm = _supabaseService.normalizeSerial(raw);
        final lastTime = _lastScannedTime[norm] ?? 0;
        return nowMs - lastTime < 1500;
      });
      if (allRecent) return; // Debounce: ignore repeated detections of the same QR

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

    final addedNorms = <String>{};
    for (final item in toCheck) {
      final norm = item['norm']!;
      if (_pendingSerials.add(norm)) {
        addedNorms.add(norm);
      }
    }

    try {
      final results = await Future.wait(toCheck.map((e) async {
        final check = await _supabaseService.checkSerialStatus(e['norm']!);
        return {
          'raw': e['raw']!,
          'norm': e['norm']!,
          'check': check,
        };
      }));

      if (isClosed) return;

      if (state.scanMode == ScanMode.inward) {
        final isPanel = state.productType != 'INVERTER';
        final dcr = isPanel ? state.dcrType : 'NON_DCR';
        final capacity = int.tryParse(
          state.wattageOrCap.replaceAll(RegExp(r'[^0-9]'), ''),
        );
        if (capacity == null || capacity <= 0) {
          _alert(AlertType.error, 'Select a valid wattage or capacity.');
          return;
        }

        final validItems = <Map<String, dynamic>>[];
        int inDbCount = 0;

        for (final r in results) {
          final check = r['check'] as Map<String, dynamic>;
          final raw = r['raw'] as String;
          final norm = r['norm'] as String;

          if (check['status'] == 'AVAILABLE') {
            inDbCount++;
            continue;
          }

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
            'status': 'AVAILABLE',
          });
        }

        if (validItems.isNotEmpty) {
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          for (final it in validItems) {
            _lastScannedTime[it['serialNormalized'] as String] = nowMs;
          }

          final updated = [...validItems, ...state.stagingItems];
          final skipped = duplicateCount + inDbCount;
          final message = skipped > 0
              ? '✓ Added ${validItems.length} serials ($skipped skipped: already in stock/tray)'
              : '✓ Added ${validItems.length} serials from QR code';

          emit(state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.success,
              message: message,
            ),
          ));
          unawaited(_soundService.playSuccessBeep());
        } else {
          await _soundService.playErrorWarning();
          emit(state.copyWith(
            lastAlert: ScanAlert(
              type: AlertType.error,
              message: 'All serials in QR already exist in inventory or tray.',
            ),
          ));
        }
      } else {
        // OUTWARD
        final validItems = <Map<String, dynamic>>[];
        int unavailableCount = 0;

        for (final r in results) {
          final check = r['check'] as Map<String, dynamic>;
          final raw = r['raw'] as String;
          final norm = r['norm'] as String;
          final itemObj = check['item'];

          if (check['status'] == 'AVAILABLE' && itemObj != null) {
            validItems.add({
              'id': norm,
              'rawSerial': raw,
              'serialNormalized': norm,
              'itemType': itemObj.itemType,
              'brand': itemObj.brand,
              'wattageOrCapacity': itemObj.wattageOrCapacity,
              'wattageWp': itemObj.wattageWp,
              'dcrType': itemObj.dcrType,
              'scannedAt': DateTime.now().toIso8601String(),
              'status': 'AVAILABLE',
            });
          } else if (check['status'] == 'LOOKUP_ERROR') {
            validItems.add({
              'id': norm,
              'rawSerial': raw,
              'serialNormalized': norm,
              'status': 'PROVISIONAL',
              'scannedAt': DateTime.now().toIso8601String(),
            });
          } else {
            unavailableCount++;
          }
        }

        if (validItems.isNotEmpty) {
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          for (final it in validItems) {
            _lastScannedTime[it['serialNormalized'] as String] = nowMs;
          }

          final updated = [...validItems, ...state.stagingItems];
          final skipped = duplicateCount + unavailableCount;
          final message = skipped > 0
              ? 'Staged ${validItems.length} serials for dispatch ($skipped skipped: unavailable)'
              : 'Staged ${validItems.length} serials from QR code for dispatch';

          emit(state.copyWith(
            stagingItems: updated,
            lastAlert: ScanAlert(
              type: AlertType.success,
              message: message,
            ),
          ));
          unawaited(_soundService.playSuccessBeep());
        } else {
          await _soundService.playErrorWarning();
          emit(state.copyWith(
            lastAlert: ScanAlert(
              type: AlertType.error,
              message:
                  'None of the serials in QR are available for outward dispatch.',
            ),
          ));
        }
      }
    } finally {
      _pendingSerials.removeAll(addedNorms);
    }
  }

  Future<void> _processSingleSerial(String raw, String? replaceId) async {
    final norm = _supabaseService.normalizeSerial(raw);
    if (norm.isEmpty || !_pendingSerials.add(norm)) return;
    try {
      await _stageSerial(raw, norm, replaceId);
    } finally {
      _pendingSerials.remove(norm);
    }
  }

  Future<void> _stageSerial(String raw, String norm, String? replaceId) async {
    // Cooldown check (1.5 seconds debounce)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _lastScannedTime.removeWhere((_, time) => nowMs - time >= 1500);
    final lastTime = _lastScannedTime[norm] ?? 0;
    if (replaceId == null && nowMs - lastTime < 1500) return;
    _lastScannedTime[norm] = nowMs;

    // Duplicate in current staging check
    final exists = state.stagingItems
        .any((i) => i['id'] != replaceId && i['serialNormalized'] == norm);
    if (exists) {
      await _soundService.playErrorWarning();
      if (isClosed) return;
      emit(state.copyWith(
        lastAlert: ScanAlert(
          type: AlertType.error,
          message: 'Duplicate! Serial $norm is already in this batch.',
        ),
      ));
      return;
    }

    if (state.scanMode == ScanMode.inward) {
      // INWARD: Check if serial already exists as AVAILABLE in inventory
      final check = await _supabaseService.checkSerialStatus(norm);
      if (check['status'] == 'AVAILABLE') {
        await _soundService.playErrorWarning();
        if (isClosed) return;
        emit(state.copyWith(
          lastAlert: ScanAlert(
            type: AlertType.error,
            message: 'Duplicate! Serial $norm already exists in inventory.',
          ),
        ));
        return;
      }

      final isPanel = state.productType != 'INVERTER';
      final dcr = isPanel ? state.dcrType : 'NON_DCR';
      final capacity = int.tryParse(
        state.wattageOrCap.replaceAll(RegExp(r'[^0-9]'), ''),
      );
      if (capacity == null || capacity <= 0) {
        _alert(AlertType.error, 'Select a valid wattage or capacity.');
        return;
      }

      final item = {
        'id': norm,
        'rawSerial': raw,
        'serialNormalized': norm,
        'itemType': isPanel ? 'PANEL' : 'INVERTER',
        'brand': state.brand,
        'wattageOrCapacity': state.wattageOrCap,
        'wattageWp': isPanel ? capacity : capacity * 1000,
        'dcrType': dcr,
        'scannedAt': DateTime.now().toIso8601String(),
        'status': 'AVAILABLE',
      };

      if (isClosed) return;
      final updated = [
        item,
        ...state.stagingItems.where((item) => item['id'] != replaceId)
      ];
      emit(state.copyWith(
        stagingItems: updated,
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: '✓ Added $norm (${state.brand} ${state.wattageOrCap})',
        ),
      ));
      unawaited(_soundService.playSuccessBeep());
    } else {
      // OUTWARD (Live stock verification against Supabase)
      final check = await _supabaseService.checkSerialStatus(norm);

      if (check['status'] == 'DISPATCHED') {
        await _soundService.playErrorWarning();
        if (isClosed) return;
        final party = check['item']?.outwardParty ?? 'Customer';
        final date = check['item']?.outwardDate ?? 'earlier';
        emit(state.copyWith(
          lastAlert: ScanAlert(
            type: AlertType.error,
            message:
                '⚠️ ALREADY SOLD! Serial $norm dispatched to $party on $date.',
          ),
        ));
        return;
      }

      if (check['status'] == 'NOT_FOUND') {
        await _soundService.playErrorWarning();
        if (isClosed) return;
        emit(state.copyWith(
          lastAlert: ScanAlert(
            type: AlertType.error,
            message:
                '⚠️ Product not in database! Serial $norm not found in inventory.',
          ),
        ));
        return;
      }

      final itemObj = check['item'];
      if (check['status'] == 'LOOKUP_ERROR') {
        if (isClosed) return;
        emit(state.copyWith(
          stagingItems: [
            {
              'id': norm,
              'rawSerial': raw,
              'serialNormalized': norm,
              'status': 'PROVISIONAL',
              'scannedAt': DateTime.now().toIso8601String(),
            },
            ...state.stagingItems.where((item) => item['id'] != replaceId)
          ],
          lastAlert: ScanAlert(
              type: AlertType.warning,
              message:
                  '⚠️ Offline: Staged $norm as PROVISIONAL. Verify online before dispatch.'),
        ));
        await _draftWrite;
        return;
      }
      if (check['status'] != 'AVAILABLE' || itemObj == null) {
        _alert(
            AlertType.error,
            check['error'] != null
                ? 'Could not verify stock. Scan $norm again.'
                : check['status'] == 'AMBIGUOUS'
                    ? 'Serial $norm matches multiple brands. Resolve the stock record before dispatch.'
                    : 'Serial $norm is unavailable for dispatch.');
        await _soundService.playErrorWarning();
        return;
      }

      final item = {
        'id': norm,
        'rawSerial': raw,
        'serialNormalized': norm,
        'itemType': itemObj.itemType,
        'brand': itemObj.brand,
        'wattageOrCapacity': itemObj.wattageOrCapacity,
        'wattageWp': itemObj.wattageWp,
        'dcrType': itemObj.dcrType,
        'scannedAt': DateTime.now().toIso8601String(),
        'status': 'AVAILABLE',
      };

      if (isClosed) return;
      final updated = [
        item,
        ...state.stagingItems.where((item) => item['id'] != replaceId)
      ];
      emit(state.copyWith(
        stagingItems: updated,
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: 'Staged $norm for dispatch (${itemObj.brand}).',
        ),
      ));
      unawaited(_soundService.playSuccessBeep());
    }
  }

  void removeItem(String id) {
    if (!_canEditTray) return;
    _lastScannedTime.remove(id);
    _soundService.playItemRemoved();
    final updated = state.stagingItems.where((i) => i['id'] != id).toList();
    emit(state.copyWith(stagingItems: updated));
  }

  void clearStaging() {
    if (!_canEditTray) return;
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
      await _supabaseService.commitInwardBatch(
        items: state.stagingItems,
        supplierName: supplier,
        challanNo: challan,
        vehicleNo: vehicle,
        batchCode: batchCode,
        remarks: finalRemarks.isNotEmpty ? finalRemarks : null,
      );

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
          } catch (excelErr, stack) {
            AppLogger.logError(
                'Excel generation failed for inward: $excelErr', stack);
          }
        }());
      }

      return true;
    } catch (e, stackTrace) {
      AppLogger.logError('Save Inward Batch Failed: $e', stackTrace);
      await _soundService.playSaveError();
      if (isClosed) return false;
      emit(state.copyWith(
        isSaving: false,
        lastAlert: ScanAlert(
          type: AlertType.error,
          message: e is PostgrestException &&
                  e.code == '23505' &&
                  e.message.contains('inventory_stock_serial_normalized_key')
              ? 'A serial in this tray already exists in inventory. Remove it and retry.'
              : 'Could not save the inward batch. Check the connection and retry.',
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
      final session = await _supabaseService.commitOutwardDispatch(
        partyName: batch.customerName.trim().isEmpty
            ? 'General Customer'
            : batch.customerName.trim(),
        challanNo:
            batch.challanNo.trim().isEmpty ? null : batch.challanNo.trim(),
        vehicleNo:
            batch.vehicleNo.trim().isEmpty ? null : batch.vehicleNo.trim(),
        sessionId: sessionId,
        items: batch.stagingItems,
      );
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
          } catch (excelErr, stack) {
            AppLogger.logError(
                'Excel generation failed for dispatch: $excelErr', stack);
          }
        }());
      }
    } catch (e, stackTrace) {
      AppLogger.logError('Confirm Outward Dispatch Failed: $e', stackTrace);
      await _soundService.playSaveError();
      _alert(
        AlertType.error,
        committed
            ? 'Dispatch saved. The Excel export could not be completed.'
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
      AppLogger.logAlert(message, isError: true);
    }
    if (!isClosed) {
      emit(state.copyWith(lastAlert: ScanAlert(type: type, message: message)));
    }
  }
}
