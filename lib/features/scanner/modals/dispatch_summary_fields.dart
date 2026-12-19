import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

Widget buildSummaryRow(
  BuildContext context,
  String label,
  String value, {
  bool isHighlight = false,
}) {
  final colors = AppColors.of(context);
  return Wrap(
    alignment: WrapAlignment.spaceBetween,
    spacing: 8,
    runSpacing: 4,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: isHighlight ? 14 : 12.5,
          fontWeight: isHighlight ? FontWeight.w600 : FontWeight.w500,
          color: isHighlight ? colors.label : colors.labelSecondary,
        ),
      ),
      Text(
        value,
        style: TextStyle(
          fontSize: isHighlight ? 15 : 12.5,
          fontWeight: FontWeight.w700,
          color: isHighlight ? colors.accentText : colors.label,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

Widget buildCustomerField(
  BuildContext context,
  TextEditingController controller,
) {
  final colors = AppColors.of(context);
  return TextField(
    controller: controller,
    textCapitalization: TextCapitalization.words,
    style: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w500,
      color: colors.label,
    ),
    decoration: InputDecoration(
      suffixIcon: const ScannerKeyboardButton(),
      suffixIconConstraints: const BoxConstraints(),
      labelText: 'Customer / Party Name *',
      hintText: 'Enter customer name',
      labelStyle: TextStyle(fontSize: 13, color: colors.labelSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      filled: true,
      fillColor: colors.bgSubtle,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.separator),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.separator),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.accentFill, width: 1.5),
      ),
    ),
  );
}

Widget buildLocationField(
  BuildContext context,
  TextEditingController controller,
) {
  final colors = AppColors.of(context);
  return TextField(
    controller: controller,
    textCapitalization: TextCapitalization.words,
    style: TextStyle(fontSize: 14, color: colors.label),
    decoration: InputDecoration(
      suffixIcon: const ScannerKeyboardButton(),
      suffixIconConstraints: const BoxConstraints(),
      labelText: 'Location (Optional)',
      hintText: 'e.g. Rajkot Site, Godown B',
      labelStyle: TextStyle(fontSize: 13, color: colors.labelSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      filled: true,
      fillColor: colors.bgSubtle,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.separator),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.separator),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.accentFill, width: 1.5),
      ),
    ),
  );
}

Widget buildRemarksField(
  BuildContext context,
  TextEditingController controller,
) {
  final colors = AppColors.of(context);
  return TextField(
    controller: controller,
    style: TextStyle(fontSize: 14, color: colors.label),
    decoration: InputDecoration(
      suffixIcon: const ScannerKeyboardButton(),
      suffixIconConstraints: const BoxConstraints(),
      labelText: 'Remarks / Notes (Optional)',
      hintText: 'e.g. Paid in cash, gate pass issued',
      labelStyle: TextStyle(fontSize: 13, color: colors.labelSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      filled: true,
      fillColor: colors.bgSubtle,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.separator),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.separator),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: colors.accentFill, width: 1.5),
      ),
    ),
    maxLines: 2,
  );
}

Widget buildMergeOption(
  BuildContext context, {
  required bool mergeWithPrevious,
  required ValueChanged<bool?> onChanged,
}) {
  final colors = AppColors.of(context);
  return InkWell(
    onTap: () => onChanged(!mergeWithPrevious),
    borderRadius: BorderRadius.circular(AppRadius.chip),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Checkbox(
            value: mergeWithPrevious,
            onChanged: onChanged,
            activeColor: colors.accentFill,
            checkColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              'Merge into one combined Excel Challan',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget buildExportOption(
  BuildContext context, {
  required bool exportExcel,
  required ValueChanged<bool?> onChanged,
}) {
  final colors = AppColors.of(context);
  return InkWell(
    onTap: () => onChanged(!exportExcel),
    borderRadius: BorderRadius.circular(AppRadius.chip),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Checkbox(
            value: exportExcel,
            onChanged: onChanged,
            activeColor: colors.accentFill,
            checkColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              'Generate & Share Dispatch Excel (.xlsx)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
