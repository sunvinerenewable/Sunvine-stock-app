import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/features/scanner/modals/dispatch_summary_fields.dart';
import 'package:sunvine_scanner/shared/widgets/app_toast.dart';

class OutwardDispatchSummarySheet extends StatefulWidget {
  final String dispatchCode;
  final String customerName;
  final String challanNo;
  final String vehicleNo;
  final String location;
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
    required String location,
  }) onConfirm;
  final VoidCallback onDismiss;

  const OutwardDispatchSummarySheet({
    super.key,
    required this.dispatchCode,
    required this.customerName,
    required this.challanNo,
    required this.vehicleNo,
    this.location = '',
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
  late final TextEditingController _locationController;
  final TextEditingController _remarksController = TextEditingController();
  bool _exportExcel = true;
  bool _mergeWithPrevious = false;

  @override
  void initState() {
    super.initState();
    _customerController = TextEditingController(text: widget.customerName);
    _locationController = TextEditingController(text: widget.location);
    _mergeWithPrevious = widget.existingTodayDispatches.isNotEmpty;
    _customerController.addListener(_onCustomerChanged);
  }

  void _onCustomerChanged() {
    final matchesOriginal = _customerController.text.trim().toLowerCase() ==
        widget.customerName.trim().toLowerCase();
    if (!matchesOriginal && _mergeWithPrevious) {
      setState(() => _mergeWithPrevious = false);
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _customerController.removeListener(_onCustomerChanged);
    _customerController.dispose();
    _locationController.dispose();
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
    final matchesOriginalParty =
        _customerController.text.trim().toLowerCase() ==
            widget.customerName.trim().toLowerCase();
    final hasPriorToday =
        widget.existingTodayDispatches.isNotEmpty && matchesOriginalParty;
    int priorPanels = 0;
    int priorInverters = 0;
    for (final s in widget.existingTodayDispatches) {
      priorPanels += s.totalPanels;
      priorInverters += s.totalInverters;
    }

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
                  child: Icon(LucideIcons.truck,
                      color: colors.accentText, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Confirm Outward Sale',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.label,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.dispatchCode,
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

            buildCustomerField(context, _customerController),
            const SizedBox(height: 12),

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
                  buildSummaryRow(
                    context,
                    'Total Dispatch Items',
                    '${widget.totalCount}',
                    isHighlight: true,
                  ),
                  if (widget.panelCount > 0) ...[
                    const SizedBox(height: 6),
                    buildSummaryRow(
                        context, 'Solar Panels', '${widget.panelCount}'),
                  ],
                  if (widget.inverterCount > 0) ...[
                    const SizedBox(height: 6),
                    buildSummaryRow(
                        context, 'Inverters', '${widget.inverterCount}'),
                  ],
                  if (widget.challanNo.isNotEmpty) ...[
                    Divider(height: 14, color: colors.separator),
                    buildSummaryRow(
                        context, 'Challan / Inv No', widget.challanNo),
                  ],
                  if (widget.vehicleNo.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    buildSummaryRow(context, 'Vehicle No', widget.vehicleNo),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (hasPriorToday) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.warningTint,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(color: colors.warningBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.alertTriangle,
                            color: colors.warning, size: 17),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Party has ${widget.existingTodayDispatches.length} dispatch(es) today',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: colors.warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Earlier today: $priorPanels panels, $priorInverters inverters dispatched.',
                      style: TextStyle(fontSize: 12, color: colors.warning),
                    ),
                    const SizedBox(height: 4),
                    buildMergeOption(
                      context,
                      mergeWithPrevious: _mergeWithPrevious,
                      onChanged: (val) =>
                          setState(() => _mergeWithPrevious = val ?? false),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            buildLocationField(context, _locationController),
            const SizedBox(height: 12),
            buildRemarksField(context, _remarksController),
            const SizedBox(height: 8),
            buildExportOption(
              context,
              exportExcel: _exportExcel,
              onChanged: (val) => setState(() => _exportExcel = val ?? true),
            ),
            const SizedBox(height: 16),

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
                        : () {
                            final party = _customerController.text.trim();
                            if (party.isEmpty) {
                              AppToast.error(
                                  context, 'Please enter a customer name.');
                              return;
                            }
                            widget.onConfirm(
                              customerName: party,
                              exportExcel: _exportExcel,
                              mergeWithPrevious: _mergeWithPrevious,
                              remarks: _remarksController.text.trim(),
                              location: _locationController.text.trim(),
                            );
                          },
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
                                'Confirm & Dispatch',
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
