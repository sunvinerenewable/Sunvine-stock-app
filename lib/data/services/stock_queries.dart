import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/models/dispatch_item_model.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';

class StockQueries {
  static Future<List<DispatchSessionModel>> getExistingDispatchesForPartyToday(
    SupabaseClient? client,
    String partyName,
    String dateStr,
  ) async {
    if (client == null) {
      throw StateError('Database offline: Supabase not initialized');
    }

    final query = client.from(SupabaseConfig.tableDispatchSessions).select();
    final rows = await query
        .eq('party_name', partyName.trim())
        .eq('dispatch_date', dateStr)
        .order('created_at', ascending: true);

    return rows.map(DispatchSessionModel.fromJson).toList();
  }

  static Future<List<DispatchItemModel>> getDispatchItemsForSessions(
    SupabaseClient? client,
    List<String> sessionIds,
  ) async {
    if (sessionIds.isEmpty) return [];
    if (client == null) {
      throw StateError('Database offline: Supabase not initialized');
    }

    final rows = await client
        .from(SupabaseConfig.tableDispatchItems)
        .select()
        .filter('session_id', 'in', sessionIds)
        .order('scanned_at', ascending: true)
        .order('id', ascending: true);

    return rows.map(DispatchItemModel.fromJson).toList();
  }

  static Future<List<DispatchSessionModel>> getRecentDispatches(
    SupabaseClient authenticatedClient,
  ) async {
    final rows = await authenticatedClient
        .from(SupabaseConfig.tableDispatchSessions)
        .select()
        .order('created_at', ascending: false)
        .limit(50);
    return rows.map(DispatchSessionModel.fromJson).toList();
  }

  static Future<Map<String, dynamic>> getLiveStockSummary({
    required SupabaseClient? client,
    required SupabaseClient authenticatedClient,
    bool Function()? isCurrent,
  }) async {
    if (client == null) {
      return {'error': 'Database offline', 'allItems': <InventoryItemModel>[]};
    }

    try {
      final items = <InventoryItemModel>[];
      String? lastId;
      while (true) {
        final page = await authenticatedClient.rpc('scanner_project_stock_page',
            params: {'p_after': lastId}) as List;
        if (isCurrent?.call() == false) return {'error': 'Refresh interrupted'};
        // A deployment's API row cap can be lower than the requested size.
        if (page.isEmpty) break;
        items.addAll(page
            .cast<Map<String, dynamic>>()
            .map(InventoryItemModel.fromJson));
        lastId = page.last['id'] as String;
      }

      int totalPanels = 0;
      int availablePanels = 0;
      int dcrPanels = 0;
      int nonDcrPanels = 0;
      int dispatchedPanels = 0;
      int quarantinedPanels = 0;
      int damagedPanels = 0;

      int totalInverters = 0;
      int availableInverters = 0;
      int dispatchedInverters = 0;
      int quarantinedInverters = 0;
      int damagedInverters = 0;

      final brandBreakdown = <String, Map<String, dynamic>>{};

      for (final item in items) {
        final isPanel = item.itemType == 'PANEL';
        final isAvail = item.status == 'AVAILABLE';
        final isDispatched = item.status == 'DISPATCHED';
        final isQuarantined = item.status == 'QUARANTINED';
        final isDamaged = item.status == 'DAMAGED';

        if (isPanel) {
          totalPanels++;
          if (isAvail) {
            availablePanels++;
            if (item.dcrType == 'DCR') {
              dcrPanels++;
            } else {
              nonDcrPanels++;
            }
          } else if (isDispatched) {
            dispatchedPanels++;
          } else if (isQuarantined) {
            quarantinedPanels++;
          } else if (isDamaged) {
            damagedPanels++;
          }
        } else {
          totalInverters++;
          if (isAvail) {
            availableInverters++;
          } else if (isDispatched) {
            dispatchedInverters++;
          } else if (isQuarantined) {
            quarantinedInverters++;
          } else if (isDamaged) {
            damagedInverters++;
          }
        }

        if (!brandBreakdown.containsKey(item.brand)) {
          brandBreakdown[item.brand] = {
            'total': 0,
            'available': 0,
            'dispatched': 0,
            'quarantined': 0,
            'damaged': 0,
            'capacities': <String, int>{},
          };
        }

        brandBreakdown[item.brand]!['total'] =
            (brandBreakdown[item.brand]!['total'] as int) + 1;
        if (isAvail) {
          brandBreakdown[item.brand]!['available'] =
              (brandBreakdown[item.brand]!['available'] as int) + 1;
          final caps = (brandBreakdown[item.brand]!['capacities'] as Map)
              .cast<String, int>();
          caps[item.wattageOrCapacity] =
              (caps[item.wattageOrCapacity] ?? 0) + 1;
        } else if (isDispatched) {
          brandBreakdown[item.brand]!['dispatched'] =
              (brandBreakdown[item.brand]!['dispatched'] as int) + 1;
        } else if (isQuarantined) {
          brandBreakdown[item.brand]!['quarantined'] =
              (brandBreakdown[item.brand]!['quarantined'] as int) + 1;
        } else if (isDamaged) {
          brandBreakdown[item.brand]!['damaged'] =
              (brandBreakdown[item.brand]!['damaged'] as int) + 1;
        }
      }

      return {
        'totalPanels': totalPanels,
        'availablePanels': availablePanels,
        'dcrPanels': dcrPanels,
        'nonDcrPanels': nonDcrPanels,
        'dispatchedPanels': dispatchedPanels,
        'quarantinedPanels': quarantinedPanels,
        'damagedPanels': damagedPanels,
        'totalInverters': totalInverters,
        'availableInverters': availableInverters,
        'dispatchedInverters': dispatchedInverters,
        'quarantinedInverters': quarantinedInverters,
        'damagedInverters': damagedInverters,
        'brandBreakdown': brandBreakdown,
        'allItems': items,
      };
    } on PostgrestException catch (e) {
      final messageLower = e.message.toLowerCase();
      if (messageLower.contains('active scanner account required') ||
          messageLower.contains('deactivated')) {
        try {
          await authenticatedClient.auth.signOut();
        } catch (_) {}
        return {
          'error': 'Your scanner account is deactivated. Contact your administrator.',
          'deactivated': true,
          'cause': e,
          'allItems': <InventoryItemModel>[],
        };
      }
      AppLogger.record(LogEvent.stockSummary, LogCategory.database,
          LogOutcome.failed, level: LogLevel.error, error: e);
      return {
        'error': e.toString(),
        'cause': e,
        'allItems': <InventoryItemModel>[],
      };
    } catch (e) {
      AppLogger.record(LogEvent.stockSummary, LogCategory.database,
          LogOutcome.failed, level: LogLevel.error, error: e);
      return {
        'error': e.toString(),
        'cause': e,
        'allItems': <InventoryItemModel>[],
      };
    }
  }

  static Future<List<PartyModel>> getParties(
    SupabaseClient? client,
    String type,
  ) async {
    if (client == null) throw StateError('Stock database is unavailable.');

    try {
      final res = await client
          .from(SupabaseConfig.tableParties)
          .select()
          .eq('type', type)
          .order('name');
      return (res as List)
          .map((e) => PartyModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return <PartyModel>[];
    }
  }
}
