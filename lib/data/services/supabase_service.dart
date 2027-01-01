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

class InwardCatalogException extends ScopedStockException {
  const InwardCatalogException(super.message);
}

class DispatchConfirmationPending extends ScopedStockException {
  const DispatchConfirmationPending()
      : super('Dispatch confirmation pending. Retry confirmation to check whether it was saved.');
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
  bool get hasPendingOutwardDispatch => _pendingStore.hasPendingOutwardDispatch;
  set hasPendingSubmission(bool val) =>
      _pendingStore.hasPendingSubmission = val;

  Future<Map<String, dynamic>?> loadDraft() => _pendingStore.loadDraft();

  Future<void> saveDraft(Map<String, dynamic> draft) =>
      _pendingStore.saveDraft(draft);

  DispatchSessionModel? get recoveredDispatch => _pendingStore.recoveredDispatch;

  Future<void> acknowledgeDispatch() => _pendingStore.acknowledgeDispatch();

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

  static final RegExp _aimSymbologyPrefixPattern =
      RegExp(r'^(?:\][A-Za-z][0-9])+');
  static final RegExp _controlCharsPattern = RegExp(r'[\x00-\x1F\x7F]');
  static final RegExp _nonWhitespaceControlCharsPattern =
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
  static final RegExp _validSerialPattern = RegExp(r'^[A-Za-z0-9\-_/.]+$');

  /// Strips non-whitespace control characters and leading AIM symbology
  /// identifiers while preserving multi-serial QR delimiters (`\n`, `\t`, spaces).
  static String sanitizeBarcodePayload(String raw) => raw
      .replaceAll(_nonWhitespaceControlCharsPattern, '')
      .trim()
      .replaceFirst(_aimSymbologyPrefixPattern, '')
      .trim();

  /// Strips non-printable ASCII control characters and leading AIM symbology
  /// identifiers (e.g. `]C1`, `]C0`, `]Q1`) while preserving case and leading zeros.
  static String sanitizeScannedSerial(String raw) => raw
      .replaceAll(_controlCharsPattern, '')
      .trim()
      .replaceFirst(_aimSymbologyPrefixPattern, '')
      .trim();

  /// Returns true when [serial] has at least [minLength] characters and only
  /// contains valid serial characters (`A-Z`, `a-z`, `0-9`, `-`, `_`, `/`, `.`).
  static bool isValidSerial(String serial, {int minLength = 4}) =>
      serial.length >= minLength && _validSerialPattern.hasMatch(serial);

  String normalizeSerial(String raw) {
    return sanitizeScannedSerial(raw);
  }

