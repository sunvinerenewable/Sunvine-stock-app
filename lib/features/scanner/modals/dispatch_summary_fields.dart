import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

Widget buildSummaryRow(String label, String value, {bool isHighlight = false}) {
  return Wrap(
    alignment: WrapAlignment.spaceBetween,
    spacing: 8,
    runSpacing: 4,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: isHighlight ? 13 : 11,
          fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w500,
          color: isHighlight ? AppTheme.textDark : AppTheme.textMuted,
        ),
      ),
      Text(
        value,
        style: TextStyle(
          fontSize: isHighlight ? 14 : 11,
          fontWeight: FontWeight.w700,
          color: isHighlight ? AppTheme.primaryGreen : AppTheme.textDark,
        ),
      ),
    ],
  );
}

Widget buildCustomerField(TextEditingController controller) {
  return TextField(
    controller: controller,
    textCapitalization: TextCapitalization.words,
    decoration: InputDecoration(
      suffixIcon: const ScannerKeyboardButton(),
      suffixIconConstraints: const BoxConstraints(),
      labelText: 'Customer / Party Name *',
      hintText: 'Enter customer name',
      labelStyle: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      filled: true,
      fillColor: AppTheme.surfaceLight,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.cardBorder),
      ),
    ),
  );
}

Widget buildRemarksField(TextEditingController controller) {
  return TextField(
    controller: controller,
    decoration: InputDecoration(
      suffixIcon: const ScannerKeyboardButton(),
      suffixIconConstraints: const BoxConstraints(),
      labelText: 'Remarks / Notes (Optional)',
      hintText: 'e.g. Paid in cash, gate pass issued',
      labelStyle: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      filled: true,
      fillColor: AppTheme.surfaceLight,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.cardBorder),
      ),
    ),
    maxLines: 2,
  );
}

Widget buildMergeOption({
  required bool mergeWithPrevious,
  required ValueChanged<bool?> onChanged,
}) {
  return InkWell(
    onTap: () => onChanged(!mergeWithPrevious),
    child: Row(
      children: [
        SizedBox(
          height: 20,
          width: 20,
          child: Checkbox(
            value: mergeWithPrevious,
            onChanged: onChanged,
            activeColor: AppTheme.primaryGreen,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            'Merge into one combined Excel Challan',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppTheme.textDark,
            ),
          ),
        ),
      ],
    ),
  );
}

Widget buildExportOption({
  required bool exportExcel,
  required ValueChanged<bool?> onChanged,
}) {
  return InkWell(
    onTap: () => onChanged(!exportExcel),
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            height: 24,
            width: 24,
            child: Checkbox(
              value: exportExcel,
              onChanged: onChanged,
              activeColor: AppTheme.primaryGreen,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Generate & Share Dispatch Excel (.xlsx)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.textDark,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
