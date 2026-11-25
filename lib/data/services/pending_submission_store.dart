import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';

class PendingSubmissionStore {
  PendingSubmissionStore({
    required this.operatorId,
    required this.getAuthenticatedClient,
  });

  final String operatorId;
  final SupabaseClient Function() getAuthenticatedClient;

  bool _submissionInFlight = false;
  bool hasPendingSubmission = false;

  Future<File> _operatorFile(String suffix) async {
    final directory = await getApplicationSupportDirectory();
    final primary = File('${_pendingPath(directory.path, operatorId)}$suffix');
    final prefix = 'scanner-$operatorId-';
    final matches = await directory.list().where((entry) {
      final name = entry.uri.pathSegments.last;
      return entry is File &&
          name.startsWith(prefix) &&
          name.endsWith('.json$suffix');
    }).cast<File>().toList();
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
    final file = await _operatorFile('');
    final request = jsonEncode({'rpc': rpc, 'payload': payload});
    final saved = await file.exists()
        ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
        : null;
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
        jsonEncode({'id': id, 'request': request}),
        flush: true,
      );
      await temp.rename(file.path);
    }
    hasPendingSubmission = true;
    try {
      final result = await AppLogger.measure(
          LogEvent.databaseRpc, LogCategory.network, () async => authClient.rpc(
                rpc,
                params: {
                  ...payload,
                  'p_client_event_id': id,
                },
              )) as Map<String, dynamic>;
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
      AppLogger.record(LogEvent.databaseRpc, LogCategory.database,
          LogOutcome.failed, level: LogLevel.error, error: error);
      if ((rpc == 'commit_inward_batch' ||
              rpc == 'commit_scoped_outward_dispatch') &&
          const {'PGRST202', '42883'}.contains(error.code)) {
        throw const ScopedStockException(
            'Stock submission service is unavailable. Verify the database migration.');
      }
      if (const {'22023', '23502', '23505', '23514'}.contains(error.code)) {
        await file.delete();
        hasPendingSubmission = false;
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
      if (error.code == '42501' ||
          error.message.toLowerCase().contains('active scanner account required') ||
          error.message.toLowerCase().contains('deactivated')) {
        try {
          final client = getAuthenticatedClient();
          await client.auth.signOut();
        } catch (_) {}
        throw const ScopedStockException(
            'Your scanner account is deactivated. Contact your administrator.');
      }
      rethrow;
    }
  }

  Future<bool> replayPendingSubmission() async {
    getAuthenticatedClient();
    final file = await _operatorFile('');
    if (!await file.exists()) return false;
    final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final request =
        jsonDecode(saved['request'] as String) as Map<String, dynamic>;
    final rpc = request['rpc'] as String;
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
