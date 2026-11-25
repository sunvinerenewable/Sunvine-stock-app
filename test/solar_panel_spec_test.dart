import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:sunvine_scanner/app/theme.dart';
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
        dcrWattages: ['535W', '540W', '545W'],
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

      // 535-545W are DCR
      for (final w in ['535W', '540W', '545W']) {
        expect(spec.isCompulsoryDcr(w), isTrue);
      }

      // 580-620W are Compulsory Non-DCR (TOPCon)
      for (final w in ['580W', '585W', '610W', '615W', '620W']) {
        expect(spec.isCompulsoryNonDcr(w), isTrue);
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
        'Selecting Adani Solar auto-selects default 545W and locks to DCR Pallet',
        () {
      cubit.setBrand('Adani Solar');
      expect(cubit.state.brand, 'Adani Solar');
      expect(cubit.state.wattageOrCap, '545W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.dcrType, 'DCR');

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

    test('Selecting Avaada auto-selects 720W and locks to Non-DCR Pallet', () {
      cubit.setBrand('Avaada');
      expect(cubit.state.brand, 'Avaada');
      expect(cubit.state.wattageOrCap, '720W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(cubit.state.dcrType, 'NON_DCR');
    });

    test('Forbidden pallet changes preserve both the pallet and wattage', () {
      cubit.setBrand('Rayzon Solar');
      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet);
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.wattageOrCap, '545W');
      cubit.setWattageOrCap('720W');
      expect(cubit.state.wattageOrCap, '545W');
      cubit.setBrand('Avaada');
      cubit.setInwardSubBatch(InwardSubBatch.dcrPallet);
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(cubit.state.wattageOrCap, '720W');
    });

    testWidgets('Waaree watt picker switches the pallet and disables DCR',
        (tester) async {
      cubit.setBrand('Waaree');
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
      await tester.tap(find.text('540W'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('580W'));
      await tester.pumpAndSettle();
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(tester.widget<Text>(find.text('DCR Pallet')).style?.color,
          AppTheme.textMuted);
      await tester.tap(find.text('DCR Pallet'));
      await tester.pumpAndSettle();
      expect(cubit.state.wattageOrCap, '580W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);

      cubit.setBrand('APS');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text('Non-DCR Pallet')).style?.color,
          AppTheme.textMuted);
      expect(find.text('Refresh brand catalog'), findsNothing);
      await tester.tap(find.text('550W'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('600W'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text('Non-DCR Pallet')).style?.color,
          AppTheme.textDark);
    });

    test('Selecting Waaree with 580W snaps to Non-DCR, 540W snaps to DCR', () {
      cubit.setBrand('Waaree');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);

      cubit.setWattageOrCap('580W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.nonDcrPallet);
      expect(cubit.state.dcrType, 'NON_DCR');

      cubit.setWattageOrCap('535W');
      expect(cubit.state.inwardSubBatch, InwardSubBatch.dcrPallet);
      expect(cubit.state.dcrType, 'DCR');
    });
  });
}
