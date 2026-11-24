import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

class OutwardDispatchSummarySheet extends StatefulWidget {
  final String dispatchCode;
  final String customerName;
  final String challanNo;
  final String vehicleNo;
  final int totalCount;
  final int panelCount;
  final int inverterCount;
  final List<DispatchSessionModel> existingTodayDispatches;
  final bool isSaving;
  final void Function({
    required String customerName,
    required bool exportExcel,
    required bool mergeWithPrevious,
    required String remarks,
  }) onConfirm;
  final VoidCallback onDismiss;

  const OutwardDispatchSummarySheet({
    super.key,
    required this.dispatchCode,
    required this.customerName,
    required this.challanNo,
    required this.vehicleNo,
    required this.totalCount,
    required this.panelCount,
    required this.inverterCount,
    required this.existingTodayDispatches,
    required this.isSaving,
    required this.onConfirm,
    required this.onDismiss,
  });

  @override
  State<OutwardDispatchSummarySheet> createState() =>
      _OutwardDispatchSummarySheetState();
}

class _OutwardDispatchSummarySheetState
    extends State<OutwardDispatchSummarySheet> {
  late final TextEditingController _customerController;
  final TextEditingController _remarksController = TextEditingController();
  bool _exportExcel = true;
  bool _mergeWithPrevious = false;

  @override
  void initState() {
    super.initState();
    _customerController = TextEditingController(text: widget.customerName);
    _mergeWithPrevious = widget.existingTodayDispatches.isNotEmpty;
  }

  @override
  void dispose() {
    _customerController.dispose();
    _remarksController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasPriorToday = widget.existingTodayDispatches.isNotEmpty;
    int priorPanels = 0;
    int priorInverters = 0;
    for (final s in widget.existingTodayDispatches) {
      priorPanels += s.totalPanels;
      priorInverters += s.totalInverters;
    }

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
                    color: AppTheme.darkGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(LucideIcons.truck,
                      color: AppTheme.darkGreen, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Confirm Outward Sale',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.dispatchCode,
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

            // Customer Name Field (Editable in review)
            TextField(
              controller: _customerController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                labelText: 'Customer / Party Name *',
                hintText: 'Enter customer name',
                labelStyle:
                    const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
            ),
            const SizedBox(height: 12),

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
                  _summaryRow(
                    'Total Dispatch Items',
                    '${widget.totalCount}',
                    isHighlight: true,
                  ),
                  if (widget.panelCount > 0) ...[
                    const SizedBox(height: 6),
                    _summaryRow('Solar Panels', '${widget.panelCount}'),
                  ],
                  if (widget.inverterCount > 0) ...[
                    const SizedBox(height: 6),
                    _summaryRow('Inverters', '${widget.inverterCount}'),
                  ],
                  if (widget.challanNo.isNotEmpty) ...[
                    const Divider(height: 14, color: AppTheme.cardBorder),
                    _summaryRow('Challan / Inv No', widget.challanNo),
                  ],
                  if (widget.vehicleNo.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    _summaryRow('Vehicle No', widget.vehicleNo),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Same-Day Merge Option (if previous dispatches today)
            if (hasPriorToday) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.alertTriangle,
                            color: Colors.amber, size: 16),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Party has ${widget.existingTodayDispatches.length} dispatch(es) today',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.amber.shade900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Earlier today: $priorPanels panels, $priorInverters inverters dispatched.',
                      style:
                          TextStyle(fontSize: 10, color: Colors.amber.shade800),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => setState(
                          () => _mergeWithPrevious = !_mergeWithPrevious),
                      child: Row(
                        children: [
                          SizedBox(
                            height: 20,
                            width: 20,
                            child: Checkbox(
                              value: _mergeWithPrevious,
                              onChanged: (val) => setState(
                                  () => _mergeWithPrevious = val ?? false),
                              activeColor: AppTheme.primaryGreen,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4)),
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
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Optional Remarks
            TextField(
              controller: _remarksController,
              decoration: InputDecoration(
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                labelText: 'Remarks / Notes (Optional)',
                hintText: 'e.g. Paid in cash, gate pass issued',
                labelStyle:
                    const TextStyle(fontSize: 12, color: AppTheme.textMuted),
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

            // Excel Generation Toggle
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
            ),
            const SizedBox(height: 18),

            // Actions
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
                        : () {
                            final party = _customerController.text.trim();
                            if (party.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('Please enter a customer name.')),
                              );
                              return;
                            }
                            widget.onConfirm(
                              customerName: party,
                              exportExcel: _exportExcel,
                              mergeWithPrevious: _mergeWithPrevious,
                              remarks: _remarksController.text.trim(),
                            );
                          },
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
                                'Confirm & Dispatch',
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
