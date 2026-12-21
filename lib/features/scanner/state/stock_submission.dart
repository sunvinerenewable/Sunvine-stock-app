import 'dart:async';
import 'dart:math';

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
  bool _checkingOutwardDispatches = false;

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
    final random = Random.secure();
    final randSuffix =
        List.generate(6, (_) => random.nextInt(16).toRadixString(16)).join();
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
      if (_host.isClosed) return true;
      unawaited(_host.soundService.playBatchSaved());

      // Instantly acknowledge successful inward save
      _host.emit(_host.state.copyWith(
        isSaving: false,
        stagingItems: [],
        brand: '',
        wattageOrCap: '',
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
            if (!_host.isClosed) {
              _host.alert(
                AlertType.warning,
                'Inward batch $batchCode saved. Retry Excel export from batch history.',
              );
            }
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
          : e is InwardCatalogException
              ? e.message
              : e is ArgumentError
                  ? e.message.toString()
                  : e is PostgrestException
                      ? (e.code == '23505'
                          ? 'A serial in this tray already exists in database. Remove it and retry.'
                          : e.message)
                      : (e.toString().contains('SocketException') ||
                              e.toString().contains('TimeoutException') ||
                              e.toString().contains('ClientException'))
                          ? 'Could not save the inward batch. Check connection and retry.'
                          : 'Could not save the inward batch: $e';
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
    final random = Random.secure();
    final randSuffix =
        List.generate(12, (_) => random.nextInt(16).toRadixString(16)).join();
    return 'DSP-$dateStr-$partyClean-$randSuffix';
  }

  Future<void> beginOutwardSave() async {
    if (_host.state.isSaving || _checkingOutwardDispatches) return;
    if (_host.supabaseService.hasPendingSubmission &&
        _host.state.scanMode == ScanMode.outward) {
      await _recoverOutward();
      return;
    }
    if (_host.state.stagingItems.isEmpty ||
        _host.state.scanMode != ScanMode.outward) {
      return;
    }
    if (_host.state.hasVerifyingItems) {
      _host.alert(AlertType.warning,
          'Items are still verifying against inventory. Please wait a moment.');
      await _host.soundService.playErrorWarning();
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
      _checkingOutwardDispatches = true;
      try {
        final today = DateTime.now().toIso8601String().split('T').first;
        final list = await _host.supabaseService
            .getExistingDispatchesForPartyToday(
              _host.state.customerName.trim(),
              today,
            )
            .timeout(const Duration(seconds: 6));
        // Only keep sessions from today's date
        existingToday = list.where((s) => s.dispatchDate == today).toList();
      } catch (_) {
      } finally {
        _checkingOutwardDispatches = false;
      }
    }

    if (_host.isClosed ||
        _host.state.scanMode != ScanMode.outward ||
        _host.state.stagingItems.isEmpty) {
      return;
    }

    _host.emit(_host.state.copyWith(
      showOutwardSummaryModal: true,
      outwardDispatchCode: code,
      existingTodayDispatches: existingToday,
    ));
  }

  Future<void> _recoverOutward() async {
    _host.emit(_host.state.copyWith(isSaving: true));
    try {
      await _host.supabaseService.replayPendingSubmission();
      final receipt = _host.supabaseService.recoveredDispatch;
      if (receipt == null) return;
      if (_host.isClosed) return;
      _emitDispatchSuccess(receipt, recovered: true);
      await _host.draftWrite;
      await _host.supabaseService.acknowledgeDispatch();
    } catch (error) {
      if (!_host.isClosed) {
        _host.alert(AlertType.warning, _host.supabaseService.hasPendingSubmission
            ? const DispatchConfirmationPending().message
            : error.toString());
      }
    } finally {
      if (!_host.isClosed) _host.emit(_host.state.copyWith(isSaving: false));
    }
  }

  void _emitDispatchSuccess(DispatchSessionModel session, {bool recovered = false}) {
    _host.lastScannedTime.clear();
    _host.emit(_host.state.copyWith(
      isSaving: true,
      stagingItems: [],
      challanNo: '',
      vehicleNo: '',
      remarks: '',
      location: '',
      outwardDispatchCode: '',
      existingTodayDispatches: [],
      showOutwardSummaryModal: false,
      lastAlert: ScanAlert(type: AlertType.success,
          message: 'Dispatch ${session.id} confirmed and saved!${recovered ? ' Export from dispatch history.' : ''}'),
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
    String? location,
  }) async {
    if (_host.state.isSaving) return;
    if (_host.supabaseService.hasPendingSubmission) {
      await _recoverOutward();
      return;
    }
    if (_host.state.stagingItems.isEmpty ||
        _host.state.scanMode != ScanMode.outward) {
      return;
    }
    if (_host.state.hasVerifyingItems) {
      _host.alert(AlertType.warning,
          'Items are still verifying against inventory. Please wait a moment.');
      await _host.soundService.playErrorWarning();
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
      location: location,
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
    String? location,
  }) async {
    final batch = _host.state;
    final finalRemarks = (remarks ?? batch.remarks).trim();
    final finalLocation = (location ?? batch.location).trim();
    if (!_host.supabaseService.hasPendingSubmission &&
        batch.stagingItems.any((item) => BarcodeVerification.isWebLink(
            (item['rawSerial'] ?? item['serialRaw'] ?? '').toString()))) {
      _host.emit(batch.copyWith(isSaving: false));
      _host.alert(AlertType.warning,
          'Remove the web link from the tray before saving.');
      return;
    }
    if (batch.stagingItems.any((i) => i['status'] == 'VERIFYING')) {
      _host.emit(batch.copyWith(isSaving: false));
      _host.alert(AlertType.warning,
          'Items are still verifying against inventory. Please wait a moment.');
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
      final session = await _host.supabaseService.commitOutwardDispatch(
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
        location: finalLocation.isNotEmpty ? finalLocation : null,
        items: batch.stagingItems,
      );
      committed = true;
      AppLogger.record(LogEvent.dispatchSave, LogCategory.database,
          LogOutcome.success, level: LogLevel.info);
      if (_host.isClosed) return;
      _emitDispatchSuccess(session);
      await _host.draftWrite;
      await _host.supabaseService.acknowledgeDispatch();
      unawaited(_host.soundService.playBatchSaved().catchError((Object error) {
        AppLogger.record(LogEvent.feedbackSound, LogCategory.ui,
            LogOutcome.failed, error: error);
      }));

      // Asynchronously generate and share Excel without keeping UI locked
      if (exportExcel) {
        unawaited(() async {
          try {
            final matchingPrior = batch.existingTodayDispatches.where(
              (prior) =>
                  prior.partyName.trim().toLowerCase() ==
                  session.partyName.trim().toLowerCase(),
            );
            final previous = mergeWithPrevious
                ? matchingPrior.toList()
                : const <DispatchSessionModel>[];
            final sessionIds = {
              for (final prior in previous) prior.id,
              session.id
            }.toList();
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
              location: session.location ?? (finalLocation.isNotEmpty ? finalLocation : null),
              items: items,
              isMerged: mergeWithPrevious,
            );
            await ExcelExportService.shareExcelFile(file, 'Sunvine Dispatch');
          } catch (excelErr) {
            AppLogger.record(LogEvent.dispatchExport, LogCategory.ui,
                LogOutcome.failed,
                level: LogLevel.error, error: excelErr);
            if (!_host.isClosed) {
              _host.alert(AlertType.warning, 'Dispatch ${session.id} saved. Retry Excel from dispatch history.');
            }
          }
        }());
      }
    } catch (e, st) {
      final confirmationPending = !committed && _host.supabaseService.hasPendingSubmission;
      AppLogger.record(LogEvent.dispatchSave, LogCategory.database,
          committed ? LogOutcome.success :
              confirmationPending ? LogOutcome.provisional : LogOutcome.failed,
          level: confirmationPending || committed ? LogLevel.warning : LogLevel.error,
          error: confirmationPending ? null : e, stackTrace: st);
      if (_host.isClosed) return;
      if (confirmationPending) {
        _host.alert(AlertType.warning, const DispatchConfirmationPending().message);
        return;
      }
      final msg = committed
          ? 'Dispatch saved. Local acknowledgement needs attention.'
          : e is ScopedStockException
              ? e.message
              : e is PostgrestException
                  ? e.message
                  : (e is ArgumentError || e is StateError)
                      ? e.toString().replaceFirst('StateError: ', '').replaceFirst('Bad state: ', '')
                      : (e.toString().contains('SocketException') ||
                              e.toString().contains('TimeoutException') ||
                              e.toString().contains('ClientException'))
                          ? 'Dispatch could not be confirmed. Check stock and connection before retrying.'
                          : 'Dispatch could not be confirmed: $e';
      _host.alert(committed ? AlertType.warning : AlertType.error, msg);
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
