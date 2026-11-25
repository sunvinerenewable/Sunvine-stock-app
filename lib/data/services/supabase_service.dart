import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/models/dispatch_item_model.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/data/services/pending_submission_store.dart';
import 'package:sunvine_scanner/data/services/stock_queries.dart';

class ScopedStockException implements Exception {
  const ScopedStockException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseService {
  SupabaseService({required this.operatorId}) {
    _pendingStore = PendingSubmissionStore(
      operatorId: operatorId,
      getAuthenticatedClient: () => _authenticatedClient,
    );
  }

  final String operatorId;
  late final PendingSubmissionStore _pendingStore;

  bool get hasPendingSubmission => _pendingStore.hasPendingSubmission;
  set hasPendingSubmission(bool val) =>
      _pendingStore.hasPendingSubmission = val;

  Future<Map<String, dynamic>?> loadDraft() => _pendingStore.loadDraft();

  Future<void> saveDraft(Map<String, dynamic> draft) =>
      _pendingStore.saveDraft(draft);

  SupabaseClient get _authenticatedClient {
    final client = _client;
    if (client == null || client.auth.currentUser?.id != operatorId) {
      throw const ScopedStockException(
          'Sign in again before submitting inventory.');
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
          LogOutcome.unavailable,
          level: LogLevel.warning, operation: operation);
      return {'status': 'LOOKUP_ERROR', 'error': 'Database offline'};
    }

    final norm = normalizeSerial(rawSerial);
    try {
      final query = client.from(SupabaseConfig.tableInventoryStock).select();
      final res = await query.eq('serial_raw', norm).limit(2);
      final slow = operation.elapsedMs >= 2000;
      AppLogger.record(LogEvent.stockLookup, LogCategory.network,
          LogOutcome.success,
          level: slow ? LogLevel.warning : LogLevel.debug,
          operation: operation,
          timed: true,
          slow: slow);
      AppLogger.record(
          LogEvent.stockLookupDecision,
          LogCategory.database,
          res.isEmpty
              ? LogOutcome.notFound
              : res.length > 1
                  ? LogOutcome.rejected
                  : LogOutcome.success,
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
    final supplier = supplierName == 'Direct Inward'
        ? null
        : await _findParty(supplierName, ['SUPPLIER']);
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
    if (rows.length != 1) {
      throw StateError('Select a unique supplier.');
    }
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
          String rpc, Map<String, dynamic> payload) =>
      _pendingStore.submit(rpc, payload);

  Future<bool> replayPendingSubmission() =>
      _pendingStore.replayPendingSubmission();

  // 4. Check for Existing Dispatches Today for Same Party
  Future<List<DispatchSessionModel>> getExistingDispatchesForPartyToday(
    String partyName,
    String dateStr,
  ) =>
      StockQueries.getExistingDispatchesForPartyToday(
          _client, partyName, dateStr);

  // 5. Get Dispatch Items for Sessions
  Future<List<DispatchItemModel>> getDispatchItemsForSessions(
    List<String> sessionIds,
  ) =>
      StockQueries.getDispatchItemsForSessions(_client, sessionIds);

  Future<List<DispatchSessionModel>> getRecentDispatches() =>
      StockQueries.getRecentDispatches(_authenticatedClient);

  // 6. Live Stock Summary
  Future<void> signOut() async {
    final client = _client;
    if (client != null) {
      await client.auth.signOut();
    }
  }

  Future<Map<String, dynamic>> getLiveStockSummary({
    bool Function()? isCurrent,
  }) =>
      StockQueries.getLiveStockSummary(
        client: _client,
        authenticatedClient: _authenticatedClient,
        isCurrent: isCurrent,
      );

  // 7. Parties Directory
  Future<List<PartyModel>> getParties(String type) =>
      StockQueries.getParties(_client, type);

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
