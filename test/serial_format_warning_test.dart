import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/modals/serial_format_warning_dialog.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/features/scanner/state/serial_format_validator.dart';
import 'package:sunvine_scanner/features/scanner/widgets/staging_tray_list.dart';

class _FakeSupabaseService extends SupabaseService {
  _FakeSupabaseService() : super(operatorId: 'test-op');

  bool throwOnLookup = false;

  @override
  bool get hasPendingSubmission => false;

  @override
  String normalizeSerial(String raw) => raw.trim().toUpperCase();

  @override
  Future<Map<String, dynamic>> checkSerialStatus(String rawSerial) async {
    if (throwOnLookup) throw Exception('Unexpected lookup crash');
    return {'status': 'NOT_FOUND'};
  }

  @override
  Future<void> saveDraft(Map<String, dynamic> draft) async {}
}

SerialFormatWarning? _validate({
  required String serial,
  String productType = 'PANEL',
  String brand = 'Adani Solar',
  String dcrType = 'DCR',
  String wattageOrCap = '540W',
  ScanMode mode = ScanMode.inward,
  List<Map<String, dynamic>> stagingItems = const [],
}) {
  return SerialFormatValidator.validateInward(
    rawCode: serial,
    lines: [serial],
    state: ContinuousScannerState(
      scanMode: mode,
      productType: productType,
      dcrType: dcrType,
      brand: brand,
      wattageOrCap: wattageOrCap,
      stagingItems: stagingItems,
    ),
    normalizeSerial: (raw) => raw.trim().toUpperCase(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (_) async => null,
    );
  });

  group('SerialFormatValidator (DB-audited rules)', () {
    test('accepts all verified panel and inverter formats cleanly', () {
      expect(_validate(serial: 'MS2611141A0610'), isNull);
      expect(
        _validate(serial: 'ms2608071b3702', wattageOrCap: '550W'),
        isNull,
      );
      expect(
        _validate(
          serial: 'AI2611061A7371',
          wattageOrCap: '630W',
          dcrType: 'NON_DCR',
        ),
        isNull,
      );
      expect(
        _validate(
          serial: 'WS12269081564518',
          brand: 'Waaree',
          wattageOrCap: '545W',
        ),
        isNull,
      );
      expect(
        _validate(
          serial: '96009001A1026208344',
          brand: 'APS',
          wattageOrCap: '600W',
        ),
        isNull,
      );
      expect(
        _validate(
          serial: 'RSBB3M0041126152769',
          brand: 'Rayzon Solar',
          wattageOrCap: '545W',
        ),
        isNull,
      );
      expect(
        _validate(
          serial: '2641-836218544P',
          productType: 'INVERTER',
          brand: 'Polycab',
          dcrType: 'NON_DCR',
          wattageOrCap: '2.2kW',
        ),
        isNull,
      );
      expect(
        _validate(
          serial: '2641836218544P',
          productType: 'INVERTER',
          brand: 'Polycab',
          dcrType: 'NON_DCR',
          wattageOrCap: '2.2kW',
        ),
        isNull,
      );
      expect(
        _validate(
          serial: '260715F5B1',
          productType: 'INVERTER',
          brand: 'Vsole',
          dcrType: 'NON_DCR',
          wattageOrCap: '2.2kW',
        ),
        isNull,
      );
      expect(
        _validate(
          serial: 'Y266J0740090',
          productType: 'INVERTER',
          brand: 'Vsole',
          dcrType: 'NON_DCR',
          wattageOrCap: '3.6kW',
        ),
        isNull,
      );
    });

    test('flags cropped Adani serial MS2611141A06 as pattern mismatch', () {
      final warning = _validate(serial: 'MS2611141A06');
      expect(warning, isNotNull);
      expect(warning!.kind, FormatWarningKind.patternMismatch);
      expect(warning.scannedLabel, '12 chars');
      expect(warning.expectedLabel, contains('14 chars'));
    });

    test('flags cropped prefix collision against staged serial', () {
      final warning = _validate(
        serial: 'MS2611141A06',
        stagingItems: const [
          {
            'id': 'MS2611141A0610',
            'rawSerial': 'MS2611141A0610',
            'serialNormalized': 'MS2611141A0610',
            'itemType': 'PANEL',
            'brand': 'Adani Solar',
            'wattageOrCapacity': '540W',
          },
        ],
      );
      expect(warning, isNotNull);
      expect(warning!.kind, FormatWarningKind.prefixCollision);
      expect(warning.shortBadge, 'Prefix match');
    });

    test('uses batch length mismatch for unknown or low-sample brands', () {
      expect(
        _validate(
          serial: '260808D13B',
          productType: 'INVERTER',
          brand: 'APS Inverter',
          dcrType: 'NON_DCR',
          wattageOrCap: '3.6kW',
        ),
        isNull,
      );

      final warning = _validate(
        serial: '260719D2',
        productType: 'INVERTER',
        brand: 'APS Inverter',
        dcrType: 'NON_DCR',
        wattageOrCap: '3.6kW',
        stagingItems: const [
          {
            'id': '260808D13B',
            'rawSerial': '260808D13B',
            'serialNormalized': '260808D13B',
            'itemType': 'INVERTER',
            'brand': 'APS Inverter',
            'wattageOrCapacity': '3.6kW',
          },
        ],
      );
      expect(warning, isNotNull);
      expect(warning!.kind, FormatWarningKind.batchLengthMismatch);
      expect(warning.shortBadge, 'Length differs');
    });

    test('skips validation in outward mode', () {
      expect(
        _validate(serial: 'MS2611141A06', mode: ScanMode.outward),
        isNull,
      );
    });

    test('treats canonical duplicates (punctuation/case) as duplicates, not warnings',
        () {
      expect(
        _validate(
          serial: 'MS001',
          stagingItems: const [
            {
              'id': 'MS-001',
              'rawSerial': 'MS-001',
              'serialNormalized': 'MS-001',
              'itemType': 'PANEL',
              'brand': 'Adani Solar',
              'wattageOrCapacity': '540W',
            },
          ],
        ),
        isNull,
      );
    });
  });

  group('Audit regression guards', () {
    test('verification exception settles item out of VERIFYING state', () async {
      final service = _FakeSupabaseService()..throwOnLookup = true;
      final cubit = ContinuousScannerCubit(
        service,
        draft: const ContinuousScannerState(
          scanMode: ScanMode.inward,
          productType: 'PANEL',
          dcrType: 'DCR',
          brand: 'Adani Solar',
          wattageOrCap: '540W',
        ),
      );
      addTearDown(cubit.close);

      await cubit.processBarcode('MS2611141A0610');
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.stagingItems.first['status'], 'AVAILABLE');
      expect(cubit.state.hasVerifyingItems, isFalse);
    });

    test('fromDraft handles unknown scan mode and malformed item entries', () {
      final restored = ContinuousScannerState.fromDraft(const {
        'mode': 'future_mode',
        'items': [
          'not-a-map',
          {'id': 'MS2611141A0610', 'serialNormalized': 'MS2611141A0610'},
        ],
      });
      expect(restored.scanMode, ScanMode.inward);
      expect(restored.stagingItems.length, 1);
      expect(restored.stagingItems.first['id'], 'MS2611141A0610');
    });
  });

  group('ContinuousScannerCubit format warning resolution', () {
    test('Rescan drops flagged scan and Keep anyway stages it with badge',
        () async {
      final cubit = ContinuousScannerCubit(
        _FakeSupabaseService(),
        draft: const ContinuousScannerState(
          scanMode: ScanMode.inward,
          productType: 'PANEL',
          dcrType: 'DCR',
          brand: 'Adani Solar',
          wattageOrCap: '540W',
        ),
      );
      addTearDown(cubit.close);

      await cubit.processBarcode('MS2611141A06');
      expect(cubit.state.stagingItems, isEmpty);
      expect(cubit.state.pendingFormatWarning, isNotNull);

      await cubit.resolvePendingFormatWarning(keep: false);
      expect(cubit.state.pendingFormatWarning, isNull);
      expect(cubit.state.stagingItems, isEmpty);

      await cubit.processBarcode('MS2611141A06');
      expect(cubit.state.pendingFormatWarning, isNotNull);

      await cubit.resolvePendingFormatWarning(keep: true);
      expect(cubit.state.pendingFormatWarning, isNull);
      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.stagingItems.first['serialNormalized'], 'MS2611141A06');
      expect(cubit.state.stagingItems.first['formatWarning'], 'Check format');
    });
  });

  group('Format warning UI', () {
    testWidgets('dialog fits narrow 320dp screen and returns user choice',
        (tester) async {
      tester.view.physicalSize = const Size(320 * 2.0, 640 * 2.0);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final warning = _validate(serial: 'MS2611141A06')!;
      bool? result;

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    result =
                        await SerialFormatWarningDialog.show(context, warning);
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Check barcode'), findsOneWidget);
      expect(find.text('MS2611141A06'), findsOneWidget);
      expect(find.text('12 chars'), findsOneWidget);
      expect(find.text('Rescan'), findsOneWidget);
      expect(find.text('Keep anyway'), findsOneWidget);

      await tester.tap(find.text('Keep anyway'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('StagingTrayList displays amber warning badge on kept item',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StagingTrayList(
              items: const [
                {
                  'id': 'MS2611141A06',
                  'rawSerial': 'MS2611141A06',
                  'serialNormalized': 'MS2611141A06',
                  'itemType': 'PANEL',
                  'brand': 'Adani Solar',
                  'wattageOrCapacity': '540W',
                  'dcrType': 'DCR',
                  'status': 'AVAILABLE',
                  'formatWarning': 'Check format',
                },
              ],
              onRemoveItem: (_) {},
              onClearAll: () {},
            ),
          ),
        ),
      );

      expect(find.text('MS2611141A06'), findsOneWidget);
      expect(find.text('Check format'), findsOneWidget);
    });
  });
}
