import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

class MockDispatchSupabaseService extends SupabaseService {
  MockDispatchSupabaseService() : super(operatorId: 'test-op');

  bool commitCalled = false;
  Map<String, dynamic>? lastCommitArgs;

  @override
  bool get hasPendingSubmission => false;

  @override
  String normalizeSerial(String raw) {
    return raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');
  }

  @override
  Future<Map<String, dynamic>> checkSerialStatus(String rawSerial) async {
    final norm = normalizeSerial(rawSerial);
    return {
      'status': 'AVAILABLE',
      'item': InventoryItemModel(
        serialNormalized: norm,
        serialRaw: rawSerial,
        itemType: 'PANEL',
        brand: 'Adani Solar',
        wattageOrCapacity: '535W',
        wattageWp: 535,
        dcrType: 'DCR',
        status: 'AVAILABLE',
        inwardDate: '2026-11-27',
      ),
    };
  }

  @override
  Future<void> saveDraft(Map<String, dynamic> draft) async {}

  @override
  Future<DispatchSessionModel> commitOutwardDispatch({
    required String partyName,
    required List<Map<String, dynamic>> items,
    String? challanNo,
    String? vehicleNo,
    String? sessionId,
    String? remarks,
    String? location,
  }) async {
    commitCalled = true;
    lastCommitArgs = {
      'partyName': partyName,
      'items': items,
      'challanNo': challanNo,
      'vehicleNo': vehicleNo,
      'sessionId': sessionId,
      'remarks': remarks,
      'location': location,
    };

    // Return the EXACT JSON payload returned by Supabase migration 026+
    final rpcResult = {
      'session_id': sessionId ?? 'DSP-20261127-CUS-783',
      'party_name': partyName,
      'dispatch_date': '2026-11-27',
      'challan_no': challanNo,
      'vehicle_no': vehicleNo,
      'total_panels': items.length,
      'total_inverters': 0,
      'remarks': remarks,
      'location': location,
      'status': 'SUCCESS',
    };

    return DispatchSessionModel.fromJson(rpcResult);
  }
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

  group('Outward Dispatch End-to-End Flow Verification', () {
    late MockDispatchSupabaseService mockService;
    late ContinuousScannerCubit cubit;

    setUp(() {
      mockService = MockDispatchSupabaseService();
      cubit = ContinuousScannerCubit(mockService);
    });

    tearDown(() async {
      await cubit.close();
    });

    test('Outward dispatch executes cleanly without null cast exception', () async {
      // 1. Switch to outward mode
      cubit.setScanMode(ScanMode.outward);
      expect(cubit.state.scanMode, equals(ScanMode.outward));

      // 2. Set customer details
      cubit.setCustomerName('Adani Green Project');
      cubit.setChallanNo('CH-9872');
      cubit.setVehicleNo('GJ-01-AB-1234');
      cubit.setLocation('Rajkot Site');

      // 3. Scan 7 panels via processBarcode
      for (int i = 1; i <= 7; i++) {
        await cubit.processBarcode('MS2611181A070$i');
      }

      // Wait for async queue verification to settle
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(cubit.state.stagingItems.length, equals(7));
      expect(cubit.state.hasVerifyingItems, isFalse);

      // 4. Confirm and execute outward dispatch
      await cubit.confirmAndExecuteOutwardDispatch(
        customerName: 'Adani Green Project',
        exportExcel: false,
        mergeWithPrevious: false,
      );

      // 5. Verification: RPC was called with expected arguments
      expect(mockService.commitCalled, isTrue);
      expect(mockService.lastCommitArgs?['partyName'], equals('Adani Green Project'));
      expect(mockService.lastCommitArgs?['challanNo'], equals('CH-9872'));
      expect(mockService.lastCommitArgs?['vehicleNo'], equals('GJ-01-AB-1234'));
      expect(mockService.lastCommitArgs?['location'], equals('Rajkot Site'));

      // 6. Verification: Staging tray cleared on success and success alert emitted
      expect(cubit.state.stagingItems, isEmpty);
      expect(cubit.state.isSaving, isFalse);
      expect(cubit.state.lastAlert?.type, equals(AlertType.success));
      expect(cubit.state.lastAlert?.message, contains('confirmed and saved!'));
    });
  });
}
