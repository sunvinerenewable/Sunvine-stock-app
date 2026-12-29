import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';

class PendingSubmissionStore {
  PendingSubmissionStore({
    required this.operatorId,
    required this.getAuthenticatedClient,
    this.getSupportDirectory = getApplicationSupportDirectory,
    this.invokeRpc,
  });

  final String operatorId;
  final SupabaseClient Function() getAuthenticatedClient;
  final Future<Directory> Function() getSupportDirectory;
  final Future<dynamic> Function(String, Map<String, dynamic>)? invokeRpc;

  bool _submissionInFlight = false;
  bool hasPendingSubmission = false;
  bool hasPendingOutwardDispatch = false;
  DispatchSessionModel? recoveredDispatch;

  Future<void> acknowledgeDispatch() async {
    if (recoveredDispatch == null) return;
    try {
      final draft = await _draftFile();
      if (await draft.exists()) await draft.delete();
      final file = await _operatorFile('');
      if (await file.exists()) await file.delete();
      hasPendingSubmission = false;
      hasPendingOutwardDispatch = false;
      recoveredDispatch = null;
    } catch (error) {
      AppLogger.record(LogEvent.dispatchReconciliation, LogCategory.database,
          LogOutcome.failed,
          level: LogLevel.warning, error: error);
    }
  }

  Future<File> _operatorFile(String suffix) async {
    final directory = await getSupportDirectory();
    final primary = File('${_pendingPath(directory.path, operatorId)}$suffix');
    final prefix = 'scanner-$operatorId-';
    final matches = await directory
        .list()
        .where((entry) {
          final name = entry.uri.pathSegments.last;
          return entry is File &&
              name.startsWith(prefix) &&
              name.endsWith('.json$suffix');
        })
        .cast<File>()
        .toList();
    if (matches.length > 1) {
      throw const ScopedStockException(
          'Multiple saved scanner sessions need reconciliation. Your files have been preserved.');
    }
    return matches.isEmpty ? primary : matches.single;
  }

  Future<File> _draftFile() => _operatorFile('.draft');

