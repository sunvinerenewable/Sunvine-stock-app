import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/features/party/state/party_cubit.dart';
import 'package:sunvine_scanner/features/home/main_navigation_screen.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';
import 'package:sunvine_scanner/features/auth/operator_sign_in_view.dart';
import 'package:sunvine_scanner/features/splash/splash_screen.dart';

void main() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final startup = AppLogger.operation();
  binding.deferFirstFrame();
  var firstFrameHeld = true;

  if (AppLogger.verbose) {
    final interval = Stopwatch()..start();
    var frameCount = 0;
    var maxFrameUs = 0;
    binding.addTimingsCallback((timings) {
      frameCount += timings.length;
      for (final timing in timings) {
        final frameUs = timing.totalSpan.inMicroseconds;
        if (frameUs > maxFrameUs) maxFrameUs = frameUs;
      }
      if (interval.elapsedMilliseconds < 5000) return;
      AppLogger.record(
          LogEvent.frames, LogCategory.performance, LogOutcome.success,
          frames: frameCount, maxFrameMs: maxFrameUs ~/ 1000);
      frameCount = maxFrameUs = 0;
      interval.reset();
    });
  }

  void releaseFirstFrame() {
    if (!firstFrameHeld) return;
    firstFrameHeld = false;
    if (!binding.sendFramesToEngine) binding.allowFirstFrame();
    AppLogger.record(
        LogEvent.appReady, LogCategory.lifecycle, LogOutcome.success,
        operation: startup, timed: true);
  }

  FlutterError.onError = (details) {
    debugPrint('FLUTTER_FRAMEWORK_ERROR: ${details.exceptionAsString()}');
    AppLogger.record(LogEvent.frameworkError, LogCategory.ui, LogOutcome.failed,
        level: LogLevel.error, error: details.exception);
  };
  PlatformDispatcher.instance.onError = (error, _) {
    AppLogger.record(
        LogEvent.uncaughtError, LogCategory.lifecycle, LogOutcome.failed,
        level: LogLevel.error, error: error);
    return true;
  };

  runApp(_AppBootstrap(releaseFirstFrame: releaseFirstFrame));
}

class _AppBootstrap extends StatefulWidget {
  const _AppBootstrap({required this.releaseFirstFrame});

  final VoidCallback releaseFirstFrame;

  @override
  State<_AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<_AppBootstrap> {
  late final Future<Widget> _app = _initializeApp();
  bool _introComplete = false;

  @override
  void initState() {
    super.initState();
    unawaited(loadSavedThemeMode());
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: appThemeMode,
        builder: (context, mode, _) => FutureBuilder<Widget>(
        future: _app,
        builder: (context, snapshot) {
          final Widget screen;
          if (_introComplete && snapshot.hasError) {
            screen = MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: const Scaffold(
                body: SafeArea(
                  child: Center(
                    child: Text(
                        'Could not start the scanner. Reopen the app to retry.'),
                  ),
                ),
              ),
            );
          } else if (_introComplete && snapshot.hasData) {
            screen = snapshot.data!;
          } else {
            screen = MaterialApp(
              key: const ValueKey('launch'),
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: SplashScreen(
                onReady: widget.releaseFirstFrame,
                onComplete: () => setState(() => _introComplete = true),
              ),
            );
          }

          return Directionality(
            textDirection: TextDirection.ltr,
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              switchInCurve: Curves.easeOut,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topLeft,
                textDirection: TextDirection.ltr,
                fit: StackFit.expand,
                children: [
                  if (current != null) current,
                  for (final outgoing in previous)
                    IgnorePointer(child: outgoing),
                ],
              ),
              transitionBuilder: (child, animation) =>
                  child.key == const ValueKey('launch')
                      ? FadeTransition(opacity: animation, child: child)
                      : child,
              child: screen,
            ),
          );
        },
      ),
      );
}

