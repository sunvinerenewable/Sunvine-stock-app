import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';

/// Centralized modern toast / popup notification banner for Sunvine.
class AppToast {
  static void show(
    BuildContext context, {
    required String message,
    IconData icon = LucideIcons.circleCheck,
    Color iconColor = const Color(0xFF4ADE80),
    Duration duration = const Duration(milliseconds: 1800),
  }) {
    HapticFeedback.lightImpact();
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppTheme.textDark,
        elevation: 10,
        margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: Color(0xFF334155), width: 1),
        ),
        duration: duration,
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 16),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void success(BuildContext context, String message) {
    show(
      context,
      message: message,
      icon: LucideIcons.circleCheck,
      iconColor: const Color(0xFF4ADE80),
    );
  }

  static void error(BuildContext context, String message) {
    show(
      context,
      message: message,
      icon: LucideIcons.alertTriangle,
      iconColor: const Color(0xFFFB7185),
    );
  }

  static void info(BuildContext context, String message) {
    show(
      context,
      message: message,
      icon: LucideIcons.info,
      iconColor: const Color(0xFF60A5FA),
    );
  }
}
