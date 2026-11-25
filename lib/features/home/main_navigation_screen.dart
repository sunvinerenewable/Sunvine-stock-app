import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/main.dart' show SunvineScannerApp;
import 'package:sunvine_scanner/features/stock_explorer/stock_explorer_screen.dart';
import 'package:sunvine_scanner/features/home/user_management_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/services/excel_export_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/dashboard/stock_dashboard_view.dart';
import 'package:sunvine_scanner/features/scanner/continuous_scanner_view.dart';
import 'package:sunvine_scanner/features/scanner/scanner_manual_page.dart';
import 'package:sunvine_scanner/features/home/widgets/bottom_nav_dock.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key, this.onSignOut, this.adminClient});

  final SupabaseClient? adminClient;
  final VoidCallback? onSignOut;

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _activeTab = 0;
  bool _exporting = false;
  bool _canViewStock = false;
  late final PageController _pageController;
  Timer? _statusWatchdog;
  RealtimeChannel? _realtimeSubscription;
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _activeTab);
    _lifecycleListener = AppLifecycleListener(onResume: _checkAccountStatus);
    _setupAccountWatchdog();
  }

  void _setupAccountWatchdog() {
    SupabaseClient? client;
    try {
      client = Supabase.instance.client;
    } catch (_) {}
    final uid = client?.auth.currentUser?.id;
    if (client == null || uid == null) return;

    try {
      _realtimeSubscription = client
          .channel('account-status-$uid')
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'scanner_users',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'id',
              value: uid,
            ),
            callback: (payload) {
              final newRecord = payload.newRecord;
              if (newRecord.isNotEmpty && newRecord['active'] == false) {
                _triggerDeactivationSignOut();
              }
            },
          )
          .subscribe();
    } catch (_) {}

    _statusWatchdog = Timer.periodic(const Duration(seconds: 4), (_) {
      _checkAccountStatus();
    });
  }

  Future<void> _checkAccountStatus() async {
    SupabaseClient? client;
    try {
      client = Supabase.instance.client;
    } catch (_) {}
    final uid = client?.auth.currentUser?.id;
    if (client == null || uid == null || !mounted) return;
    try {
      Map<String, dynamic>? res; try { res = await client.from('scanner_users').select('role,active,can_view_stock').eq('id', uid).maybeSingle(); } catch (_) { res = await client.from('scanner_users').select('role,active').eq('id', uid).maybeSingle(); }
      if (!mounted) return;
      if (res != null) {
        if (res['active'] != true) {
          _triggerDeactivationSignOut();
          return;
        }
        final allowed =
            res['role'] == 'super_admin' || res['can_view_stock'] == true;
        if (_canViewStock != allowed) {
          setState(() => _canViewStock = allowed);
        }
      }
    } on PostgrestException catch (e) {
      if (!mounted) return;
      if (e.code == '42501' ||
          e.message.toLowerCase().contains('active scanner account required') ||
          e.message.toLowerCase().contains('deactivated')) {
        _triggerDeactivationSignOut();
      }
    } catch (_) {}
  }

  void _triggerDeactivationSignOut() {
    _statusWatchdog?.cancel();
    _realtimeSubscription?.unsubscribe();
    SunvineScannerApp.deactivationNotice.value =
        'Your scanner account is deactivated. Contact your administrator.';
    if (widget.onSignOut != null) {
      widget.onSignOut!();
    } else {
      try {
        Supabase.instance.client.auth.signOut();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _statusWatchdog?.cancel();
    _realtimeSubscription?.unsubscribe();
    _lifecycleListener.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openReturn() async {
    String serial = '';
    String brand = '';
    String action = 'RETURN';
    final form = GlobalKey<FormState>();
    final movement =
        await showDialog<({String serial, String brand, String action})>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Return or inspection'),
        content: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                decoration: const InputDecoration(
                    suffixIcon: ScannerKeyboardButton(),
                    suffixIconConstraints: BoxConstraints(),
                    labelText: 'Exact serial'),
                validator: (value) =>
                    value?.trim().isNotEmpty == true ? null : 'Enter a serial',
                onSaved: (value) => serial = value!.trim(),
              ),
              TextFormField(
                decoration: const InputDecoration(
                    suffixIcon: ScannerKeyboardButton(),
                    suffixIconConstraints: BoxConstraints(),
                    labelText: 'Brand'),
                validator: (value) =>
                    value?.trim().isNotEmpty == true ? null : 'Enter the brand',
                onSaved: (value) => brand = value!.trim(),
              ),
              const SizedBox(height: 10),
              AppDropdown<String>(
                label: 'Movement',
                value: action,
                searchable: false,
                items: const [
                  AppDropdownItem(
                      value: 'RETURN', label: 'Receive into quarantine'),
                  AppDropdownItem(
                      value: 'AVAILABLE', label: 'Inspection passed'),
                  AppDropdownItem(value: 'DAMAGED', label: 'Mark damaged'),
                ],
                onChanged: (value) {
                  if (value != null) action = value;
                },
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              form.currentState!.save();
              Navigator.pop(dialogContext,
                  (serial: serial, brand: brand, action: action));
            },
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (!mounted || movement == null) return;
    String message;
    try {
      final status = await context.read<SupabaseService>().updateReturn(
            serial: movement.serial,
            brand: movement.brand,
            disposition: movement.action == 'RETURN' ? null : movement.action,
          );
      message = 'Stock status updated to $status.';
      if (mounted) {
        context.read<DashboardCubit>().loadStockSummary(afterWrite: true);
      }
    } catch (_) {
      message =
          'Movement not confirmed. Check access, stock status and connection.';
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _openDispatchHistory() async {
    setState(() => _exporting = true);
    final service = context.read<SupabaseService>();
    try {
      final recent = await service.getRecentDispatches();
      if (!mounted) return;
      final session = await showDialog<DispatchSessionModel>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('Recent dispatches'),
          children: [
            if (recent.isEmpty)
              const SimpleDialogOption(
                  child: Text('No dispatches in this warehouse.')),
            for (final dispatch in recent)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(dispatch),
                child: ListTile(
                  title: Text(dispatch.partyName),
                  subtitle: Text(
                      '${dispatch.dispatchDate} · ${dispatch.challanNo ?? dispatch.id}'),
                  trailing: const Icon(Icons.download_outlined),
                ),
              ),
          ],
        ),
      );
      if (session == null || !mounted) return;
      final items = await service.getDispatchItemsForSessions([session.id]);
      if (items.length != session.totalPanels + session.totalInverters) {
        throw StateError('The saved dispatch has missing lines.');
      }
      final file = await ExcelExportService.generateDispatchExcel(
        dispatchId: session.id,
        partyName: session.partyName,
        dispatchDate: session.dispatchDate,
        challanNo: session.challanNo,
        vehicleNo: session.vehicleNo,
        items: items,
      );
      if (mounted) {
        await ExcelExportService.shareExcelFile(file, 'Sunvine Dispatch');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Could not export the saved dispatch. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceLight,
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              if (widget.adminClient != null)
                ListTile(
                    leading: const Icon(Icons.manage_accounts),
                    title: const Text('User Management'),
                    onTap: () {
                      final nav = Navigator.of(context);
                      nav.pop();
                      nav.push(MaterialPageRoute<void>(
                          builder: (_) => UserManagementScreen(
                              client: widget.adminClient!)));
                    }),
              if (_canViewStock)
                ListTile(
                  leading: const Icon(LucideIcons.boxes),
                  title: const Text('Stock & Series Explorer'),
                  onTap: () {
                    final nav = Navigator.of(context);
                    final cubit = context.read<DashboardCubit>();
                    nav.pop();
                    nav.push(MaterialPageRoute<void>(
                      builder: (_) => StockExplorerScreen(
                        dashboardCubit: cubit,
                      ),
                    ));
                  },
                ),
              ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: const Text('Scanner Manual'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push<void>(MaterialPageRoute(
                    builder: (_) => const ScannerManualPage(),
                  ));
                },
              ),
              if (widget.onSignOut != null)
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Sign out'),
                  onTap: () {
                    Navigator.of(context).pop();
                    widget.onSignOut!();
                  },
                ),
            ],
          ),
        ),
      ),
      appBar: AppBar(
        toolbarHeight: 68,
        elevation: 0,
        backgroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Image.asset(
              'assets/branding/sunvine-logo.png',
              width: 168,
              height: 36,
              alignment: Alignment.centerLeft,
              fit: BoxFit.contain,
              semanticLabel: 'Sunvine Renewable Energy',
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Return or inspection',
            icon: const Icon(Icons.assignment_return_outlined),
            onPressed: _activeTab == 0 ? _openReturn : null,
          ),
          IconButton(
            tooltip: 'Dispatch history and export',
            icon: const Icon(Icons.history),
            onPressed: _exporting ? null : _openDispatchHistory,
          ),
          IconButton(
            tooltip: 'Refresh Stock',
            icon: const Icon(LucideIcons.refreshCw, size: 18),
            color: AppTheme.textDark,
            onPressed: () {
              context.read<DashboardCubit>().loadStockSummary(); _checkAccountStatus();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: MediaQuery.viewInsetsOf(context).bottom == 0,
        child: PageView(
          controller: _pageController,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            const StockDashboardView(),
            ContinuousScannerView(active: _activeTab == 1),
          ],
        ),
      ),
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : SafeArea(
              top: false,
              child: BlocSelector<ContinuousScannerCubit,
                  ContinuousScannerState, int>(
                selector: (state) => state.stagingItems.length,
                builder: (context, stagingCount) {
                  return BottomNavDock(
                    activeIndex: _activeTab,
                    stagingCount: stagingCount,
                    onIndexChanged: (idx) {
                      if (idx == _activeTab) return;
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() => _activeTab = idx);
                      _pageController.animateToPage(
                        idx,
                        duration: const Duration(milliseconds: 250),
                        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                      );
                    },
                  );
                },
              ),
            ),
    );
  }
}
