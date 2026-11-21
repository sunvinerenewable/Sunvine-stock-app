import 'package:material_ui/material_ui.dart';
import '../../../config/theme.dart';

class PalletProgressBar extends StatelessWidget {
  final int currentCount;
  final int targetCapacity;
  final String label;

  const PalletProgressBar({
    super.key,
    required this.currentCount,
    required this.targetCapacity,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final progress = targetCapacity > 0
        ? (currentCount / targetCapacity).clamp(0.0, 1.0)
        : 0.0;
    final percentage = (progress * 100).toInt();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textDark,
                ),
              ),
              Text(
                '$currentCount / $targetCapacity Items ($percentage%)',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primaryGreen,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: AppTheme.surfaceLight,
              color: AppTheme.primaryGreen,
            ),
          ),
        ],
      ),
    );
  }
}
