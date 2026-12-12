import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/ios_patterns.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

class InwardBatchSummarySheet extends StatefulWidget {
  final String batchCode;
  final String supplierName;
  final String brand;
  final String productType;
  final String dcrType;
  final String wattageOrCapacity;
  final String challanNo;
  final String vehicleNo;
  final int totalCount;
  final int panelCount;
  final int inverterCount;
  final bool isSaving;
  final void Function({required bool exportExcel, required String remarks})
      onConfirm;
  final VoidCallback onDismiss;

  const InwardBatchSummarySheet({
    super.key,
    required this.batchCode,
    required this.supplierName,
    required this.brand,
    required this.productType,
    required this.dcrType,
    required this.wattageOrCapacity,
    required this.challanNo,
    required this.vehicleNo,
    required this.totalCount,
    required this.panelCount,
    required this.inverterCount,
    required this.isSaving,
    required this.onConfirm,
    required this.onDismiss,
  });

  @override
  State<InwardBatchSummarySheet> createState() =>
      _InwardBatchSummarySheetState();
}

class _InwardBatchSummarySheetState extends State<InwardBatchSummarySheet> {
  final TextEditingController _remarksController = TextEditingController();
  bool _exportExcel = true;

  @override
  void dispose() {
    _remarksController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPadding = bottomInset > 0
        ? bottomInset + 16
        : AppTheme.bottomBarClearance(context, extra: 16, minClearance: 24);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottomPadding),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.accentTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(LucideIcons.packageCheck,
                      color: colors.accentText, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Review Inward Batch',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.label,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.batchCode,
                        style: serialTextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: colors.accentText,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: Icon(LucideIcons.x,
                      size: 20, color: colors.labelSecondary),
                  onPressed: widget.isSaving ? null : widget.onDismiss,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Summary Stats Box
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.bgSubtle,
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(color: colors.separator),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IosLabeledRow(
                    label: 'Total Items Scanned',
                    value: '${widget.totalCount}',
                    highlight: true,
                  ),
                  if (widget.panelCount > 0) ...[
                    const SizedBox(height: 6),
                    IosLabeledRow(
                      label: 'Solar Panels',
                      value: '${widget.panelCount}',
                    ),
                  ],
                  if (widget.inverterCount > 0) ...[
                    const SizedBox(height: 6),
                    IosLabeledRow(
                      label: 'Inverters',
                      value: '${widget.inverterCount}',
                    ),
                  ],
                  Divider(height: 16, thickness: 0.5, color: colors.separator),
                  IosLabeledRow(
                    label: 'Supplier',
                    value: widget.supplierName.isEmpty
                        ? 'Direct Inward'
                        : widget.supplierName,
                  ),
                  const SizedBox(height: 6),
                  IosLabeledRow(label: 'Brand', value: widget.brand),
                  const SizedBox(height: 6),
                  IosLabeledRow(
                    label: 'Wattage / capacity',
                    value: widget.wattageOrCapacity,
                  ),
                  if (widget.productType == 'PANEL') ...[
                    const SizedBox(height: 6),
                    IosLabeledRow(
                      label: 'Classification',
                      value: widget.dcrType,
                    ),
                  ],
                  if (widget.challanNo.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    IosLabeledRow(
                      label: 'Challan / PO',
                      value: widget.challanNo,
                    ),
                  ],
                  if (widget.vehicleNo.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    IosLabeledRow(
                      label: 'Vehicle No',
                      value: widget.vehicleNo,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Optional Remarks Field
            TextField(
              controller: _remarksController,
              style: TextStyle(fontSize: 14, color: colors.label),
              decoration: InputDecoration(
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                labelText: 'Batch Notes / Remarks (Optional)',
                hintText: 'e.g. Received in good condition, pallet 2 of 4',
                labelStyle:
                    TextStyle(fontSize: 13, color: colors.labelSecondary),
                hintStyle:
                    TextStyle(fontSize: 13, color: colors.labelSecondary),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
            ),
            const SizedBox(height: 8),

            // Excel Export Checkbox
            InkWell(
              onTap: () => setState(() => _exportExcel = !_exportExcel),
              borderRadius: BorderRadius.circular(AppRadius.chip),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    Checkbox(
                      value: _exportExcel,
                      onChanged: (val) =>
                          setState(() => _exportExcel = val ?? true),
                      activeColor: colors.accentFill,
                      checkColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        'Generate & Share Inward Excel (.xlsx)',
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
            ),
            const SizedBox(height: 16),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.isSaving ? null : widget.onDismiss,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      side: BorderSide(color: colors.separator),
                      foregroundColor: colors.label,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                      ),
                    ),
                    child: const Text(
                      'Cancel',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: widget.isSaving
                        ? null
                        : () => widget.onConfirm(
                              exportExcel: _exportExcel,
                              remarks: _remarksController.text.trim(),
                            ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: colors.accentFill,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                      ),
                    ),
                    child: widget.isSaving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(LucideIcons.check, size: 17),
                              SizedBox(width: 6),
                              Text(
                                'Save Inward Batch',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
