import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/models/dispatch_item_model.dart';

class ScopedStockException implements Exception {
  const ScopedStockException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseService {
  SupabaseService({required this.operatorId});

  final String operatorId;
  bool _submissionInFlight = false;
  bool hasPendingSubmission = false;

  // Continue using a pre-cutover operator file when a warehouse-specific draft
  // or unacknowledged submission still exists on this installation.
  Future<File> _operatorFile(String suffix) async {
    final directory = await getApplicationSupportDirectory();
    final primary = File('${_pendingPath(directory.path, operatorId)}$suffix');
    final prefix = 'scanner-$operatorId-';
    final matches = await directory.list().where((entry) {
      final name = entry.uri.pathSegments.last;
      return entry is File && name.startsWith(prefix) && name.endsWith('.json$suffix');
    }).cast<File>().toList();
    if (matches.length > 1) {
      throw const ScopedStockException('Multiple saved scanner sessions need reconciliation. Your files have been preserved.');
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

  SupabaseClient get _authenticatedClient {
    final client = _client;
    if (client == null || client.auth.currentUser?.id != operatorId) {
      throw const ScopedStockException('Sign in again before submitting inventory.');
    }
    return client;
  }

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  String normalizeSerial(String raw) {
    return raw.trim();
  }

  // 1. Check Serial Status
  Future<Map<String, dynamic>> checkSerialStatus(String rawSerial) async {
    final operation = AppLogger.operation();
    final client = _client;
    if (client == null) {
      AppLogger.record(LogEvent.stockLookup, LogCategory.network,
          LogOutcome.unavailable, level: LogLevel.warning, operation: operation);
      return {'status': 'LOOKUP_ERROR', 'error': 'Database offline'};
    }

    final norm = normalizeSerial(rawSerial);
    try {
      final query = client.from(SupabaseConfig.tableInventoryStock).select();
      final res = await query.eq('serial_raw', norm)
          .limit(2);
      final slow = operation.elapsedMs >= 2000;
      AppLogger.record(LogEvent.stockLookup, LogCategory.network,
          LogOutcome.success,
          level: slow ? LogLevel.warning : LogLevel.debug,
          operation: operation, timed: true, slow: slow);
      AppLogger.record(LogEvent.stockLookupDecision, LogCategory.database,
          res.isEmpty ? LogOutcome.notFound
              : res.length > 1 ? LogOutcome.rejected : LogOutcome.success,
          operation: operation);

      if (res.length > 1) return {'status': 'AMBIGUOUS'};
      if (res.length == 1) {
        final item = InventoryItemModel.fromJson(res.single);
        return {
          'status': item.status,
          'item': item,
        };
      }
      return {'status': 'NOT_FOUND'};
    } catch (e) {
      AppLogger.record(LogEvent.stockLookup, LogCategory.network,
          e is TimeoutException ? LogOutcome.timeout : LogOutcome.failed,
          level: LogLevel.error, error: e, operation: operation, timed: true);
      return {'status': 'LOOKUP_ERROR', 'error': e.toString()};
    }
  }

  Future<int> commitInwardBatch({
    required List<Map<String, dynamic>> items,
    required String supplierName,
    String? challanNo,
    String? vehicleNo,
    String? batchCode,
    String? remarks,
  }) async {
    final supplier = supplierName == 'Direct Inward' ? null : await _findParty(supplierName, ['SUPPLIER']);
    final result = await _submit('commit_inward_batch', {
      'p_supplier_id': supplier,
      'p_vehicle_no': vehicleNo,
      'p_batch_code': batchCode,
      'p_remarks': remarks,
      'p_challan_no': challanNo,
      'p_items': items
          .map((item) => {
                'serial_raw': item['rawSerial'],
                'brand': item['brand'],
                'item_type': item['itemType'],
                'wattage_or_capacity': item['wattageOrCapacity'],
                'wattage_wp': item['wattageWp'],
                'dcr_type': item['dcrType'],
              })
          .toList(),
    });
    return result['total_items'] as int;
  }

  Future<DispatchSessionModel> commitOutwardDispatch({
    required String partyName,
    required List<Map<String, dynamic>> items,
    String? challanNo,
    String? vehicleNo,
    String? sessionId,
  }) async {
    final result = await _submit('commit_scoped_outward_dispatch', {
        'p_party_name': partyName,
        'p_challan_no': challanNo,
        'p_vehicle_no': vehicleNo,
        'p_session_id': sessionId,
        'p_items': items.map((item) => {
          'serial_raw': item['rawSerial'] ?? item['serialRaw'],
          'brand': item['brand'],
        }).toList(),
      });
      return DispatchSessionModel.fromJson(result);
  }

  Future<String> _findParty(String name, List<String> types) async {
    final rows = await _authenticatedClient
        .from(SupabaseConfig.tableParties)
        .select('id')
        .eq('name', name.trim())
        .inFilter('type', types)
        .limit(2);
    if (rows.length != 1)
      throw StateError('Select a unique supplier.');
    return rows.single['id'] as String;
  }

  Future<String> updateReturn({
    required String serial,
    required String brand,
    String? disposition,
  }) async {
    final result = await _submit(
      'record_stock_return',
      {
        'p_serial_raw': serial.trim(),
        'p_brand': brand.trim(),
        if (disposition != null) 'p_disposition': disposition,
      },
    );
    return result['status'] as String;
  }

  Future<Map<String, dynamic>> _submit(
      String rpc, Map<String, dynamic> payload) async {
    if (_submissionInFlight)
      throw StateError('An inventory submission is in progress.');
    _submissionInFlight = true;
    try {
      return await _persistAndSubmit(rpc, payload);
    } on AuthException {
      throw const ScopedStockException('Your session expired. Sign in again before retrying.');
    } finally {
      _submissionInFlight = false;
    }
  }

  Future<Map<String, dynamic>> _persistAndSubmit(
      String rpc, Map<String, dynamic> payload) async {
    _authenticatedClient;
    final file = await _operatorFile('');
    final request =
        jsonEncode({'rpc': rpc, 'payload': payload});
    final saved = await file.exists()
        ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
        : null;
    final previous = saved == null ? null : jsonDecode(saved['request'] as String) as Map<String, dynamic>;
    if (previous != null && (previous['rpc'] != rpc || jsonEncode(previous['payload']) != jsonEncode(payload))) {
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
          LogEvent.databaseRpc, LogCategory.network,
          () async => _authenticatedClient.rpc(rpc, params: {
        ...payload,
        'p_client_event_id': id,
      })) as Map<String, dynamic>;
      if (rpc == 'commit_inward_batch' || rpc == 'commit_outward_dispatch' || rpc == 'commit_scoped_outward_dispatch') {
        final draft = await _draftFile();
        if (await draft.exists()) await draft.delete();
      }
      await file.delete();
      hasPendingSubmission = false;
      return result;
    } on PostgrestException catch (error) {
      AppLogger.record(LogEvent.databaseRpc, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: error);
      if ((rpc == 'commit_inward_batch' || rpc == 'commit_scoped_outward_dispatch') &&
          const {'PGRST202', '42883'}.contains(error.code)) {
        throw const ScopedStockException('Stock submission service is unavailable. Verify the database migration.');
      }
      if (const {'22023', '23502', '23505', '23514'}.contains(error.code)) {
        await file.delete();
        hasPendingSubmission = false;
      }
      if (const {'PGRST301', 'PGRST303'}.contains(error.code)) {
        throw const ScopedStockException('Your session expired. Sign in again before retrying.');
      }
      if (error.code == '42501') {
        throw const ScopedStockException('Sign in again to submit stock.');
      }
      rethrow;
    }
  }

  Future<bool> replayPendingSubmission() async {
    _authenticatedClient;
    final file = await _operatorFile('');
    if (!await file.exists()) return false;
    final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final request =
        jsonDecode(saved['request'] as String) as Map<String, dynamic>;
    final rpc = request['rpc'] as String;
    if (!const {
          'commit_inward_batch',
          'commit_outward_dispatch',
          'commit_scoped_outward_dispatch',
          'commit_inventory_return',
          'record_stock_return',
          'inspect_inventory_return'
        }.contains(rpc)) {
      throw StateError(
          'Pending submission has an invalid warehouse or operation.');
    }
    await _submit(rpc, request['payload'] as Map<String, dynamic>);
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

  // 4. Check for Existing Dispatches Today for Same Party
  Future<List<DispatchSessionModel>> getExistingDispatchesForPartyToday(
    String partyName,
    String dateStr,
  ) async {
    final client = _client;
    if (client == null) {
      throw StateError('Database offline: Supabase not initialized');
    }

    final query = client.from(SupabaseConfig.tableDispatchSessions).select();
    final rows = await query
        .eq('party_name', partyName.trim())
        .eq('dispatch_date', dateStr);

    return rows.map(DispatchSessionModel.fromJson).toList();
  }

  // 5. Get Dispatch Items for Sessions
  Future<List<DispatchItemModel>> getDispatchItemsForSessions(
    List<String> sessionIds,
  ) async {
    if (sessionIds.isEmpty) return [];
    final client = _client;
    if (client == null) {
      throw StateError('Database offline: Supabase not initialized');
    }

    final rows = await client
        .from(SupabaseConfig.tableDispatchItems)
        .select()
        .filter('session_id', 'in', sessionIds);

    return rows.map(DispatchItemModel.fromJson).toList();
  }

  Future<List<DispatchSessionModel>> getRecentDispatches() async {
    final rows = await _authenticatedClient
        .from(SupabaseConfig.tableDispatchSessions)
        .select()
        .order('created_at', ascending: false)
        .limit(50);
    return rows.map(DispatchSessionModel.fromJson).toList();
  }

  // 6. Live Stock Summary
  Future<Map<String, dynamic>> getLiveStockSummary({
    bool Function()? isCurrent,
  }) async {
    final client = _client;
    if (client == null) {
      return {'error': 'Database offline', 'allItems': <InventoryItemModel>[]};
    }

    try {
      final items = <InventoryItemModel>[];
      String? lastId;
      while (true) {
        final page = await _authenticatedClient.rpc('scanner_project_stock_page', params: {'p_after': lastId}) as List;
        if (isCurrent?.call() == false) return {'error': 'Refresh interrupted'};
        // A deployment's API row cap can be lower than the requested size.
        if (page.isEmpty) break;
        items.addAll(page.cast<Map<String, dynamic>>().map(InventoryItemModel.fromJson));
        lastId = page.last['id'] as String;
      }

      int totalPanels = 0;
      int availablePanels = 0;
      int dcrPanels = 0;
      int nonDcrPanels = 0;
      int dispatchedPanels = 0;

      int totalInverters = 0;
      int availableInverters = 0;
      int dispatchedInverters = 0;

      final brandBreakdown = <String, Map<String, dynamic>>{};

      for (final item in items) {
        final isPanel = item.itemType == 'PANEL';
        final isAvail = item.status == 'AVAILABLE';
        final isDispatched = item.status == 'DISPATCHED';

        if (isPanel) {
          totalPanels++;
          if (isAvail) {
            availablePanels++;
            if (item.dcrType == 'DCR')
              dcrPanels++;
            else
              nonDcrPanels++;
          } else if (isDispatched) {
            dispatchedPanels++;
          }
        } else {
          totalInverters++;
          if (isAvail)
            availableInverters++;
          else if (isDispatched) dispatchedInverters++;
        }

        if (!brandBreakdown.containsKey(item.brand)) {
          brandBreakdown[item.brand] = {
            'total': 0,
            'available': 0,
            'dispatched': 0,
            'capacities': <String, int>{},
          };
        }

        brandBreakdown[item.brand]!['total'] =
            (brandBreakdown[item.brand]!['total'] as int) + 1;
        if (isAvail) {
          brandBreakdown[item.brand]!['available'] =
              (brandBreakdown[item.brand]!['available'] as int) + 1;
          final caps =
              (brandBreakdown[item.brand]!['capacities'] as Map).cast<String, int>();
          caps[item.wattageOrCapacity] = (caps[item.wattageOrCapacity] ?? 0) + 1;
        } else if (isDispatched) {
          brandBreakdown[item.brand]!['dispatched'] =
              (brandBreakdown[item.brand]!['dispatched'] as int) + 1;
        }
      }

      return {
        'totalPanels': totalPanels,
        'availablePanels': availablePanels,
        'dcrPanels': dcrPanels,
        'nonDcrPanels': nonDcrPanels,
        'dispatchedPanels': dispatchedPanels,
        'totalInverters': totalInverters,
        'availableInverters': availableInverters,
        'dispatchedInverters': dispatchedInverters,
        'brandBreakdown': brandBreakdown,
        'allItems': items,
      };
    } catch (e) {
      AppLogger.record(LogEvent.stockSummary, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
      return {'error': e.toString(), 'allItems': <InventoryItemModel>[]};
    }
  }

  // 7. Parties Directory
  Future<List<PartyModel>> getParties(String type) async {
    final client = _client;
    if (client == null) throw StateError('Stock database is unavailable.');

    try {
      final res = await client
          .from(SupabaseConfig.tableParties)
          .select()
          .eq('type', type)
          .order('name');
      return (res as List).map((e) => PartyModel.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return <PartyModel>[];
    }
  }

  Future<PartyModel> addParty({
    required String name,
    required String type,
    String? phone,
    String? city,
  }) async {
    final client = _client;
    if (client == null) {
      throw Exception('Database offline: Supabase not initialized');
    }

    final res = await client
        .from(SupabaseConfig.tableParties)
        .insert({
          'name': name.trim(),
          'type': type,
          'phone': phone?.trim(),
          'city': city?.trim(),
        })
        .select()
        .single();
    return PartyModel.fromJson(res);
  }
}
