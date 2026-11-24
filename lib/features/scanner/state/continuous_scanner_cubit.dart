import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sunvine_scanner/core/feedback/sound_feedback_service.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/state/barcode_verification.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/features/scanner/state/stock_submission.dart';

class ContinuousScannerCubit extends Cubit<ContinuousScannerState>
    implements BarcodeVerificationHost, StockSubmissionHost {
  final SupabaseService _supabaseService;
  final SoundFeedbackService _soundService = SoundFeedbackService();
  final Map<String, int> _lastScannedTime = {};
  final Set<String> _pendingSerials = {};
  int _activeReads = 0;
  Future<bool> _draftWrite = Future.value(true);

  // Bounded verification queue parameters
  final List<VerificationTask> _verificationQueue = [];
  final Set<String> _inFlightVerifications = {};
  int _activeVerifications = 0;
  int _batchGeneration = 0;

  late final BarcodeVerification _barcodeVerification =
      BarcodeVerification(this);
  late final StockSubmission _stockSubmission = StockSubmission(this);

  ContinuousScannerCubit(this._supabaseService, {ContinuousScannerState? draft})
      : super(draft ?? const ContinuousScannerState());

  Timer? _alertDismissTimer;

  // Host interface implementations
  @override
  SupabaseService get supabaseService => _supabaseService;

  @override
  SoundFeedbackService get soundService => _soundService;

  @override
  Map<String, int> get lastScannedTime => _lastScannedTime;

  @override
  Set<String> get pendingSerials => _pendingSerials;

  @override
  List<VerificationTask> get verificationQueue => _verificationQueue;

  @override
  Set<String> get inFlightVerifications => _inFlightVerifications;

  @override
  int get activeVerifications => _activeVerifications;

  @override
  set activeVerifications(int value) => _activeVerifications = value;

  @override
  int get batchGeneration => _batchGeneration;

  @override
  int get activeReads => _activeReads;

  @override
  set activeReads(int value) => _activeReads = value;

  @override
  int get totalInFlightVerification =>
      _verificationQueue.length + _activeVerifications;

  @override
  bool get isLocked => state.isSaving || state.showMergeDialog;

  @override
  Future<bool> get draftWrite => _draftWrite;

  bool get _canEditTray =>
      !isLocked && !state.isReading && !_supabaseService.hasPendingSubmission;

  @override
  bool get canSave =>
      !isLocked &&
      !state.isReading &&
      !state.hasVerifyingItems &&
      state.stagingItems.isNotEmpty &&
      (state.scanMode == ScanMode.inward || !state.hasProvisionalItems);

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
        alert(AlertType.error,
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
      alert(AlertType.warning,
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

  void setBrand(String brand) {
    if (!isLocked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(brand: brand));
    }
  }

  void setWattageOrCap(String watt) {
    if (!isLocked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(wattageOrCap: watt));
    }
  }

  void setSupplierName(String name) {
    if (!isLocked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(supplierName: name));
    }
  }

  void setCustomerName(String name) {
    if (!isLocked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(customerName: name));
    }
  }

  void setChallanNo(String challan) {
    if (!isLocked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(challanNo: challan));
    }
  }

  void setVehicleNo(String vehicle) {
    if (!isLocked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(vehicleNo: vehicle));
    }
  }

  // Process Scanned Code / Multiple serials
  Future<void> processBarcode(String rawCode, {String? replaceId}) =>
      _barcodeVerification.processBarcode(rawCode, replaceId: replaceId);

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

  void openInwardSummaryModal() => _stockSubmission.openInwardSummaryModal();

  void closeInwardSummaryModal() => _stockSubmission.closeInwardSummaryModal();

  Future<bool> confirmAndSaveInwardBatch({
    bool exportExcel = true,
    String? remarks,
  }) =>
      _stockSubmission.confirmAndSaveInwardBatch(
        exportExcel: exportExcel,
        remarks: remarks,
      );

  Future<bool> saveInwardBatch() => _stockSubmission.saveInwardBatch();

  Future<void> beginOutwardSave() => _stockSubmission.beginOutwardSave();

  void closeOutwardSummaryModal() => _stockSubmission.closeOutwardSummaryModal();

  Future<void> confirmAndExecuteOutwardDispatch({
    String? customerName,
    required bool exportExcel,
    required bool mergeWithPrevious,
    String? remarks,
  }) =>
      _stockSubmission.confirmAndExecuteOutwardDispatch(
        customerName: customerName,
        exportExcel: exportExcel,
        mergeWithPrevious: mergeWithPrevious,
        remarks: remarks,
      );

  Future<void> executeOutwardSave({required bool mergeWithPrevious}) =>
      _stockSubmission.executeOutwardSave(
          mergeWithPrevious: mergeWithPrevious);

  void dismissMergeDialog() => _stockSubmission.dismissMergeDialog();

  @override
  void alert(AlertType type, String message) {
    if (type == AlertType.error) {
      AppLogger.record(
          LogEvent.scanAlert, LogCategory.scanner, LogOutcome.failed,
          level: LogLevel.error);
    }
    if (!isClosed) {
      emit(state.copyWith(lastAlert: ScanAlert(type: type, message: message)));
    }
  }
}
