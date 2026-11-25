import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/features/party/state/party_cubit.dart';
import 'package:sunvine_scanner/features/home/main_navigation_screen.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';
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
  Widget build(BuildContext context) => FutureBuilder<Widget>(
        future: _app,
        builder: (context, snapshot) {
          final Widget screen;
          if (_introComplete && snapshot.hasError) {
            screen = MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              home: const Scaffold(
                body: Center(
                  child: Text(
                      'Could not start the scanner. Reopen the app to retry.'),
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
  if (profile == null || profile['active'] != true) {
    await client.auth.signOut();
    throw const ScopedStockException(
        'Your scanner account is deactivated. Contact your administrator.');
  }
  final canViewStock =
      profile['role'] == 'super_admin' || profile['can_view_stock'] == true;
  final service = SupabaseService(operatorId: operator.id);
  InwardCatalogException? catalogError;
  try {
    await service.replayPendingSubmission();
  } on InwardCatalogException catch (error) {
    catalogError = error;
  }
  final saved = await service.loadDraft();
  var draft = saved == null ? null : ContinuousScannerState.fromDraft(saved);
  if (catalogError != null) {
    draft = (draft ?? const ContinuousScannerState()).copyWith(
      lastAlert:
          ScanAlert(type: AlertType.warning, message: catalogError.message),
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
            create: (_) => ContinuousScannerCubit(service, draft: draft)),
        BlocProvider(create: (_) => PartyCubit(service)),
      ],
      child: MainNavigationScreen(
          catalogClient: client,
          adminClient:
              profile['role'] == 'super_admin' ? client : null,
          initialCanViewStock: canViewStock,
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
    return MaterialApp(
      title: 'Sunvine Scanner',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: buildPhysicalKeyboardFallback,
      home: database == null
          ? const Scaffold(
              body: Center(
                  child:
                      Text('Configure the Supabase project before starting.')))
          : StreamBuilder<AuthState>(
              stream: database.auth.onAuthStateChange,
              builder: (context, snapshot) {
                final user = database.auth.currentUser;
                if (user == null) {
                  _initialDashboard = null;
                  return _OperatorSignIn(client: database);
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
    );
  }
}

class _OperatorSignIn extends StatefulWidget {
  const _OperatorSignIn({required this.client});
  final SupabaseClient client;

  @override
  State<_OperatorSignIn> createState() => _OperatorSignInState();
}

class _OperatorSignInState extends State<_OperatorSignIn> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = SunvineScannerApp.deactivationNotice.value;
    SunvineScannerApp.deactivationNotice.value = null;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await widget.client.auth.signInWithPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      final userId = res.user?.id;
      if (userId != null) {
        final profile = await widget.client
            .from('scanner_users')
            .select('role,active')
            .eq('id', userId)
            .maybeSingle();
        if (profile == null || profile['active'] != true) {
          await widget.client.auth.signOut();
          if (mounted) {
            setState(() => _error =
                'Your scanner account is deactivated. Contact your administrator.');
          }
          return;
        }
      }
    } on AuthException catch (e) {
      if (mounted) {
        final msg = e.message.toLowerCase();
        if (msg.contains('invalid login credentials')) {
          setState(() => _error = 'Invalid email or password.');
        } else if (msg.contains('banned')) {
          setState(() => _error =
              'Your scanner account is deactivated. Contact your administrator.');
        } else {
          setState(() => _error = e.message);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Sign-in failed. Check your credentials and connection.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sunvine Scanner')),
        body: SafeArea(
            top: false,
            child: ListView(padding: const EdgeInsets.all(24), children: [
              TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      suffixIcon: ScannerKeyboardButton(),
                      suffixIconConstraints: BoxConstraints(),
                      labelText: 'Work email')),
              TextField(
                  controller: _password,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: Colors.grey.shade700,
                              size: 22,
                            ),
                            tooltip: _obscurePassword
                                ? 'Show password'
                                : 'Hide password',
                            onPressed: () => setState(() =>
                                _obscurePassword = !_obscurePassword),
                          ),
                          const ScannerKeyboardButton(),
                        ],
                      ),
                      suffixIconConstraints: const BoxConstraints(),
                      labelText: 'Password')),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Colors.red.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: _busy ? null : _signIn,
                  child: const Text('Sign in')),
            ])),
      );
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
