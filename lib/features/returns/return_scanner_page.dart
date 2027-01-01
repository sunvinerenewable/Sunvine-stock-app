import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/camera_scan_page.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/shared/widgets/app_toast.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

enum ReturnMode {
  receive(
    label: 'Receive',
    title: 'Receive Return',
    allowedFromStatuses: ['DISPATCHED'],
    targetStatus: 'AVAILABLE',
    disposition: null,
  ),
  damaged(
    label: 'Damaged',
    title: 'Mark Damaged',
    allowedFromStatuses: ['AVAILABLE', 'QUARANTINED'],
    targetStatus: 'DAMAGED',
    disposition: 'DAMAGED',
  );

  const ReturnMode({
    required this.label,
    required this.title,
    required this.allowedFromStatuses,
    required this.targetStatus,
    required this.disposition,
  });

  final String label;
  final String title;
  final List<String> allowedFromStatuses;
  final String targetStatus;
  final String? disposition;

  String get requiredStatusLabel => allowedFromStatuses.join(' or ');
}

typedef ReturnLookupCallback = Future<List<InventoryItemModel>> Function(
  String rawSerial,
);

typedef ReturnBatchSubmitCallback = Future<({int count, String status})>
    Function({
  required List<InventoryItemModel> items,
  String? disposition,
  String? remarks,
});

class ReturnScannerPage extends StatefulWidget {
  const ReturnScannerPage({
    super.key,
    required this.lookupCandidates,
    required this.submitBatch,
  });

  final ReturnLookupCallback lookupCandidates;
  final ReturnBatchSubmitCallback submitBatch;

  @override
  State<ReturnScannerPage> createState() => _ReturnScannerPageState();
}

class _ReturnScannerPageState extends State<ReturnScannerPage> {
  final _serialController = TextEditingController();
  final _remarksController = TextEditingController();
  final _serialFocus = FocusNode();
  late final ValueNotifier<ContinuousScannerState> _cameraState =
      ValueNotifier<ContinuousScannerState>(_buildCameraState());

  ReturnMode _mode = ReturnMode.receive;
  final List<InventoryItemModel> _items = [];
  ScanAlert? _lastCameraAlert;
  bool _isLookingUp = false;
  bool _isSubmitting = false;
  String? _submitError;

  @override
  void dispose() {
    _cameraState.dispose();
    _serialController.dispose();
    _remarksController.dispose();
    _serialFocus.dispose();
    super.dispose();
  }

  ContinuousScannerState _buildCameraState() => ContinuousScannerState(
        scanMode: ScanMode.outward,
        stagingItems: [
          for (final item in _items)
            {
              'id': _itemKey(item),
              'serialNormalized': item.serialRaw,
              'serialRaw': item.serialRaw,
              'itemType': item.itemType,
              'brand': item.brand,
              'wattageOrCapacity': item.wattageOrCapacity,
              'dcrType': item.dcrType,
              'status': 'VERIFIED',
              if (item.outwardParty != null) 'outwardParty': item.outwardParty,
            },
        ],
        lastAlert: _lastCameraAlert,
      );

  void _syncCameraState([ScanAlert? alert]) {
    if (alert != null) _lastCameraAlert = alert;
    _cameraState.value = _buildCameraState();
  }

  String _itemKey(InventoryItemModel item) =>
      '${item.brand.toLowerCase()}::${item.serialRaw}';

  int get _panelCount =>
      _items.where((e) => e.itemType.toUpperCase() == 'PANEL').length;
  int get _inverterCount =>
      _items.where((e) => e.itemType.toUpperCase() == 'INVERTER').length;

  void _setMode(ReturnMode next) {
    if (_isSubmitting || next == _mode) return;
    if (_items.isNotEmpty) {
      AppToast.show(
        context,
        message:
            'Clear or submit the current ${_mode.title} list before switching mode.',
        icon: Icons.warning_amber_rounded,
        iconColor: const Color(0xFFFBBF24),
      );
      return;
    }
    setState(() {
      _mode = next;
      _submitError = null;
    });
    _syncCameraState();
    _serialFocus.requestFocus();
  }

