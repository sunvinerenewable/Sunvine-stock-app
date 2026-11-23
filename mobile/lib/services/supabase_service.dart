import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_logger.dart';
import '../config/supabase_config.dart';
import '../models/party_model.dart';
import '../models/inventory_item_model.dart';
import '../models/dispatch_session_model.dart';
import '../models/dispatch_item_model.dart';

class ScopedStockException implements Exception {
  const ScopedStockException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SupabaseService {
  static const scopedMode = bool.fromEnvironment('SCOPED_MODE');
  static const masterExcelEnabled = bool.fromEnvironment('ENABLE_MASTER_EXCEL');
  SupabaseService({
    required this.organizationId,
    required this.warehouseId,
    this.warehouseName,
    required this.operatorId,
  });

  SupabaseService.withoutSignIn()
      : organizationId = '',
        warehouseId = '',
        warehouseName = null,
        operatorId = 'local';

  bool get hasWarehouseScope => warehouseId.isNotEmpty;

  final String organizationId;
  final String warehouseId;
  final String? warehouseName;
  final String operatorId;
  bool _submissionInFlight = false;
  bool hasPendingSubmission = false;

  Future<File> _draftFile() async {
    final directory = await getApplicationSupportDirectory();
    return File('${_pendingPath(directory.path, operatorId)}.draft');
  }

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
    return hasWarehouseScope
        ? raw.trim()
        : raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');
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
      final res = await (hasWarehouseScope
              ? query.eq('warehouse_id', warehouseId).eq('serial_raw', norm)
              : query.eq('serial_normalized', norm))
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
    if (!scopedMode) {
      return _legacyInward(
        items: items,
        supplierName: supplierName,
        challanNo: challanNo,
        vehicleNo: vehicleNo,
        batchCode: batchCode,
        remarks: remarks,
      );
    }
    if (!hasWarehouseScope) {
      throw const ScopedStockException('Stock receiving is unavailable for this account. Ask your administrator to configure scanner access.');
    }
    final supplier = await _findParty(supplierName, ['SUPPLIER']);
    final result = await _submit('commit_inward_batch', {
      'p_supplier_id': supplier,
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
    if (scopedMode) {
      if (!hasWarehouseScope) {
        throw const ScopedStockException('Stock dispatch is unavailable for this account. Ask your administrator to configure scanner access.');
      }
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
    // 1. Try atomic database transaction RPC first if client is available
    final client = _client;
    if (client != null) {
      try {
        final lines = items.map((item) => {
          'serial_raw': item['rawSerial'] ?? item['serialRaw'] ?? '',
          'brand': item['brand'] ?? '',
        }).toList();

        final dynamic rpcRes = await AppLogger.measure(
          LogEvent.dispatchRpc, LogCategory.network, () async => client.rpc(
          'commit_outward_dispatch_atomic',
          params: {
            'p_party_name': partyName.trim(),
            'p_challan_no': challanNo?.trim(),
            'p_vehicle_no': vehicleNo?.trim(),
            'p_session_id': sessionId,
            'p_items': lines,
          },
        ));

        if (rpcRes != null && rpcRes is Map) {
          return DispatchSessionModel.fromJson(Map<String, dynamic>.from(rpcRes));
        }
      } catch (e) {
        final errStr = e.toString();
        // 1. If it's a domain/validation error from the RPC (e.g. already dispatched or not found), bubble it up immediately
        if (errStr.contains('already') ||
            errStr.contains('not found') ||
            errStr.contains('Cannot dispatch') ||
            errStr.contains('required')) {
          rethrow;
        }

        // 2. Reconcile ambiguous response / network timeout: check if the transaction committed despite the error
        if (sessionId != null && sessionId.isNotEmpty) {
          try {
            final existing = await AppLogger.measure(
                LogEvent.dispatchReconciliation, LogCategory.network, () async => client
                .from('dispatch_sessions')
                .select()
                .eq('id', sessionId)
                .maybeSingle());
            if (existing != null) {
              AppLogger.record(LogEvent.dispatchReconciliation, LogCategory.database, LogOutcome.success, level: LogLevel.info);
              return DispatchSessionModel.fromJson(Map<String, dynamic>.from(existing));
            }
          } catch (reconcileErr) {
            AppLogger.record(LogEvent.dispatchReconciliation, LogCategory.database, LogOutcome.failed, level: LogLevel.warning, error: reconcileErr);
          }
        }

        // 3. Only fall back to legacy if RPC function is missing (PostgreSQL code 42883 or function not defined)
        final isFunctionMissing = errStr.contains('42883') ||
            errStr.contains('does not exist') ||
            errStr.contains('Could not find the function');
        if (isFunctionMissing) {
          AppLogger.record(LogEvent.dispatchRpc, LogCategory.database, LogOutcome.fallback, level: LogLevel.warning, error: e);
        } else {
          // Network failure, socket timeout, or unexpected server error - DO NOT fall back to non-atomic writes
          AppLogger.record(LogEvent.dispatchRpc, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
          rethrow;
        }
      }
    }

    return _legacyOutward(
      items: items,
      partyName: partyName,
      challanNo: challanNo,
      vehicleNo: vehicleNo,
      customSessionId: sessionId,
    );
  }

  Future<int> _legacyInward({
    required List<Map<String, dynamic>> items,
    required String supplierName,
    String? challanNo,
    String? vehicleNo,
    String? batchCode,
    String? remarks,
  }) async {
    final client = _client;
    if (client == null) {
      throw Exception('Database offline: Supabase not initialized');
    }

    final today = DateTime.now().toIso8601String().split('T').first;
    final now = DateTime.now().toIso8601String();

    final payload = items.map((i) {
      final norm = normalizeSerial(i['rawSerial'] as String);
      return {
        'serial_normalized': norm,
        'serial_raw': i['rawSerial'],
        'item_type': i['itemType'],
        'brand': i['brand'],
        'wattage_or_capacity': i['wattageOrCapacity'],
        'wattage_wp': i['wattageWp'] ?? 550,
        'dcr_type': i['dcrType'],
        'status': 'AVAILABLE',
        'inward_date': today,
        'inward_supplier': supplierName,
        'inward_challan': challanNo,
        'updated_at': now,
      };
    }).toList();

    final norms = payload.map((i) => i['serial_normalized'] as String).toList();
    try {
      final existingCheck = await client
          .from(SupabaseConfig.tableInventoryStock)
          .select('serial_raw, status')
          .inFilter('serial_normalized', norms);
      if (existingCheck.isNotEmpty) {
        final duplicates = (existingCheck as List)
            .map((e) => '${e['serial_raw']}')
            .join(', ');
        throw ArgumentError('Serial(s) already exist in database: $duplicates');
      }
    } catch (e) {
      if (e is ArgumentError) rethrow;
    }

    await client.from(SupabaseConfig.tableInventoryStock).insert(payload);

    try {
      await client.from(SupabaseConfig.tableInwardBatches).insert({
        'supplier_name': supplierName.isEmpty ? 'Direct Inward' : supplierName,
        'challan_no': challanNo,
        'batch_date': today,
        'total_items': payload.length,
        'batch_code': batchCode,
        'vehicle_no': vehicleNo,
        'remarks': remarks,
      });
    } catch (_) {
      try {
        await client.from(SupabaseConfig.tableInwardBatches).insert({
          'supplier_name': supplierName.isEmpty ? 'Direct Inward' : supplierName,
          'challan_no': challanNo,
          'batch_date': today,
          'total_items': payload.length,
        });
      } catch (err) {
        AppLogger.record(LogEvent.inwardLedger, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: err);
      }
    }

    return payload.length;
  }

  // 3. Commit Outward Dispatch Batch
  Future<DispatchSessionModel> _legacyOutward({
    required String partyName,
    required List<Map<String, dynamic>> items,
    String? challanNo,
    String? vehicleNo,
    String? customSessionId,
  }) async {
    if (partyName.trim().isEmpty || items.isEmpty) {
      throw ArgumentError(
          'Select a customer and add stock before dispatching.');
    }

    final client = _client;
    if (client == null) {
      throw Exception('Database offline: Supabase not initialized');
    }

    final today = DateTime.now().toIso8601String().split('T').first;
    final now = DateTime.now();
    final sessionId = customSessionId ??
        'DSP-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.millisecondsSinceEpoch.toString().substring(7)}';

    int totalPanels = 0;
    int totalInverters = 0;

    final dispatchItemsPayload = <Map<String, dynamic>>[];
    final stockUpdatePayload = <Map<String, dynamic>>[];
    final serials = <String>{};

    for (final item in items) {
      final rawSerial = item['rawSerial'] ?? item['serialRaw'];
      if (rawSerial is! String || item['status'] != 'AVAILABLE') {
        throw ArgumentError('Dispatch requires verified available stock.');
      }
      final norm = normalizeSerial(rawSerial);
      if (norm.isEmpty || !serials.add(norm)) {
        throw ArgumentError('Dispatch contains a blank or duplicate serial.');
      }
      final itemType = item['itemType'] ?? 'PANEL';
      final brand = item['brand'] ?? 'Sunvine Solar';
      final capacity = item['wattageOrCapacity'] ?? '550W';
      final dcrType = item['dcrType'] ?? 'DCR';
      if ((itemType != 'PANEL' && itemType != 'INVERTER') ||
          brand is! String ||
          brand.trim().isEmpty ||
          capacity is! String ||
          capacity.trim().isEmpty ||
          (dcrType != 'DCR' && dcrType != 'NON_DCR')) {
        throw ArgumentError('Stock metadata is incomplete for serial $norm.');
      }
      final isPanel = itemType == 'PANEL';
      if (isPanel) {
        totalPanels++;
      } else {
        totalInverters++;
      }

      dispatchItemsPayload.add({
        'session_id': sessionId,
        'serial_normalized': norm,
        'serial_raw': rawSerial,
        'item_type': itemType,
        'brand': brand,
        'wattage_or_capacity': capacity,
        'dcr_type': dcrType,
        'scanned_at': now.toIso8601String(),
      });

      // CRITICAL FIX: Include serial_raw and metadata so upsert satisfies all NOT NULL constraints in inventory_stock (Postgres 23502)
      stockUpdatePayload.add({
        'serial_normalized': norm,
        'serial_raw': rawSerial,
        'item_type': itemType,
        'brand': brand,
        'wattage_or_capacity': capacity,
        'dcr_type': dcrType,
        'status': 'DISPATCHED',
        'outward_date': today,
        'outward_party': partyName,
        'outward_challan': challanNo,
        'outward_vehicle': vehicleNo,
        'updated_at': now.toIso8601String(),
      });
    }

    final session = DispatchSessionModel(
      id: sessionId,
      partyName: partyName,
      dispatchDate: today,
      challanNo: challanNo,
      vehicleNo: vehicleNo,
      totalPanels: totalPanels,
      totalInverters: totalInverters,
      createdAt: now,
    );

    try {
      // Step 1: Update stock to DISPATCHED first!
      // If any serial fails or constraint errors out, no session or items exist yet.
      await client.from(SupabaseConfig.tableInventoryStock).upsert(
            stockUpdatePayload,
            onConflict: 'serial_normalized',
          );

      // Step 2: Save session
      await client
          .from(SupabaseConfig.tableDispatchSessions)
          .insert(session.toJson());

      // Step 3: Save line items
      await client
          .from(SupabaseConfig.tableDispatchItems)
          .insert(dispatchItemsPayload);
    } catch (e) {
      AppLogger.record(LogEvent.outwardWrite, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
      // Attempt rollback to keep database clean
      try {
        await client.from(SupabaseConfig.tableDispatchItems).delete().eq('session_id', sessionId);
        await client.from(SupabaseConfig.tableDispatchSessions).delete().eq('id', sessionId);
      } catch (_) {}
      rethrow;
    }

    return session;
  }

  Future<String> _findParty(String name, List<String> types) async {
    final rows = await _authenticatedClient
        .from(SupabaseConfig.tableParties)
        .select('id')
        .eq('organization_id', organizationId)
        .eq('name', name.trim())
        .inFilter('type', types)
        .limit(2);
    if (rows.length != 1)
      throw StateError('Choose a unique party in this organization.');
    return rows.single['id'] as String;
  }

  Future<String> updateReturn({
    required String serial,
    required String brand,
    String? disposition,
  }) async {
    final result = await _submit(
      disposition == null
          ? 'commit_inventory_return'
          : 'inspect_inventory_return',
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
    final client = _authenticatedClient;
    final actor = client.auth.currentUser!.id;
    final directory = await getApplicationSupportDirectory();
    final file = File(_pendingPath(directory.path, actor));
    final request =
        jsonEncode({'rpc': rpc, 'warehouse': warehouseId, 'payload': payload});
    final saved = await file.exists()
        ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
        : null;
    if (saved != null && saved['request'] != request) {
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
        if (rpc != 'commit_scoped_outward_dispatch') 'p_warehouse_id': warehouseId,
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
        throw const ScopedStockException('Scoped stock RPC is unavailable. Ask your administrator to verify the scoped stock migrations.');
      }
      if (const {'22023', '23502', '23505', '23514'}.contains(error.code)) {
        await file.delete();
        hasPendingSubmission = false;
      }
      if (scopedMode && const {'PGRST301', 'PGRST303'}.contains(error.code)) {
        throw const ScopedStockException('Your session expired. Sign in again before retrying.');
      }
      if (scopedMode && error.code == '42501') {
        throw const ScopedStockException('You do not have permission for this warehouse. Ask your administrator to check your membership.');
      }
      if (scopedMode && error.code == '22023' &&
          error.message == 'Dispatch contains serials from multiple warehouses.') {
        throw ScopedStockException('${error.message}\n${error.details}\nSplit them into separate dispatches.');
      }
      rethrow;
    }
  }

  Future<bool> replayPendingSubmission() async {
    _authenticatedClient;
    final directory = await getApplicationSupportDirectory();
    final file = File(_pendingPath(directory.path, operatorId));
    if (!await file.exists()) return false;
    final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final request =
        jsonDecode(saved['request'] as String) as Map<String, dynamic>;
    final rpc = request['rpc'] as String;
    if (request['warehouse'] != warehouseId ||
        !const {
          'commit_inward_batch',
          'commit_outward_dispatch',
          'commit_scoped_outward_dispatch',
          'commit_inventory_return',
          'inspect_inventory_return'
        }.contains(rpc)) {
      throw StateError(
          'Pending submission has an invalid warehouse or operation.');
    }
    await _submit(rpc, request['payload'] as Map<String, dynamic>);
    return true;
  }

  String _pendingPath(String directory, String actor) =>
      '$directory${Platform.pathSeparator}scanner-$actor-$warehouseId.json';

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
    final rows = await (hasWarehouseScope
            ? query.eq('warehouse_id', warehouseId)
            : query)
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
        .eq('warehouse_id', warehouseId)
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
        final List<dynamic> page;
        if (scopedMode) {
          page = await _authenticatedClient.rpc(
            'scanner_project_stock_page',
            params: {'p_after': lastId},
          ) as List;
        } else {
          final stock = client.from(SupabaseConfig.tableInventoryStock).select();
          final query =
              hasWarehouseScope ? stock.eq('warehouse_id', warehouseId) : stock;
          page = await (lastId == null ? query : query.gt('id', lastId))
              .order('id', ascending: true)
              .limit(500);
        }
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
      if (hasWarehouseScope && organizationId.isNotEmpty) {
        final res = await client
            .from(SupabaseConfig.tableParties)
            .select()
            .eq('organization_id', organizationId)
            .eq('type', type)
            .order('name');
        return (res as List).map((e) => PartyModel.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (_) {
      // Organization scope column may not exist on parties table in Supabase
    }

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
