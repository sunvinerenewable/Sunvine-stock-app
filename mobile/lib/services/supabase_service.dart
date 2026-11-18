import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../models/party_model.dart';
import '../models/inventory_item_model.dart';
import '../models/dispatch_session_model.dart';
import '../models/dispatch_item_model.dart';

class SupabaseService {
  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  String normalizeSerial(String raw) {
    return raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');
  }

  // 1. Check Serial Status
  Future<Map<String, dynamic>> checkSerialStatus(String rawSerial) async {
    final client = _client;
    if (client == null) {
      return {'status': 'LOOKUP_ERROR', 'error': 'Database offline'};
    }

    final norm = normalizeSerial(rawSerial);
    try {
      final res = await client
          .from(SupabaseConfig.tableInventoryStock)
          .select()
          .eq('serial_normalized', norm)
          .maybeSingle();

      if (res != null) {
        final item = InventoryItemModel.fromJson(res);
        return {
          'status': item.status,
          'item': item,
        };
      }
      return {'status': 'NOT_FOUND'};
    } catch (e) {
      return {'status': 'LOOKUP_ERROR', 'error': e.toString()};
    }
  }

  // 2. Commit Inward Delivery Batch
  Future<int> commitInwardBatch({
    required List<Map<String, dynamic>> items,
    required String supplierName,
    String? challanNo,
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

    await client.from(SupabaseConfig.tableInventoryStock).insert(payload);

    return payload.length;
  }

  // 3. Commit Outward Dispatch Batch
  Future<DispatchSessionModel> commitOutwardDispatch({
    required String partyName,
    required List<Map<String, dynamic>> items,
    String? challanNo,
    String? vehicleNo,
  }) async {
    if (partyName.trim().isEmpty || items.isEmpty) {
      throw ArgumentError('Select a customer and add stock before dispatching.');
    }

    final client = _client;
    if (client == null) {
      throw Exception('Database offline: Supabase not initialized');
    }

    final today = DateTime.now().toIso8601String().split('T').first;
    final now = DateTime.now();
    final sessionId = 'DS-${now.millisecondsSinceEpoch.toString().substring(7)}';

    int totalPanels = 0;
    int totalInverters = 0;

    final dispatchItemsPayload = <Map<String, dynamic>>[];
    final stockUpdatePayload = <Map<String, dynamic>>[];
    final serials = <String>{};

    for (final item in items) {
      final rawSerial = item['rawSerial'];
      if (rawSerial is! String || item['status'] != 'AVAILABLE') {
        throw ArgumentError('Dispatch requires verified available stock.');
      }
      final norm = normalizeSerial(rawSerial);
      if (norm.isEmpty || !serials.add(norm)) {
        throw ArgumentError('Dispatch contains a blank or duplicate serial.');
      }
      final itemType = item['itemType'];
      final brand = item['brand'];
      final capacity = item['wattageOrCapacity'];
      final dcrType = item['dcrType'];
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

      stockUpdatePayload.add({
        'serial_normalized': norm,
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

    // Save session
    await client.from(SupabaseConfig.tableDispatchSessions).insert(session.toJson());

    // Save line items
    await client.from(SupabaseConfig.tableDispatchItems).insert(dispatchItemsPayload);

    // Update stock to DISPATCHED
    await client.from(SupabaseConfig.tableInventoryStock).upsert(
          stockUpdatePayload,
          onConflict: 'serial_normalized',
        );

    return session;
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

    final rows = await client
        .from(SupabaseConfig.tableDispatchSessions)
        .select()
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

  // 6. Live Stock Summary
  Future<Map<String, dynamic>> getLiveStockSummary() async {
    final client = _client;
    if (client == null) {
      return {'error': 'Database offline', 'allItems': <InventoryItemModel>[]};
    }

    try {
      final items = <InventoryItemModel>[];
      String? lastId;
      while (true) {
        final query = client.from(SupabaseConfig.tableInventoryStock).select();
        final page = await (lastId == null ? query : query.gt('id', lastId))
            .order('id', ascending: true)
            .limit(500);
        // A deployment's API row cap can be lower than the requested size.
        if (page.isEmpty) break;
        items.addAll(page.map(InventoryItemModel.fromJson));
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
            if (item.dcrType == 'DCR') dcrPanels++;
            else nonDcrPanels++;
          } else if (isDispatched) {
            dispatchedPanels++;
          }
        } else {
          totalInverters++;
          if (isAvail) availableInverters++;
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
        } else if (isDispatched) {
          brandBreakdown[item.brand]!['dispatched'] =
              (brandBreakdown[item.brand]!['dispatched'] as int) + 1;
        }

        final caps = brandBreakdown[item.brand]!['capacities'] as Map<String, int>;
        caps[item.wattageOrCapacity] = (caps[item.wattageOrCapacity] ?? 0) + 1;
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
      return {'error': e.toString(), 'allItems': <InventoryItemModel>[]};
    }
  }

  // 7. Parties Directory
  Future<List<PartyModel>> getParties(String type) async {
    final client = _client;
    if (client == null) throw StateError('Stock database is unavailable.');

    final res = await client
        .from(SupabaseConfig.tableParties)
        .select()
        .eq('type', type)
        .order('name');
    return res.map(PartyModel.fromJson).toList();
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
