import 'package:flutter_bloc/flutter_bloc.dart';
import '../../services/supabase_service.dart';
import '../../services/sound_feedback_service.dart';
import '../../services/excel_export_service.dart';
import '../../models/dispatch_session_model.dart';
import 'continuous_scanner_state.dart';

class ContinuousScannerCubit extends Cubit<ContinuousScannerState> {
  final SupabaseService _supabaseService;
  final SoundFeedbackService _soundService = SoundFeedbackService();
  final Map<String, int> _lastScannedTime = {};

  ContinuousScannerCubit(this._supabaseService)
      : super(const ContinuousScannerState());

  void setScanMode(ScanMode mode) {
    emit(state.copyWith(scanMode: mode, clearAlert: true));
  }

  void setInwardSubBatch(InwardSubBatch sub) {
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

  void setBrand(String brand) => emit(state.copyWith(brand: brand));
  void setWattageOrCap(String watt) => emit(state.copyWith(wattageOrCap: watt));
  void setSupplierName(String name) => emit(state.copyWith(supplierName: name));
  void setCustomerName(String name) => emit(state.copyWith(customerName: name));
  void setChallanNo(String challan) => emit(state.copyWith(challanNo: challan));
  void setVehicleNo(String vehicle) => emit(state.copyWith(vehicleNo: vehicle));

  // Process Scanned Code / Multiple serials
  Future<void> processBarcode(String rawCode) async {
    final clean = rawCode.trim();
    if (clean.isEmpty) return;

    // Master Pallet multi-serial unpack
    final lines = clean
        .split(RegExp(r'[\r\n,;|]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    for (final raw in lines) {
      await _processSingleSerial(raw);
    }
  }

  Future<void> _processSingleSerial(String raw) async {
    final norm = _supabaseService.normalizeSerial(raw);
    if (norm.isEmpty) return;

    // Cooldown check (2.5 seconds debounce)
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final lastTime = _lastScannedTime[norm] ?? 0;
    if (nowMs - lastTime < 2500) return;
    _lastScannedTime[norm] = nowMs;

    // Duplicate in current staging check
    final exists = state.stagingItems.any((i) => i['serialNormalized'] == norm);
    if (exists) {
      await _soundService.playErrorWarning();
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
      final dcr = state.inwardSubBatch == InwardSubBatch.dcrPallet ? 'DCR' : 'NON_DCR';

      final item = {
        'id': norm,
        'rawSerial': raw,
        'serialNormalized': norm,
        'itemType': isPanel ? 'PANEL' : 'INVERTER',
        'brand': state.brand,
        'wattageOrCapacity': state.wattageOrCap,
        'wattageWp': int.tryParse(state.wattageOrCap.replaceAll(RegExp(r'[^0-9]'), '')) ?? 550,
        'dcrType': dcr,
        'scannedAt': DateTime.now().toIso8601String(),
        'status': 'AVAILABLE',
      };

      await _soundService.playSuccessBeep();
      final updated = [item, ...state.stagingItems];
      emit(state.copyWith(
        stagingItems: updated,
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: '✓ Added $norm (${state.brand} ${state.wattageOrCap})',
        ),
      ));
    } else {
      // OUTWARD (Live stock verification against Supabase)
      final check = await _supabaseService.checkSerialStatus(norm);

      if (check['status'] == 'DISPATCHED') {
        await _soundService.playErrorWarning();
        final party = check['item']?.outwardParty ?? 'Customer';
        final date = check['item']?.outwardDate ?? 'earlier';
        emit(state.copyWith(
          lastAlert: ScanAlert(
            type: AlertType.error,
            message: '⚠️ ALREADY SOLD! Serial $norm dispatched to $party on $date.',
          ),
        ));
        return;
      }

      final isAvail = check['status'] == 'AVAILABLE';
      final itemObj = check['item'];

      final item = {
        'id': norm,
        'rawSerial': raw,
        'serialNormalized': norm,
        'itemType': itemObj?.itemType ?? 'PANEL',
        'brand': itemObj?.brand ?? 'Sunvine Solar',
        'wattageOrCapacity': itemObj?.wattageOrCapacity ?? '550W',
        'wattageWp': itemObj?.wattageWp ?? 550,
        'dcrType': itemObj?.dcrType ?? 'DCR',
        'scannedAt': DateTime.now().toIso8601String(),
        'status': isAvail ? 'AVAILABLE' : 'NOT_FOUND',
      };

      await _soundService.playSuccessBeep();
      final updated = [item, ...state.stagingItems];
      emit(state.copyWith(
        stagingItems: updated,
        lastAlert: ScanAlert(
          type: isAvail ? AlertType.success : AlertType.warning,
          message: isAvail
              ? '✓ In Stock: $norm (${item['brand']} ${item['wattageOrCapacity']})'
              : 'ℹ Unrecorded Serial: $norm (Added to Dispatch)',
        ),
      ));
    }
  }

  void removeItem(String id) {
    final updated = state.stagingItems.where((i) => i['id'] != id).toList();
    emit(state.copyWith(stagingItems: updated));
  }

  void clearStaging() {
    emit(state.copyWith(stagingItems: [], clearAlert: true));
  }

  // Save Inward Batch directly to Supabase
  Future<bool> saveInwardBatch() async {
    if (state.stagingItems.isEmpty) return false;
    emit(state.copyWith(isSaving: true));
    try {
      await _supabaseService.commitInwardBatch(
        items: state.stagingItems,
        supplierName: state.supplierName,
        challanNo: state.challanNo.isNotEmpty ? state.challanNo : null,
      );
      emit(state.copyWith(
        isSaving: false,
        stagingItems: [],
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: '🎉 Inward delivery batch committed to Supabase!',
        ),
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        lastAlert: ScanAlert(type: AlertType.error, message: 'Failed: $e'),
      ));
      return false;
    }
  }