  Future<ScanAlert> _processSerial(
    String raw, {
    required bool allowPicker,
    String? replaceId,
  }) async {
    final cleaned = SupabaseService.sanitizeScannedSerial(raw);
    if (cleaned.isEmpty) {
      const alert = ScanAlert(
        type: AlertType.warning,
        message: 'Empty barcode ignored.',
      );
      _syncCameraState(alert);
      return alert;
    }

    List<InventoryItemModel> candidates;
    try {
      candidates = await widget.lookupCandidates(cleaned);
    } catch (error) {
      final alert = ScanAlert(
        type: AlertType.error,
        message: error is ScopedStockException
            ? error.message
            : 'Lookup failed. Check connection.',
      );
      _syncCameraState(alert);
      return alert;
    }

    if (candidates.isEmpty) {
      final alert = ScanAlert(
        type: AlertType.error,
        message: '$cleaned is not in stock yet.',
      );
      _syncCameraState(alert);
      return alert;
    }

    InventoryItemModel selected;
    if (candidates.length == 1) {
      selected = candidates.single;
    } else {
      if (!allowPicker || !mounted) {
        final alert = ScanAlert(
          type: AlertType.warning,
          message:
              '$cleaned matches ${candidates.length} brands. Close camera to pick brand.',
        );
        _syncCameraState(alert);
        return alert;
      }
      final picked = await _showBrandPicker(cleaned, candidates);
      if (picked == null) {
        const alert = ScanAlert(
          type: AlertType.warning,
          message: 'Selection cancelled.',
        );
        _syncCameraState(alert);
        return alert;
      }
      selected = picked;
    }

    if (!_mode.allowedFromStatuses.contains(selected.status)) {
      final String message;
      if (selected.status == 'DAMAGED') {
        message =
            '${selected.serialRaw} (${selected.brand}) is marked DAMAGED — cannot return.';
      } else if (_mode == ReturnMode.receive && selected.status == 'AVAILABLE') {
        message =
            '${selected.serialRaw} (${selected.brand}) is already in warehouse — cannot return before outward.';
      } else if (_mode == ReturnMode.damaged &&
          selected.status == 'DISPATCHED') {
        message =
            '${selected.serialRaw} (${selected.brand}) is DISPATCHED — return it first before marking damaged.';
      } else {
        message =
            '${selected.serialRaw} (${selected.brand}) is ${selected.status}. Needs ${_mode.requiredStatusLabel}.';
      }
      final alert = ScanAlert(
        type: AlertType.error,
        message: message,
      );
      _syncCameraState(alert);
      return alert;
    }

    final key = _itemKey(selected);
    if (_items.any((e) => _itemKey(e) == key && _itemKey(e) != replaceId)) {
      final alert = ScanAlert(
        type: AlertType.warning,
        message: '${selected.serialRaw} (${selected.brand}) already in list.',
      );
      _syncCameraState(alert);
      return alert;
    }

    if (!mounted) {
      return const ScanAlert(
        type: AlertType.warning,
        message: 'Page closed.',
      );
    }

    setState(() {
      if (replaceId != null) {
        _items.removeWhere((e) => _itemKey(e) == replaceId);
      }
      _items.insert(0, selected);
      _submitError = null;
    });

    final partyPart = (selected.outwardParty?.trim().isNotEmpty ?? false)
        ? ' · ${selected.outwardParty!.trim()}'
        : '';
    final alert = ScanAlert(
      type: AlertType.success,
      message:
          'Added ${selected.serialRaw} · ${selected.brand} ${selected.wattageOrCapacity}$partyPart',
    );
    _syncCameraState(alert);
    return alert;
  }

