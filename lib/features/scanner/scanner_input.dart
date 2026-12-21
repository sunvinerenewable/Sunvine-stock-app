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

  // If batch is locked, saving, or awaiting warning resolution, ignore
  final cubit = context.read<ContinuousScannerCubit>();
  if (cubit.state.isSaving ||
      cubit.state.showMergeDialog ||
      cubit.state.pendingFormatWarning != null) {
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
  final colors = AppColors.of(context);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accentFill,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
        ),
        onPressed: batchLocked ? null : onOpen,
        icon: const Icon(LucideIcons.camera, size: 20),
        label: Text(
          'Open Camera Scanner',
          style: AppType.headline(color: Colors.white),
        ),
      ),
      const SizedBox(height: AppSpace.xs),
      Text(
        'Full-screen continuous viewfinder with instant feedback',
        textAlign: TextAlign.center,
        style: AppType.caption1(color: colors.labelSecondary),
      ),
    ],
  );
}
