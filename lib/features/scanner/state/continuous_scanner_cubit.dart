import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sunvine_scanner/core/feedback/sound_feedback_service.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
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
  bool get isLocked =>
      state.isSaving ||
      state.showMergeDialog ||
      state.pendingFormatWarning != null;

  bool get hasPendingOutwardDispatch => _supabaseService.hasPendingOutwardDispatch;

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
      (state.scanMode == ScanMode.inward
          ? state.hasInwardSpecification
          : !state.hasProvisionalItems);

  void clearAlert() {
    _alertDismissTimer?.cancel();
    if (!isClosed && state.lastAlert != null) {
      emit(state.copyWith(clearAlert: true));
    }
  }

  @override
  void onChange(Change<ContinuousScannerState> change) {
    super.onChange(change);

    // Auto-dismiss non-error scan alerts after 4 seconds once read
    if (change.nextState.lastAlert != null &&
        change.nextState.lastAlert != change.currentState.lastAlert) {
      _alertDismissTimer?.cancel();
      if (change.nextState.lastAlert!.type != AlertType.error) {
        _alertDismissTimer = Timer(const Duration(seconds: 4), () {
          if (!isClosed &&
              state.lastAlert != null &&
              state.lastAlert!.type != AlertType.error) {
            emit(state.copyWith(clearAlert: true));
          }
        });
      }
    }

    if (change.nextState.hasSameDraftAs(change.currentState)) return;
    if (_supabaseService.recoveredDispatch != null &&
        change.nextState.stagingItems.isEmpty) {
      return;
    }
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
        scanMode: mode,
        challanNo: '',
        vehicleNo: '',
        location: '',
        clearAlert: true,
        clearPendingFormatWarning: true));
  }

  void setInwardSubBatch(InwardSubBatch sub) {
    if (!_canEditTray || sub == state.inwardSubBatch) return;
    final inverter = sub == InwardSubBatch.inverter;
    final changedProduct = inverter != (state.productType == 'INVERTER');
    final brand = BrandService()
        .getBrandByName(state.brand, productType: state.productType);
    if (!changedProduct && brand != null) {
      final wattage = state.wattageOrCap;
      if ((sub == InwardSubBatch.dcrPallet &&
              brand.isCompulsoryNonDcr(wattage)) ||
          (sub == InwardSubBatch.nonDcrPallet &&
              brand.isCompulsoryDcr(wattage))) {
        return;
      }
    }

    final updatedItems = state.stagingItems.map((item) => {
      ...item,
      'itemType': inverter ? 'INVERTER' : 'PANEL',
      'dcrType': sub == InwardSubBatch.dcrPallet ? 'DCR' : 'NON_DCR',
    }).toList();

    emit(state.copyWith(
      inwardSubBatch: sub,
      productType: inverter ? 'INVERTER' : 'PANEL',
      dcrType: sub == InwardSubBatch.dcrPallet ? 'DCR' : 'NON_DCR',
      brand: changedProduct ? '' : state.brand,
      wattageOrCap: changedProduct ? '' : state.wattageOrCap,
      palletCapacity: inverter ? 50 : 36,
      stagingItems: updatedItems,
    ));
  }

  void setBrand(String name) {
    if (!_canEditTray || name == state.brand) return;
    final brand =
        BrandService().getBrandByName(name, productType: state.productType);
    if (brand == null) return;
    _selectSpecification(brand, '');
  }

  void setWattageOrCap(String wattage) {
    if (!_canEditTray) return;
    final brand = BrandService()
        .getBrandByName(state.brand, productType: state.productType);
    if (brand == null ||
        !brand.wattagesForProduct(state.productType).contains(wattage)) {
      return;
    }
    _selectSpecification(brand, wattage);
  }

  void _selectSpecification(BrandModel brand, String wattage) {
    var subBatch = state.inwardSubBatch;
    if (state.productType == 'PANEL') {
      if (brand.isCompulsoryDcr(wattage)) {
        subBatch = InwardSubBatch.dcrPallet;
      } else if (brand.isCompulsoryNonDcr(wattage)) {
        subBatch = InwardSubBatch.nonDcrPallet;
      }
    }
    emit(state.copyWith(
      brand: brand.name,
      wattageOrCap: wattage,
      inwardSubBatch: subBatch,
      dcrType: subBatch == InwardSubBatch.dcrPallet ? 'DCR' : 'NON_DCR',
    ));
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

  void setLocation(String location) {
    if (!isLocked && !_supabaseService.hasPendingSubmission) {
      emit(state.copyWith(location: location));
    }
  }

  // Process Scanned Code / Multiple serials
  Future<void> processBarcode(String rawCode, {String? replaceId}) =>
      _barcodeVerification.processBarcode(rawCode, replaceId: replaceId);

  Future<void> resolvePendingFormatWarning({required bool keep}) async {
    final warning = state.pendingFormatWarning;
    if (warning == null || isClosed) return;
    emit(state.copyWith(clearPendingFormatWarning: true));
    if (keep) {
      await _barcodeVerification.processBarcode(
        warning.rawCode,
        replaceId: warning.replaceId,
        allowFormatWarning: true,
        formatWarnings: warning.warningsByNorm,
      );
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
    emit(state.copyWith(
      stagingItems: [],
      clearAlert: true,
      clearPendingFormatWarning: true,
    ));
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

  Future<void> finishRecoveredDispatch() async {
    if (isClosed) return;
    await _supabaseService.acknowledgeDispatch();
    if (!isClosed) emit(state.copyWith(isSaving: false));
  }

  void closeOutwardSummaryModal() =>
      _stockSubmission.closeOutwardSummaryModal();

  Future<void> confirmAndExecuteOutwardDispatch({
    String? customerName,
    required bool exportExcel,
    required bool mergeWithPrevious,
    String? remarks,
    String? location,
  }) =>
      _stockSubmission.confirmAndExecuteOutwardDispatch(
        customerName: customerName,
        exportExcel: exportExcel,
        mergeWithPrevious: mergeWithPrevious,
        remarks: remarks,
        location: location,
      );

  Future<void> executeOutwardSave({required bool mergeWithPrevious}) =>
      _stockSubmission.executeOutwardSave(mergeWithPrevious: mergeWithPrevious);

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
