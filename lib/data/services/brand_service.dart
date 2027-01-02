import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';

class BrandService {
  static final BrandService _instance = BrandService._internal();
  factory BrandService() => _instance;
  BrandService._internal();

  List<BrandModel> _cachedBrands = [];
  Future<void>? _refresh;

  void setCachedBrands(List<BrandModel> brands) {
    _cachedBrands = List.unmodifiable(brands.where((brand) => brand.isActive));
  }

  List<BrandModel> brandsFor(String productType) => _cachedBrands
      .where((brand) =>
          brand.productType == productType ||
          brand.productType == 'BOTH')
      .toList();

  BrandModel? getBrandByName(String name, {required String productType}) =>
      brandsFor(productType).where((brand) => brand.name == name).firstOrNull;

  /// Auto-formats raw numeric input into canonical catalog capacity text.
  /// PANEL: '590' / '590w' -> '590W' (integer >= 1).
  /// INVERTER: '15' / '2.2' / '2.2kw' -> '15kW' / '2.2kW' (decimal > 0).
  static String? formatCatalogCapacity(String raw, String productType) {
    final trimmed = raw.trim();
    final match = RegExp(r'^(\d+(?:\.\d+)?)\s*(?:kw|wp|w)?$',
            caseSensitive: false)
        .firstMatch(trimmed);
    if (match == null) return null;
    final numText = match.group(1)!;
    final parsed = double.tryParse(numText);
    if (parsed == null || parsed <= 0) return null;
    if (productType == 'INVERTER') {
      return '${numText}kW';
    }
    final watts = parsed.round();
    if (watts < 1) return null;
    return '${watts}W';
  }

  Future<List<BrandModel>> fetchAllBrandsForAdmin() async {
    final rows = await Supabase.instance.client
        .from(SupabaseConfig.tableBrands)
        .select()
        .order('name')
        .timeout(const Duration(seconds: 8));
    return rows.map(BrandModel.fromJson).toList();
  }

  Future<void> upsertBrand({
    required String name,
    required String productType,
    required List<String> dcrWattages,
    required List<String> nonDcrWattages,
    String? defaultCapacity,
    bool isActive = true,
  }) async {
    await Supabase.instance.client.rpc(
      'admin_upsert_brand',
      params: {
        'p_name': name.trim(),
        'p_product_type': productType,
        'p_dcr_wattages': dcrWattages,
        'p_non_dcr_wattages': nonDcrWattages,
        if (defaultCapacity != null && defaultCapacity.trim().isNotEmpty)
          'p_default_capacity': defaultCapacity.trim(),
        'p_is_active': isActive,
      },
    );
    await refresh();
  }

  Future<void> setBrandActive({
    required String name,
    required bool isActive,
  }) async {
    await Supabase.instance.client.rpc(
      'admin_set_brand_active',
      params: {
        'p_name': name.trim(),
        'p_is_active': isActive,
      },
    );
    await refresh();
  }

  Future<void> refresh() =>
      _refresh ??= _load().whenComplete(() => _refresh = null);

  Future<void> _load() async {
    File? cache;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final project = base64Url.encode(utf8.encode(SupabaseConfig.url));
      cache = File('${dir.path}/brand_catalog_$project.json');
      if (_cachedBrands.isEmpty && await cache.exists()) {
        final rows = jsonDecode(await cache.readAsString()) as List;
        setCachedBrands(rows
            .cast<Map<String, dynamic>>()
            .map(BrandModel.fromJson)
            .toList());
      }
    } catch (error) {
      _logFailure(error);
    }

    try {
      final rows = await Supabase.instance.client
          .from(SupabaseConfig.tableBrands)
          .select()
          .eq('is_active', true)
          .order('name')
          .timeout(const Duration(seconds: 5));
      setCachedBrands(rows.map(BrandModel.fromJson).toList());
      if (cache != null) {
        final temporary = File('${cache.path}.tmp');
        await temporary.writeAsString(jsonEncode(rows), flush: true);
        await temporary.rename(cache.path);
      }
    } catch (error) {
      _logFailure(error);
    }
  }

  void _logFailure(Object error) => AppLogger.record(
      LogEvent.brandLoad, LogCategory.database, LogOutcome.failed,
      level: LogLevel.error, error: error);
}
