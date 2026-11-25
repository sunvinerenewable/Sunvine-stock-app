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
          (productType == 'INVERTER' && brand.productType == 'BOTH'))
      .toList();

  BrandModel? getBrandByName(String name, {required String productType}) =>
      brandsFor(productType).where((brand) => brand.name == name).firstOrNull;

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
