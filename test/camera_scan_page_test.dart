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
import 'package:sunvine_scanner/features/scanner/native_camera_preview.dart';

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
            const MethodChannel('xyz.luan/audioplayers'), (call) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel(
                'dev.steenbakker.mobile_scanner/scanner/method'),
            (call) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel(
                'dev.steenbakker.mobile_scanner/scanner/event'),
            (call) async => null);
  });

  setUp(() {
    CameraScanPage.resetPreferencesForTest();
  });

  testWidgets('camera recovery waits for native stop before retrying start',
      (tester) async {
    const channel =
        MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const events =
        MethodChannel('dev.steenbakker.mobile_scanner/scanner/event');
    messenger.setMockMethodCallHandler(events, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(events, null));
    final operations = <String>[];
    var stopAllowed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'request':
          return true;
        case 'start':
          operations.add('start');
          if (operations.length == 1) {
            throw PlatformException(
                code: 'MobileScanner',
                message: 'Called start() while already started');
          }
          return <String, Object>{'textureId': 1};
        case 'stop':
          operations.add('stop');
          if (!stopAllowed) throw PlatformException(code: 'stop_failed');
          return null;
        default:
          return null;
      }
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(channel, (call) async => null));

    final session = CameraSession(
      camera: MobileScannerController(autoStart: false),
      cameraOperation: AppLogger.operation(),
      diagnostics: false,
      isMounted: () => true,
      isDialogOpen: () => false,
      onSubmitBarcode: (_) async {},
    );
    try {
      session.syncCamera();
      await tester.pumpAndSettle();
      expect(operations, ['start', 'stop']);
      expect(session.camera.value.isRunning, isFalse);

      stopAllowed = true;
      session.syncCamera();
      await tester.pumpAndSettle();
      expect(operations, ['start', 'stop', 'stop', 'start']);
      expect(session.camera.value.isRunning, isTrue);
    } finally {
      session.dispose();
      await CameraSession.flushQueueForTest();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
      'CameraScanPage opens in 1D tall guide mode and switches between 1D, horizontal 1D, and QR',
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
    expect(window.height, greaterThan(window.width));
    expect(window.height, greaterThan(640 * 0.28));
    expect(scanner.controller!.cameraResolution, isNull);
    expect(scanner.controller!.formats, contains(BarcodeFormat.code128));
    expect(scanner.controller!.formats, contains(BarcodeFormat.qrCode));

    // 1. Verify mode switch & rotate button exist, and NO Pause/Resume buttons
    expect(find.text('1D Barcode'), findsOneWidget);
    expect(find.text('QR Code'), findsOneWidget);
    expect(find.byTooltip('Rotate guide to horizontal'), findsOneWidget);
    expect(find.text('Pause'), findsNothing);
    expect(find.text('Resume'), findsNothing);
    expect(find.text('Paused (Idle timeout)'), findsNothing);
    expect(find.text('Scanner Paused'), findsNothing);

    // 2. Verify Manual and Done buttons exist and are visible
    expect(find.text('Manual'), findsOneWidget);
    expect(find.textContaining('Done'), findsOneWidget);

    // 3. Rotate 1D guide to horizontal
    await tester.tap(find.byTooltip('Rotate guide to horizontal'));
    await tester.pumpAndSettle();
    final rotatedWindow =
        tester.widget<MobileScanner>(find.byType(MobileScanner)).scanWindow!;
    expect(rotatedWindow.width, greaterThan(rotatedWindow.height));

    // 4. Switch to QR Code mode -> square guide, smooth morph, and same continuous controller
    await tester.tap(find.text('QR Code'));
    await tester.pump();
    await CameraSession.flushQueueForTest();
    await tester.pumpAndSettle();
    final qrScanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
    final qrWindow = qrScanner.scanWindow!;
    expect(qrWindow.width, closeTo(qrWindow.height, 0.001));
    expect(identical(qrScanner.controller, scanner.controller), isTrue);

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      cubit.close();
    });
  });

  testWidgets(
      'Leaving camera idle for 90 seconds does not pause or show paused overlay',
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

  testWidgets(
      'Opening and canceling Manual dialog keeps tray unchanged and restores view without restarting camera',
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
      expect(submitted, isEmpty); // Single frame does not submit yet
      await detect([first]);
      expect(submitted, isEmpty); // Two frames still wait for 3-frame 1D consensus
      await detect([first]);
      await detect([second]);
      expect(submitted, ['000-A']);

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 240));
      });
      await detect([second, first]);
      expect(submitted, ['000-A']);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 620));
      });
      await detect([second]);
      await detect([second]);
      await detect([second]);
      expect(submitted, ['000-A', '000-B']);
    });

    test('rejects barcode partially outside guide rect even if center is inside',
        () {
      // guideRect on 400x800 widget with 720x1280 preview:
      // center of guideRect is (200, 320), width=328, height=224 -> y in [208, 432]
      // In preview coords (scale ~ 0.625, offsetX = -25):
      // y = 200 -> widget y = 125 (outside top), y = 600 -> widget y = 375 (inside)
      // Center y = 400 -> widget y = 250 (inside!), but top corner is outside!
      const clippedBarcode = Barcode(
        rawValue: '5512452722225',
        corners: [
          Offset(340, 200),
          Offset(380, 200),
          Offset(380, 600),
          Offset(340, 600),
        ],
      );

      final inGuide = isBarcodeInGuide(
        barcode: clippedBarcode,
        guideRect: guideRect,
        widgetSize: widgetSize,
        previewSize: previewSize,
      );
      expect(inGuide, isFalse);
    });

    testWidgets(
        'single-frame misread does not submit and resets when next frame differs',
        (tester) async {
      const misread = Barcode(
        rawValue: '96098401A1026208713',
        format: BarcodeFormat.code128,
        corners: [
          Offset(340, 492),
          Offset(380, 492),
          Offset(380, 532),
          Offset(340, 532),
        ],
      );
      const actual = Barcode(
        rawValue: '96009001A1026208713',
        format: BarcodeFormat.code128,
        corners: [
          Offset(340, 492),
          Offset(380, 492),
          Offset(380, 532),
          Offset(340, 532),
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

      Future<void> detect(Barcode b) => session.onDetect(
            BarcodeCapture(barcodes: [b], size: previewSize),
            guideRect: guideRect,
            widgetSize: widgetSize,
          );

      await detect(misread);
      expect(submitted, isEmpty);

      await detect(actual);
      expect(submitted, isEmpty);

      await detect(actual);
      expect(submitted, isEmpty);

      await detect(actual);
      expect(submitted, ['96009001A1026208713']);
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

    test('rejects barcode when corner geometry is missing', () {
      const missingCornersBarcode = Barcode(
        rawValue: 'SN-NO-CORNERS',
        corners: [],
      );

      final inGuide = isBarcodeInGuide(
        barcode: missingCornersBarcode,
        guideRect: guideRect,
        widgetSize: widgetSize,
        previewSize: previewSize,
      );
      expect(inGuide, isFalse);
    });

    test('rejects barcode touching the white guide border or slightly outside',
        () {
      // guideRect y in [208, 432]; with preview scale 0.625, y=336 maps to widget y=210
      // (2dp inside the outer border, within the 8dp border-stroke deflate margin).
      const borderTouching = Barcode(
        rawValue: 'MS2699991A9001',
        format: BarcodeFormat.code128,
        corners: [
          Offset(340, 336),
          Offset(420, 336),
          Offset(420, 500),
          Offset(340, 500),
        ],
      );

      expect(
        isBarcodeInGuide(
          barcode: borderTouching,
          guideRect: guideRect,
          widgetSize: widgetSize,
          previewSize: previewSize,
        ),
        isFalse,
      );
    });

    testWidgets(
        'two similarly centered barcodes trigger ambiguity without submitting',
        (tester) async {
      const left = Barcode(
        rawValue: '000-LEFT',
        corners: [Offset(350, 512)],
      );
      const right = Barcode(
        rawValue: '000-RIGHT',
        corners: [Offset(370, 512)],
      );
      final submitted = <String>[];
      var isAmbiguous = false;
      final session = CameraSession(
        camera: MobileScannerController(autoStart: false),
        cameraOperation: AppLogger.operation(),
        diagnostics: false,
        isMounted: () => true,
        isDialogOpen: () => false,
        onAmbiguityChanged: (ambiguous) => isAmbiguous = ambiguous,
        onSubmitBarcode: (serial) async => submitted.add(serial),
      );
      addTearDown(session.dispose);

      await session.onDetect(
        const BarcodeCapture(barcodes: [left, right], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );

      expect(submitted, isEmpty);
      expect(isAmbiguous, isTrue);
    });

    testWidgets(
        'blocks scanning when one barcode is inside guide and a second barcode partially overlaps guide',
        (tester) async {
      const fullyInside = Barcode(
        rawValue: '96009001A1026208713',
        format: BarcodeFormat.code128,
        corners: [
          Offset(340, 492),
          Offset(380, 492),
          Offset(380, 532),
          Offset(340, 532),
        ],
      );
      const partiallyOverlapping = Barcode(
        rawValue: '96009001A1026208666',
        format: BarcodeFormat.code128,
        corners: [
          Offset(340, 200),
          Offset(380, 200),
          Offset(380, 400),
          Offset(340, 400),
        ],
      );
      final submitted = <String>[];
      var isAmbiguous = false;
      final session = CameraSession(
        camera: MobileScannerController(autoStart: false),
        cameraOperation: AppLogger.operation(),
        diagnostics: false,
        isMounted: () => true,
        isDialogOpen: () => false,
        onAmbiguityChanged: (ambiguous) => isAmbiguous = ambiguous,
        onSubmitBarcode: (serial) async => submitted.add(serial),
      );
      addTearDown(session.dispose);

      await session.onDetect(
        const BarcodeCapture(
            barcodes: [fullyInside, partiallyOverlapping], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );
      await session.onDetect(
        const BarcodeCapture(
            barcodes: [fullyInside, partiallyOverlapping], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );

      expect(submitted, isEmpty);
      expect(isAmbiguous, isTrue);
    });

    testWidgets(
        'ambiguity hold blocks scan when ML Kit momentarily drops 2nd barcode',
        (tester) async {
      const first = Barcode(
        rawValue: '96009001A1026208697',
        format: BarcodeFormat.code128,
        corners: [
          Offset(300, 492),
          Offset(340, 492),
          Offset(340, 532),
          Offset(300, 532),
        ],
      );
      const second = Barcode(
        rawValue: '96009001A1026208702',
        format: BarcodeFormat.code128,
        corners: [
          Offset(380, 492),
          Offset(420, 492),
          Offset(420, 532),
          Offset(380, 532),
        ],
      );
      final submitted = <String>[];
      var isAmbiguous = false;
      final session = CameraSession(
        camera: MobileScannerController(autoStart: false),
        cameraOperation: AppLogger.operation(),
        diagnostics: false,
        isMounted: () => true,
        isDialogOpen: () => false,
        onAmbiguityChanged: (ambiguous) => isAmbiguous = ambiguous,
        onSubmitBarcode: (serial) async => submitted.add(serial),
      );
      addTearDown(session.dispose);

      // Frame 1: both barcodes detected -> ambiguity triggered
      await session.onDetect(
        const BarcodeCapture(barcodes: [first, second], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );
      expect(isAmbiguous, isTrue);

      // Frames 2 & 3 (50ms later): ML Kit momentarily drops 2nd barcode
      await session.onDetect(
        const BarcodeCapture(barcodes: [first], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );
      await session.onDetect(
        const BarcodeCapture(barcodes: [first], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );
      expect(submitted, isEmpty);
      expect(isAmbiguous, isTrue);

      // After 620ms of only 1 barcode in guide -> 3 clean frames submit it
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 620));
      });
      await session.onDetect(
        const BarcodeCapture(barcodes: [first], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );
      await session.onDetect(
        const BarcodeCapture(barcodes: [first], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );
      await session.onDetect(
        const BarcodeCapture(barcodes: [first], size: previewSize),
        guideRect: guideRect,
        widgetSize: widgetSize,
      );
      expect(submitted, ['96009001A1026208697']);
      expect(isAmbiguous, isFalse);
    });

    testWidgets(
        'strips ]C1 prefix and ignores truncated (MS2) or corrupted (%) 1D reads',
        (tester) async {
      const truncated = Barcode(
        rawValue: 'MS2',
        format: BarcodeFormat.code128,
        corners: [
          Offset(300, 492),
          Offset(340, 492),
          Offset(340, 532),
          Offset(300, 532),
        ],
      );
      const corrupted = Barcode(
        rawValue: 'MS2612051BU%G',
        format: BarcodeFormat.code39,
        corners: [
          Offset(300, 492),
          Offset(420, 492),
          Offset(420, 532),
          Offset(300, 532),
        ],
      );
      const prefixed = Barcode(
        rawValue: ']C1MS2612051B1130',
        format: BarcodeFormat.code128,
        corners: [
          Offset(300, 492),
          Offset(420, 492),
          Offset(420, 532),
          Offset(300, 532),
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

      for (var i = 0; i < 4; i++) {
        await session.onDetect(
          const BarcodeCapture(barcodes: [truncated], size: previewSize),
          guideRect: guideRect,
          widgetSize: widgetSize,
        );
        await session.onDetect(
          const BarcodeCapture(barcodes: [corrupted], size: previewSize),
          guideRect: guideRect,
          widgetSize: widgetSize,
        );
      }
      expect(submitted, isEmpty);

      for (var i = 0; i < 3; i++) {
        await session.onDetect(
          const BarcodeCapture(barcodes: [prefixed], size: previewSize),
          guideRect: guideRect,
          widgetSize: widgetSize,
        );
      }
      expect(submitted, ['MS2612051B1130']);
    });
  });

  group('CameraScanPage layout and 1D/QR flow', () {
    for (final entry in <String, double>{
      'gesture nav (24dp)': 24.0,
      '3-button nav (48dp)': 48.0,
      'zero inset (0dp)': 0.0,
    }.entries) {
      testWidgets(
          'Manual and Done clear bottom nav bar and do not collide (${entry.key})',
          (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320 * 2.0, 640 * 2.0);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockSupabase = MockSupabaseService();
        final cubit = ContinuousScannerCubit(mockSupabase);
        addTearDown(cubit.close);

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 640),
                viewPadding: EdgeInsets.only(bottom: entry.value),
                textScaler: const TextScaler.linear(1.3),
              ),
              child: BlocProvider<ContinuousScannerCubit>.value(
                value: cubit,
                child: const CameraScanPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final manualRect = tester.getRect(find.text('Manual'));
        final doneRect = tester.getRect(find.textContaining('Done'));
        final guidanceRect = tester
            .getRect(find.text('Point camera at 1D barcode inside the guide'));

        // Buttons do not overlap each other horizontally
        expect(manualRect.right, lessThan(doneRect.left));

        // Buttons sit above the system bottom navigation bar
        expect(manualRect.bottom, lessThanOrEqualTo(640.0 - entry.value));
        expect(doneRect.bottom, lessThanOrEqualTo(640.0 - entry.value));

        // No dead 44px alert gap above buttons when lastAlert is null
        expect(doneRect.top - guidanceRect.bottom, lessThan(42.0));
      });
    }

    testWidgets(
        'Switching 1D Barcode <-> QR Code keeps rotate slot stable and preserves zoom',
        (WidgetTester tester) async {
      final mockSupabase = MockSupabaseService();
      final cubit = ContinuousScannerCubit(mockSupabase);
      addTearDown(cubit.close);

      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<ContinuousScannerCubit>.value(
            value: cubit,
            child: const CameraScanPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialRotateX =
          tester.getCenter(find.byTooltip('Rotate guide to horizontal')).dx;
      final initialZoomX = tester.getCenter(find.text('1x')).dx;

      // Cycle zoom to 1.5x before switching mode
      await tester.tap(find.text('1x'));
      await tester.pumpAndSettle();
      expect(find.text('1.5x'), findsOneWidget);

      // Switch to QR Code
      await tester.tap(find.text('QR Code'));
      await tester.pumpAndSettle();

      // Zoom is preserved and both rotate & zoom buttons stayed in place
      expect(find.text('1.5x'), findsOneWidget);
      expect(
        tester.getCenter(find.byTooltip('Square guide for QR')).dx,
        closeTo(initialRotateX, 1.0),
      );
      expect(tester.getCenter(find.text('1.5x')).dx, closeTo(initialZoomX, 1.0));
      expect(
        find.text('Point camera at QR code inside the guide'),
        findsOneWidget,
      );
    });
  });

  group('NativeCameraController event parsing', () {
    test('maps ML Kit formats and corners into BarcodeCapture', () {
      final capture = NativeCameraController.parseBarcodeCapture({
        'type': 'barcodes',
        'width': 720.0,
        'height': 1280.0,
        'barcodes': [
          {
            'rawValue': 'SN-001',
            'format': 1, // CODE_128
            'corners': [
              [100.0, 200.0],
              [300.0, 200.0],
              [300.0, 260.0],
              [100.0, 260.0],
            ],
          },
          {
            'rawValue': 'QR-002',
            'format': 256, // QR_CODE
            'corners': [
              [150.0, 400.0],
              [250.0, 400.0],
            ],
          },
        ],
      });

      expect(capture, isNotNull);
      expect(capture!.size, const Size(720, 1280));
      expect(capture.barcodes.length, 2);
      expect(capture.barcodes[0].rawValue, 'SN-001');
      expect(capture.barcodes[0].format, BarcodeFormat.code128);
      expect(capture.barcodes[0].corners.length, 4);
      expect(capture.barcodes[1].rawValue, 'QR-002');
      expect(capture.barcodes[1].format, BarcodeFormat.qrCode);
    });
  });
}
