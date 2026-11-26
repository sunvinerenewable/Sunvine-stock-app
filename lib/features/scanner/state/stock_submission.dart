import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/feedback/sound_feedback_service.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/data/services/excel_export_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/state/barcode_verification.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

abstract class StockSubmissionHost {
  ContinuousScannerState get state;
  void emit(ContinuousScannerState state);
  bool get isClosed;
  bool get canSave;
  SupabaseService get supabaseService;
  SoundFeedbackService get soundService;
  Map<String, int> get lastScannedTime;
  Future<bool> get draftWrite;
  void alert(AlertType type, String message);
}

class StockSubmission {
  final StockSubmissionHost _host;

  StockSubmission(this._host);

  static String generateBatchCode(String supplier) {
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
    if (_host.state.scanMode != ScanMode.inward) return;
    if (!_host.state.hasInwardSpecification) {
      _host.alert(AlertType.warning, 'Select brand and capacity/wattage before saving.');
      return;
    }
    if (!_host.canSave) return;
    final code = generateBatchCode(_host.state.supplierName);
    _host.emit(_host.state.copyWith(
      showInwardSummaryModal: true,
      inwardBatchCode: code,
    ));
  }

  void closeInwardSummaryModal() {
    if (!_host.isClosed && _host.state.showInwardSummaryModal) {
      _host.emit(_host.state.copyWith(showInwardSummaryModal: false));
    }
  }

  Future<bool> confirmAndSaveInwardBatch({
    bool exportExcel = true,
    String? remarks,
  }) async {
    if (!_host.canSave || !_host.state.hasInwardSpecification ||
        _host.state.scanMode != ScanMode.inward) {
      return false;
    }
    _host.emit(_host.state.copyWith(isSaving: true, showInwardSummaryModal: false));
    final batchCode = _host.state.inwardBatchCode.isNotEmpty
        ? _host.state.inwardBatchCode
        : generateBatchCode(_host.state.supplierName);
    final supplier = _host.state.supplierName.trim().isEmpty
        ? 'Direct Inward'
        : _host.state.supplierName.trim();
    final challan = _host.state.challanNo.trim().isEmpty
        ? null
        : _host.state.challanNo.trim();
    final vehicle = _host.state.vehicleNo.trim().isEmpty
        ? null
        : _host.state.vehicleNo.trim();
    final savedItems = _host.state.inwardItems;
    final finalRemarks = (remarks ?? _host.state.remarks).trim();

    try {
      if (!await _host.draftWrite) {
        await _host.supabaseService.saveDraft(_host.state.toDraft());
      }
      await AppLogger.measure(
          LogEvent.inwardSave,
          LogCategory.database,
          () => _host.supabaseService.commitInwardBatch(
                items: savedItems,
                supplierName: supplier,
                challanNo: challan,
                vehicleNo: vehicle,
                batchCode: batchCode,
                remarks: finalRemarks.isNotEmpty ? finalRemarks : null,
              ));

      // Auto-save supplier to parties directory for future dropdown suggestions
      unawaited(_host.supabaseService.ensureSupplierExists(supplier));

      _host.lastScannedTime.clear();
      unawaited(_host.soundService.playBatchSaved());

      // Instantly acknowledge successful inward save
      _host.emit(_host.state.copyWith(
        isSaving: false,
        stagingItems: [],
        challanNo: '',
        vehicleNo: '',
        supplierName: '',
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
            AppLogger.record(LogEvent.inwardExport, LogCategory.ui,
                LogOutcome.failed,
                level: LogLevel.error, error: excelErr);
          }
        }());
      }

