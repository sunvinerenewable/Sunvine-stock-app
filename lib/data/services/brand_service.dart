import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';

class BrandService {
  static final BrandService _instance = BrandService._internal();
  factory BrandService() => _instance;
  BrandService._internal();

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // Built-in fallback brands if offline or initial load
  static const List<BrandModel> defaultBrands = [
    BrandModel(id: '1', name: 'Sunvine Solar', productType: 'PANEL', defaultCapacity: '550W'),
    BrandModel(id: '2', name: 'Waaree', productType: 'PANEL', defaultCapacity: '540W'),
    BrandModel(id: '3', name: 'Adani Solar', productType: 'PANEL', defaultCapacity: '545W'),
    BrandModel(id: '4', name: 'Rayzon Solar', productType: 'PANEL', defaultCapacity: '550W'),
    BrandModel(id: '5', name: 'Vikram Solar', productType: 'PANEL', defaultCapacity: '550W'),
    BrandModel(id: '6', name: 'Goldi Solar', productType: 'PANEL', defaultCapacity: '540W'),
    BrandModel(id: '7', name: 'Tata Power Solar', productType: 'PANEL', defaultCapacity: '545W'),
    BrandModel(id: '8', name: 'Sunvine Power', productType: 'INVERTER', defaultCapacity: '5kW'),
    BrandModel(id: '9', name: 'Growatt', productType: 'INVERTER', defaultCapacity: '5kW'),
    BrandModel(id: '10', name: 'Deye', productType: 'INVERTER', defaultCapacity: '5kW'),
    BrandModel(id: '11', name: 'Solis', productType: 'INVERTER', defaultCapacity: '5kW'),
    BrandModel(id: '12', name: 'Sungrow', productType: 'INVERTER', defaultCapacity: '10kW'),
  ];

  List<BrandModel> _cachedBrands = List.from(defaultBrands);
  Future<List<BrandModel>> getBrands({String? productType}) async {
    final client = _client;
    if (client != null) {
      try {
        var query = client
            .from(SupabaseConfig.tableBrands)
            .select()
            .eq('is_active', true)
            .order('name', ascending: true);

        final response = await query;
        final list = (response as List)
            .map((json) => BrandModel.fromJson(json as Map<String, dynamic>))
            .toList();

        if (list.isNotEmpty) {
          _cachedBrands = list;
        }
      } catch (e) {
        AppLogger.record(LogEvent.brandLoad, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
      }
    }

    if (productType != null && productType.isNotEmpty) {
      return _cachedBrands
          .where((b) => b.productType == productType || b.productType == 'BOTH')
          .toList();
    }
    return _cachedBrands;
  }

  Future<BrandModel> addBrand({
    required String name,
    required String productType,
    String defaultCapacity = '550W',
  }) async {
    final client = _client;
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Brand name cannot be empty');
    }

    // Check if brand already exists in cache
    final existing = _cachedBrands.where(
      (b) => b.name.toLowerCase() == trimmedName.toLowerCase(),
    );
    if (existing.isNotEmpty) {
      return existing.first;
    }

    final newBrand = BrandModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: trimmedName,
      productType: productType,
      defaultCapacity: defaultCapacity,
    );

    if (client != null) {
      try {
        final inserted = await client
            .from(SupabaseConfig.tableBrands)
            .insert({
              'name': trimmedName,
              'product_type': productType,
              'default_capacity': defaultCapacity,
              'is_active': true,
            })
            .select()
            .single();

        final created = BrandModel.fromJson(inserted);
        _cachedBrands = [..._cachedBrands, created];
        return created;
      } catch (e) {
        AppLogger.record(LogEvent.brandSave, LogCategory.database, LogOutcome.failed, level: LogLevel.error, error: e);
      }
    }

    // If offline, add to memory cache
    _cachedBrands = [..._cachedBrands, newBrand];
    return newBrand;
  }
}
