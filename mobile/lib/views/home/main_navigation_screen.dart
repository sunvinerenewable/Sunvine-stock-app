import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../config/theme.dart';
import '../../blocs/dashboard/dashboard_cubit.dart';
import '../../blocs/scanner/continuous_scanner_cubit.dart';
import '../../blocs/scanner/continuous_scanner_state.dart';
import '../../models/dispatch_session_model.dart';
import '../../services/excel_export_service.dart';
import '../../services/supabase_service.dart';
import '../dashboard/stock_dashboard_view.dart';
import '../scanner/continuous_scanner_view.dart';
import '../scanner/scanner_manual_page.dart';
import 'widgets/bottom_nav_dock.dart';
import '../widgets/physical_keyboard_fallback.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _activeTab = 0;
  bool _exporting = false;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _activeTab);
  }

  @override
  void dispose() {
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
              DropdownButtonFormField<String>(
                initialValue: action,
                decoration: const InputDecoration(labelText: 'Movement'),
                items: const [
                  DropdownMenuItem(
                      value: 'RETURN', child: Text('Receive into quarantine')),
                  DropdownMenuItem(
                      value: 'AVAILABLE', child: Text('Inspection passed')),
                  DropdownMenuItem(
                      value: 'DAMAGED', child: Text('Mark damaged')),
                ],
                onChanged: (value) => action = value!,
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
      if (mounted)
        context.read<DashboardCubit>().loadStockSummary(afterWrite: true);
    } catch (_) {
      message =
          'Movement not confirmed. Check access, stock status and connection.';
    }
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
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
      if (mounted)
        await ExcelExportService.shareExcelFile(file, 'Sunvine Dispatch');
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
          if (context.read<SupabaseService>().hasWarehouseScope)
            IconButton(
              tooltip: 'Return or inspection',
              icon: const Icon(Icons.assignment_return_outlined),
              onPressed: _activeTab == 0 ? _openReturn : null,
            ),
          if (context.read<SupabaseService>().hasWarehouseScope)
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
              context.read<DashboardCubit>().loadStockSummary();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        children: [
          // Smooth sliding page view preserving state and camera lifecycle
          PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              const StockDashboardView(),
              ContinuousScannerView(active: _activeTab == 1),
            ],
          ),

          // Fade the content immediately behind the floating dock.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 82,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.72, 1.0],
                    colors: [
                      Color(0x00F8FAFC),
                      AppTheme.surfaceLight,
                      AppTheme.surfaceLight
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Floating bottom navigation dock
          BlocSelector<ContinuousScannerCubit, ContinuousScannerState, int>(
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
        ],
      ),
    );
  }
}