  Future<void> _handleInputSubmit([String? rawOverride]) async {
    if (_isLookingUp || _isSubmitting) return;
    final payload = SupabaseService.sanitizeBarcodePayload(
      rawOverride ?? _serialController.text,
    );
    if (payload.isEmpty) {
      _serialFocus.requestFocus();
      return;
    }
    final tokens = payload
        .split(RegExp(r'[\r\n\t,; ]+'))
        .map(SupabaseService.sanitizeScannedSerial)
        .where((s) => s.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return;

    _serialController.clear();
    setState(() => _isLookingUp = true);
    try {
      ScanAlert? last;
      var addedCount = 0;
      var rejectedCount = 0;
      for (final token in tokens) {
        final alert = await _processSerial(token, allowPicker: true);
        last = alert;
        if (alert.type == AlertType.success) {
          addedCount++;
        } else {
          rejectedCount++;
        }
        if (!mounted) return;
      }
      if (!mounted || last == null) return;
      if (tokens.length == 1) {
        switch (last.type) {
          case AlertType.success:
            AppToast.success(context, last.message);
          case AlertType.warning:
            AppToast.show(
              context,
              message: last.message,
              icon: Icons.warning_amber_rounded,
              iconColor: const Color(0xFFFBBF24),
            );
          case AlertType.error:
            AppToast.error(context, last.message);
        }
      } else if (rejectedCount == 0) {
        AppToast.success(context, 'Added $addedCount serial(s).');
      } else {
        AppToast.show(
          context,
          message: 'Added $addedCount, skipped/rejected $rejectedCount.',
          icon: Icons.warning_amber_rounded,
          iconColor: const Color(0xFFFBBF24),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLookingUp = false);
        _serialFocus.requestFocus();
      }
    }
  }

  Future<void> _openCamera() async {
    if (_isSubmitting) return;
    _syncCameraState();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CameraScanPage(
          externalState: _cameraState,
          onExternalBarcode: (raw, {replaceId}) async {
            await _processSerial(raw, allowPicker: false, replaceId: replaceId);
          },
          onExternalRemove: (id) {
            setState(() {
              _items.removeWhere((e) => _itemKey(e) == id);
              _submitError = null;
            });
            _syncCameraState();
          },
        ),
      ),
    );
    if (mounted) {
      _serialFocus.requestFocus();
    }
  }

  Future<InventoryItemModel?> _showBrandPicker(
    String serial,
    List<InventoryItemModel> candidates,
  ) {
    final colors = AppColors.of(context);
    return showModalBottomSheet<InventoryItemModel>(
      context: context,
      backgroundColor: colors.bgCell,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Multiple brands found',
                style: AppType.headline(color: colors.label),
              ),
              const SizedBox(height: 4),
              Text(
                'Pick the correct unit for $serial',
                style: AppType.footnote(color: colors.labelSecondary),
              ),
              const SizedBox(height: 12),
              for (final item in candidates)
                Card(
                  elevation: 0,
                  color: colors.bgSubtle,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    side: BorderSide(color: colors.separator),
                  ),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      '${item.brand} · ${item.wattageOrCapacity}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colors.label,
                      ),
                    ),
                    subtitle: Text(
                      [
                        item.status,
                        if (item.outwardParty?.trim().isNotEmpty ?? false)
                          'Party: ${item.outwardParty!.trim()}',
                        if (item.outwardDate?.trim().isNotEmpty ?? false)
                          item.outwardDate!.trim(),
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.labelSecondary,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      color: colors.labelSecondary,
                    ),
                    onTap: () => Navigator.of(sheetContext).pop(item),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_isSubmitting || _items.isEmpty) return;
    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });
    try {
      final result = await widget.submitBatch(
        items: List<InventoryItemModel>.unmodifiable(_items),
        disposition: _mode.disposition,
        remarks: _remarksController.text.trim(),
      );
      if (!mounted) return;
      AppToast.success(
        context,
        '${result.count} serial(s) updated to ${result.status}.',
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final message = error is ScopedStockException
          ? error.message
          : 'Could not save return batch. Check connection and try again.';
      setState(() => _submitError = message);
      AppToast.error(context, message);
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _removeItem(InventoryItemModel item) {
    if (_isSubmitting) return;
    setState(() {
      _items.removeWhere((e) => _itemKey(e) == _itemKey(item));
      _submitError = null;
    });
    _syncCameraState();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
      canPop: !_isSubmitting,
      child: Scaffold(
        backgroundColor: colors.bgGrouped,
        appBar: AppBar(
          backgroundColor: colors.bgGrouped,
          surfaceTintColor: Colors.transparent,
          title: const Text('Return & Inspection'),
          actions: [
            if (_items.isNotEmpty && !_isSubmitting)
              TextButton(
                onPressed: () => setState(() {
                  _items.clear();
                  _submitError = null;
                }),
                child: const Text('Clear'),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: [
                    // 3-way mode selector
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colors.bgCell,
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        border: Border.all(color: colors.separator),
                      ),
                      child: Row(
                        children: [
                          for (final mode in ReturnMode.values)
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _setMode(mode),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 10),
                                  decoration: BoxDecoration(
                                    color: _mode == mode
                                        ? colors.accentFill
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(
                                        AppRadius.segment),
                                  ),
                                  child: Text(
                                    mode.label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: _mode == mode
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: _mode == mode
                                          ? Colors.white
                                          : colors.labelSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _mode == ReturnMode.receive
                          ? 'DISPATCHED → AVAILABLE · Full return history saved'
                          : 'AVAILABLE or QUARANTINED → DAMAGED · Locked from outward',
                      style: AppType.caption1(color: colors.labelSecondary),
                    ),
                    const SizedBox(height: 12),

                    // Scan input card
                    StockCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _serialController,
                            focusNode: _serialFocus,
                            autofocus: true,
                            enabled: !_isSubmitting,
                            textInputAction: TextInputAction.send,
                            textCapitalization: TextCapitalization.characters,
                            onSubmitted: _handleInputSubmit,
                            decoration: InputDecoration(
                              labelText: 'Scan or enter serial number',
                              hintText: 'Brand, Wp & party load automatically',
                              suffixIconConstraints: const BoxConstraints(),
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const ScannerKeyboardButton(),
                                  if (_isLookingUp)
                                    const Padding(
                                      padding: EdgeInsets.all(12),
                                      child: SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    )
                                  else
                                    IconButton(
                                      tooltip: 'Add serial',
                                      onPressed: _isSubmitting
                                          ? null
                                          : _handleInputSubmit,
                                      icon: const Icon(LucideIcons.plus,
                                          size: 18),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _isSubmitting ? null : _openCamera,
                            icon: const Icon(LucideIcons.scanBarcode, size: 18),
                            label: const Text('Open Camera Scanner'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(44),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Remarks field
                    StockCard(
                      padding: const EdgeInsets.all(14),
                      child: TextField(
                        controller: _remarksController,
                        enabled: !_isSubmitting,
                        maxLines: 2,
                        minLines: 1,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Remarks (optional)',
                          hintText: 'Reason, vehicle, condition note...',
                          suffixIcon: ScannerKeyboardButton(),
                          suffixIconConstraints: BoxConstraints(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (_submitError != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.dangerTint,
                          borderRadius:
                              BorderRadius.circular(AppRadius.control),
                          border: Border.all(color: colors.dangerBorder),
                        ),
                        child: Text(
                          _submitError!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.danger,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Summary header
                    Row(
                      children: [
                        Text(
                          'Scanned (${_items.length})',
                          style: AppType.headline(color: colors.label),
                        ),
                        const Spacer(),
                        if (_panelCount > 0)
                          Text(
                            '$_panelCount P',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.inwardText,
                            ),
                          ),
                        if (_panelCount > 0 && _inverterCount > 0)
                          const SizedBox(width: 8),
                        if (_inverterCount > 0)
                          Text(
                            '$_inverterCount INV',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.accentText,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    if (_items.isEmpty)
                      StockCard(
                        padding: const EdgeInsets.symmetric(
                            vertical: 28, horizontal: 16),
                        child: Column(
                          children: [
                            Icon(
                              LucideIcons.undo2,
                              size: 28,
                              color: colors.labelSecondary,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No serials scanned yet',
                              style: AppType.subhead(color: colors.label),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Scan with gun or camera to auto-load brand, Wp & outward party.',
                              textAlign: TextAlign.center,
                              style:
                                  AppType.footnote(color: colors.labelSecondary),
                            ),
                          ],
                        ),
                      )
                    else
                      for (final item in _items) ...[
                        _ReturnItemCard(
                          item: item,
                          onRemove: _isSubmitting
                              ? null
                              : () => _removeItem(item),
                        ),
                        const SizedBox(height: 8),
                      ],
                  ],
                ),
              ),

              // Bottom submit bar
              if (bottomInset == 0)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  decoration: BoxDecoration(
                    color: colors.bgCell,
                    border: Border(
                      top: BorderSide(color: colors.separator),
                    ),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: _isSubmitting || _items.isEmpty
                          ? null
                          : _submit,
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              _items.isEmpty
                                  ? _mode.title
                                  : '${_mode.title} (${_items.length})',
                            ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReturnItemCard extends StatelessWidget {
  const _ReturnItemCard({
    required this.item,
    this.onRemove,
  });

  final InventoryItemModel item;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isPanel = item.itemType.toUpperCase() == 'PANEL';
    final dcrLabel = item.dcrType == 'DCR' ? 'DCR' : 'Non-DCR';
    final party = item.outwardParty?.trim();
    final metaParts = <String>[
      item.brand,
      item.wattageOrCapacity,
      if (isPanel) dcrLabel else 'Inverter',
    ];
    final outwardParts = <String>[
      if (party != null && party.isNotEmpty) 'From: $party',
      if (item.outwardDate?.trim().isNotEmpty ?? false)
        item.outwardDate!.trim(),
      if (item.outwardChallan?.trim().isNotEmpty ?? false)
        'CH: ${item.outwardChallan!.trim()}',
    ];

    return StockCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.serialRaw,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.label,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  metaParts.join(' · '),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.accentText,
                  ),
                ),
                if (outwardParts.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    outwardParts.join(' · '),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.labelSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove serial',
            onPressed: onRemove,
            icon: Icon(
              Icons.close,
              size: 18,
              color: colors.labelSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
