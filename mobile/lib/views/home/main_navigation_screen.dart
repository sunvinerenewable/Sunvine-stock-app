import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../config/theme.dart';
import '../../blocs/dashboard/dashboard_cubit.dart';
import '../../blocs/scanner/continuous_scanner_cubit.dart';
import '../../blocs/scanner/continuous_scanner_state.dart';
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
              const StockDashboardView(),
              ContinuousScannerView(active: _activeTab == 1),
            ],
          ),

          // Bottom Gradient Blur Barrier (Completely prevents collision with floating dock)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 110,
            child: IgnorePointer(
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.white.withValues(alpha: 0.85),
                          Colors.white,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Floating Glassmorphic Bottom Navigation Dock
          BlocBuilder<ContinuousScannerCubit, ContinuousScannerState>(
            builder: (context, scannerState) {
              return BottomNavDock(
                activeIndex: _activeTab,
                stagingCount: scannerState.stagingItems.length,
                onIndexChanged: (idx) {
                  setState(() => _activeTab = idx);
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