      return true;
    } catch (e) {
      AppLogger.record(LogEvent.inwardSave, LogCategory.database,
          LogOutcome.failed,
          level: LogLevel.error, error: e);
      if (e is InwardCatalogException) await BrandService().refresh();
      await _host.soundService.playSaveError();
      if (_host.isClosed) return false;
      final msg = e is ScopedStockException
          ? e.message
          : e is ArgumentError
              ? e.message.toString()
              : (e is PostgrestException &&
                      e.code == '23505' &&
                      (e.message.contains('inventory_stock_serial_normalized_key') ||
                          e.message.contains('inventory_stock_brand_serial_normalized_key') ||
                          e.message.contains('inventory_stock_brand_serial_raw_key')))
                  ? 'A serial in this tray already exists in database. Remove it and retry.'
                  : 'Could not save the inward batch. Check connection and retry.';
      _host.emit(_host.state.copyWith(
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
    if (_host.state.scanMode != ScanMode.inward) return false;
    if (!_host.state.hasInwardSpecification) {
      _host.alert(AlertType.warning,
          'Select a valid brand, capacity and pallet type before saving.');
      return false;
    }
    if (!_host.canSave) return false;
    if (!_host.supabaseService.hasPendingSubmission &&
        _host.state.stagingItems.any(
            (item) => BarcodeVerification.isWebLink(item['rawSerial'] as String))) {
      _host.alert(AlertType.warning,
          'Remove the web link from the tray before saving.');
      return false;
    }
    openInwardSummaryModal();
    return true;
  }

  static String generateDispatchId(String party) {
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
    if (_host.state.stagingItems.isEmpty ||
        _host.state.scanMode != ScanMode.outward) {
      return;
    }
    if (_host.state.hasProvisionalItems) {
      _host.alert(AlertType.error,
          'Cannot dispatch while offline or with provisional items. Connect to internet to verify stock.');
      await _host.soundService.playSaveError();
      return;
    }

    final code = generateDispatchId(_host.state.customerName);
    List<DispatchSessionModel> existingToday = [];
    if (_host.state.customerName.trim().isNotEmpty) {
      try {
        final today = DateTime.now().toIso8601String().split('T').first;
        final list = await _host.supabaseService.getExistingDispatchesForPartyToday(
          _host.state.customerName.trim(),
          today,
        );
        // Only keep sessions from today's date
        existingToday = list.where((s) => s.dispatchDate == today).toList();
      } catch (_) {}
    }

    _host.emit(_host.state.copyWith(
      showOutwardSummaryModal: true,
      outwardDispatchCode: code,
      existingTodayDispatches: existingToday,
    ));
  }

  void closeOutwardSummaryModal() {
    if (!_host.isClosed && _host.state.showOutwardSummaryModal) {
      _host.emit(_host.state.copyWith(showOutwardSummaryModal: false));
    }
  }

  Future<void> confirmAndExecuteOutwardDispatch({
    String? customerName,
    required bool exportExcel,
    required bool mergeWithPrevious,
    String? remarks,
  }) async {
    if (_host.state.stagingItems.isEmpty ||
        _host.state.scanMode != ScanMode.outward) {
      return;
    }
    if (customerName != null && customerName.trim().isNotEmpty) {
      _host.emit(_host.state.copyWith(customerName: customerName.trim()));
    }
    _host.emit(_host.state.copyWith(isSaving: true, showOutwardSummaryModal: false));
    await saveOutward(
      mergeWithPrevious: mergeWithPrevious,
      exportExcel: exportExcel,
      remarks: remarks,
    );
  }

  Future<void> executeOutwardSave({required bool mergeWithPrevious}) async {
    if (!_host.state.showMergeDialog || _host.state.isSaving) return;
    _host.emit(_host.state.copyWith(isSaving: true, showMergeDialog: false));
    await saveOutward(mergeWithPrevious: mergeWithPrevious);
  }

  Future<void> saveOutward({
    required bool mergeWithPrevious,
    bool exportExcel = true,
    String? remarks,
  }) async {
    final batch = _host.state;
    final finalRemarks = (remarks ?? batch.remarks).trim();
    if (!_host.supabaseService.hasPendingSubmission &&
        batch.stagingItems.any((item) => BarcodeVerification.isWebLink(
            (item['rawSerial'] ?? item['serialRaw'] ?? '') as String))) {
      _host.emit(batch.copyWith(isSaving: false));
      _host.alert(AlertType.warning,
          'Remove the web link from the tray before saving.');
      return;
    }
    var committed = false;
    final sessionId = batch.outwardDispatchCode.isNotEmpty
        ? batch.outwardDispatchCode
        : generateDispatchId(batch.customerName);

    try {
      if (!await _host.draftWrite) {
        await _host.supabaseService.saveDraft(batch.toDraft());
      }
      final session = await AppLogger.measure(
          LogEvent.dispatchSave,
          LogCategory.database,
          () => _host.supabaseService.commitOutwardDispatch(
                partyName: batch.customerName.trim().isEmpty
                    ? 'General Customer'
                    : batch.customerName.trim(),
                challanNo: batch.challanNo.trim().isEmpty
                    ? null
                    : batch.challanNo.trim(),
                vehicleNo: batch.vehicleNo.trim().isEmpty
                    ? null
                    : batch.vehicleNo.trim(),
                sessionId: sessionId,
                remarks: finalRemarks.isNotEmpty ? finalRemarks : null,
                items: batch.stagingItems,
              ));
      committed = true;
      _host.lastScannedTime.clear();
      unawaited(_host.soundService.playBatchSaved());

      // Instantly acknowledge successful dispatch
      _host.emit(_host.state.copyWith(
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
                await _host.supabaseService.getDispatchItemsForSessions(sessionIds);
            final expected = previous.fold<int>(
                batch.stagingItems.length,
                (sum, prior) =>
                    sum + prior.totalPanels + prior.totalInverters);
            if (items.length != expected) {
              throw StateError('Dispatch export is missing line items');
            }
            final file = await ExcelExportService.generateDispatchExcel(
              dispatchId: session.id,
              partyName: session.partyName,
              dispatchDate: session.dispatchDate,
              challanNo: session.challanNo,
              vehicleNo: session.vehicleNo,
              remarks: session.remarks ?? (finalRemarks.isNotEmpty ? finalRemarks : null),
              items: items,
              isMerged: mergeWithPrevious,
            );
            await ExcelExportService.shareExcelFile(file, 'Sunvine Dispatch');
          } catch (excelErr) {
            AppLogger.record(LogEvent.dispatchExport, LogCategory.ui,
                LogOutcome.failed,
                level: LogLevel.error, error: excelErr);
          }
        }());
      }
    } catch (e) {
      AppLogger.record(LogEvent.dispatchSave, LogCategory.database,
          LogOutcome.failed,
          level: LogLevel.error, error: e);
      await _host.soundService.playSaveError();
      _host.alert(
        AlertType.error,
        committed
            ? 'Dispatch saved. The Excel export could not be completed.'
            : e is ScopedStockException
                ? e.message
                : 'Dispatch could not be confirmed. Check stock and connection before retrying.',
      );
    } finally {
      if (!_host.isClosed) _host.emit(_host.state.copyWith(isSaving: false));
    }
  }

  void dismissMergeDialog() {
    if (!_host.isClosed && _host.state.showMergeDialog) {
      _host.emit(_host.state.copyWith(
          showMergeDialog: false, existingTodayDispatches: []));
    }
  }
}
