import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/features/stock_explorer/models/stock_series_group.dart';

void main() {
  group('StockSeriesGroup Tests', () {
    test('Groups sequential serials into a single range', () {
      final items = List.generate(
        100,
        (i) => InventoryItemModel(
          serialNormalized: 'SV550${(100 + i).toString().padLeft(5, '0')}',
          serialRaw: 'SV-550-${(100 + i).toString().padLeft(5, '0')}',
          itemType: 'PANEL',
          brand: 'Waaree Solar',
          wattageOrCapacity: '550W',
          wattageWp: 550,
          dcrType: 'DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-24',
          inwardSupplier: 'M/s Vikram Solar',
          inwardChallan: 'CH-1001',
          operatorEmail: 'nitin@sunvine.com',
        ),
      );

      final groups = StockSeriesGroup.buildLotGroups(items);
      expect(groups.length, 1);
      final g = groups.first;
      expect(g.count, 100);
      expect(g.startSerial, 'SV-550-00100');
      expect(g.endSerial, 'SV-550-00199');
      expect(g.brand, 'Waaree Solar');
      expect(g.operatorEmail, 'nitin@sunvine.com');
      expect(g.serials.length, 100);
    });

    test('Lot grouping keeps non-consecutive serials from same delivery together', () {
      final items = [
        const InventoryItemModel(
          serialNormalized: '95509001A0926468527',
          serialRaw: '95509001A0926468527',
          itemType: 'PANEL',
          brand: 'Waaree',
          wattageOrCapacity: '600W',
          wattageWp: 600,
          dcrType: 'NON_DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-25',
          inwardChallan: 'CH-9921',
        ),
        const InventoryItemModel(
          serialNormalized: '95509001A0926468531',
          serialRaw: '95509001A0926468531',
          itemType: 'PANEL',
          brand: 'Waaree',
          wattageOrCapacity: '600W',
          wattageWp: 600,
          dcrType: 'NON_DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-25',
          inwardChallan: 'CH-9921',
        ),
        const InventoryItemModel(
          serialNormalized: '95509001A0926468539',
          serialRaw: '95509001A0926468539',
          itemType: 'PANEL',
          brand: 'Waaree',
          wattageOrCapacity: '600W',
          wattageWp: 600,
          dcrType: 'NON_DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-25',
          inwardChallan: 'CH-9921',
        ),
      ];

      final lots = StockSeriesGroup.buildLotGroups(items);
      expect(lots.length, 1);
      expect(lots.first.count, 3);
      expect(lots.first.startSerial, '95509001A0926468527');
      expect(lots.first.endSerial, '95509001A0926468539');
      expect(lots.first.serials.length, 3);
    });

    test('Splits discontinuous serials into separate groups when splitOnGaps is true', () {
      final items = [
        const InventoryItemModel(
          serialNormalized: 'PANEL001',
          serialRaw: 'PANEL-001',
          itemType: 'PANEL',
          brand: 'Sunvine',
          wattageOrCapacity: '550W',
          wattageWp: 550,
          dcrType: 'DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-20',
        ),
        const InventoryItemModel(
          serialNormalized: 'PANEL002',
          serialRaw: 'PANEL-002',
          itemType: 'PANEL',
          brand: 'Sunvine',
          wattageOrCapacity: '550W',
          wattageWp: 550,
          dcrType: 'DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-20',
        ),
        // Gap of 3, 4
        const InventoryItemModel(
          serialNormalized: 'PANEL005',
          serialRaw: 'PANEL-005',
          itemType: 'PANEL',
          brand: 'Sunvine',
          wattageOrCapacity: '550W',
          wattageWp: 550,
          dcrType: 'DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-20',
        ),
      ];

      final groups = StockSeriesGroup.buildSeriesGroups(items, splitOnGaps: true);
      expect(groups.length, 2);
      expect(groups[0].count, 2);
      expect(groups[0].startSerial, 'PANEL-001');
      expect(groups[0].endSerial, 'PANEL-002');
      expect(groups[1].count, 1);
      expect(groups[1].startSerial, 'PANEL-005');
      expect(groups[1].isRange, isFalse);
    });

    test('Separates Panels and Inverters into distinct groups', () {
      final items = [
        const InventoryItemModel(
          serialNormalized: 'INV001',
          serialRaw: 'INV-001',
          itemType: 'INVERTER',
          brand: 'Growatt',
          wattageOrCapacity: '5kW',
          wattageWp: 5000,
          dcrType: 'NON_DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-22',
        ),
        const InventoryItemModel(
          serialNormalized: 'PNL001',
          serialRaw: 'PNL-001',
          itemType: 'PANEL',
          brand: 'Sunvine',
          wattageOrCapacity: '550W',
          wattageWp: 550,
          dcrType: 'DCR',
          status: 'AVAILABLE',
          inwardDate: '2026-11-22',
        ),
      ];

      final lots = StockSeriesGroup.buildLotGroups(items);
      expect(lots.length, 2);
      expect(lots.any((g) => g.itemType == 'INVERTER'), isTrue);
      expect(lots.any((g) => g.itemType == 'PANEL'), isTrue);
    });
  });
}