  Future<Map<String, dynamic>?> loadDraft() async {
    final file = await _draftFile();
    if (!await file.exists()) return null;
    return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  Future<void> saveDraft(Map<String, dynamic> draft) async {
    final file = await _draftFile();
    final temp = await File('${file.path}.tmp')
        .writeAsString(jsonEncode(draft), flush: true);
    await temp.rename(file.path);
  }

  Future<Map<String, dynamic>> submit(
      String rpc, Map<String, dynamic> payload) async {
    if (!const {
      'commit_inward_batch',
      'commit_outward_dispatch',
      'commit_scoped_outward_dispatch',
      'commit_inventory_return',
      'record_stock_return',
      'record_stock_return_batch',
      'inspect_inventory_return',
    }.contains(rpc)) {
      throw StateError('Unsupported inventory submission operation.');
    }
    if (_submissionInFlight) {
      throw StateError('An inventory submission is in progress.');
    }
    _submissionInFlight = true;
    try {
      return await _persistAndSubmit(rpc, payload);
    } on AuthException {
      throw const ScopedStockException(
          'Your session expired. Sign in again before retrying.');
    } finally {
      _submissionInFlight = false;
    }
  }

  Future<Map<String, dynamic>> _persistAndSubmit(
      String rpc, Map<String, dynamic> payload) async {
    final authClient = getAuthenticatedClient();
    Future<dynamic> callRpc(String name, Map<String, dynamic> params) async =>
        invokeRpc != null
            ? invokeRpc!(name, params)
            : authClient.rpc(name, params: params);
    final file = await _operatorFile('');
    final request = jsonEncode({'rpc': rpc, 'payload': payload});
    final saved = await file.exists()
        ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
        : null;
    if (saved != null) hasPendingSubmission = true;
    final previous = saved == null
        ? null
        : jsonDecode(saved['request'] as String) as Map<String, dynamic>;
    if (previous != null &&
        (previous['rpc'] != rpc ||
            jsonEncode(previous['payload']) != jsonEncode(payload))) {
      throw StateError(
          'An earlier submission is pending. Retry that submission first.');
    }
    final id = saved?['id'] as String? ?? _newEventId();
    if (saved == null) {
      final temp = await File('${file.path}.tmp').writeAsString(
        jsonEncode({'version': 1, 'id': id, 'request': request}),
        flush: true,
      );
      await temp.rename(file.path);
    }
    hasPendingSubmission = true;
    final outward = rpc == 'commit_scoped_outward_dispatch';
    hasPendingOutwardDispatch = outward;
    try {
      dynamic response = saved?['receipt'];
      if (response == null && outward && saved != null) {
        try {
          response = await callRpc(
              'get_outward_dispatch_receipt', {'p_client_event_id': id});
        } on PostgrestException catch (error) {
          if (!const {'PGRST202', '42883'}.contains(error.code)) rethrow;
        }
      }
      response ??= await AppLogger.measure(
          LogEvent.databaseRpc,
          LogCategory.network,
          () => callRpc(
                rpc,
                {
                  ...payload,
                  'p_client_event_id': id,
                },
              ));
      if (response is! Map) {
        throw const FormatException('Unexpected inventory response shape');
      }
      final result = Map<String, dynamic>.from(response);
      if (outward) {
        final receipt = DispatchSessionModel.fromReceipt(result,
            expectedCount: (payload['p_items'] as List).length,
            expectedSessionId: payload['p_session_id'] as String?);
        final temp = await File('${file.path}.tmp').writeAsString(
          jsonEncode(
              {'version': 1, 'id': id, 'request': request, 'receipt': result}),
          flush: true,
        );
        await temp.rename(file.path);
        recoveredDispatch = receipt;
        return result;
      }
      if (rpc == 'commit_inward_batch' ||
          rpc == 'commit_outward_dispatch' ||
          rpc == 'commit_scoped_outward_dispatch') {
        final draft = await _draftFile();
        if (await draft.exists()) await draft.delete();
      }
      await file.delete();
      hasPendingSubmission = false;
      return result;
    } on PostgrestException catch (error) {
      AppLogger.record(
          LogEvent.databaseRpc, LogCategory.database, LogOutcome.failed,
          level: LogLevel.error, error: error);
      if ((rpc == 'commit_inward_batch' ||
              rpc == 'commit_scoped_outward_dispatch') &&
          const {'PGRST202', '42883'}.contains(error.code)) {
        throw const ScopedStockException(
            'Stock submission service is unavailable. Verify the database migration.');
      }
      if (outward &&
          error.code == '22023' &&
          error.message == 'Retry ID already used for another dispatch') {
        throw const DispatchConfirmationPending();
      }
      if (const {'22023', '23502', '23505', '23514', 'P0001'}
          .contains(error.code)) {
        await file.delete();
        hasPendingSubmission = false;
        hasPendingOutwardDispatch = false;
      }
      if (rpc == 'commit_inward_batch' &&
          error.code == '22023' &&
          error.hint == 'inward_catalog_mismatch') {
        throw const InwardCatalogException(
          'Refresh the brand catalog and update the inward batch selections before saving.',
        );
      }
      if (const {'PGRST301', 'PGRST303'}.contains(error.code)) {
        throw const ScopedStockException(
            'Your session expired. Sign in again before retrying.');
      }
      final messageLower = error.message.toLowerCase();
      if (messageLower.contains('active scanner account required') ||
          messageLower.contains('deactivated')) {
        try {
          final client = getAuthenticatedClient();
          await client.auth.signOut();
        } catch (_) {}
        throw const ScopedStockException(
            'Your scanner account is deactivated. Contact your administrator.');
      }
      if (error.code == '42501') {
        throw ScopedStockException(error.message);
      }
      if (error.code == 'P0001') {
        throw ScopedStockException(error.message);
      }
      if (error.code == '23505') {
        throw const ScopedStockException(
            'A serial in this batch already exists in database. Remove it and retry.');
      }
      if (error.code == '22023') {
        throw ScopedStockException(error.message);
      }
      throw ScopedStockException(error.message);
    } catch (error, stackTrace) {
      if (outward) {
        AppLogger.record(LogEvent.dispatchReconciliation, LogCategory.database,
            LogOutcome.failed,
            level: LogLevel.error, error: error, stackTrace: stackTrace);
        throw const DispatchConfirmationPending();
      }
      rethrow;
    }
  }

  Future<bool> replayPendingSubmission() async {
    getAuthenticatedClient();
    final file = await _operatorFile('');
    if (!await file.exists()) return false;
    hasPendingSubmission = true;
    final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final request =
        jsonDecode(saved['request'] as String) as Map<String, dynamic>;
    final rpc = request['rpc'] as String;
    hasPendingOutwardDispatch = rpc == 'commit_scoped_outward_dispatch';
    await submit(rpc, request['payload'] as Map<String, dynamic>);
    return true;
  }

  String _pendingPath(String directory, String actor) =>
      '$directory${Platform.pathSeparator}scanner-$actor-.json';

  String _newEventId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
