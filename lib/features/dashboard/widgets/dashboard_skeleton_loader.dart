import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

class DashboardSkeletonLoader extends StatefulWidget {
  const DashboardSkeletonLoader({super.key});

  @override
  State<DashboardSkeletonLoader> createState() =>
      _DashboardSkeletonLoaderState();
}

class _DashboardSkeletonLoaderState extends State<DashboardSkeletonLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextReduce = MediaQuery.disableAnimationsOf(context);
    if (nextReduce != _reduceMotion) {
      _reduceMotion = nextReduce;
      if (_reduceMotion) {
        _animCtrl.stop();
      } else if (!_animCtrl.isAnimating) {
        _animCtrl.repeat();
      }
    } else if (!_reduceMotion && !_animCtrl.isAnimating) {
      _animCtrl.repeat();
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AnimatedBuilder(
      animation: _animCtrl,
      builder: (context, _) {
        final shimmerValue = _reduceMotion ? 0.5 : _animCtrl.value;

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
              _bone(
                colors: colors,
                width: double.infinity,
                height: 48,
                borderRadius: AppRadius.control,
                progress: shimmerValue,
              ),
              const SizedBox(height: 14),
              _buildKpiSkeleton(
                colors: colors,
                progress: shimmerValue,
                hasSubDetail: true,
              ),
              const SizedBox(height: 14),
              _buildKpiSkeleton(
                colors: colors,
                progress: shimmerValue,
                hasSubDetail: false,
              ),
              const SizedBox(height: 16),
              _buildSearchSkeleton(colors: colors, progress: shimmerValue),
              const SizedBox(height: 16),
              _buildTableSkeleton(colors: colors, progress: shimmerValue),
            ],
          ),
        );
      },
    );
  }

  Widget _buildKpiSkeleton({
    required AppColors colors,
    required double progress,
    required bool hasSubDetail,
  }) {
    return StockCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _bone(
                colors: colors,
                width: 30,
                height: 30,
                borderRadius: 10,
                progress: progress,
              ),
              const SizedBox(width: 10),
              _bone(
                colors: colors,
                width: 140,
                height: 14,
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
                colors: colors,
                width: 80,
                height: 34,
                borderRadius: 8,
                progress: progress,
              ),
              const SizedBox(width: 8),
              _bone(
                colors: colors,
                width: 56,
                height: 12,
                progress: progress,
              ),
            ],
          ),
          if (hasSubDetail) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                _bone(
                  colors: colors,
                  width: 90,
                  height: 12,
                  progress: progress,
                ),
                const SizedBox(width: 8),
                _bone(
                  colors: colors,
                  width: 80,
                  height: 12,
                  progress: progress,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchSkeleton({
    required AppColors colors,
    required double progress,
  }) {
    return StockCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _bone(colors: colors, width: 130, height: 14, progress: progress),
          const SizedBox(height: 10),
          _bone(
            colors: colors,
            width: double.infinity,
            height: 46,
            borderRadius: AppRadius.control,
            progress: progress,
          ),
        ],
      ),
    );
  }

  Widget _buildTableSkeleton({
    required AppColors colors,
    required double progress,
  }) {
    return StockCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _bone(
                colors: colors,
                width: 160,
                height: 14,
                progress: progress,
              ),
              _bone(
                colors: colors,
                width: 64,
                height: 20,
                borderRadius: 8,
                progress: progress,
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (int i = 0; i < 3; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _bone(
                colors: colors,
                width: double.infinity,
                height: 48,
                borderRadius: AppRadius.control,
                progress: progress,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bone({
    required AppColors colors,
    double? width,
    required double height,
    double borderRadius = 6,
    required double progress,
  }) {
    if (_reduceMotion) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: colors.separator.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(borderRadius),
        ),
      );
    }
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
          colors: [
            colors.separator.withValues(alpha: 0.55),
            colors.bgSubtle,
            colors.separator.withValues(alpha: 0.55),
          ],
          stops: const [0.0, 0.5, 1.0],
        ),
      ),
    );
  }
}
