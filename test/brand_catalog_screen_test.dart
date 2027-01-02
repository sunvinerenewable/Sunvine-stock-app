import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/features/admin_stock/brand_catalog_screen.dart';

void main() {
  test('formatCatalogCapacity auto-formats panels and inverters', () {
    expect(BrandService.formatCatalogCapacity('590', 'PANEL'), '590W');
    expect(BrandService.formatCatalogCapacity('590w', 'PANEL'), '590W');
    expect(BrandService.formatCatalogCapacity('710 Wp', 'PANEL'), '710W');
    expect(BrandService.formatCatalogCapacity('15', 'INVERTER'), '15kW');
    expect(BrandService.formatCatalogCapacity('2.2', 'INVERTER'), '2.2kW');
    expect(BrandService.formatCatalogCapacity('80kw', 'INVERTER'), '80kW');
    expect(BrandService.formatCatalogCapacity('', 'PANEL'), isNull);
    expect(BrandService.formatCatalogCapacity('abc', 'PANEL'), isNull);
    expect(BrandService.formatCatalogCapacity('0', 'PANEL'), isNull);
  });

  testWidgets('switches Panels/Inverters tabs, searches, and confirms chip removal',
      (tester) async {
    String? savedName;
    List<String>? savedDcr;
    final sample = [
      const BrandModel(
        id: '1',
        name: 'Waaree',
        productType: 'PANEL',
        defaultCapacity: '545W',
        dcrWattages: ['545W', '590W'],
        nonDcrWattages: ['590W', '710W'],
        isActive: true,
      ),
      const BrandModel(
        id: '2',
        name: 'Vsole',
        productType: 'INVERTER',
        defaultCapacity: '2.2kW',
        dcrWattages: [],
        nonDcrWattages: ['2.2kW', '80kW'],
        isActive: true,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: BrandCatalogScreen(
          loadBrands: () async => sample,
          onUpsertBrand: ({
            required name,
            required productType,
            required dcrWattages,
            required nonDcrWattages,
            defaultCapacity,
            isActive = true,
          }) async {
            savedName = name;
            savedDcr = dcrWattages;
          },
          onSetBrandActive: ({required name, required isActive}) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Waaree'), findsOneWidget);
    expect(find.text('Vsole'), findsNothing);

    await tester.tap(find.text('Inverters'));
    await tester.pumpAndSettle();
    expect(find.text('Vsole'), findsOneWidget);
    expect(find.text('80kW'), findsOneWidget);

    await tester.tap(find.text('Panels'));
    await tester.pumpAndSettle();

    // Tap delete icon on the first InputChip (Waaree DCR 545W)
    final firstDelete = find.descendant(
      of: find.byType(InputChip).first,
      matching: find.byIcon(Icons.close),
    );
    await tester.tap(firstDelete);
    await tester.pumpAndSettle();

    expect(find.text('Remove Capacity?'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(savedName, 'Waaree');
    expect(savedDcr, ['590W']);
  });

  testWidgets('opening and cancelling Add Brand dialog does not crash',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: BrandCatalogScreen(
          loadBrands: () async => const [],
          onUpsertBrand: ({
            required name,
            required productType,
            required dcrWattages,
            required nonDcrWattages,
            defaultCapacity,
            isActive = true,
          }) async {},
          onSetBrandActive: ({required name, required isActive}) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Brand'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'Luminous');
    await tester.enterText(find.byType(TextField).at(2), '590');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Add New Brand'), findsNothing);
  });
}
