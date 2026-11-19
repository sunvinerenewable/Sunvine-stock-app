import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config/supabase_config.dart';
import 'config/theme.dart';
import 'services/supabase_service.dart';
import 'blocs/dashboard/dashboard_cubit.dart';
import 'blocs/scanner/continuous_scanner_cubit.dart';
import 'blocs/scanner/continuous_scanner_state.dart';
import 'blocs/party/party_cubit.dart';
import 'views/home/main_navigation_screen.dart';
import 'views/splash/splash_screen.dart';

const _requireSignIn = bool.fromEnvironment('SCANNER_REQUIRE_SIGN_IN');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _AppBootstrap());
}

class _AppBootstrap extends StatefulWidget {
  const _AppBootstrap();

  @override
  State<_AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<_AppBootstrap> {
  late final Future<Widget> _app = _initializeApp();

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
        future: _app,
        builder: (context, snapshot) =>
            snapshot.data ??
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              home: snapshot.hasError
                  ? const Scaffold(
                      body: Center(
                          child: Text(
                              'Could not start the scanner. Reopen the app to retry.')))
                  : const SplashScreen(),
            ),
      );
}

Future<Widget> _initializeApp() async {
  // Initialize Supabase Client
  final url = SupabaseConfig.url;
  final anonKey = SupabaseConfig.anonKey;

  if (url.isNotEmpty && anonKey.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: url,
        anonKey: anonKey,
      );
    } catch (e) {
      debugPrint('Supabase initialization error: $e');
    }
  } else {
    debugPrint('Supabase credentials not found in environment');
  }

  final client =
      url.isNotEmpty && anonKey.isNotEmpty ? _initializedClient() : null;
  if (_requireSignIn) {
    return SunvineScannerApp(client: client);
  } else {
    final service = SupabaseService.withoutSignIn();
    ContinuousScannerState? draft;
    try {
      final saved = await service.loadDraft();
      if (saved != null) draft = ContinuousScannerState.fromDraft(saved);
    } catch (error) {
      debugPrint('Could not restore the local scan draft.');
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
        body: ListView(padding: const EdgeInsets.all(24), children: [
          TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Work email')),
          TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password')),
          if (_error != null) Text(_error!),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: _busy ? null : _signIn, child: const Text('Sign in')),
        ]),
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
        body: FutureBuilder<List<Map<String, dynamic>>>(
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
        ),
      );
}
