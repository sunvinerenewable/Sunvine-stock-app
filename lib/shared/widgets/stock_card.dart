import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';

class StockCard extends StatelessWidget {
  const StockCard({
    super.key,
    this.width,
    required this.shadowOpacity,
    required this.shadowBlurRadius,
    required this.child,
  });

  final double? width;
  final double shadowOpacity;
  final double shadowBlurRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: shadowOpacity),
            blurRadius: shadowBlurRadius,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}