Future<Widget> _initializeApp() async {
  // Initialize Supabase Client
  const url = SupabaseConfig.url;
  const anonKey = SupabaseConfig.anonKey;

  if (url.isNotEmpty && anonKey.isNotEmpty) {
    final operation = AppLogger.operation();
    try {
      await Supabase.initialize(
        url: url,
        publishableKey: anonKey,
      );
      AppLogger.record(
          LogEvent.supabaseInit, LogCategory.network, LogOutcome.success,
          operation: operation, timed: true);
    } catch (e) {
      AppLogger.record(
          LogEvent.supabaseInit, LogCategory.network, LogOutcome.failed,
          level: LogLevel.error, error: e, operation: operation, timed: true);
    }
  } else {
    AppLogger.record(
        LogEvent.supabaseInit, LogCategory.network, LogOutcome.unavailable,
        level: LogLevel.warning);
  }

  final client =
      url.isNotEmpty && anonKey.isNotEmpty ? _initializedClient() : null;

  Widget? preloadedDashboard;
  if (client != null && client.auth.currentUser != null) {
    try {
      preloadedDashboard = await _buildDashboard(client).timeout(
        const Duration(seconds: 4),
      );
    } catch (_) {
      // Fall back to runtime dashboard resolution on error/timeout.
    }
  }

  return SunvineScannerApp(
    client: client,
    initialDashboard: preloadedDashboard,
  );
}

SupabaseClient? _initializedClient() {
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
}

Future<Widget?> _buildDashboard(SupabaseClient client) async {
  final operator = client.auth.currentUser;
  if (operator == null) return null;
  Map<String, dynamic>? profile;
  try {
    profile = await client
        .from('scanner_users')
        .select('role,active,can_view_stock,can_edit_stock')
        .eq('id', operator.id)
        .maybeSingle();
  } catch (_) {
    try {
      profile = await client
          .from('scanner_users')
          .select('role,active,can_view_stock')
          .eq('id', operator.id)
          .maybeSingle();
    } catch (_) {
      profile = await client
          .from('scanner_users')
          .select('role,active')
          .eq('id', operator.id)
          .maybeSingle();
    }
  }
  if (profile == null || profile['active'] != true) {
    await client.auth.signOut();
    throw const ScopedStockException(
        'Your scanner account is deactivated. Contact your administrator.');
  }
  final canViewStock =
      profile['role'] == 'super_admin' || profile['can_view_stock'] == true;
  final canEditStock =
      profile['role'] == 'super_admin' || profile['can_edit_stock'] == true;
  final service = SupabaseService(operatorId: operator.id);
  InwardCatalogException? catalogError;
  String? replayAlert;
  DispatchSessionModel? recoveredDispatch;
  try {
    await service.replayPendingSubmission();
    recoveredDispatch = service.recoveredDispatch;
  } on InwardCatalogException catch (error) {
    catalogError = error;
  } on ScopedStockException catch (error) {
    replayAlert = error.message;
  } catch (error) {
    AppLogger.record(LogEvent.databaseRpc, LogCategory.database,
        LogOutcome.failed, level: LogLevel.warning, error: error);
    service.hasPendingSubmission = true;
    replayAlert = 'Saved scanner data needs reconciliation. Your files have been preserved.';
  }
  ContinuousScannerState? draft;
  try {
    final saved = recoveredDispatch == null ? await service.loadDraft() : null;
    draft = saved == null ? null : ContinuousScannerState.fromDraft(saved);
  } catch (error, stackTrace) {
    AppLogger.record(LogEvent.draftRestore, LogCategory.lifecycle,
        LogOutcome.failed, level: LogLevel.warning, error: error, stackTrace: stackTrace);
    service.hasPendingSubmission = true;
    replayAlert = 'Saved scanner data needs reconciliation. Your files have been preserved.';
  }
  if (service.hasPendingOutwardDispatch) {
    draft = (draft ?? const ContinuousScannerState()).copyWith(scanMode: ScanMode.outward);
  }
  if (recoveredDispatch != null) {
    draft = ContinuousScannerState(
        scanMode: ScanMode.outward,
        isSaving: true,
        lastAlert: ScanAlert(type: AlertType.success,
            message: 'Dispatch ${recoveredDispatch.id} confirmed and saved! Export from dispatch history.'));
  }
  final alertMessage = catalogError?.message ?? replayAlert;
  if (alertMessage != null) {
    draft = (draft ?? const ContinuousScannerState()).copyWith(
      lastAlert:
          ScanAlert(type: AlertType.warning, message: alertMessage),
    );
  }
  if (client.auth.currentUser?.id != operator.id) return null;
  return RepositoryProvider.value(
    value: service,
    child: MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => DashboardCubit(
            service,
            operatorEnded: () => client.auth.currentUser?.id != operator.id,
          ),
        ),
        BlocProvider(
            create: (_) {
              final cubit = ContinuousScannerCubit(service, draft: draft);
              if (recoveredDispatch != null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  unawaited(cubit.finishRecoveredDispatch());
                });
              }
              return cubit;
            }),
        BlocProvider(create: (_) => PartyCubit(service)),
      ],
      child: MainNavigationScreen(
          catalogClient: client,
          adminClient:
              profile['role'] == 'super_admin' ? client : null,
          initialCanViewStock: canViewStock,
          initialCanEditStock: canEditStock,
          onSignOut: () => client.auth.signOut()),
    ),
  );
}

