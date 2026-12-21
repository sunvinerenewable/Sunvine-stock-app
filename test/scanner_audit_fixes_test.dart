import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/party/state/party_cubit.dart';
import 'package:sunvine_scanner/features/party/state/party_state.dart';
import 'package:sunvine_scanner/features/scanner/camera_session.dart';
import 'package:sunvine_scanner/features/scanner/scanner_stock_fields.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

class _VirtualSupabaseService extends SupabaseService {
  _VirtualSupabaseService() : super(operatorId: 'virtual-op');

  bool failAddParty = false;
  int committedBatches = 0;

  @override
  bool get hasPendingSubmission => false;

  @override
  String normalizeSerial(String raw) =>
      raw.trim().toUpperCase().replaceAll(RegExp(r'[\s_-]'), '');

  @override
  Future<Map<String, dynamic>> checkSerialStatus(String rawSerial) async =>
      {'status': 'NOT_FOUND'};

  @override
  Future<void> saveDraft(Map<String, dynamic> draft) async {}

  @override
  Future<int> commitInwardBatch({
    required List<Map<String, dynamic>> items,
    required String supplierName,
    String? challanNo,
    String? vehicleNo,
    String? batchCode,
    String? remarks,
  }) async {
    committedBatches++;
    return items.length;
  }

  @override
  Future<void> ensureSupplierExists(String name) async {}

  @override
  Future<List<PartyModel>> getParties(String type) async => const [
        PartyModel(id: 'p1', name: 'Existing Supplier', type: 'SUPPLIER'),
      ];

