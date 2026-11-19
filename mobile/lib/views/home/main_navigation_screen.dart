import 'package:flutter/material.dart';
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
import 'widgets/bottom_nav_dock.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _activeTab = 0;
  bool _scannerOpened = false;
  bool _exporting = false;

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
                decoration: const InputDecoration(labelText: 'Exact serial'),
                validator: (value) =>
                    value?.trim().isNotEmpty == true ? null : 'Enter a serial',
                onSaved: (value) => serial = value!.trim(),
              ),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Brand'),
                validator: (value) =>
                    value?.trim().isNotEmpty == true ? null : 'Enter the brand',
                onSaved: (value) => brand = value!.trim(),
              ),
              DropdownButtonFormField<String>(
                value: action,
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
      appBar: AppBar(
        toolbarHeight: 68,
        elevation: 0,
        backgroundColor: Colors.white,
        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Center(
                child: Text(
                  'S',
                  style: TextStyle(
                    color: AppTheme.accentLime,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Sunvine Renewable Energy',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.textDark,
                    ),
                  ),
                  SizedBox(height: 1),
                  Text(
                    'Continuous Scanner • Stock Bridge',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.darkGreen,
                    ),
                  ),
                ],
              ),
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
          // Persistent tab stack preserving scanner state and camera lifecycle
          IndexedStack(
            index: _activeTab,
            children: [
              TickerMode(
                  enabled: _activeTab == 0, child: const StockDashboardView()),
              if (_scannerOpened)
                TickerMode(
                    enabled: _activeTab == 1,
                    child: ContinuousScannerView(active: _activeTab == 1)),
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
                  setState(() {
                    _activeTab = idx;
                    if (idx == 1) _scannerOpened = true;
                  });
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
