import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/models/inward_batch_summary_model.dart';
import 'package:sunvine_scanner/data/models/stock_audit_log_model.dart';

void main() {
  test('InventoryItemModel parses optional id', () {
    final item = InventoryItemModel.fromJson(const {
      'id': 'stock-uuid-1',
      'serial_normalized': 'MS2611181A1385',
      'serial_raw': 'MS2611181A1385',
      'item_type': 'PANEL',
      'brand': 'Adani Solar',
      'wattage_or_capacity': '535W',
      'wattage_wp': 535,
      'dcr_type': 'DCR',
      'status': 'AVAILABLE',
      'inward_date': '2026-12-14',
    });

    expect(item.id, 'stock-uuid-1');
    expect(item.wattageWp, 535);
  });

  test('InwardBatchSummaryModel parses counts and edit metadata', () {
    final batch = InwardBatchSummaryModel.fromJson(const {
      'batch_id': 'batch-1',
      'batch_date': '2026-12-14',
      'supplier_name': 'Adani',
      'total_items': 36,
      'available_count': 35,
      'dispatched_count': 1,
      'deleted_count': 0,
      'brand': 'Adani Solar',
      'item_type': 'PANEL',
      'wattage_or_capacity': '535W',
      'dcr_type': 'DCR',
      'edit_count': 2,
      'last_edited_by_email': 'admin@sunvine.com',
    });

    expect(batch.isDeleted, isFalse);
    expect(batch.editCount, 2);
    expect(batch.availableCount, 35);
    expect(batch.dispatchedCount, 1);
  });

  test('StockAuditLogModel parses old and new values', () {
    final log = StockAuditLogModel.fromJson(const {
      'id': 'log-1',
      'action': 'BATCH_EDIT',
      'batch_id': 'batch-1',
      'affected_count': 35,
      'skipped_dispatched_count': 1,
      'old_values': {'wattage_or_capacity': '540W'},
      'new_values': {'wattage_or_capacity': '535W'},
      'reason': 'Wrong Wattage',
      'actor_email': 'admin@sunvine.com',
      'created_at': '2026-12-15T05:00:00Z',
    });

    expect(log.action, 'BATCH_EDIT');
    expect(log.oldValues?['wattage_or_capacity'], '540W');
    expect(log.newValues?['wattage_or_capacity'], '535W');
    expect(log.reason, 'Wrong Wattage');
  });
}
