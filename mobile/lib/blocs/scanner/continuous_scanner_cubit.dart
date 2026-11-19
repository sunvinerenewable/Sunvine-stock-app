import 'package:flutter_bloc/flutter_bloc.dart';
import '../../services/supabase_service.dart';
import '../../services/sound_feedback_service.dart';
import '../../services/excel_export_service.dart';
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
      !_locked && !state.isReading && state.stagingItems.isNotEmpty;

  ContinuousScannerCubit(this._supabaseService, {ContinuousScannerState? draft})
      : super(draft ?? const ContinuousScannerState());

  @override
  void onChange(Change<ContinuousScannerState> change) {
    super.onChange(change);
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

  void setScanMode(ScanMode mode) {
    if (!_canEditTray || mode == state.scanMode) return;
    if (state.stagingItems.isNotEmpty) {
      _alert(
          AlertType.warning, 'Save or clear the tray before switching modes.');
      return;
    }
    _lastScannedTime.clear();
    emit(state.copyWith(
        scanMode: mode, challanNo: '', vehicleNo: '', clearAlert: true));
  }

  void setInwardSubBatch(InwardSubBatch sub) {
    if (!_canEditTray || sub == state.inwardSubBatch) return;
    if (state.stagingItems.isNotEmpty) {
      _alert(AlertType.warning,
          'Save or clear the tray before changing the batch type.');
      return;
    }
    String brand = 'Sunvine Solar';
    String watt = '550W';
    int cap = 36;

    if (sub == InwardSubBatch.nonDcrPallet) {
      brand = 'Waaree';
      watt = '540W';
      cap = 36;
    } else if (sub == InwardSubBatch.inverter) {
      brand = 'Sunvine Power';
      watt = '5kW';
      cap = 50;
    }

    emit(state.copyWith(
      inwardSubBatch: sub,
      brand: brand,
      wattageOrCap: watt,
      palletCapacity: cap,
    ));
  }

  void setBrand(String brand) {
    if (_canEditTray && state.stagingItems.isEmpty)
      emit(state.copyWith(brand: brand));
  }

  void setWattageOrCap(String watt) {
    if (_canEditTray && state.stagingItems.isEmpty)
      emit(state.copyWith(wattageOrCap: watt));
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

  // Process Scanned Code / Multiple serials
  Future<void> processBarcode(String rawCode) async {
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
    _activeReads++;
    if (!state.isReading) emit(state.copyWith(isReading: true));
    try {
      for (final raw in lines) {
        if (isClosed) break;
        await _processSingleSerial(raw);
      }
    } finally {
      _activeReads--;
      if (!isClosed && _activeReads == 0)
        emit(state.copyWith(isReading: false));
    }
  }

  Future<void> _processSingleSerial(String raw) async {
    final norm = _supabaseService.normalizeSerial(raw);
    if (norm.isEmpty || !_pendingSerials.add(norm)) return;
    try {
      await _stageSerial(raw, norm);
    } finally {
      _pendingSerials.remove(norm);
    }
  }

  Future<void> _stageSerial(String raw, String norm) async {
    // Cooldown check (2.5 seconds debounce)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _lastScannedTime.removeWhere((_, time) => nowMs - time >= 2500);
    final lastTime = _lastScannedTime[norm] ?? 0;
    if (nowMs - lastTime < 2500) return;
    _lastScannedTime[norm] = nowMs;

    // Duplicate in current staging check
    final exists = state.stagingItems.any((i) => i['serialNormalized'] == norm);
    if (exists) {
      await _soundService.playErrorWarning();
      if (isClosed) return;
      emit(state.copyWith(
        lastAlert: ScanAlert(
          type: AlertType.warning,
          message: 'Duplicate! Serial $norm is already in this batch.',
        ),
      ));
      return;
    }

    if (state.scanMode == ScanMode.inward) {
      // INWARD
      final isPanel = state.inwardSubBatch != InwardSubBatch.inverter;
      final dcr =
          state.inwardSubBatch == InwardSubBatch.dcrPallet ? 'DCR' : 'NON_DCR';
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
      final updated = [item, ...state.stagingItems];
      emit(state.copyWith(
        stagingItems: updated,
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: '✓ Added $norm (${state.brand} ${state.wattageOrCap})',
        ),
      ));
      if (await _draftWrite) await _soundService.playSuccessBeep();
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
            ...state.stagingItems
          ],
          lastAlert: ScanAlert(
              type: AlertType.warning,
              message:
                  'Provisional scan saved for $norm. Verify stock when online.'),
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
      final updated = [item, ...state.stagingItems];
      emit(state.copyWith(
        stagingItems: updated,
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: 'Staged $norm for dispatch.',
        ),
      ));
      if (await _draftWrite) await _soundService.playSuccessBeep();
    }
  }

  void removeItem(String id) {
    if (!_canEditTray) return;
    _lastScannedTime.remove(id);
    final updated = state.stagingItems.where((i) => i['id'] != id).toList();
    emit(state.copyWith(stagingItems: updated));
  }

  void clearStaging() {
    if (!_canEditTray) return;
    _lastScannedTime.clear();
    emit(state.copyWith(stagingItems: [], clearAlert: true));
  }

  // Save Inward Batch directly to Supabase
  Future<bool> saveInwardBatch() async {
    if (!_canSave || state.scanMode != ScanMode.inward) return false;
    emit(state.copyWith(isSaving: true));
    try {
      if (!await _draftWrite) await _supabaseService.saveDraft(state.toDraft());
      await _supabaseService.commitInwardBatch(
        items: state.stagingItems,
        supplierName: state.supplierName,
        challanNo: state.challanNo.isNotEmpty ? state.challanNo : null,
      );
      if (isClosed) return true;
      _lastScannedTime.clear();
      emit(state.copyWith(
        isSaving: false,
        stagingItems: [],
        challanNo: '',
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: '🎉 Inward delivery batch committed to Supabase!',
        ),
      ));
      return true;
    } catch (e) {
      if (isClosed) return false;
      emit(state.copyWith(
        isSaving: false,
        lastAlert: ScanAlert(type: AlertType.error, message: 'Failed: $e'),
      ));
      return false;
    }
  }

  Future<void> beginOutwardSave() async {
    if (!_canSave || state.scanMode != ScanMode.outward) return;
    if (state.customerName.trim().isEmpty) {
      _alert(
          AlertType.warning, 'Select a customer before saving the dispatch.');
      return;
    }
    emit(state.copyWith(isSaving: true));
    try {
      final today = DateTime.now().toIso8601String().split('T').first;
      final existing =
          await _supabaseService.getExistingDispatchesForPartyToday(
        state.customerName,
        today,
      );
      if (isClosed) return;
      if (existing.isEmpty) {
        await _saveOutward(mergeWithPrevious: false);
      } else {
        emit(state.copyWith(
          isSaving: false,
          existingTodayDispatches: existing,
          showMergeDialog: true,
        ));
      }
    } catch (_) {
      if (isClosed) return;
      emit(state.copyWith(isSaving: false));
      _alert(
          AlertType.error, 'Could not check previous dispatches. Try again.');
    }
  }

  Future<void> executeOutwardSave({required bool mergeWithPrevious}) async {
    if (!state.showMergeDialog || state.isSaving) return;
    emit(state.copyWith(isSaving: true, showMergeDialog: false));
    await _saveOutward(mergeWithPrevious: mergeWithPrevious);
  }

  Future<void> _saveOutward({required bool mergeWithPrevious}) async {
    final batch = state;
    var committed = false;
    try {
      if (!await _draftWrite) await _supabaseService.saveDraft(batch.toDraft());
      final session = await _supabaseService.commitOutwardDispatch(
        partyName: batch.customerName.trim(),
        challanNo:
            batch.challanNo.trim().isEmpty ? null : batch.challanNo.trim(),
        vehicleNo:
            batch.vehicleNo.trim().isEmpty ? null : batch.vehicleNo.trim(),
        items: batch.stagingItems,
      );
      committed = true;
      if (isClosed) return;
      _lastScannedTime.clear();
      emit(state.copyWith(
        stagingItems: [],
        challanNo: '',
        vehicleNo: '',
        existingTodayDispatches: [],
      ));

      final previous = batch.existingTodayDispatches.take(
        mergeWithPrevious ? batch.existingTodayDispatches.length : 0,
      );
      final sessionIds = [for (final prior in previous) prior.id, session.id];
      final items =
          await _supabaseService.getDispatchItemsForSessions(sessionIds);
      final expected = previous.fold<int>(batch.stagingItems.length,
          (sum, prior) => sum + prior.totalPanels + prior.totalInverters);
      if (items.length != expected)
        throw StateError('Dispatch export is missing line items');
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
      _alert(AlertType.success, 'Dispatch saved and Excel file created.');
    } catch (_) {
      _alert(
        AlertType.error,
        committed
            ? 'Dispatch saved. The Excel export could not be completed.'
            : 'Dispatch could not be confirmed. Check stock and dispatch history before retrying.',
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
    if (!isClosed)
      emit(state.copyWith(lastAlert: ScanAlert(type: type, message: message)));
  }
}
