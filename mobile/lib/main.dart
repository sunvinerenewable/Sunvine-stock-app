import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config/supabase_config.dart';
import 'config/theme.dart';
import 'services/app_logger.dart';
import 'services/supabase_service.dart';
import 'blocs/dashboard/dashboard_cubit.dart';
import 'blocs/scanner/continuous_scanner_cubit.dart';
import 'blocs/scanner/continuous_scanner_state.dart';
import 'blocs/party/party_cubit.dart';
import 'views/home/main_navigation_screen.dart';
import 'views/widgets/physical_keyboard_fallback.dart';
import 'views/splash/splash_screen.dart';

const _requireSignIn = bool.fromEnvironment('SCANNER_REQUIRE_SIGN_IN');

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
      AppLogger.record(LogEvent.frames, LogCategory.performance,
          LogOutcome.success, frames: frameCount, maxFrameMs: maxFrameUs ~/ 1000);
      frameCount = maxFrameUs = 0;
      interval.reset();
    });
  }

  void releaseFirstFrame() {
    if (!firstFrameHeld) return;
    firstFrameHeld = false;
    if (!binding.sendFramesToEngine) binding.allowFirstFrame();
    AppLogger.record(LogEvent.appReady, LogCategory.lifecycle,
        LogOutcome.success, operation: startup, timed: true);
  }

  FlutterError.onError = (details) {
    AppLogger.record(LogEvent.frameworkError, LogCategory.ui, LogOutcome.failed,
        level: LogLevel.error, error: details.exception);
  };
  PlatformDispatcher.instance.onError = (error, _) {
    AppLogger.record(LogEvent.uncaughtError, LogCategory.lifecycle, LogOutcome.failed,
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
                  child: Text('Could not start the scanner. Reopen the app to retry.'),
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
  final url = SupabaseConfig.url;
  final anonKey = SupabaseConfig.anonKey;

  if (url.isNotEmpty && anonKey.isNotEmpty) {
    final operation = AppLogger.operation();
    try {
      await Supabase.initialize(
        url: url,
        publishableKey: anonKey,
      );
      AppLogger.record(LogEvent.supabaseInit, LogCategory.network,
          LogOutcome.success, operation: operation, timed: true);
    } catch (e) {
      AppLogger.record(LogEvent.supabaseInit, LogCategory.network, LogOutcome.failed,
          level: LogLevel.error, error: e, operation: operation, timed: true);
    }
  } else {
    AppLogger.record(LogEvent.supabaseInit, LogCategory.network, LogOutcome.unavailable,
        level: LogLevel.warning);
  }

  final client =
      url.isNotEmpty && anonKey.isNotEmpty ? _initializedClient() : null;
  if (_requireSignIn) {
    return SunvineScannerApp(client: client);
  } else {
    final service = SupabaseService.withoutSignIn();
    ContinuousScannerState? draft;
    final operation = AppLogger.operation();
    try {
      final saved = await service.loadDraft();
      if (saved != null) draft = ContinuousScannerState.fromDraft(saved);
      AppLogger.record(LogEvent.draftRestore, LogCategory.lifecycle,
          saved == null ? LogOutcome.notFound : LogOutcome.success,
          operation: operation, timed: true);
    } catch (error) {
      AppLogger.record(LogEvent.draftRestore, LogCategory.lifecycle, LogOutcome.failed,
          level: LogLevel.error, error: error, operation: operation, timed: true);
    }
    return RepositoryProvider.value(
      value: service,
      child: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => DashboardCubit(service)),
          BlocProvider(
              create: (_) => ContinuousScannerCubit(service, draft: draft)),
          BlocProvider(create: (_) => PartyCubit(service)),
        ],
        child: MaterialApp(
          title: 'Sunvine Scanner',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          builder: buildPhysicalKeyboardFallback,
          home: const MainNavigationScreen(),
        ),
      ),
    );
  }
}

SupabaseClient? _initializedClient() {
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
}

class SunvineScannerApp extends StatelessWidget {
  const SunvineScannerApp({super.key, required this.client});