  static String canonicalSerialKey(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[\s_-]'), '');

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
      final query =
          _authenticatedClient.from(SupabaseConfig.tableInventoryStock).select();
      var res = await query
          .eq('serial_raw', norm)
          .neq('status', 'DELETED')
          .isFilter('deleted_at', null)
          .limit(2);
      final key = canonicalSerialKey(norm);
      if (res.isEmpty && key.isNotEmpty) {
        res = await _authenticatedClient
            .from(SupabaseConfig.tableInventoryStock)
            .select()
            .eq('serial_normalized', key)
            .neq('status', 'DELETED')
            .isFilter('deleted_at', null)
            .limit(2);
      }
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
    final supplier = supplierName.trim().toLowerCase() == 'direct inward'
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
    String? remarks,
    String? location,
  }) async {
    final dispatchItems = <Map<String, dynamic>>[];
    for (final item in items) {
      final serial = item['verifiedStockSerial'] ??
          item['rawSerial'] ?? item['serialRaw'];
      final brand = item['brand'];
      if (serial is! String || serial.trim().isEmpty ||
          brand is! String || brand.trim().isEmpty ||
          item['status'] == 'VERIFYING' || item['status'] == 'PROVISIONAL') {
        throw const ScopedStockException(
            'Every dispatch item must be verified before saving.');
      }
      dispatchItems.add({'serial_raw': serial, 'brand': brand});
    }
    final result = await _submit('commit_scoped_outward_dispatch', {
      'p_party_name': partyName,
      'p_challan_no': challanNo,
      'p_vehicle_no': vehicleNo,
      'p_session_id': sessionId,
      'p_remarks': remarks,
      'p_location': location,
      'p_items': dispatchItems,
    });
    return DispatchSessionModel.fromReceipt(result,
        expectedCount: items.length, expectedSessionId: sessionId);
  }

  static String _escapeLikePattern(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  Future<String> _findParty(String name, List<String> types) async {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw const ScopedStockException('Select or enter a valid supplier name.');
    }
    final client = _authenticatedClient;
    final rows = await client
        .from(SupabaseConfig.tableParties)
        .select('id')
        .ilike('name', _escapeLikePattern(clean))
        .inFilter('type', types)
        .limit(5);
    if (rows.isNotEmpty) {
      return rows.first['id'] as String;
    }
    try {
      final inserted = await client
          .from(SupabaseConfig.tableParties)
          .insert({
            'name': clean,
            'type': types.isNotEmpty ? types.first : 'SUPPLIER',
          })
          .select('id')
          .single();
      return inserted['id'] as String;
    } catch (_) {
      final retryRows = await client
          .from(SupabaseConfig.tableParties)
          .select('id')
          .ilike('name', clean)
          .inFilter('type', types)
          .limit(1);
      if (retryRows.isNotEmpty) {
        return retryRows.first['id'] as String;
      }
      throw const ScopedStockException('Select a valid supplier from the directory.');
    }
  }

  Future<List<InventoryItemModel>> lookupReturnSerialCandidates(
      String rawSerial) async {
    final client = _client;
    if (client == null) {
      throw const ScopedStockException('Database offline.');
    }
    final norm = normalizeSerial(rawSerial);
    if (norm.isEmpty) return const [];
    var rows = await _authenticatedClient
        .from(SupabaseConfig.tableInventoryStock)
        .select()
        .eq('serial_raw', norm)
        .neq('status', 'DELETED')
        .isFilter('deleted_at', null)
        .limit(10);
    final key = canonicalSerialKey(norm);
    if (rows.isEmpty && key.isNotEmpty) {
      rows = await _authenticatedClient
          .from(SupabaseConfig.tableInventoryStock)
          .select()
          .eq('serial_normalized', key)
          .neq('status', 'DELETED')
          .isFilter('deleted_at', null)
          .limit(10);
    }
    return rows.map(InventoryItemModel.fromJson).toList();
  }

  Future<List<Map<String, dynamic>>> getSerialHistory({
    required String serialRaw,
    required String brand,
  }) async {
    final client = _client;
    if (client == null) {
      throw const ScopedStockException('Database offline.');
    }
    final result = await _authenticatedClient.rpc(
      'get_serial_history',
      params: {
        'p_serial_raw': serialRaw,
        'p_brand': brand,
      },
    );
    if (result is! List) return const [];
    return result
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<({int count, String status})> commitReturnBatch({
    required List<InventoryItemModel> items,
    String? disposition,
    String? remarks,
  }) async {
    final trimmedRemarks = remarks?.trim();
    final result = await _submit(
      'record_stock_return_batch',
      {
        'p_items': [
          for (final item in items)
            {
              'serial_raw': item.serialRaw,
              'brand': item.brand,
            },
        ],
        if (disposition != null) 'p_disposition': disposition,
        if (trimmedRemarks != null && trimmedRemarks.isNotEmpty)
          'p_remarks': trimmedRemarks,
      },
    );
    return (
      count: (result['count'] as num).toInt(),
      status: result['status'] as String,
    );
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
  ) async =>
      StockQueries.getExistingDispatchesForPartyToday(
          _authenticatedClient, partyName, dateStr);

  // 5. Get Dispatch Items for Sessions
  Future<List<DispatchItemModel>> getDispatchItemsForSessions(
    List<String> sessionIds,
  ) async =>
      StockQueries.getDispatchItemsForSessions(_authenticatedClient, sessionIds);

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
  Future<List<PartyModel>> getParties(String type) async =>
      StockQueries.getParties(_authenticatedClient, type);

  Future<void> ensureSupplierExists(String name) async {
    final clean = name.trim();
    if (clean.isEmpty ||
        clean.toLowerCase() == 'direct inward' ||
        clean.toLowerCase() == 'unavailable') {
      return;
    }
    try {
      final client = _authenticatedClient;
      final existing = await client
          .from(SupabaseConfig.tableParties)
          .select('id')
          .ilike('name', _escapeLikePattern(clean))
          .eq('type', 'SUPPLIER')
          .maybeSingle();
      if (existing == null) {
        await client.from(SupabaseConfig.tableParties).insert({
          'name': clean,
          'type': 'SUPPLIER',
        });
      }
    } catch (_) {}
  }

  Future<PartyModel> addParty({
    required String name,
    required String type,
    String? phone,
    String? city,
  }) async {
    final client = _authenticatedClient;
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
