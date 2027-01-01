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
  bool _canEditStock = false;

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
      Map<String, dynamic>? profile;
      try {
        profile = await client
            .from('scanner_users')
            .select('role,can_view_stock,can_edit_stock')
            .eq('id', uid)
            .maybeSingle();
      } catch (_) {
        try {
          profile = await client
              .from('scanner_users')
              .select('role,can_view_stock')
              .eq('id', uid)
              .maybeSingle();
        } catch (_) {
          profile = await client
              .from('scanner_users')
              .select('role')
              .eq('id', uid)
              .maybeSingle();
        }
      }
      if (mounted && profile != null) {
        final p = profile;
        setState(() {
          _canViewStock = p['role'] == 'super_admin' || p['can_view_stock'] == true;
          _canEditStock = p['role'] == 'super_admin' || p['can_edit_stock'] == true;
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
          final colors = AppColors.of(context);
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.warningTint,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.alertTriangle,
                      size: 36,
                      color: colors.warning,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Error: ${state.message}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.label,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accentFill,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                      ),
                    ),
                    onPressed: () =>
                        context.read<DashboardCubit>().loadStockSummary(),
                    icon: const Icon(LucideIcons.refreshCw, size: 17),
                    label: const Text(
                      'Retry Connection',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        if (state is DashboardLoaded) {
          final colors = AppColors.of(context);
          return RefreshIndicator(
            color: colors.accentFill,
            onRefresh: () async {
              await context.read<DashboardCubit>().loadStockSummary();
              await _checkPermission();
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.only(
                top: AppSpace.sm,
                left: AppSpace.md,
                right: AppSpace.md,
                bottom: AppTheme.floatingDockClearance(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(
                      left: AppSpace.xxs,
                      right: AppSpace.xxs,
                      bottom: AppSpace.sm,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: state.isOfflineCached
                                        ? colors.warning
                                        : colors.accentText,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    state.isOfflineCached
                                        ? 'CACHED INVENTORY'
                                        : 'LIVE INVENTORY',
                                    style: AppType.caption1(
                                      color: colors.labelSecondary,
                                    ).copyWith(
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.9,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Stock',
                              style: AppType.largeTitle(color: colors.label),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accentTint,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: colors.accentBorder,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.packageCheck,
                                size: 14,
                                color: colors.accentText,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  '${NumberFormat.decimalPattern().format(state.availablePanels + state.availableInverters)} in stock',
                                  style: AppType.caption1(
                                    color: colors.accentText,
                                    tabular: true,
                                  ).copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  MasterExcelDownload(scope: context.read<SupabaseService>()),
                  if (_canViewStock)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.label,
                          backgroundColor: colors.bgCell,
                          side: BorderSide(color: colors.separator, width: 1.2),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.control)),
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
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  // Offline Cached Notice Banner
                  if (state.isOfflineCached && state.cachedAt != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                        decoration: BoxDecoration(
                          color: colors.warningTint,
                          borderRadius:
                              BorderRadius.circular(AppRadius.control),
                          border: Border.all(color: colors.warningBorder),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.wifiOff,
                                size: 16, color: colors.warning),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Offline Mode · Cached stock from ${DateFormat('d MMM, h:mm:ss a').format(state.cachedAt!.toLocal())}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.warning,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Retry refresh',
                              constraints: const BoxConstraints(
                                  minWidth: 44, minHeight: 44),
                              onPressed: () => context
                                  .read<DashboardCubit>()
                                  .loadStockSummary(),
                              icon: Icon(LucideIcons.refreshCw,
                                  size: 16, color: colors.warning),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (state.quarantinedPanels + state.quarantinedInverters > 0 ||
                      state.damagedPanels + state.damagedInverters > 0)
                    _AnimatedItem(
                      delayMs: 40,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Material(
                          color: colors.warningTint,
                          borderRadius:
                              BorderRadius.circular(AppRadius.control),
                          child: InkWell(
                            borderRadius:
                                BorderRadius.circular(AppRadius.control),
                            onTap: () {
                              final cubit = context.read<DashboardCubit>();
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => StockExplorerScreen(
                                    dashboardCubit: cubit,
                                    initialStatusTab: 1,
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.control),
                                border:
                                    Border.all(color: colors.warningBorder),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    LucideIcons.undo2,
                                    size: 18,
                                    color: colors.warning,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      [
                                        if (state.quarantinedPanels +
                                                state.quarantinedInverters >
                                            0)
                                          '${state.quarantinedPanels + state.quarantinedInverters} returned (quarantined)',
                                        if (state.damagedPanels +
                                                state.damagedInverters >
                                            0)
                                          '${state.damagedPanels + state.damagedInverters} damaged',
                                      ].join(' · '),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: colors.warning,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    size: 18,
                                    color: colors.warning,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // KPI 1: Solar Panels with Staggered Entrance
                  _AnimatedItem(
                    delayMs: 60,
                    child: KpiCard(
                      title: 'Solar Panels',
                      icon: LucideIcons.zap,
                      heroCount: '${state.availablePanels}',
                      heroUnit: 'in stock',
                      totalInwardCount: '${state.totalPanels}',
                      soldCount: '${state.dispatchedPanels}',
                      accentColor: colors.accentText,
                      subDetail: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${state.dcrPanels} DCR Subsidy',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.accentText,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            '·  ${state.nonDcrPanels} Non-DCR',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: colors.labelSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (state.quarantinedPanels > 0)
                            Text(
                              '·  ${state.quarantinedPanels} Quarantined',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.warning,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          if (state.damagedPanels > 0)
                            Text(
                              '·  ${state.damagedPanels} Damaged',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.danger,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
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
                      title: 'Solar Inverters',
                      icon: LucideIcons.boxes,
                      heroCount: '${state.availableInverters}',
                      heroUnit: 'in stock',
                      totalInwardCount: '${state.totalInverters}',
                      soldCount: '${state.dispatchedInverters}',
                      accentColor: colors.inwardText,
                      subDetail: (state.quarantinedInverters > 0 ||
                              state.damagedInverters > 0)
                          ? Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                if (state.quarantinedInverters > 0)
                                  Text(
                                    '${state.quarantinedInverters} Quarantined',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.warning,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                if (state.damagedInverters > 0)
                                  Text(
                                    '${state.damagedInverters} Damaged',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.danger,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                              ],
                            )
                          : null,
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Live Serial Inspector
                  _AnimatedItem(
                    delayMs: 220,
                    child: SerialInspector(
                      allItems: state.allItems,
                      canEditStock: _canEditStock,
                      onStockMutated: () => context
                          .read<DashboardCubit>()
                          .loadStockSummary(afterWrite: true),
                    ),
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
