import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../config/theme.dart';
import '../../../blocs/dashboard/dashboard_cubit.dart';
import '../../../blocs/dashboard/dashboard_state.dart';
import 'widgets/kpi_card.dart';
import 'widgets/serial_inspector.dart';
import 'widgets/brand_matrix_table.dart';

class StockDashboardView extends StatefulWidget {
  const StockDashboardView({super.key});

  @override
  State<StockDashboardView> createState() => _StockDashboardViewState();
}

class _StockDashboardViewState extends State<StockDashboardView> {
  @override
  void initState() {
    super.initState();
    context.read<DashboardCubit>().loadStockSummary();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DashboardCubit, DashboardState>(
      builder: (context, state) {
        if (state is DashboardLoading) {
          return const Center(
            child: CircularProgressIndicator(color: AppTheme.primaryGreen),
          );
        }

        if (state is DashboardError) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(LucideIcons.alertTriangle, size: 36, color: Colors.amber),
                const SizedBox(height: 12),
                Text('Error: ${state.message}', style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => context.read<DashboardCubit>().loadStockSummary(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }

        if (state is DashboardLoaded) {
          return RefreshIndicator(
            color: AppTheme.primaryGreen,
            onRefresh: () => context.read<DashboardCubit>().loadStockSummary(),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(
                top: 12,
                left: 16,
                right: 16,
                bottom: 100, // Space for floating bottom nav
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Live Status Banner
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.cardBorder),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppTheme.primaryGreen,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Supabase Cloud DB Live',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textDark,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.refreshCw, size: 16),
                          onPressed: () =>
                              context.read<DashboardCubit>().loadStockSummary(),
                          color: AppTheme.textMuted,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // KPI 1: Solar Panels
                  KpiCard(
                    title: 'Solar Panels Stock',
                    icon: LucideIcons.zap,
                    totalCount: '${state.totalPanels}',
                    availableCount: '${state.availablePanels}',
                    soldCount: '${state.dispatchedPanels}',
                    accentColor: AppTheme.primaryGreen,
                    subDetail: Row(
                      children: [
                        Text(
                          '${state.dcrPanels} DCR Subsidy',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.darkGreen,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '•  ${state.nonDcrPanels} Non-DCR',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // KPI 2: Inverters
                  KpiCard(
                    title: 'Solar Inverters Stock',
                    icon: LucideIcons.boxes,
                    totalCount: '${state.totalInverters}',
                    availableCount: '${state.availableInverters}',
                    soldCount: '${state.dispatchedInverters}',
                    accentColor: Colors.blue.shade700,
                  ),

                  const SizedBox(height: 14),

                  // Live Serial Inspector
                  SerialInspector(allItems: state.allItems),

                  const SizedBox(height: 14),

                  // Brand Matrix
                  BrandMatrixTable(brandBreakdown: state.brandBreakdown),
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
