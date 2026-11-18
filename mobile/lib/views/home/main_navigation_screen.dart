import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../config/theme.dart';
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
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(10),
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
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Sunvine Renewable Energy',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.textDark,
                  ),
                ),
                Text(
                  'Continuous Scanner • Stock Bridge',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.darkGreen,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Stack(
        children: [
          // Active Screen
          IndexedStack(
            index: _activeTab,
            children: const [
              StockDashboardView(),
              ContinuousScannerView(),
            ],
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
