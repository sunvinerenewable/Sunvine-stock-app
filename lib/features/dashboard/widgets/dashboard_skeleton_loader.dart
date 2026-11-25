import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';

class DashboardSkeletonLoader extends StatefulWidget {
  const DashboardSkeletonLoader({super.key});

  @override
  State<DashboardSkeletonLoader> createState() =>
      _DashboardSkeletonLoaderState();
}

class _DashboardSkeletonLoaderState extends State<DashboardSkeletonLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animCtrl,
      builder: (context, _) {
        final shimmerValue = _animCtrl.value;

        return SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.only(
            top: 14,
            left: 16,
            right: 16,
            bottom: 120,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top status banner placeholder
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _bone(width: 140, height: 14, progress: shimmerValue),
                  _bone(
                    width: 90,
                    height: 22,
                    borderRadius: 12,
                    progress: shimmerValue,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // KPI 1 Skeleton (Solar Panels)
              _buildKpiSkeleton(
                progress: shimmerValue,
                accentColor: AppTheme.primaryGreen,
                hasSubDetail: true,
              ),

              const SizedBox(height: 14),

              // KPI 2 Skeleton (Solar Inverters)
              _buildKpiSkeleton(
                progress: shimmerValue,
                accentColor: Colors.blue.shade700,
                hasSubDetail: false,
              ),

              const SizedBox(height: 16),

              // Serial Inspector Search Bar Skeleton
              _buildSearchSkeleton(progress: shimmerValue),

              const SizedBox(height: 16),

              // Brand Matrix Table Skeleton
              _buildTableSkeleton(progress: shimmerValue),
            ],
          ),
        );
      },
    );
  }

  Widget _buildKpiSkeleton({
    required double progress,
    required Color accentColor,
    required bool hasSubDetail,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  _bone(
                    width: 28,
                    height: 28,
                    borderRadius: 10,
                    progress: progress,
                  ),
                  const SizedBox(width: 8),
                  _bone(width: 120, height: 14, progress: progress),
                ],
              ),
              _bone(
                width: 64,
                height: 22,
                borderRadius: 12,
                progress: progress,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              _bone(
                width: 72,
                height: 38,
                borderRadius: 8,
                progress: progress,
              ),
              const SizedBox(width: 8),
              _bone(width: 48, height: 12, progress: progress),
            ],
          ),
          if (hasSubDetail) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                _bone(width: 84, height: 12, progress: progress),
                const SizedBox(width: 8),
                _bone(width: 76, height: 12, progress: progress),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchSkeleton({required double progress}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Row(
        children: [
          _bone(width: 20, height: 20, borderRadius: 6, progress: progress),
          const SizedBox(width: 10),
          _bone(width: 180, height: 14, progress: progress),
        ],
      ),
    );
  }

  Widget _buildTableSkeleton({required double progress}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _bone(width: 160, height: 14, progress: progress),
              _bone(
                width: 50,
                height: 18,
                borderRadius: 8,
                progress: progress,
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Table header placeholder
          Row(
            children: [
              Expanded(flex: 3, child: _bone(height: 12, progress: progress)),
              const SizedBox(width: 12),
              Expanded(child: _bone(height: 12, progress: progress)),
              const SizedBox(width: 12),
              Expanded(child: _bone(height: 12, progress: progress)),
              const SizedBox(width: 12),
              Expanded(child: _bone(height: 12, progress: progress)),
            ],
          ),
          const Divider(height: 20, color: Color(0xFFF1F5F9)),
          // 4 Table rows
          for (int i = 0; i < 4; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _bone(
                      height: 14,
                      width: i % 2 == 0 ? 80 : 110,
                      progress: progress,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _bone(height: 14, progress: progress)),
                  const SizedBox(width: 12),
                  Expanded(child: _bone(height: 14, progress: progress)),
                  const SizedBox(width: 12),
                  Expanded(child: _bone(height: 14, progress: progress)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bone({
    double? width,
    required double height,
    double borderRadius = 6,
    required double progress,
  }) {
    // Smooth moving gradient animation
    final beginPercent = -1.0 + (progress * 2.0);
    final endPercent = beginPercent + 1.0;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment(beginPercent, -0.2),
          end: Alignment(endPercent, 0.2),
          colors: const [
            Color(0xFFE2E8F0), // Slate-200 base
            Color(0xFFF8FAFC), // Slate-50 highlight
            Color(0xFFE2E8F0), // Slate-200 base
          ],
          stops: const [0.0, 0.5, 1.0],
        ),
      ),
    );
  }
}
