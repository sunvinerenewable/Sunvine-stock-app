import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';
import 'package:sunvine_scanner/features/party/state/party_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/continuous_scanner_view.dart';

class MockSupabaseService extends SupabaseService {
  MockSupabaseService()
      : super(


          operatorId: 'test-op',
        );


  @override
  bool get hasPendingSubmission => false;

  @override
  String normalizeSerial(String raw) => raw.trim().toUpperCase();

  @override
  Future<Map<String, dynamic>> checkSerialStatus(String rawSerial) async =>
      {'status': 'NOT_FOUND'};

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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('sunvine/keyboard'),
            (call) async => false);
  });

  testWidgets('Continuous barcode gun scanning retains focus on manual text field after submit',
      (WidgetTester tester) async {
    final mockSupabase = MockSupabaseService();
    final cubit = ContinuousScannerCubit(mockSupabase);
    final partyCubit = PartyCubit(mockSupabase);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MultiBlocProvider(
            providers: [
              Provider<SupabaseService>.value(value: mockSupabase),
              BlocProvider<ContinuousScannerCubit>.value(value: cubit),
              BlocProvider<PartyCubit>.value(value: partyCubit),
            ],
            child: const ContinuousScannerView(active: true),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final inputFinder = find.byType(TextField);
    expect(inputFinder, findsWidgets);

    // The manual barcode field is the one with monospace font
    final manualFieldFinder = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Manual serial or Bluetooth Gun scan...',
    );
    expect(manualFieldFinder, findsOneWidget);

    // 1. Focus the manual input field
    await tester.tap(manualFieldFinder);
    await tester.pumpAndSettle();

    // 2. Simulate 1st scan from scanner gun (types serial + presses Enter)
    await tester.enterText(manualFieldFinder, 'PANEL_SERIAL_001');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pumpAndSettle();

    // Verify 1st item entered tray and text field is cleared
    expect(cubit.state.stagingItems.length, 1);
    expect(cubit.state.stagingItems.first['rawSerial'], 'PANEL_SERIAL_001');
    final textFieldAfterFirstScan = tester.widget<TextField>(manualFieldFinder);
    expect(textFieldAfterFirstScan.controller?.text, '');

    // Verify focus is STILL on manual text field (NO manual tap required!)
    expect(textFieldAfterFirstScan.focusNode?.hasPrimaryFocus, isTrue);

    // 3. Simulate 2nd scan from scanner gun immediately without any tap
    await tester.enterText(manualFieldFinder, 'PANEL_SERIAL_002');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pumpAndSettle();

    // Verify 2nd item also entered tray seamlessly
    expect(cubit.state.stagingItems.length, 2);
    expect(cubit.state.stagingItems.any((i) => i['rawSerial'] == 'PANEL_SERIAL_002'), isTrue);
    final textFieldAfterSecondScan = tester.widget<TextField>(manualFieldFinder);
    expect(textFieldAfterSecondScan.controller?.text, '');
    expect(textFieldAfterSecondScan.focusNode?.hasPrimaryFocus, isTrue);

    // 4. Simulate Bluetooth gun scanning space-separated Master Pallet QR code
    await tester.enterText(manualFieldFinder, 'MS2611181A0815 MS2611181A0865 MS2611181A1270');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pumpAndSettle();

    // Verify all 3 serials from gun scan unpacked into individual items in the tray
    expect(cubit.state.stagingItems.length, 5);
    expect(cubit.state.stagingItems.any((i) => i['rawSerial'] == 'MS2611181A0815'), isTrue);
    expect(cubit.state.stagingItems.any((i) => i['rawSerial'] == 'MS2611181A0865'), isTrue);
    expect(cubit.state.stagingItems.any((i) => i['rawSerial'] == 'MS2611181A1270'), isTrue);

    cubit.close();
    partyCubit.close();
  });
}