  // Outward: Check for same-party same-date dispatches
  Future<List<DispatchSessionModel>> checkOutwardSavePrerequisites() async {
    final today = DateTime.now().toIso8601String().split('T').first;
    final existing = await _supabaseService.getExistingDispatchesForPartyToday(
      state.customerName,
      today,
    );
    if (existing.isNotEmpty) {
      emit(state.copyWith(
        existingTodayDispatches: existing,
        showMergeDialog: true,
      ));
    }
    return existing;
  }

  // Complete Outward and Export
  Future<void> executeOutwardSave({required bool mergeWithPrevious}) async {
    emit(state.copyWith(isSaving: true, showMergeDialog: false));
    try {
      final session = await _supabaseService.commitOutwardDispatch(
        partyName: state.customerName,
        challanNo: state.challanNo.isNotEmpty ? state.challanNo : null,
        vehicleNo: state.vehicleNo.isNotEmpty ? state.vehicleNo : null,
        items: state.stagingItems,
      );

      final sessionIds = mergeWithPrevious
          ? [...state.existingTodayDispatches.map((s) => s.id), session.id]
          : [session.id];

      final dispatchItems =
          await _supabaseService.getDispatchItemsForSessions(sessionIds);

      final file = await ExcelExportService.generateDispatchExcel(
        partyName: state.customerName,
        dispatchDate: session.dispatchDate,
        challanNo: state.challanNo,
        vehicleNo: state.vehicleNo,
        items: dispatchItems,
        isMerged: mergeWithPrevious,
      );

      final summary =
          'Sunvine Dispatch for ${state.customerName}: ${dispatchItems.length} items (${session.totalPanels} panels, ${session.totalInverters} inverters).';

      await ExcelExportService.shareExcelFile(file, summary);

      emit(state.copyWith(
        isSaving: false,
        stagingItems: [],
        challanNo: '',
        vehicleNo: '',
        lastAlert: ScanAlert(
          type: AlertType.success,
          message: '✓ Dispatch saved & Excel created for ${state.customerName}',
        ),
      ));
    } catch (e) {
      emit(state.copyWith(
        isSaving: false,
        lastAlert: ScanAlert(type: AlertType.error, message: 'Save error: $e'),
      ));
    }
  }

  void dismissMergeDialog() {
    emit(state.copyWith(showMergeDialog: false));
  }
}
