import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/features/scanner/camera_session.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/camera_scan_page.dart';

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
            const MethodChannel('dev.steenbakker.mobile_scanner/scanner/method'),
            (call) async => null);
  });

  testWidgets('CameraScanPage UI has NO Pause/Resume button and displays Manual and Done filling width',
      (WidgetTester tester) async {
    // Test on narrow 320dp screen width with large text scale
    tester.view.physicalSize = const Size(320 * 2.0, 640 * 2.0);
    tester.view.devicePixelRatio = 2.0;

    final mockSupabase = MockSupabaseService();
    final cubit = ContinuousScannerCubit(mockSupabase);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.3), // Large text scale
          ),
          child: BlocProvider<ContinuousScannerCubit>.value(
            value: cubit,
            child: const CameraScanPage(),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
    final window = scanner.scanWindow!;
    expect(window.width, closeTo(window.height, 0.001));
    expect(window.height, greaterThan(640 * 0.28));
    expect(scanner.controller!.cameraResolution, isNull);

    // 1. Verify Pause and Resume buttons DO NOT EXIST anywhere
    expect(find.text('Pause'), findsNothing);
    expect(find.text('Resume'), findsNothing);
    expect(find.text('Paused (Idle timeout)'), findsNothing);
    expect(find.text('Scanner Paused'), findsNothing);

    // 2. Verify Manual and Done buttons exist and are visible
    expect(find.text('Manual'), findsOneWidget);
    expect(find.textContaining('Done'), findsOneWidget);

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      cubit.close();
    });
  });

  testWidgets('Leaving camera idle for 90 seconds does not pause or show paused overlay',
      (WidgetTester tester) async {
    final mockSupabase = MockSupabaseService();
    final cubit = ContinuousScannerCubit(mockSupabase);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<ContinuousScannerCubit>.value(
          value: cubit,
          child: const CameraScanPage(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Advance clock by 90 seconds (past old 60s idle timeout)
    await tester.pump(const Duration(seconds: 90));

    // Confirm NO pause overlay or resume button appears
    expect(find.text('Resume'), findsNothing);
    expect(find.text('Paused (Idle timeout)'), findsNothing);
    expect(find.text('Manual'), findsOneWidget);
    expect(find.textContaining('Done'), findsOneWidget);

    cubit.close();
  });

  testWidgets('Opening and canceling Manual dialog keeps tray unchanged and restores view without restarting camera',
      (WidgetTester tester) async {
    final mockSupabase = MockSupabaseService();
    final cubit = ContinuousScannerCubit(mockSupabase);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<ContinuousScannerCubit>.value(
          value: cubit,
          child: const CameraScanPage(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Tap Manual button to open dialog
    await tester.tap(find.text('Manual'));
    await tester.pumpAndSettle();

    // Verify dialog is open
    expect(find.text('Manual Entry'), findsOneWidget);
    expect(find.text('Add Serial'), findsOneWidget);

    // Tap Cancel
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Verify dialog is closed and tray remains 0 items
    expect(find.text('Manual Entry'), findsNothing);
    expect(cubit.state.stagingItems.isEmpty, true);
    expect(find.text('Manual'), findsOneWidget);

    cubit.close();
  });

  testWidgets('App lifecycle background and resume does not require Resume tap',
      (WidgetTester tester) async {
    final mockSupabase = MockSupabaseService();
    final cubit = ContinuousScannerCubit(mockSupabase);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<ContinuousScannerCubit>.value(
          value: cubit,
          child: const CameraScanPage(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Background the app
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    // Reopen / resume foreground
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    // Verify that camera view is ready and no Resume button is required
    expect(find.text('Resume'), findsNothing);
    expect(find.text('Manual'), findsOneWidget);
    expect(find.textContaining('Done'), findsOneWidget);

    cubit.close();
  });

  group('Camera scan guide box filtering', () {
    const widgetSize = Size(400, 800);
    const previewSize = Size(720, 1280);
    final guideRect = Rect.fromCenter(
      center: Offset(widgetSize.width / 2, widgetSize.height * 0.40),
      width: widgetSize.width * 0.82,
      height: widgetSize.height * 0.28,
    );

    testWidgets('rapid intake waits for the aim to move off a held label',
        (tester) async {
      const first = Barcode(
        rawValue: '000-A',
        corners: [Offset(360, 512)],
      );
      const second = Barcode(
        rawValue: '000-B',
        corners: [Offset(440, 512)],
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

      Future<void> detect(List<Barcode> labels) => session.onDetect(
            BarcodeCapture(barcodes: labels, size: previewSize),
            guideRect: guideRect,
            widgetSize: widgetSize,
          );

      await detect([first]);
      await detect([second]);
      expect(submitted, ['000-A']);

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 240));
      });
      await detect([second, first]);
      expect(submitted, ['000-A']);
      await detect([second]);
      expect(submitted, ['000-A', '000-B']);
    });

    test('accepts barcode centered inside guide rect', () {
      const insideBarcode = Barcode(
        rawValue: 'SN-INSIDE-123',
        corners: [
          Offset(340, 492),
          Offset(380, 492),
          Offset(380, 532),
          Offset(340, 532),
        ],
      );

      final inGuide = isBarcodeInGuide(
        barcode: insideBarcode,
        guideRect: guideRect,
        widgetSize: widgetSize,
        previewSize: previewSize,
      );
      expect(inGuide, isTrue);
    });

    test('rejects barcode positioned outside guide rect (below guide box)', () {
      const outsideBarcode = Barcode(
        rawValue: 'SN-OUTSIDE-BELOW',
        corners: [
          Offset(340, 1100),
          Offset(380, 1100),
          Offset(380, 1140),
          Offset(340, 1140),
        ],
      );

      final inGuide = isBarcodeInGuide(
        barcode: outsideBarcode,
        guideRect: guideRect,
        widgetSize: widgetSize,
        previewSize: previewSize,
      );
      expect(inGuide, isFalse);
    });

    test('rejects barcode positioned outside guide rect (above guide box)', () {
      const outsideBarcode = Barcode(
        rawValue: 'SN-OUTSIDE-ABOVE',
        corners: [
          Offset(340, 60),
          Offset(380, 60),
          Offset(380, 100),
          Offset(340, 100),
        ],
      );

      final inGuide = isBarcodeInGuide(
        barcode: outsideBarcode,
        guideRect: guideRect,
        widgetSize: widgetSize,
        previewSize: previewSize,
      );
      expect(inGuide, isFalse);
    });
  });
}
