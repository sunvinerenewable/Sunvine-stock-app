import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/models/inward_batch_summary_model.dart';
import 'package:sunvine_scanner/data/models/stock_audit_log_model.dart';

class AdminStockService {
  const AdminStockService(this._client);

  final SupabaseClient _client;

  Future<List<InwardBatchSummaryModel>> fetchInwardBatches({
    bool includeDeleted = false,
    int limit = 80,
  }) async {
    final rows = await _client.rpc(
      'get_inward_batches_summary',
      params: {
        'p_include_deleted': includeDeleted,
        'p_limit': limit,
      },
    ) as List<dynamic>;
    return rows
        .map((e) =>
            InwardBatchSummaryModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<InventoryItemModel>> fetchBatchItems(String batchId) async {
    final rows = await _client.rpc(
      'get_inward_batch_items',
      params: {'p_batch_id': batchId},
    ) as List<dynamic>;
    return rows
        .map((e) =>
            InventoryItemModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<StockAuditLogModel>> fetchAuditLogs({
    String? batchId,
    int limit = 100,
  }) async {
    final rows = await _client.rpc(
      'get_stock_audit_logs',
      params: {
        if (batchId != null) 'p_batch_id': batchId,
        'p_limit': limit,
      },
    ) as List<dynamic>;
    return rows
        .map((e) =>
            StockAuditLogModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<({int updatedCount, int skippedDispatchedCount})> updateInwardBatch({
    required String batchId,
    required String brand,
    required String itemType,
    required String wattageOrCapacity,
    required String dcrType,
    required String supplierName,
    String? challanNo,
    String? vehicleNo,
    String? remarks,
    String? reason,
  }) async {
    final res = await _client.rpc(
      'admin_update_inward_batch',
      params: {
        'p_batch_id': batchId,
        'p_brand': brand,
        'p_item_type': itemType,
        'p_wattage_or_capacity': wattageOrCapacity,
        'p_dcr_type': dcrType,
        'p_supplier_name': supplierName,
        'p_challan_no': challanNo,
        'p_vehicle_no': vehicleNo,
        'p_remarks': remarks,
        'p_reason': reason,
      },
    ) as Map<String, dynamic>;
    return (
      updatedCount: (res['updated_count'] as num?)?.toInt() ?? 0,
      skippedDispatchedCount:
          (res['skipped_dispatched_count'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> updateStockItem({
    required String stockId,
    required String serialRaw,
    required String brand,
    required String itemType,
    required String wattageOrCapacity,
    required String dcrType,
    String? inwardSupplier,
    String? inwardChallan,
    String? reason,
  }) async {
    await _client.rpc(
      'admin_update_stock_item',
      params: {
        'p_stock_id': stockId,
        'p_serial_raw': serialRaw,
        'p_brand': brand,
        'p_item_type': itemType,
        'p_wattage_or_capacity': wattageOrCapacity,
        'p_dcr_type': dcrType,
        'p_inward_supplier': inwardSupplier,
        'p_inward_challan': inwardChallan,
        'p_reason': reason,
      },
    );
  }

  Future<({int deletedCount, int skippedDispatchedCount})> softDeleteStock({
    String? batchId,
    String? stockId,
    String? reason,
  }) async {
    final res = await _client.rpc(
      'admin_soft_delete_stock',
      params: {
        if (batchId != null) 'p_batch_id': batchId,
        if (stockId != null) 'p_stock_id': stockId,
        'p_reason': reason,
      },
    ) as Map<String, dynamic>;
    return (
      deletedCount: (res['deleted_count'] as num?)?.toInt() ?? 0,
      skippedDispatchedCount:
          (res['skipped_dispatched_count'] as num?)?.toInt() ?? 0,
    );
  }

  Future<int> restoreStock({
    String? batchId,
    String? stockId,
    String? reason,
  }) async {
    final res = await _client.rpc(
      'admin_restore_stock',
      params: {
        if (batchId != null) 'p_batch_id': batchId,
        if (stockId != null) 'p_stock_id': stockId,
        'p_reason': reason,
      },
    ) as Map<String, dynamic>;
    return (res['restored_count'] as num?)?.toInt() ?? 0;
  }
}
