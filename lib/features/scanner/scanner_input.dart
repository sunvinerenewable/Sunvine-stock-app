import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/features/scanner/camera_scan_page.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

void refocusManualInput(FocusNode manualFocusNode, {required bool mounted}) {
  if (!mounted) return;
  manualFocusNode.requestFocus();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && manualFocusNode.canRequestFocus) {
      manualFocusNode.requestFocus();
    }
  });
}

bool handleHardwareKey({
  required KeyEvent event,
  required BuildContext context,
  required FocusNode manualFocusNode,
  required TextEditingController manualInputCtrl,
  required bool active,
  required bool mounted,
  required VoidCallback onRefocus,
}) {
  if (!active || !mounted) return false;

  // Check if a modal dialog or route is covering this screen
  final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
  if (!isCurrentRoute) return false;

  // If batch is locked or saving, ignore
  final cubit = context.read<ContinuousScannerCubit>();
  if (cubit.state.isSaving || cubit.state.showMergeDialog) {
    return false;
  }

  // If manual focus node already has focus, TextField handles it natively
  if (manualFocusNode.hasPrimaryFocus) {
    return false;
  }

  // If user is editing another field (e.g. Customer, Challan, Vehicle), don't intercept
  final primaryFocus = FocusManager.instance.primaryFocus;
  final editor =
      primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();
  if (editor != null && editor.widget.controller != manualInputCtrl) {
    return false;
  }

  // Otherwise, direct the physical scanner gun input to the serial box
  if (event is KeyDownEvent) {
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final val = manualInputCtrl.text.trim();
      if (val.isNotEmpty) {
        cubit.processBarcode(val);
        manualInputCtrl.clear();
      }
      onRefocus();
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
      if (manualInputCtrl.text.isNotEmpty) {
        manualInputCtrl.text = manualInputCtrl.text
            .substring(0, manualInputCtrl.text.length - 1);
        manualInputCtrl.selection =
            TextSelection.collapsed(offset: manualInputCtrl.text.length);
      }
      onRefocus();
      return true;
    } else if (event.character != null && event.character!.isNotEmpty) {
      manualInputCtrl.text += event.character!;
      manualInputCtrl.selection =
          TextSelection.collapsed(offset: manualInputCtrl.text.length);
      onRefocus();
      return true;
    }
  }

  return false;
}

void openCamera(BuildContext context, {VoidCallback? onDone}) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BlocProvider.value(
        value: context.read<ContinuousScannerCubit>(),
        child: const CameraScanPage(),
      ),
      fullscreenDialog: true,
    ),
  );
  onDone?.call();
}

Widget buildCameraLauncher(
  BuildContext context,
  ContinuousScannerState state,
  bool batchLocked, {
  required VoidCallback onOpen,
}) {
  final isOutward = state.scanMode == ScanMode.outward;
  final primaryColor =
      isOutward ? AppTheme.primaryGreen : Colors.blue.shade700;

  return Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppTheme.cardBorder),
      boxShadow: [
        BoxShadow(
          color: primaryColor.withValues(alpha: 0.08),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: primaryColor,
            foregroundColor: Colors.white,
            elevation: 2,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: batchLocked ? null : onOpen,
          icon: const Icon(LucideIcons.camera, size: 20),
          label: const Text(
            'Open Camera Scanner',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(LucideIcons.scanLine, size: 13, color: AppTheme.textMuted),
            SizedBox(width: 5),
            Flexible(
              child: Text(
                'Full-screen continuous viewfinder with instant feedback',
                style: TextStyle(
                  fontSize: 10.5,
                  color: AppTheme.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