  final SupabaseClient? client;

  @override
  Widget build(BuildContext context) {
    final database = client;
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
                return user == null
                    ? _OperatorSignIn(client: database)
                    : _WarehouseGate(key: ValueKey(user.id), client: database);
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
  String? _error;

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
      await widget.client.auth.signInWithPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
    } catch (_) {
      if (mounted)
        setState(() =>
            _error = 'Sign-in failed. Check your credentials and connection.');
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
                  obscureText: true,
                  decoration: const InputDecoration(
                      suffixIcon: ScannerKeyboardButton(),
                      suffixIconConstraints: BoxConstraints(),
                      labelText: 'Password')),
              if (_error != null) Text(_error!),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: _busy ? null : _signIn,
                  child: const Text('Sign in')),
            ])),
      );
}

class _WarehouseGate extends StatefulWidget {
  const _WarehouseGate({super.key, required this.client});
  final SupabaseClient client;

  @override
  State<_WarehouseGate> createState() => _WarehouseGateState();
}

class _WarehouseGateState extends State<_WarehouseGate> {
  late Future<List<Map<String, dynamic>>> _warehouses = _loadWarehouses();
  bool _opening = false;

  Future<List<Map<String, dynamic>>> _loadWarehouses() async {
    final operator = widget.client.auth.currentUser!;
    final directory = await getApplicationSupportDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}warehouses-${operator.id}.json',
    );
    List<Map<String, dynamic>> rows;
    try {
      rows = await widget.client
          .from('scanner_warehouses')
          .select('id,organization_id,name')
          .order('name');
    } on PostgrestException {
      rethrow;
    } on AuthException {
      rethrow;
    } catch (_) {
      if (!await file.exists()) rethrow;
      return (jsonDecode(await file.readAsString()) as List)
          .cast<Map<String, dynamic>>();
    }
    try {
      final temp = await File('${file.path}.tmp')
          .writeAsString(jsonEncode(rows), flush: true);
      await temp.rename(file.path);
    } on FileSystemException {
      // Warehouse browsing can still work online if local storage is full.
    }
    return rows;
  }

  Future<void> _open(Map<String, dynamic> warehouse) async {
    final operator = widget.client.auth.currentUser;
    if (_opening || operator == null) return;
    setState(() => _opening = true);
    final service = SupabaseService(
      organizationId: warehouse['organization_id'] as String,
      warehouseId: warehouse['id'] as String,
      operatorId: operator.id,
    );
    ContinuousScannerState? draft;
    try {
      if (await service.replayPendingSubmission() && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Pending inventory submission confirmed.')),
        );
      }
      final saved = await service.loadDraft();
      if (saved != null) draft = ContinuousScannerState.fromDraft(saved);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Could not confirm the pending submission. Check your connection and reopen this warehouse.')),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _opening = false);
    }
    if (!mounted || widget.client.auth.currentUser?.id != operator.id) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => RepositoryProvider.value(
        value: service,
        child: MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => DashboardCubit(service)),
            BlocProvider(
                create: (_) => ContinuousScannerCubit(service, draft: draft)),
            BlocProvider(create: (_) => PartyCubit(service)),
          ],
          child: const MainNavigationScreen(),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Select warehouse'), actions: [
          IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout),
              onPressed: _opening ? null : () => widget.client.auth.signOut()),
        ]),
        body: SafeArea(
            top: false,
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _warehouses,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                      child: TextButton(
                    onPressed: () =>
                        setState(() => _warehouses = _loadWarehouses()),
                    child: const Text('Warehouse list unavailable. Retry'),
                  ));
                }
                final rows = snapshot.data!;
                if (rows.isEmpty)
                  return const Center(
                      child: Text('No warehouses assigned to this account.'));
                return ListView(children: [
                  for (final row in rows)
                    ListTile(
                      title: Text(row['name'] as String),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _opening ? null : () => _open(row),
                    ),
                ]);
              },
            )),
      );
}