  @override
  Future<PartyModel> addParty({
    required String name,
    required String type,
    String? phone,
    String? city,
  }) async {
    if (failAddParty) throw Exception('Network error');
    return PartyModel(id: 'p2', name: name, type: type);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<BrandModel> savedCatalog;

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

  setUp(() {
    final catalog = BrandService();
    savedCatalog = [
      ...catalog.brandsFor('PANEL'),
      ...catalog.brandsFor('INVERTER'),
    ];
    catalog.setCachedBrands(const [
      BrandModel(
        id: 'adani-1',
        name: 'Adani Solar',
        productType: 'PANEL',
        defaultCapacity: '545W',
        dcrWattages: ['540W', '545W'],
        nonDcrWattages: ['630W'],
        isActive: true,
      ),
      BrandModel(
        id: 'aps-1',
        name: 'APS',
        productType: 'PANEL',
        defaultCapacity: '545W',
        dcrWattages: ['545W', '600W'],
        nonDcrWattages: ['545W'],
        isActive: true,
      ),
    ]);
  });

  tearDown(() {
    BrandService().setCachedBrands(savedCatalog);
  });

  group('Format warning lock & PartyCubit resilience', () {
    test('pendingFormatWarning blocks concurrent scans until resolved',
        () async {
      final service = _VirtualSupabaseService();
      final cubit = ContinuousScannerCubit(service);
      addTearDown(cubit.close);

      cubit.setBrand('Adani Solar');
      cubit.setWattageOrCap('540W');

      await cubit.processBarcode('MS2699991A90');
      expect(cubit.state.pendingFormatWarning, isNotNull);
      expect(cubit.isLocked, isTrue);

      // A second scan while the warning is open must be ignored cleanly.
      await cubit.processBarcode('MS2699991A9009');
      expect(cubit.state.stagingItems, isEmpty);
      expect(cubit.state.pendingFormatWarning!.primarySerial, 'MS2699991A90');

      // Rescan unlocks the scanner so the next valid scan succeeds.
      await cubit.resolvePendingFormatWarning(keep: false);
      expect(cubit.isLocked, isFalse);
      await cubit.processBarcode('MS2699991A9009');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(cubit.state.stagingItems.length, 1);
      expect(
        cubit.state.stagingItems.first['serialNormalized'],
        'MS2699991A9009',
      );
    });

    test('PartyCubit.addParty keeps existing PartyLoaded list on error',
        () async {
      final service = _VirtualSupabaseService()..failAddParty = true;
      final cubit = PartyCubit(service);
      addTearDown(cubit.close);

      await cubit.loadParties('SUPPLIER');
      expect(cubit.state, isA<PartyLoaded>());

      final added = await cubit.addParty(name: 'New Co', type: 'SUPPLIER');
      expect(added, isNull);
      expect(cubit.state, isA<PartyLoaded>());
      expect(
        (cubit.state as PartyLoaded).parties.single.name,
        'Existing Supplier',
      );
    });

    test(
        'confirmAndSaveInwardBatch resets brand, wattage, and tray back to blank',
        () async {
      final service = _VirtualSupabaseService();
      final cubit = ContinuousScannerCubit(service);
      addTearDown(cubit.close);

      cubit.setBrand('Adani Solar');
      cubit.setWattageOrCap('540W');
      await cubit.processBarcode('MS2699991A9001');
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(cubit.state.hasInwardSpecification, isTrue);
      expect(cubit.state.stagingItems.length, 1);

      final saved = await cubit.confirmAndSaveInwardBatch(exportExcel: false);
      expect(saved, isTrue);
      expect(service.committedBatches, 1);
      expect(cubit.state.stagingItems, isEmpty);
      expect(cubit.state.brand, isEmpty);
      expect(cubit.state.wattageOrCap, isEmpty);
      expect(cubit.state.hasInwardSpecification, isFalse);
    });
  });

  group('Manual Brand & Watt Pick flow + post-save reset', () {
    testWidgets(
        'Inward form starts blank and picking a brand does not auto-select wattage',
        (tester) async {
      final service = _VirtualSupabaseService();
      final cubit = ContinuousScannerCubit(service);
      final supplier = TextEditingController();
      final challan = TextEditingController();
      final vehicle = TextEditingController();
      final suppliers = Future.value(<PartyModel>[]);
      addTearDown(() {
        supplier.dispose();
        challan.dispose();
        vehicle.dispose();
        cubit.close();
      });

      await tester.pumpWidget(
        RepositoryProvider<SupabaseService>.value(
          value: service,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BlocBuilder<ContinuousScannerCubit,
                    ContinuousScannerState>(
                  bloc: cubit,
                  builder: (context, state) => buildInwardConfig(
                    context: context,
                    state: state,
                    cubit: cubit,
                    onProductTypeChanged: () {},
                    supplierCtrl: supplier,
                    challanCtrl: challan,
                    vehicleCtrl: vehicle,
                    suppliersFuture: suppliers,
                    onSuppliersFutureChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Select brand'), findsOneWidget);
      expect(find.text('Select watt'), findsOneWidget);
      expect(find.text('545W'), findsNothing);

      cubit.setBrand('Adani Solar');
      await tester.pumpAndSettle();

      expect(cubit.state.brand, 'Adani Solar');
      expect(cubit.state.wattageOrCap, isEmpty);
      expect(find.text('Adani Solar'), findsOneWidget);
      expect(find.text('Select watt'), findsOneWidget);
      expect(find.textContaining('no longer valid'), findsNothing);
    });
  });

  group('Strict white-box camera guide filtering', () {
    const widgetSize = Size(400, 800);
    const previewSize = Size(720, 1280);
    final guideRect = Rect.fromCenter(
      center: Offset(widgetSize.width / 2, widgetSize.height * 0.40),
      width: widgetSize.width * 0.82,
      height: widgetSize.height * 0.28,
    );

    testWidgets(
        'onDetect ignores barcode touching the white box border across 5 frames',
        (tester) async {
      // guideRect y in [208, 432]; scale 0.625 maps y=336 to widget y=210 (within 8dp deflate).
      const edgeBarcode = Barcode(
        rawValue: 'MS2699991A9001',
        format: BarcodeFormat.code128,
        corners: [
          Offset(300, 336),
          Offset(420, 336),
          Offset(420, 500),
          Offset(300, 500),
        ],
      );
      final submitted = <String>[];
      final session = CameraSession(
        camera: MobileScannerController(autoStart: false),
        cameraOperation: AppLogger.operation(),
        diagnostics: false,
        isMounted: () => true,
        isDialogOpen: () => false,
        onSubmitBarcode: (serial) async => submitted.add(serial),
      );
      addTearDown(session.dispose);

      for (var i = 0; i < 5; i++) {
        await session.onDetect(
          const BarcodeCapture(barcodes: [edgeBarcode], size: previewSize),
          guideRect: guideRect,
          widgetSize: widgetSize,
        );
      }

      expect(submitted, isEmpty);
    });

    test('doesBarcodeTouchGuide ignores barcode 4dp outside the white box', () {
      // guideRect top is y=208; scale 0.625 maps y=326 -> widget y=203.75 (outside).
      const outsideBarcode = Barcode(
        rawValue: 'MS2699991A9002',
        format: BarcodeFormat.code128,
        corners: [
          Offset(300, 200),
          Offset(420, 200),
          Offset(420, 326),
          Offset(300, 326),
        ],
      );

      expect(
        doesBarcodeTouchGuide(
          barcode: outsideBarcode,
          guideRect: guideRect,
          widgetSize: widgetSize,
          previewSize: previewSize,
        ),
        isFalse,
      );
    });
  });
}
