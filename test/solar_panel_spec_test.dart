import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/features/scanner/scanner_stock_fields.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

class MockSupabaseService extends SupabaseService {
  MockSupabaseService() : super(operatorId: 'test-op');

  @override
  bool get hasPendingSubmission => false;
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
            const MethodChannel('xyz.luan/audioplayers'), (call) async => null);

    // Simulate database brands loaded from Supabase migration 021
    BrandService().setCachedBrands([
      const BrandModel(
        id: '1',
        name: 'Adani Solar',
        productType: 'PANEL',
        defaultCapacity: '545W',
        dcrWattages: ['535W', '540W', '545W', '550W', '620W', '625W', '630W'],
        nonDcrWattages: ['620W', '625W', '630W'],
      ),
      const BrandModel(
        id: '2',
        name: 'Waaree',
        productType: 'PANEL',
        defaultCapacity: '540W',
        dcrWattages: [
          '535W',
          '540W',
          '545W',
          '580W',
          '585W',
          '610W',
          '615W',
          '620W'
        ],
        nonDcrWattages: ['580W', '585W', '610W', '615W', '620W'],
      ),
      const BrandModel(
        id: '3',
        name: 'APS',
        productType: 'PANEL',
        defaultCapacity: '550W',
        dcrWattages: ['550W', '600W'],
        nonDcrWattages: ['600W'],
      ),
      const BrandModel(
        id: '4',
        name: 'Rayzon Solar',
        productType: 'PANEL',
        defaultCapacity: '545W',
        dcrWattages: ['545W', '550W'],
        nonDcrWattages: [],
      ),
      const BrandModel(
        id: '5',
        name: 'Avaada',
        productType: 'PANEL',
        defaultCapacity: '720W',
        dcrWattages: [],
        nonDcrWattages: ['720W'],
      ),
      const BrandModel(
        id: 'future-panel',
        name: 'Future Solar',
        defaultCapacity: '700W',
        dcrWattages: ['700W', '710W'],
        nonDcrWattages: ['710W', '730W'],
      ),
      const BrandModel(
        id: 'future-inverter',
        name: 'Future Inverter',
        productType: 'INVERTER',
        defaultCapacity: '7.2kW',
        nonDcrWattages: ['7.2kW', '9.3kW'],
      ),
    ]);
  });

  BrandModel panel(String name) =>
      BrandService().getBrandByName(name, productType: 'PANEL')!;

  group('Panel catalog matrix', () {
    test('Adani Solar rules', () {
      final spec = panel('Adani Solar');
      expect(spec.name, contains('Adani'));
      expect(spec.allWattages,
          ['535W', '540W', '545W', '550W', '620W', '625W', '630W']);

      // 535-550W are Compulsory DCR
      for (final w in ['535W', '540W', '545W', '550W']) {
        expect(spec.isCompulsoryDcr(w), isTrue);
        expect(spec.isCompulsoryNonDcr(w), isFalse);
      }

      // 620-630W allow both DCR & Non-DCR
      for (final w in ['620W', '625W', '630W']) {
        expect(spec.allowsBoth(w), isTrue);
      }
    });

    test('Waaree rules', () {
      final spec = panel('Waaree');
      expect(spec.name, contains('Waaree'));

      // 535-545W are Compulsory DCR
      for (final w in ['535W', '540W', '545W']) {
        expect(spec.isCompulsoryDcr(w), isTrue);
        expect(spec.isCompulsoryNonDcr(w), isFalse);
      }

      // 580-620W allow both DCR & Non-DCR
      for (final w in ['580W', '585W', '610W', '615W', '620W']) {
        expect(spec.allowsBoth(w), isTrue);
      }
    });

    test('APS rules', () {
      final spec = panel('APS');
      expect(spec.isCompulsoryDcr('550W'), isTrue);
      expect(spec.allowsBoth('600W'), isTrue);
    });

    test('Rayzon rules', () {
      final spec = panel('Rayzon Solar');
      expect(spec.isCompulsoryDcr('545W'), isTrue);
      expect(spec.isCompulsoryDcr('550W'), isTrue);
    });

    test('Avaada rules', () {
      final spec = panel('Avaada');
      expect(spec.isCompulsoryNonDcr('720W'), isTrue);
    });

    test('catalog lookup requires an exact brand and matching product', () {
      expect(
          BrandService().getBrandByName('Adani', productType: 'PANEL'), isNull);
      expect(
          BrandService().getBrandByName('Adani Solar', productType: 'INVERTER'),
          isNull);
    });
  });

  group('ContinuousScannerCubit Brand & Wattage Auto-Locking', () {
    late ContinuousScannerCubit cubit;

    setUp(() {
      cubit = ContinuousScannerCubit(MockSupabaseService());
    });

    tearDown(() {
      cubit.close();
    });

    test(
        'Selecting Adani Solar leaves wattage empty until chosen, then locks DCR Pallet',
        () {
      cubit.setBrand('Adani Solar');
      expect(cubit.state.brand, 'Adani Solar');
      expect(cubit.state.wattageOrCap, isEmpty);

      cubit.setWattageOrCap('545W');
      expect(cubit.state.wattageOrCap, '545W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.dcrType, 'DCR');

      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet);
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.wattageOrCap, '545W');

      // Changing to 630W (allows both) keeps DCR Pallet
      cubit.setWattageOrCap('630W');
      expect(cubit.state.wattageOrCap, '630W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);

      // User switches to Non-DCR for 630W
      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet);
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(cubit.state.dcrType, 'NON_DCR');

      // User changes wattage back to 540W (compulsory DCR) -> snaps back to DCR Pallet
      cubit.setWattageOrCap('540W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.dcrType, 'DCR');
    });

    test('Selecting Avaada requires manual wattage, then locks to Non-DCR Pallet', () {
      cubit.setBrand('Avaada');
      expect(cubit.state.brand, 'Avaada');
      expect(cubit.state.wattageOrCap, isEmpty);

      cubit.setWattageOrCap('720W');
      expect(cubit.state.wattageOrCap, '720W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(cubit.state.dcrType, 'NON_DCR');
    });

    test('Forbidden pallet changes preserve both the pallet and wattage', () {
      cubit.setBrand('Rayzon Solar');
      cubit.setWattageOrCap('545W');
      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet);
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.wattageOrCap, '545W');
      cubit.setWattageOrCap('720W');
      expect(cubit.state.wattageOrCap, '545W');
      cubit.setBrand('Avaada');
      cubit.setWattageOrCap('720W');
      cubit.setInwardSubBatch(InwardSubBatch.dcrPallet);
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(cubit.state.wattageOrCap, '720W');
    });

    testWidgets('Waaree allows both DCR and Non-DCR on TOPCon wattages',
        (tester) async {
      cubit.setBrand('Waaree');
      cubit.setWattageOrCap('540W');
      final supplier = TextEditingController();
      final challan = TextEditingController();
      final vehicle = TextEditingController();
      final suppliers = Future.value(<PartyModel>[]);
      addTearDown(() {
        supplier.dispose();
        challan.dispose();
        vehicle.dispose();
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BlocBuilder<ContinuousScannerCubit, ContinuousScannerState>(
            bloc: cubit,
            builder: (context, state) => buildInwardConfig(
              context: context,
              state: state,
              cubit: cubit,
              supplierCtrl: supplier,
              challanCtrl: challan,
              vehicleCtrl: vehicle,
              onProductTypeChanged: () {},
              suppliersFuture: suppliers,
              onSuppliersFutureChanged: (_) {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('DCR Pallet'), findsOneWidget);
      expect(find.text('Non-DCR Pallet'), findsOneWidget);

      // A DCR-only wattage must retain its classification and wattage.
      await tester.tap(find.text('Non-DCR Pallet'));
      await tester.pumpAndSettle();
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.wattageOrCap, '540W');

      await tester.tap(find.text('540W'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('580W'));
      await tester.pumpAndSettle();
      expect(cubit.state.wattageOrCap, '580W');

      // Both categories are enabled for the selected dual-eligible wattage.
      await tester.tap(find.text('Non-DCR Pallet'));
      await tester.pumpAndSettle();
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(cubit.state.wattageOrCap, '580W');

      // Tap DCR Pallet -> switches back to DCR Pallet
      await tester.tap(find.text('DCR Pallet'));
      await tester.pumpAndSettle();
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.wattageOrCap, '580W');
    });

    test(
        'Selecting Waaree auto-selects default 540W and locks to DCR, 580W allows both',
        () {
      cubit.setBrand('Waaree');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);

      // 580W allows both DCR and Non-DCR
      cubit.setWattageOrCap('580W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.dcrType, 'DCR');

      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet);
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(cubit.state.dcrType, 'NON_DCR');

      // 535W is locked DCR
      cubit.setWattageOrCap('535W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.dcrType, 'DCR');
    });

    test('New catalog brands use the same rules without brand-specific code', () {
      cubit.setBrand('Future Solar');
      expect(cubit.state.wattageOrCap, isEmpty);
      cubit.setWattageOrCap('700W');
      expect(cubit.state.wattageOrCap, '700W');
      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet);
      expect(cubit.state.dcrType, 'DCR');
      expect(cubit.state.wattageOrCap, '700W');

      cubit.setWattageOrCap('710W');
      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet);
      expect(cubit.state.dcrType, 'NON_DCR');
      expect(cubit.state.wattageOrCap, '710W');

      cubit.setWattageOrCap('730W');
      cubit.setInwardSubBatch(InwardSubBatch.dcrPallet);
      expect(cubit.state.dcrType, 'NON_DCR');
      expect(cubit.state.wattageOrCap, '730W');
      expect(cubit.state.hasInwardSpecification, isTrue);
    });

    test('New inverter capacities and product switches use catalog data', () {
      cubit.setBrand('Future Solar');
      cubit.setInwardSubBatch(InwardSubBatch.inverter);
      expect(cubit.state.brand, isEmpty);
      expect(cubit.state.wattageOrCap, isEmpty);
      cubit.setBrand('Future Inverter');
      expect(cubit.state.wattageOrCap, isEmpty);
      cubit.setWattageOrCap('9.3kW');
      expect(cubit.state.inwardWatts, 9300);
      expect(cubit.state.hasInwardSpecification, isTrue);
      cubit.setInwardSubBatch(InwardSubBatch.dcrPallet);
      expect(cubit.state.productType, 'PANEL');
      expect(cubit.state.brand, isEmpty);
      expect(cubit.state.wattageOrCap, isEmpty);
    });

    test('Empty draft clears brand and wattage back to unselected', () {
      final restored = ContinuousScannerState.fromDraft(const {
        'mode': 'inward',
        'batch': 'nonDcrPallet',
        'brand': 'APS',
        'capacity': '545W',
        'items': [],
      });
      expect(restored.brand, isEmpty);
      expect(restored.wattageOrCap, isEmpty);
    });

    test('Catalog refresh invalidates a draft without changing its serials', () {
      final catalog = BrandService();
      final savedCatalog = [
        ...catalog.brandsFor('PANEL'),
        ...catalog.brandsFor('INVERTER'),
      ];
      addTearDown(() => catalog.setCachedBrands(savedCatalog));
      const draft = ContinuousScannerState(
        brand: 'Future Solar',
        wattageOrCap: '710W',
        stagingItems: [
          {'id': 'fixture', 'rawSerial': '00AbC', 'status': 'VERIFIED'},
        ],
      );
      expect(draft.hasInwardSpecification, isTrue);

      catalog.setCachedBrands([
        ...savedCatalog.where((brand) => brand.name != 'Future Solar'),
        const BrandModel(
          id: 'future-panel',
          name: 'Future Solar',
          defaultCapacity: '700W',
          dcrWattages: ['700W'],
          nonDcrWattages: ['710W', '730W', '740W'],
        ),
      ]);
      expect(draft.hasInwardSpecification, isFalse);
      expect(draft.wattageOrCap, '710W');
      expect(draft.stagingItems.single['rawSerial'], '00AbC');
      expect(catalog.brandsFor('PANEL').firstWhere(
          (brand) => brand.name == 'Future Solar').allWattages, contains('740W'));

      final corrected = draft.copyWith(
        inwardSubBatch: InwardSubBatch.nonDcrPallet,
        dcrType: 'NON_DCR',
      );
      expect(corrected.hasInwardSpecification, isTrue);
      expect(corrected.stagingItems, draft.stagingItems);

      catalog.setCachedBrands(
          savedCatalog.where((brand) => brand.name != 'Future Solar').toList());
      expect(corrected.hasInwardSpecification, isFalse);
      expect(corrected.stagingItems.single['rawSerial'], '00AbC');
    });

    test('BrandService.brandsFor includes BOTH productType for both PANEL and INVERTER', () {
      final catalog = BrandService();
      final previous = [...catalog.brandsFor('PANEL'), ...catalog.brandsFor('INVERTER')];
      const dualBrand = BrandModel(
        id: 'dual-1',
        name: 'Dual Brand Solar',
        productType: 'BOTH',
        dcrWattages: ['550W'],
        nonDcrWattages: ['5kW'],
        isActive: true,
      );
      catalog.setCachedBrands([...previous, dualBrand]);
      addTearDown(() => catalog.setCachedBrands(previous));

      expect(catalog.brandsFor('PANEL').any((b) => b.name == 'Dual Brand Solar'), isTrue);
      expect(catalog.brandsFor('INVERTER').any((b) => b.name == 'Dual Brand Solar'), isTrue);
    });

    test('Switching inward sub-batch keeps staging items itemType and dcrType in sync', () async {
      final mock = MockSupabaseService();
      final cubit = ContinuousScannerCubit(mock);
      cubit.setBrand('Waaree');
      cubit.setWattageOrCap('540W');

      await cubit.processBarcode('WS10269078663560');
      expect(cubit.state.stagingItems.length, 1);
      expect(cubit.state.stagingItems.first['itemType'], 'PANEL');
      expect(cubit.state.stagingItems.first['dcrType'], 'DCR');

      // Switch to Inverter sub-batch: items in tray sync to INVERTER
      cubit.setInwardSubBatch(InwardSubBatch.inverter);
      expect(cubit.state.inwardSubBatch, InwardSubBatch.inverter);
      expect(cubit.state.stagingItems.first['itemType'], 'INVERTER');
      expect(cubit.state.stagingItems.first['dcrType'], 'NON_DCR');
      expect(cubit.state.inverterCount, 1);
      expect(cubit.state.panelCount, 0);
    });

    test('Inverter decimal capacity parses correctly to wattageWp without 10x error', () async {
      final catalog = BrandService();
      const invBrand = BrandModel(
        id: 'vsole-1',
        name: 'Vsole',
        productType: 'INVERTER',
        defaultCapacity: '3.3kW',
        nonDcrWattages: ['3.3kW', '5kW'],
        isActive: true,
      );
      catalog.setCachedBrands([invBrand]);

      final mock = MockSupabaseService();
      final cubit = ContinuousScannerCubit(mock);
      cubit.setInwardSubBatch(InwardSubBatch.inverter);
      cubit.setBrand('Vsole');
      cubit.setWattageOrCap('3.3kW');

      await cubit.processBarcode('VSOLE_INV_01');
      expect(cubit.state.stagingItems.length, 1);
      final item = cubit.state.stagingItems.first;
      expect(item['wattageWp'], 3300);
      expect(item['itemType'], 'INVERTER');
    });
  });
}
