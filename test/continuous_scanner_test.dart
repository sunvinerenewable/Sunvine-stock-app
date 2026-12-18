import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/state/barcode_verification.dart';

// Mock SupabaseService for unit testing
class MockSupabaseService extends SupabaseService {
  final Map<String, Map<String, dynamic>> mockLookupResults = {};
  int lookupDelayMs = 0;

  MockSupabaseService()
      : super(


          operatorId: 'test-op',
        );


  @override
  bool get hasPendingSubmission => false;

  @override
  String normalizeSerial(String raw) {
    return raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');
  }

  @override
  Future<Map<String, dynamic>> checkSerialStatus(String rawSerial) async {
    if (lookupDelayMs > 0) {
      await Future.delayed(Duration(milliseconds: lookupDelayMs));
    }
    final norm = normalizeSerial(rawSerial);
    return mockLookupResults[norm] ?? {'status': 'NOT_FOUND'};
  }

  @override
  Future<void> saveDraft(Map<String, dynamic> draft) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('xyz.luan/audioplayers.global'),
            (call) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('xyz.luan/audioplayers'),
            (call) async => null);
  });

  late MockSupabaseService mockSupabase;
  late ContinuousScannerCubit cubit;

  setUp(() {
    mockSupabase = MockSupabaseService();
    cubit = ContinuousScannerCubit(mockSupabase);
  });

  tearDown(() async {
    await cubit.close();
  });

  test('final inward selection applies to every serial and survives a draft', () async {
    BrandService().setCachedBrands(const [
      BrandModel(id: 'panel', name: 'Chosen brand', dcrWattages: ['575W'], nonDcrWattages: ['575W']),
      BrandModel(id: 'inverter', name: 'Inverter brand', productType: 'INVERTER', nonDcrWattages: ['3.5kW']),
    ]);
    addTearDown(() => BrandService().setCachedBrands([]));
    await cubit.processBarcode('0001');
    cubit.setBrand('Chosen brand');
    cubit.setWattageOrCap('575W');
    cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet);
    expect(cubit.state.brand, 'Chosen brand');
    expect(cubit.state.inwardItems.single['dcrType'], 'NON_DCR');
    expect(cubit.state.inwardItems.single['wattageWp'], 575);
    cubit.setInwardSubBatch(InwardSubBatch.inverter);
    expect(cubit.state.hasInwardSpecification, isFalse);
    expect(cubit.state.stagingItems.single['rawSerial'], '0001');
    cubit.setBrand('Inverter brand');
    cubit.setWattageOrCap('3.5kW');
    final restored = ContinuousScannerState.fromDraft(cubit.state.toDraft());
    expect(restored.inwardItems.single, containsPair('itemType', 'INVERTER'));
    expect(restored.inwardItems.single, containsPair('wattageWp', 3500));
    expect(restored.inwardItems.single, containsPair('brand', 'Inverter brand'));
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  group('Decoupled Camera Intake & Bounded Queue Tests', () {
    test('Intake stages item immediately with VERIFYING state without waiting for network', () async {
      mockSupabase.lookupDelayMs = 500; // Simulate slow network lookup

      // Trigger barcode intake
      await cubit.processBarcode('00123ABC');

      // Immediate state check (< 50ms): item must be staged in tray with VERIFYING status
      expect(cubit.state.stagingItems.length, 1);
      final staged = cubit.state.stagingItems.first;
      expect(staged['serialNormalized'], '00123ABC');
      expect(staged['rawSerial'], '00123ABC'); // Raw serial case & leading zero preserved
      expect(staged['status'], 'VERIFYING');
      expect(cubit.state.lastAlert, isNull);

      // Wait for verification worker to finish
      await Future.delayed(const Duration(milliseconds: 600));

      // After verification: status settles to AVAILABLE for inward
      expect(cubit.state.stagingItems.first['status'], 'AVAILABLE');
      expect(cubit.state.lastAlert?.type, AlertType.success);
    });

    test('Preserves raw serial case and leading zeros', () async {
      await cubit.processBarcode('009988_aBc-d');
      expect(cubit.state.stagingItems.length, 1);
      final item = cubit.state.stagingItems.first;
      expect(item['rawSerial'], '009988_aBc-d');
      expect(item['serialNormalized'], '009988ABCD');
    });

    test('Master pallet multi-serial QR code stages all items in one atomic batch', () async {
      const palletQr = '123456789\n987654321\n012345678\n876543210';
      await cubit.processBarcode(palletQr);

      expect(cubit.state.stagingItems.length, 4);
      final serials = cubit.state.stagingItems.map((i) => i['serialNormalized']).toList();
      expect(serials, containsAll(['123456789', '987654321', '012345678', '876543210']));
    });

    test('Master pallet space-separated multi-serial QR unpacks all serials individually', () async {
      const spaceQr = 'MS2611181A0815 MS2611181A0865 MS2611181A1270 MS2611181A0862';
      await cubit.processBarcode(spaceQr);

      expect(cubit.state.stagingItems.length, 4);
      final serials = cubit.state.stagingItems.map((i) => i['serialNormalized']).toList();
      expect(serials, containsAll(['MS2611181A0815', 'MS2611181A0865', 'MS2611181A1270', 'MS2611181A0862']));
    });

    test('Duplicate serial in current batch is rejected', () async {
      await cubit.processBarcode('SERIAL_101');
      expect(cubit.state.stagingItems.length, 1);

      // Wait past 500ms camera frame debounce to test logical batch duplicate rejection
      await Future.delayed(const Duration(milliseconds: 550));

      // Try scanning same serial again
      await cubit.processBarcode('SERIAL_101');
      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.lastAlert?.type, AlertType.error);
      expect(cubit.state.lastAlert?.message, contains('Duplicate'));
    });

    test('Stale responses are discarded when tray is cleared while lookup in flight', () async {
      mockSupabase.lookupDelayMs = 300;
      await cubit.processBarcode('SLOW_SERIAL');
      expect(cubit.state.stagingItems.length, 1);

      // Clear tray immediately before lookup finishes
      cubit.clearStaging();
      expect(cubit.state.stagingItems.isEmpty, true);

      // Wait for delayed lookup to complete
      await Future.delayed(const Duration(milliseconds: 400));

      // Staging tray must remain empty, stale item must NOT be revived
      expect(cubit.state.stagingItems.isEmpty, true);
    });

    test('Stale responses are discarded when item is deleted while lookup in flight', () async {
      mockSupabase.lookupDelayMs = 300;
      await cubit.processBarcode('DELETED_SERIAL');
      expect(cubit.state.stagingItems.length, 1);

      // Remove item before lookup returns
      cubit.removeItem('DELETEDSERIAL');
      expect(cubit.state.stagingItems.isEmpty, true);

      await Future.delayed(const Duration(milliseconds: 400));
      expect(cubit.state.stagingItems.isEmpty, true);
    });

    test('Inward rejects duplicate if serial already exists in database', () async {
      mockSupabase.lookupDelayMs = 200;
      mockSupabase.mockLookupResults['EXISTING999'] = {
        'status': 'AVAILABLE',
        'item': {'id': 'some-id'},
      };

      await cubit.processBarcode('EXISTING999');
      // Initially staged as VERIFYING
      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.stagingItems.first['status'], 'VERIFYING');
      expect(cubit.state.lastAlert, isNull);

      // Wait for verification worker to finish
      await Future.delayed(const Duration(milliseconds: 300));

      // After verification: duplicate is detected, item removed from tray, and error alert emitted
      expect(cubit.state.stagingItems.isEmpty, true);
      expect(cubit.state.lastAlert?.type, AlertType.error);
      expect(cubit.state.lastAlert?.message, contains('already exists in inventory'));
    });

    test('Outward mode verifies available stock and updates metadata', () async {
      cubit.setScanMode(ScanMode.outward);
      mockSupabase.lookupDelayMs = 150;
      const testItem = InventoryItemModel(
        serialNormalized: 'OUT100',
        serialRaw: 'OUT100',
        itemType: 'PANEL',
        brand: 'Adani Solar',
        wattageOrCapacity: '545W',
        wattageWp: 545,
        dcrType: 'DCR',
        status: 'AVAILABLE',
        inwardDate: '2026-11-20',
      );
      mockSupabase.mockLookupResults['OUT100'] = {
        'status': 'AVAILABLE',
        'item': testItem,
      };

      await cubit.processBarcode('OUT100');
      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.stagingItems.first['status'], 'VERIFYING');

      await Future.delayed(const Duration(milliseconds: 250));

      expect(cubit.state.stagingItems.length, 1);
      final verified = cubit.state.stagingItems.first;
      expect(verified['status'], 'AVAILABLE');
      expect(verified['brand'], 'Adani Solar');
      expect(verified['wattageOrCapacity'], '545W');
      expect(cubit.state.lastAlert?.type, AlertType.success);
      expect(cubit.state.lastAlert?.message, contains('Verified OUT100 (Adani Solar)'));
    });

    test('Outward mode rejects already sold/dispatched stock and cleans tray', () async {
      cubit.setScanMode(ScanMode.outward);
      mockSupabase.lookupDelayMs = 150;
      const soldItem = InventoryItemModel(
        serialNormalized: 'SOLD99',
        serialRaw: 'SOLD99',
        itemType: 'PANEL',
        brand: 'Adani Solar',
        wattageOrCapacity: '550W',
        wattageWp: 550,
        dcrType: 'DCR',
        status: 'DISPATCHED',
        inwardDate: '2026-11-01',
        outwardParty: 'Apex Power Ltd',
        outwardDate: '2026-11-15',
      );
      mockSupabase.mockLookupResults['SOLD99'] = {
        'status': 'DISPATCHED',
        'item': soldItem,
      };

      await cubit.processBarcode('SOLD99');
      expect(cubit.state.stagingItems.length, 1);

      await Future.delayed(const Duration(milliseconds: 250));

      // Must be removed from staging tray
      expect(cubit.state.stagingItems.isEmpty, true);
      expect(cubit.state.lastAlert?.type, AlertType.error);
      expect(cubit.state.lastAlert?.message, contains('ALREADY SOLD!'));
    });

    test('Outward mode stages unknown serial as PROVISIONAL when offline (lookup error)', () async {
      cubit.setScanMode(ScanMode.outward);
      mockSupabase.lookupDelayMs = 150;
      mockSupabase.mockLookupResults['OFFLINESER'] = {
        'status': 'LOOKUP_ERROR',
        'error': 'Network timeout',
      };

      await cubit.processBarcode('OFFLINE_SER');
      expect(cubit.state.stagingItems.length, 1);

      await Future.delayed(const Duration(milliseconds: 250));

      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.stagingItems.first['status'], 'PROVISIONAL');
      expect(cubit.state.hasProvisionalItems, true);
      expect(cubit.state.lastAlert?.type, AlertType.warning);
      expect(cubit.state.lastAlert?.message, contains('PROVISIONAL'));
    });

    test('Bounded queue prevents silent dropping by issuing overload warning', () async {
      mockSupabase.lookupDelayMs = 1000; // Hold lookups in flight

      // Push maxQueueDepth items to fill the queue
      for (int i = 1; i <= BarcodeVerification.maxQueueDepth; i++) {
        await cubit.processBarcode('QUEUE_ITEM_$i');
      }
      expect(cubit.state.stagingItems.length, BarcodeVerification.maxQueueDepth);

      // Attempt next item: queue capacity exceeded
      await cubit.processBarcode('QUEUE_ITEM_${BarcodeVerification.maxQueueDepth + 1}');
      expect(cubit.state.stagingItems.length, BarcodeVerification.maxQueueDepth); // Not added
      expect(cubit.state.lastAlert?.type, AlertType.warning);
      expect(cubit.state.lastAlert?.message, contains('Verification queue full'));
    });

    test('Master pallet QR with 36 serials unpacks successfully without queue overload', () async {
      final serials36 = List.generate(36, (i) => 'WS1026907866${3560 + i}').join('\n');
      await cubit.processBarcode(serials36);

      expect(cubit.state.stagingItems.length, 36);
      expect(cubit.state.lastAlert?.type, isNot(AlertType.warning));
    });

    test('Two distinct labels under slow network conditions are both staged immediately without blocking', () async {
      mockSupabase.lookupDelayMs = 800; // 800ms network lookup latency

      // Scan first label
      await cubit.processBarcode('DISTINCT_LABEL_01');
      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.stagingItems[0]['status'], 'VERIFYING');

      // Scan second distinct label immediately while first lookup is still in flight
      await cubit.processBarcode('DISTINCT_LABEL_02');
      expect(cubit.state.stagingItems.length, 2);
      expect(cubit.state.stagingItems[0]['status'], 'VERIFYING');
      expect(cubit.state.stagingItems[1]['status'], 'VERIFYING');

      // Wait for both concurrent lookups to settle
      await Future.delayed(const Duration(milliseconds: 900));

      expect(cubit.state.stagingItems.length, 2);
      expect(cubit.state.stagingItems[0]['status'], 'AVAILABLE');
      expect(cubit.state.stagingItems[1]['status'], 'AVAILABLE');
    });

    test('AIM symbology prefix ]C1 is stripped and matches unprefixed duplicate', () async {
      await cubit.processBarcode(']C1MS2612051B1130');
      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.stagingItems.first['rawSerial'], 'MS2612051B1130');
      expect(
          cubit.state.stagingItems.first['serialNormalized'], 'MS2612051B1130');

      await Future.delayed(const Duration(milliseconds: 550));
      await cubit.processBarcode('MS2612051B1130');
      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.lastAlert?.type, AlertType.error);
      expect(cubit.state.lastAlert?.message, contains('Duplicate'));
    });

    test('Corrupted character (%) and truncated (<4 chars) serials are rejected', () async {
      await cubit.processBarcode('MS2612051BU%G');
      expect(cubit.state.stagingItems, isEmpty);
      expect(cubit.state.lastAlert?.type, AlertType.warning);

      await cubit.processBarcode('MS2');
      expect(cubit.state.stagingItems, isEmpty);
      expect(cubit.state.lastAlert?.type, AlertType.warning);
    });
  });
}
