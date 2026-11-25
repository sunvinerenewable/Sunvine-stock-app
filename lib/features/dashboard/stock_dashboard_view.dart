import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_state.dart';
import 'package:sunvine_scanner/features/dashboard/widgets/kpi_card.dart';
import 'package:sunvine_scanner/features/dashboard/widgets/serial_inspector.dart';
import 'package:sunvine_scanner/features/dashboard/widgets/brand_matrix_table.dart';
import 'package:sunvine_scanner/features/dashboard/widgets/dashboard_skeleton_loader.dart';
import 'package:sunvine_scanner/features/dashboard/widgets/master_excel_download.dart';
import 'package:sunvine_scanner/features/stock_explorer/stock_explorer_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';

class StockDashboardView extends StatefulWidget {
  const StockDashboardView({super.key});

  @override
  State<StockDashboardView> createState() => _StockDashboardViewState();
}

class _StockDashboardViewState extends State<StockDashboardView>
    with AutomaticKeepAliveClientMixin {
  bool _canViewStock = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    context.read<DashboardCubit>().loadStockSummary();
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    try {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return;
      Map<String, dynamic>? profile; try { profile = await client.from('scanner_users').select('role,can_view_stock').eq('id', uid).maybeSingle(); } catch (_) { profile = await client.from('scanner_users').select('role').eq('id', uid).maybeSingle(); }
      if (mounted && profile != null) {
        final p = profile;
        setState(() {
          _canViewStock = p['role'] == 'super_admin' || p['can_view_stock'] == true;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return BlocBuilder<DashboardCubit, DashboardState>(
      builder: (context, state) {
        if (state is DashboardLoading || state is DashboardInitial) {
          return const DashboardSkeletonLoader();
        }

        if (state is DashboardError) {
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.alertTriangle,
                      size: 38,
                      color: Colors.amber,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Error: ${state.message}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textDark,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () =>
                        context.read<DashboardCubit>().loadStockSummary(),
                    icon: const Icon(LucideIcons.refreshCw, size: 16),
                    label: const Text(
                      'Retry Connection',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        if (state is DashboardLoaded) {
          return RefreshIndicator(
            color: AppTheme.primaryGreen,
            onRefresh: () async {
              await context.read<DashboardCubit>().loadStockSummary();
              await _checkPermission();
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.only(
                top: 14,
                left: 16,
                right: 16,
                bottom: 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MasterExcelDownload(scope: context.read<SupabaseService>()),
                  if (_canViewStock)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0F172A),
                          side: const BorderSide(
                              color: Color(0xFF0F172A), width: 1.5),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => StockExplorerScreen(
                                dashboardCubit: context.read<DashboardCubit>(),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(LucideIcons.boxes, size: 18),
                        label: const Text(
                          'Stock & Series Explorer',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  // Offline Cached Notice Banner
                  if (state.isOfflineCached && state.cachedAt != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.amber.shade200),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.wifiOff,
                                size: 15, color: Colors.amber.shade900),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Offline Mode · Showing cached stock from ${DateFormat('d MMM, h:mm:ss a').format(state.cachedAt!.toLocal())}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.amber.shade900,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => context
                                  .read<DashboardCubit>()
                                  .loadStockSummary(),
                              child: Icon(LucideIcons.refreshCw,
                                  size: 14, color: Colors.amber.shade900),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // KPI 1: Solar Panels with Staggered Entrance
                  _AnimatedItem(
                    delayMs: 60,
                    child: KpiCard(
                      title: 'Solar Panels Stock',
                      icon: LucideIcons.zap,
                      heroCount: '${state.availablePanels}',
                      heroUnit: 'in stock',
                      totalInwardCount: '${state.totalPanels}',
                      soldCount: '${state.dispatchedPanels}',
                      accentColor: AppTheme.primaryGreen,
                      subDetail: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${state.dcrPanels} DCR Subsidy',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.darkGreen,
                            ),
                          ),
                          Text(
                            '•  ${state.nonDcrPanels} Non-DCR',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // KPI 2: Inverters with Staggered Entrance
                  _AnimatedItem(
                    delayMs: 140,
                    child: KpiCard(
                      title: 'Solar Inverters Stock',
                      icon: LucideIcons.boxes,
                      heroCount: '${state.availableInverters}',
                      heroUnit: 'in stock',
                      totalInwardCount: '${state.totalInverters}',
                      soldCount: '${state.dispatchedInverters}',
                      accentColor: Colors.blue.shade700,
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Live Serial Inspector
                  _AnimatedItem(
                    delayMs: 220,
                    child: SerialInspector(allItems: state.allItems),
                  ),

                  const SizedBox(height: 16),

                  // Brand Matrix Table / Responsive Breakdown
                  _AnimatedItem(
                    delayMs: 300,
                    child:
                        BrandMatrixTable(brandBreakdown: state.brandBreakdown),
                  ),
                ],
              ),
            ),
          );
        }

        return const SizedBox();
      },
    );
  }
}

class _AnimatedItem extends StatelessWidget {
  final int delayMs;
  final Widget child;

  const _AnimatedItem({
    required this.delayMs,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Duration(milliseconds: 120 + delayMs ~/ 4),
      curve: Curves.easeOutCubic,
      builder: (context, value, animChild) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 16 * (1.0 - value)),
            child: animChild,
          ),
        );
      },
      child: child,
    );
  }
}
