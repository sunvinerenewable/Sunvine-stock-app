import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:sunvine_scanner/features/dashboard/state/dashboard_state.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';

class DashboardCacheService {
  DashboardCacheService(this.scope);

  final String scope;

  Future<File> _getCacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    final key = base64Url.encode(utf8.encode(scope));
    return File('${dir.path}/dashboard_cache_$key.json');
  }

  Future<void> clear() async {
    try {
      final file = await _getCacheFile();
      for (final entry in [file, File('${file.path}.tmp')]) {
        if (await entry.exists()) await entry.delete();
      }
    } catch (error) {
      AppLogger.record(LogEvent.dashboardCache, LogCategory.lifecycle,
          LogOutcome.failed, level: LogLevel.error, error: error);
    }
  }

  Future<DashboardLoaded?> getCachedSummary() async {
    try {
      final file = await _getCacheFile();
      if (!await file.exists()) return null;
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (data['project'] != SupabaseConfig.url) return null;
      final cachedAt = DateTime.tryParse(data['cachedAt'] as String);
      if (cachedAt == null) return null;

      return DashboardLoaded(
        totalPanels: data['totalPanels'] as int,
        availablePanels: data['availablePanels'] as int,
        dcrPanels: data['dcrPanels'] as int,
        nonDcrPanels: data['nonDcrPanels'] as int,
        dispatchedPanels: data['dispatchedPanels'] as int,
        quarantinedPanels: (data['quarantinedPanels'] as int?) ?? 0,
        damagedPanels: (data['damagedPanels'] as int?) ?? 0,
        totalInverters: data['totalInverters'] as int,
        availableInverters: data['availableInverters'] as int,
        dispatchedInverters: data['dispatchedInverters'] as int,
        quarantinedInverters: (data['quarantinedInverters'] as int?) ?? 0,
        damagedInverters: (data['damagedInverters'] as int?) ?? 0,
        brandBreakdown: data['brandBreakdown'] as Map<String, dynamic>,
        allItems: (data['allItems'] as List)
            .cast<Map<String, dynamic>>()
            .map(InventoryItemModel.fromJson)
            .toList(),
        isOfflineCached: true,
        cachedAt: cachedAt,
      );
    } catch (e) {
      AppLogger.record(LogEvent.dashboardCache, LogCategory.lifecycle, LogOutcome.failed, level: LogLevel.error, error: e);
      return null;
    }
  }

  Future<bool> saveCachedSummary(DashboardLoaded snapshot) async {
    try {
      final file = await _getCacheFile();
      final temp = File('${file.path}.tmp');
      final data = {
        'project': SupabaseConfig.url,
        'totalPanels': snapshot.totalPanels,
        'availablePanels': snapshot.availablePanels,
        'dcrPanels': snapshot.dcrPanels,
        'nonDcrPanels': snapshot.nonDcrPanels,
        'dispatchedPanels': snapshot.dispatchedPanels,
        'quarantinedPanels': snapshot.quarantinedPanels,
        'damagedPanels': snapshot.damagedPanels,
        'totalInverters': snapshot.totalInverters,
        'availableInverters': snapshot.availableInverters,
        'dispatchedInverters': snapshot.dispatchedInverters,
        'quarantinedInverters': snapshot.quarantinedInverters,
        'damagedInverters': snapshot.damagedInverters,
        'brandBreakdown': snapshot.brandBreakdown,
        'allItems': snapshot.allItems.map((item) => item.toJson()).toList(),
        'cachedAt': snapshot.cachedAt!.toUtc().toIso8601String(),
      };
      await temp.writeAsString(jsonEncode(data), flush: true);
      await temp.rename(file.path);
      return true;
    } catch (e) {
      AppLogger.record(LogEvent.dashboardCache, LogCategory.lifecycle, LogOutcome.failed, level: LogLevel.error, error: e);
      return false;
    }
  }
}
