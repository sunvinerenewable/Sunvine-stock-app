import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';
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
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(LucideIcons.packageCheck,
                      color: AppTheme.primaryGreen, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Review Inward Batch',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.batchCode,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primaryGreen,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x,
                      size: 18, color: AppTheme.textMuted),
                  onPressed: widget.onDismiss,
                  splashRadius: 18,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Summary Stats Box
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.surfaceLight,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.cardBorder),
              ),
              child: Column(
                children: [
                  _summaryRow('Total Items Scanned', '${widget.totalCount}',
                      isHighlight: true),
                  if (widget.panelCount > 0) ...[
                    const SizedBox(height: 6),
                    _summaryRow('Solar Panels', '${widget.panelCount}'),
                  ],
                  if (widget.inverterCount > 0) ...[
                    const SizedBox(height: 6),
                    _summaryRow('Inverters', '${widget.inverterCount}'),
                  ],
                  const Divider(height: 16, color: AppTheme.cardBorder),
                  _summaryRow(
                    'Supplier',
                    widget.supplierName.isEmpty
                        ? 'Direct Inward'
                        : widget.supplierName,
                  ),
                  const SizedBox(height: 6),
                  _summaryRow('Brand', widget.brand),
                  _summaryRow('Wattage / capacity', widget.wattageOrCapacity),
                  if (widget.productType == 'PANEL') ...[
                    const SizedBox(height: 6),
                    _summaryRow('Classification', widget.dcrType),
                  ],
                  if (widget.challanNo.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _summaryRow('Challan / PO', widget.challanNo),
                  ],
                  if (widget.vehicleNo.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _summaryRow('Vehicle No', widget.vehicleNo),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Optional Remarks Field
            TextField(
              controller: _remarksController,
              decoration: InputDecoration(
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                labelText: 'Batch Notes / Remarks (Optional)',
                hintText: 'e.g. Received in good condition, pallet 2 of 4',
                labelStyle:
                    const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                hintStyle: TextStyle(fontSize: 12, color: Colors.grey.shade400),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
            ),
            const SizedBox(height: 12),

            // Excel Export Checkbox
            InkWell(
              onTap: () => setState(() => _exportExcel = !_exportExcel),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      height: 24,
                      width: 24,
                      child: Checkbox(
                        value: _exportExcel,
                        onChanged: (val) =>
                            setState(() => _exportExcel = val ?? true),
                        activeColor: AppTheme.primaryGreen,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Generate & Share Inward Excel (.xlsx)',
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
            ),
            const SizedBox(height: 18),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.isSaving ? null : widget.onDismiss,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      side: const BorderSide(color: AppTheme.cardBorder),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textMuted),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: widget.isSaving
                        ? null
                        : () => widget.onConfirm(
                              exportExcel: _exportExcel,
                              remarks: _remarksController.text.trim(),
                            ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: widget.isSaving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(LucideIcons.check, size: 16),
                              SizedBox(width: 6),
                              Text(
                                'Save Inward Batch',
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w800),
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

  Widget _summaryRow(String label, String value, {bool isHighlight = false}) {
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
}