class SunvineScannerApp extends StatefulWidget {
  const SunvineScannerApp({
    super.key,
    required this.client,
    this.initialDashboard,
  });

  final SupabaseClient? client;
  final Widget? initialDashboard;

  static final ValueNotifier<String?> deactivationNotice =
      ValueNotifier<String?>(null);

  @override
  State<SunvineScannerApp> createState() => _SunvineScannerAppState();
}

class _SunvineScannerAppState extends State<SunvineScannerApp> {
  late Widget? _initialDashboard = widget.initialDashboard;

  @override
  Widget build(BuildContext context) {
    final database = widget.client;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appThemeMode,
      builder: (context, mode, _) => MaterialApp(
        title: 'Sunvine Scanner',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: mode,
        scrollBehavior: const AppScrollBehavior(),
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.systemOverlayStyle(Theme.of(context).brightness),
          child: buildPhysicalKeyboardFallback(context, child),
        ),
      home: database == null
          ? const Scaffold(
              body: SafeArea(
                child: Center(
                    child: Text(
                        'Configure the Supabase project before starting.')),
              ),
            )
          : StreamBuilder<AuthState>(
              stream: database.auth.onAuthStateChange,
              builder: (context, snapshot) {
                final user = database.auth.currentUser;
                if (user == null) {
                  _initialDashboard = null;
                  final notice = SunvineScannerApp.deactivationNotice.value;
                  SunvineScannerApp.deactivationNotice.value = null;
                  return OperatorSignInView(
                    client: database,
                    initialError: notice,
                  );
                }
                final dashboardToUse = _initialDashboard;
                _initialDashboard = null;
                return _SignedInDashboard(
                  key: ValueKey(user.id),
                  client: database,
                  initialDashboard: dashboardToUse,
                );
              },
            ),
      ),
    );
  }
}

class _SignedInDashboard extends StatefulWidget {
  const _SignedInDashboard({
    super.key,
    required this.client,
    this.initialDashboard,
  });
  final SupabaseClient client;
  final Widget? initialDashboard;

  @override
  State<_SignedInDashboard> createState() => _SignedInDashboardState();
}

class _SignedInDashboardState extends State<_SignedInDashboard> {
  late Future<Widget?> _dashboard = widget.initialDashboard != null
      ? Future.value(widget.initialDashboard)
      : _buildDashboard(widget.client);

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget?>(
        future: _dashboard,
        builder: (context, snapshot) {
          final ready = snapshot.connectionState == ConnectionState.done;
          if (ready && snapshot.hasData) return snapshot.data!;
          if (!ready) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }
          final error = snapshot.error;
          return Scaffold(
            appBar: AppBar(title: const Text('Sunvine Scanner'), actions: [
              IconButton(
                tooltip: 'Sign out',
                icon: const Icon(Icons.logout),
                onPressed: () => widget.client.auth.signOut(),
              ),
            ]),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      error is ScopedStockException
                          ? error.message
                          : snapshot.hasError
                              ? 'Stock could not be opened. Check your connection and retry.'
                              : 'Sign in again to view stock.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _dashboard = _buildDashboard(widget.client);
                    }),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        },
      );
}
