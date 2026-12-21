import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_state.dart';
import 'package:sunvine_scanner/features/party/state/party_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/data/services/dashboard_cache_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/home/main_navigation_screen.dart';
import 'package:sunvine_scanner/features/home/widgets/bottom_nav_dock.dart';
import 'package:sunvine_scanner/features/scanner/modals/outward_merge_dialog.dart';
import 'continuous_scanner_test.dart' show MockSupabaseService;

class _LayoutDashboardCubit extends DashboardCubit {
  _LayoutDashboardCubit(super.supabaseService)
      : super(cacheService: _EmptyCache());

  @override
  Future<void> loadStockSummary({bool afterWrite = false}) async {
    emit(const DashboardLoaded(
      totalPanels: 190293,
      availablePanels: 90293,
      dcrPanels: 40938,
      nonDcrPanels: 49355,
      dispatchedPanels: 100000,
      totalInverters: 12345,
      availableInverters: 123,
      dispatchedInverters: 12222,
      brandBreakdown: {},
      allItems: [],
    ));
  }
}

class _EmptyCache extends DashboardCacheService {
  _EmptyCache() : super('layout-test');

  @override
  Future<DashboardLoaded?> getCachedSummary() async => null;
}

void main() {
  for (final (size, scale, padding) in [
    (const Size(320, 640), 2.0, const EdgeInsets.only(bottom: 48)),
    (const Size(360, 740), 1.5, const EdgeInsets.only(bottom: 24)),
    (const Size(412, 800), 1.0, EdgeInsets.zero),
    (const Size(810, 1080), 1.0, EdgeInsets.zero),
    (const Size(1080, 810), 1.0, EdgeInsets.zero),
    (const Size(640, 320), 2.0, const EdgeInsets.only(right: 48)),
  ]) {
    testWidgets('Main layout fits $size at ${scale}x with $padding',
        (tester) async {
      for (final channel in [
        'xyz.luan/audioplayers.global',
        'xyz.luan/audioplayers',
        'sunvine/keyboard',
      ]) {
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          MethodChannel(channel),
          (_) async => channel == 'sunvine/keyboard' ? false : null,
        );
        addTearDown(() =>
            messenger.setMockMethodCallHandler(MethodChannel(channel), null));
      }
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final service = MockSupabaseService();
      final scanner = ContinuousScannerCubit(service);
      final party = PartyCubit(service);
      final dashboard = _LayoutDashboardCubit(service);
      addTearDown(scanner.close);
      addTearDown(party.close);
      addTearDown(dashboard.close);
      final keyboard = ValueNotifier(false);
      addTearDown(keyboard.dispose);
      await tester.pumpWidget(MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: keyboard,
          builder: (_, keyboardOpen, child) => MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
              padding: keyboardOpen ? padding.copyWith(bottom: 0) : padding,
              viewPadding: padding,
              viewInsets: EdgeInsets.only(bottom: keyboardOpen ? 160 : 0),
            ),
            child: child!,
          ),
          child: MultiBlocProvider(
            providers: [
              RepositoryProvider<SupabaseService>.value(value: service),
              BlocProvider.value(value: scanner),
              BlocProvider.value(value: party),
              BlocProvider<DashboardCubit>.value(value: dashboard),
            ],
            child: const MainNavigationScreen(),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final dock = find.byType(BottomNavDock);
      final scannerTab = find.descendant(
        of: dock,
        matching: find.textContaining('Scanner'),
      );
      final dashboardTab = find.descendant(
        of: dock,
        matching: find.textContaining('Dashboard'),
      );
      expect(tester.getRect(dock).bottom,
          lessThanOrEqualTo(size.height - padding.bottom));
      expect(tester.getRect(scannerTab).right,
          lessThan(size.width - padding.right));
      expect(dashboardTab.hitTestable(), findsOneWidget);
      expect(scannerTab.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      final brandSummary = find.text('Stock by Brand & Capacity');
      await tester.ensureVisible(brandSummary);
      await tester.pumpAndSettle();
      expect(brandSummary.hitTestable(), findsOneWidget);

      await tester.tap(scannerTab);
      await tester.pumpAndSettle();
      final subtitle =
          find.text('Full-screen continuous viewfinder with instant feedback');
      await tester.ensureVisible(subtitle);
      await tester.pumpAndSettle();
      expect(subtitle.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      final save = find.textContaining('Save Inward Batch');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(tester.getRect(save).bottom, lessThan(tester.getTopLeft(dock).dy));

      keyboard.value = true;
      await tester.pumpAndSettle();
      expect(dock, findsNothing);
      expect(tester.takeException(), isNull);
      keyboard.value = false;
      await tester.pumpAndSettle();
      expect(scannerTab.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('Dispatch merge actions fit a short viewport with large text',
      (tester) async {
    const size = Size(320, 320);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var dismissed = false;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data:
            const MediaQueryData(size: size, textScaler: TextScaler.linear(2)),
        child: OutwardMergeDialog(
          partyName: 'A long customer name for dispatch layout testing',
          existingSessions: const [],
          newItemsCount: 10000,
          onMergeSelected: () {},
          onSeparateSelected: () {},
          onDismiss: () => dismissed = true,
        ),
      ),
    ));
    final cancel = find.text('Cancel');
    await tester.ensureVisible(cancel);
    await tester.pumpAndSettle();
    await tester.tap(cancel);
    expect(dismissed, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final entry in <String, double>{
    'gesture nav (24dp)': 24.0,
    '3-button nav (48dp)': 48.0,
    'zero inset (0dp)': 0.0,
  }.entries) {
    testWidgets(
      'MainNavigationScreen BottomNavDock clears system bottom navigation bar (${entry.key})',
      (tester) async {
        final service = MockSupabaseService();
        final scanner = ContinuousScannerCubit(service);
        final party = PartyCubit(service);
        final dashboard = _LayoutDashboardCubit(service);
        addTearDown(scanner.close);
        addTearDown(party.close);
        addTearDown(dashboard.close);

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 780),
                viewPadding: EdgeInsets.only(bottom: entry.value),
              ),
              child: MultiBlocProvider(
                providers: [
                  RepositoryProvider<SupabaseService>.value(value: service),
                  BlocProvider.value(value: scanner),
                  BlocProvider.value(value: party),
                  BlocProvider<DashboardCubit>.value(value: dashboard),
                ],
                child: const MainNavigationScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.extendBody, isFalse);

        final pageViewRect = tester.getRect(find.byType(PageView));
        final dockRect = tester.getRect(find.byType(BottomNavDock));
        expect(pageViewRect.bottom, lessThanOrEqualTo(dockRect.top));
        expect(dockRect.bottom, lessThanOrEqualTo(780.0 - entry.value));
        expect(dockRect.bottom, lessThanOrEqualTo(780.0 - 10.0));
      },
    );
  }

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'MainNavigationScreen uses opaque themed bottom bar surface in ${brightness.name} mode',
      (tester) async {
        const size = Size(360, 780);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final service = MockSupabaseService();
        final scanner = ContinuousScannerCubit(service);
        final party = PartyCubit(service);
        final dashboard = _LayoutDashboardCubit(service);
        addTearDown(scanner.close);
        addTearDown(party.close);
        addTearDown(dashboard.close);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 780),
                viewPadding: EdgeInsets.only(bottom: 48.0),
              ),
              child: MultiBlocProvider(
                providers: [
                  RepositoryProvider<SupabaseService>.value(value: service),
                  BlocProvider.value(value: scanner),
                  BlocProvider.value(value: party),
                  BlocProvider<DashboardCubit>.value(value: dashboard),
                ],
                child: const MainNavigationScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final expectedColor = brightness == Brightness.dark
            ? const Color(0xFF000000)
            : const Color(0xFFF2F2F7);
        final dockBarFinder = find
            .ancestor(
              of: find.byType(BottomNavDock),
              matching: find.byType(ColoredBox),
            )
            .first;
        final dockContainer = tester.widget<ColoredBox>(dockBarFinder);
        expect(dockContainer.color, expectedColor);
        expect(dockContainer.color.a, 1.0);
        expect(tester.getRect(dockBarFinder).bottom, equals(780.0));
      },
    );
  }
}
