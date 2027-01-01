import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/returns/return_scanner_page.dart';

InventoryItemModel _makeItem({
  required String serial,
  required String brand,
  String wattage = '710W',
  String itemType = 'PANEL',
  String dcrType = 'NON_DCR',
  String status = 'DISPATCHED',
  String? outwardParty = 'Sun Solar Traders',
  String? outwardDate = '2026-12-20',
  String? outwardChallan = 'CH-101',
}) =>
    InventoryItemModel(
      serialNormalized: serial.toUpperCase(),
      serialRaw: serial,
      itemType: itemType,
      brand: brand,
      wattageOrCapacity: wattage,
      wattageWp: 710,
      dcrType: dcrType,
      status: status,
      inwardDate: '2026-12-01',
      outwardParty: outwardParty,
      outwardDate: outwardDate,
      outwardChallan: outwardChallan,
    );

void main() {
  Widget wrap(Widget child) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: child,
      );

  testWidgets('auto-populates item details and rejects invalid status',
      (tester) async {
    final stock = <String, List<InventoryItemModel>>{
      'SN001': [_makeItem(serial: 'SN001', brand: 'Avaada')],
      'SN002': [
        _makeItem(serial: 'SN002', brand: 'Waaree', status: 'AVAILABLE'),
      ],
    };

    await tester.pumpWidget(
      wrap(
        ReturnScannerPage(
          lookupCandidates: (raw) async => stock[raw] ?? const [],
          submitBatch: ({required items, disposition, remarks}) async =>
              (count: items.length, status: 'QUARANTINED'),
        ),
      ),
    );

    final serialField = find.byType(TextField).first;
    await tester.enterText(serialField, 'SN001');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();

    expect(find.text('SN001'), findsOneWidget);
    expect(find.text('Avaada · 710W · Non-DCR'), findsOneWidget);
    expect(
      find.text('From: Sun Solar Traders · 2026-12-20 · CH: CH-101'),
      findsOneWidget,
    );

    // Wrong status serial is rejected and not added.
    await tester.enterText(serialField, 'SN002');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();

    expect(find.text('Scanned (1)'), findsOneWidget);
    expect(find.text('SN002'), findsNothing);
  });

  testWidgets('opens brand picker for ambiguous serials and submits remarks',
      (tester) async {
    List<InventoryItemModel>? submittedItems;
    String? submittedDisposition;
    String? submittedRemarks;

    await tester.pumpWidget(
      wrap(
        ReturnScannerPage(
          lookupCandidates: (raw) async {
            if (raw == 'DUP001') {
              return [
                _makeItem(
                  serial: 'DUP001',
                  brand: 'Waaree',
                  outwardParty: 'Alpha Energy',
                ),
                _makeItem(
                  serial: 'DUP001',
                  brand: 'Adani Solar',
                  outwardParty: 'Beta Solar',
                ),
              ];
            }
            return const [];
          },
          submitBatch: ({required items, disposition, remarks}) async {
            submittedItems = items;
            submittedDisposition = disposition;
            submittedRemarks = remarks;
            return (count: items.length, status: 'QUARANTINED');
          },
        ),
      ),
    );

    final serialField = find.byType(TextField).first;
    await tester.enterText(serialField, 'DUP001');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Multiple brands found'), findsOneWidget);
    await tester.tap(find.text('Adani Solar · 710W'));
    await tester.pumpAndSettle();

    expect(find.text('Adani Solar · 710W · Non-DCR'), findsOneWidget);

    final remarksField = find.byType(TextField).at(1);
    await tester.enterText(remarksField, 'Customer returned damaged carton');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receive Return (1)'));
    await tester.pumpAndSettle();

    expect(submittedItems, hasLength(1));
    expect(submittedItems!.single.brand, 'Adani Solar');
    expect(submittedDisposition, isNull);
    expect(submittedRemarks, 'Customer returned damaged carton');
  });

  testWidgets('shows exact backend conflict error and preserves tray',
      (tester) async {
    await tester.pumpWidget(
      wrap(
        ReturnScannerPage(
          lookupCandidates: (raw) async => [
            _makeItem(serial: raw, brand: 'Waaree'),
          ],
          submitBatch: ({required items, disposition, remarks}) async {
            throw const ScopedStockException(
              'Serial SN009 (Waaree) is not in DISPATCHED status',
            );
          },
        ),
      ),
    );

    final serialField = find.byType(TextField).first;
    await tester.enterText(serialField, 'SN009');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Receive Return (1)'));
    await tester.pumpAndSettle();

    expect(
      find.text('Serial SN009 (Waaree) is not in DISPATCHED status'),
      findsWidgets,
    );
    expect(find.text('Scanned (1)'), findsOneWidget);
  });

  testWidgets('Damaged tab accepts AVAILABLE inwarded stock without outward',
      (tester) async {
    List<InventoryItemModel>? submittedItems;
    String? submittedDisposition;

    await tester.pumpWidget(
      wrap(
        ReturnScannerPage(
          lookupCandidates: (raw) async => [
            _makeItem(
              serial: raw,
              brand: 'Avaada',
              status: 'AVAILABLE',
              outwardParty: null,
              outwardDate: null,
              outwardChallan: null,
            ),
          ],
          submitBatch: ({required items, disposition, remarks}) async {
            submittedItems = items;
            submittedDisposition = disposition;
            return (count: items.length, status: 'DAMAGED');
          },
        ),
      ),
    );

    await tester.tap(find.text('Damaged'));
    await tester.pumpAndSettle();

    final serialField = find.byType(TextField).first;
    await tester.enterText(serialField, 'AVGB-DMG-01');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.text('AVGB-DMG-01'), findsOneWidget);
    await tester.tap(find.text('Mark Damaged (1)'));
    await tester.pumpAndSettle();

    expect(submittedItems, hasLength(1));
    expect(submittedItems!.single.status, 'AVAILABLE');
    expect(submittedDisposition, 'DAMAGED');
  });

  testWidgets('Pass tab is removed and Receive shows clear status messages',
      (tester) async {
    await tester.pumpWidget(
      wrap(
        ReturnScannerPage(
          lookupCandidates: (raw) async {
            if (raw == 'MISS') return const [];
            if (raw == 'INW') {
              return [
                _makeItem(serial: 'INW', brand: 'Avaada', status: 'AVAILABLE'),
              ];
            }
            if (raw == 'DMG') {
              return [
                _makeItem(serial: 'DMG', brand: 'Avaada', status: 'DAMAGED'),
              ];
            }
            return const [];
          },
          submitBatch: ({required items, disposition, remarks}) async =>
              (count: items.length, status: 'AVAILABLE'),
        ),
      ),
    );

    expect(find.text('Receive'), findsOneWidget);
    expect(find.text('Damaged'), findsOneWidget);
    expect(find.text('Pass'), findsNothing);

    final serialField = find.byType(TextField).first;

    await tester.enterText(serialField, 'MISS');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.text('MISS is not in stock yet.'), findsOneWidget);

    await tester.enterText(serialField, 'INW');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'INW (Avaada) is already in warehouse — cannot return before outward.',
      ),
      findsOneWidget,
    );

    await tester.enterText(serialField, 'DMG');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(
      find.text('DMG (Avaada) is marked DAMAGED — cannot return.'),
      findsOneWidget,
    );
    expect(find.text('Scanned (0)'), findsOneWidget);
  });
}
