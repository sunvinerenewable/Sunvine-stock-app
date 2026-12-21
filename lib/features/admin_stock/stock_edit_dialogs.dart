import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/models/inward_batch_summary_model.dart';
import 'package:sunvine_scanner/data/services/admin_stock_service.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';

const _editReasonChips = [
  'Wrong Wattage',
  'Wrong Brand',
  'Wrong DCR Type',
  'Metadata Typo',
];

const _deleteReasonChips = [
  'Wrong Entry',
  'Duplicate / Test',
  'Re-scan Needed',
];

class _CatalogSpecFields extends StatelessWidget {
  const _CatalogSpecFields({
    required this.itemType,
    required this.brand,
    required this.wattage,
    required this.dcrType,
    required this.onItemTypeChanged,
    required this.onBrandChanged,
    required this.onWattageChanged,
    required this.onDcrChanged,
  });

  final String itemType;
  final String brand;
  final String wattage;
  final String dcrType;
  final ValueChanged<String> onItemTypeChanged;
  final ValueChanged<String> onBrandChanged;
  final ValueChanged<String> onWattageChanged;
  final ValueChanged<String> onDcrChanged;

  @override
  Widget build(BuildContext context) {
    final brands = BrandService().brandsFor(itemType);
    final brandNames = brands.map((b) => b.name).toList();
    if (brand.isNotEmpty && !brandNames.contains(brand)) {
      brandNames.insert(0, brand);
    }
    final BrandModel? selectedBrand =
        BrandService().getBrandByName(brand, productType: itemType);
    final wattages = selectedBrand?.wattagesForProduct(itemType) ?? <String>[];
    final wattageOptions = [...wattages];
    if (wattage.isNotEmpty && !wattageOptions.contains(wattage)) {
      wattageOptions.insert(0, wattage);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: itemType,
          decoration: const InputDecoration(
            labelText: 'Product Type',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'PANEL', child: Text('Solar Panel')),
            DropdownMenuItem(value: 'INVERTER', child: Text('Solar Inverter')),
          ],
          onChanged: (v) {
            if (v != null) onItemTypeChanged(v);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: brandNames.contains(brand) ? brand : null,
          decoration: const InputDecoration(
            labelText: 'Brand',
            border: OutlineInputBorder(),
          ),
          items: brandNames
              .map((b) => DropdownMenuItem(value: b, child: Text(b)))
              .toList(),
          onChanged: (v) {
            if (v != null) onBrandChanged(v);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: wattageOptions.isNotEmpty
                  ? DropdownButtonFormField<String>(
                      initialValue:
                          wattageOptions.contains(wattage) ? wattage : null,
                      decoration: const InputDecoration(
                        labelText: 'Wattage / Capacity',
                        border: OutlineInputBorder(),
                      ),
                      items: wattageOptions
                          .map(
                              (w) => DropdownMenuItem(value: w, child: Text(w)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) onWattageChanged(v);
                      },
                    )
                  : TextFormField(
                      initialValue: wattage,
                      decoration: const InputDecoration(
                        labelText: 'Wattage / Capacity',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: onWattageChanged,
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: dcrType,
                decoration: const InputDecoration(
                  labelText: 'DCR Type',
                  border: OutlineInputBorder(),
                ),
                items: itemType == 'INVERTER'
                    ? const [
                        DropdownMenuItem(
                            value: 'NON_DCR', child: Text('Non-DCR')),
                      ]
                    : const [
                        DropdownMenuItem(value: 'DCR', child: Text('DCR')),
                        DropdownMenuItem(
                            value: 'NON_DCR', child: Text('Non-DCR')),
                      ],
                onChanged: (v) {
                  if (v != null) onDcrChanged(v);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ReasonField extends StatelessWidget {
  const _ReasonField({
    required this.controller,
    required this.chips,
    required this.label,
  });

  final TextEditingController controller;
  final List<String> chips;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: chips
              .map(
                (chip) => ActionChip(
                  label: Text(chip, style: const TextStyle(fontSize: 12)),
                  onPressed: () {
                    controller.text = chip;
                  },
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: label,
            hintText: 'Optional note for audit log',
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

Future<bool> showBatchEditSheet({
  required BuildContext context,
  required AdminStockService service,
  required InwardBatchSummaryModel batch,
}) async {
  await BrandService().refresh();
  if (!context.mounted) return false;

  final updated = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _BatchEditSheet(service: service, batch: batch),
  );
  return updated == true;
}

class _BatchEditSheet extends StatefulWidget {
  const _BatchEditSheet({
    required this.service,
    required this.batch,
  });

  final AdminStockService service;
  final InwardBatchSummaryModel batch;

  @override
  State<_BatchEditSheet> createState() => _BatchEditSheetState();
}

class _BatchEditSheetState extends State<_BatchEditSheet> {
  late final String _initialItemType =
      widget.batch.itemType.isEmpty ? 'PANEL' : widget.batch.itemType;
  late final String _initialBrand = widget.batch.brand;
  late final String _initialWattage = widget.batch.wattageOrCapacity;
  late final String _initialDcr = _initialItemType == 'INVERTER'
      ? 'NON_DCR'
      : (widget.batch.dcrType.isEmpty ? 'DCR' : widget.batch.dcrType);
  late final String _initialSupplier = widget.batch.supplierName.trim();
  late final String _initialChallan = (widget.batch.challanNo ?? '').trim();
  late final String _initialVehicle = (widget.batch.vehicleNo ?? '').trim();
  late final String _initialRemarks = (widget.batch.remarks ?? '').trim();

  late String _itemType = _initialItemType;
  late String _brand = _initialBrand;
  late String _wattage = _initialWattage;
  late String _dcrType = _initialDcr;

  late final TextEditingController _supplierCtrl =
      TextEditingController(text: _initialSupplier);
  late final TextEditingController _challanCtrl =
      TextEditingController(text: _initialChallan);
  late final TextEditingController _vehicleCtrl =
      TextEditingController(text: _initialVehicle);
  late final TextEditingController _remarksCtrl =
      TextEditingController(text: _initialRemarks);
  final TextEditingController _reasonCtrl = TextEditingController();

  bool _saving = false;
  String? _errorText;

  bool get _hasChanges =>
      _itemType != _initialItemType ||
      _brand != _initialBrand ||
      _wattage != _initialWattage ||
      _dcrType != _initialDcr ||
      _supplierCtrl.text.trim() != _initialSupplier ||
      _challanCtrl.text.trim() != _initialChallan ||
      _vehicleCtrl.text.trim() != _initialVehicle ||
      _remarksCtrl.text.trim() != _initialRemarks;

  @override
  void dispose() {
    _supplierCtrl.dispose();
    _challanCtrl.dispose();
    _vehicleCtrl.dispose();
    _remarksCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Edit Inward Batch (${widget.batch.availableCount} Available)',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.label,
              ),
            ),
            if (widget.batch.dispatchedCount > 0) ...[
              const SizedBox(height: 6),
              Text(
                '${widget.batch.dispatchedCount} dispatched item(s) will remain untouched.',
                style: TextStyle(
                  fontSize: 12,
                  color: colors.warning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 14),
            _CatalogSpecFields(
              itemType: _itemType,
              brand: _brand,
              wattage: _wattage,
              dcrType: _dcrType,
              onItemTypeChanged: (v) => setState(() {
                _itemType = v;
                if (v == 'INVERTER') _dcrType = 'NON_DCR';
                final list = BrandService().brandsFor(v);
                if (list.isNotEmpty && !list.any((b) => b.name == _brand)) {
                  _brand = list.first.name;
                }
                final b =
                    BrandService().getBrandByName(_brand, productType: v);
                final watts = b?.wattagesForProduct(v) ?? [];
                if (watts.isNotEmpty && !watts.contains(_wattage)) {
                  _wattage = watts.first;
                }
              }),
              onBrandChanged: (v) => setState(() {
                _brand = v;
                final b =
                    BrandService().getBrandByName(v, productType: _itemType);
                final watts = b?.wattagesForProduct(_itemType) ?? [];
                if (watts.isNotEmpty && !watts.contains(_wattage)) {
                  _wattage = watts.first;
                }
              }),
              onWattageChanged: (v) => setState(() => _wattage = v),
              onDcrChanged: (v) => setState(() => _dcrType = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _supplierCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Supplier',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _challanCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Challan No',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _vehicleCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Vehicle No',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _remarksCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Remarks',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            _ReasonField(
              controller: _reasonCtrl,
              chips: _editReasonChips,
              label: 'Edit Reason (optional)',
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(_errorText!,
                  style: TextStyle(color: colors.danger, fontSize: 13)),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _saving || !_hasChanges
                  ? null
                  : () async {
                      setState(() {
                        _saving = true;
                        _errorText = null;
                      });
                      try {
                        await widget.service.updateInwardBatch(
                          batchId: widget.batch.batchId,
                          brand: _brand,
                          itemType: _itemType,
                          wattageOrCapacity: _wattage,
                          dcrType: _dcrType,
                          supplierName: _supplierCtrl.text.trim(),
                          challanNo: _challanCtrl.text.trim(),
                          vehicleNo: _vehicleCtrl.text.trim(),
                          remarks: _remarksCtrl.text.trim(),
                          reason: _reasonCtrl.text.trim(),
                        );
                        if (context.mounted) Navigator.of(context).pop(true);
                      } catch (e) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = e.toString();
                          });
                        }
                      }
                    },
              child: Text(_saving ? 'Saving...' : 'Save Batch Changes'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> showItemEditSheet({
  required BuildContext context,
  required AdminStockService service,
  required InventoryItemModel item,
}) async {
  final stockId = item.id;
  if (stockId == null || stockId.isEmpty) return false;
  await BrandService().refresh();
  if (!context.mounted) return false;

  final updated = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        _ItemEditSheet(service: service, item: item, stockId: stockId),
  );
  return updated == true;
}

class _ItemEditSheet extends StatefulWidget {
  const _ItemEditSheet({
    required this.service,
    required this.item,
    required this.stockId,
  });

  final AdminStockService service;
  final InventoryItemModel item;
  final String stockId;

  @override
  State<_ItemEditSheet> createState() => _ItemEditSheetState();
}

class _ItemEditSheetState extends State<_ItemEditSheet> {
  late final String _initialItemType =
      widget.item.itemType.isEmpty ? 'PANEL' : widget.item.itemType;
  late final String _initialBrand = widget.item.brand;
  late final String _initialWattage = widget.item.wattageOrCapacity;
  late final String _initialDcr = _initialItemType == 'INVERTER'
      ? 'NON_DCR'
      : (widget.item.dcrType.isEmpty ? 'DCR' : widget.item.dcrType);
  late final String _initialSerial = widget.item.serialRaw;
  late final String _initialSupplier =
      (widget.item.inwardSupplier ?? '').trim();
  late final String _initialChallan =
      (widget.item.inwardChallan ?? '').trim();

  late String _itemType = _initialItemType;
  late String _brand = _initialBrand;
  late String _wattage = _initialWattage;
  late String _dcrType = _initialDcr;

  late final TextEditingController _serialCtrl =
      TextEditingController(text: _initialSerial);
  late final TextEditingController _supplierCtrl =
      TextEditingController(text: _initialSupplier);
  late final TextEditingController _challanCtrl =
      TextEditingController(text: _initialChallan);
  final TextEditingController _reasonCtrl = TextEditingController();

  bool _saving = false;
  String? _errorText;

  bool get _hasChanges =>
      _serialCtrl.text != _initialSerial ||
      _itemType != _initialItemType ||
      _brand != _initialBrand ||
      _wattage != _initialWattage ||
      _dcrType != _initialDcr ||
      _supplierCtrl.text.trim() != _initialSupplier ||
      _challanCtrl.text.trim() != _initialChallan;

  @override
  void dispose() {
    _serialCtrl.dispose();
    _supplierCtrl.dispose();
    _challanCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Edit Stock Item',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.label,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _serialCtrl,
              onChanged: (_) => setState(() {}),
              style: serialTextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
              decoration: const InputDecoration(
                labelText: 'Serial Number (case & leading zeros kept)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            _CatalogSpecFields(
              itemType: _itemType,
              brand: _brand,
              wattage: _wattage,
              dcrType: _dcrType,
              onItemTypeChanged: (v) => setState(() {
                _itemType = v;
                if (v == 'INVERTER') _dcrType = 'NON_DCR';
                final list = BrandService().brandsFor(v);
                if (list.isNotEmpty && !list.any((b) => b.name == _brand)) {
                  _brand = list.first.name;
                }
                final b =
                    BrandService().getBrandByName(_brand, productType: v);
                final watts = b?.wattagesForProduct(v) ?? [];
                if (watts.isNotEmpty && !watts.contains(_wattage)) {
                  _wattage = watts.first;
                }
              }),
              onBrandChanged: (v) => setState(() {
                _brand = v;
                final b =
                    BrandService().getBrandByName(v, productType: _itemType);
                final watts = b?.wattagesForProduct(_itemType) ?? [];
                if (watts.isNotEmpty && !watts.contains(_wattage)) {
                  _wattage = watts.first;
                }
              }),
              onWattageChanged: (v) => setState(() => _wattage = v),
              onDcrChanged: (v) => setState(() => _dcrType = v),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _supplierCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Supplier',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _challanCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Challan No',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _ReasonField(
              controller: _reasonCtrl,
              chips: _editReasonChips,
              label: 'Edit Reason (optional)',
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(_errorText!,
                  style: TextStyle(color: colors.danger, fontSize: 13)),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _saving || !_hasChanges
                  ? null
                  : () async {
                      final trimmedSerial = _serialCtrl.text.trim();
                      if (trimmedSerial.isEmpty) {
                        setState(() {
                          _errorText = 'Serial number cannot be empty.';
                        });
                        return;
                      }
                      setState(() {
                        _saving = true;
                        _errorText = null;
                      });
                      try {
                        await widget.service.updateStockItem(
                          stockId: widget.stockId,
                          serialRaw: trimmedSerial,
                          brand: _brand,
                          itemType: _itemType,
                          wattageOrCapacity: _wattage,
                          dcrType: _dcrType,
                          inwardSupplier: _supplierCtrl.text.trim(),
                          inwardChallan: _challanCtrl.text.trim(),
                          reason: _reasonCtrl.text.trim(),
                        );
                        if (context.mounted) Navigator.of(context).pop(true);
                      } catch (e) {
                        if (mounted) {
                          setState(() {
                            _saving = false;
                            _errorText = e.toString();
                          });
                        }
                      }
                    },
              child: Text(_saving ? 'Saving...' : 'Save Item Changes'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> showSoftDeleteConfirmSheet({
  required BuildContext context,
  required AdminStockService service,
  required String title,
  required String summary,
  String? batchId,
  String? stockId,
}) async {
  final deleted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SoftDeleteSheet(
      service: service,
      title: title,
      summary: summary,
      batchId: batchId,
      stockId: stockId,
    ),
  );
  return deleted == true;
}

class _SoftDeleteSheet extends StatefulWidget {
  const _SoftDeleteSheet({
    required this.service,
    required this.title,
    required this.summary,
    this.batchId,
    this.stockId,
  });

  final AdminStockService service;
  final String title;
  final String summary;
  final String? batchId;
  final String? stockId;

  @override
  State<_SoftDeleteSheet> createState() => _SoftDeleteSheetState();
}

class _SoftDeleteSheetState extends State<_SoftDeleteSheet> {
  final TextEditingController _reasonCtrl = TextEditingController();
  bool _deleting = false;
  String? _errorText;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.danger,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${widget.summary}\nSoft-deleted items move to the Deleted tab and can be restored anytime.',
            style: TextStyle(fontSize: 13, color: colors.labelSecondary),
          ),
          const SizedBox(height: 12),
          _ReasonField(
            controller: _reasonCtrl,
            chips: _deleteReasonChips,
            label: 'Delete Reason (optional)',
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 8),
            Text(_errorText!,
                style: TextStyle(color: colors.danger, fontSize: 13)),
          ],
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.danger,
            ),
            onPressed: _deleting
                ? null
                : () async {
                    setState(() {
                      _deleting = true;
                      _errorText = null;
                    });
                    try {
                      await widget.service.softDeleteStock(
                        batchId: widget.batchId,
                        stockId: widget.stockId,
                        reason: _reasonCtrl.text.trim(),
                      );
                      if (context.mounted) Navigator.of(context).pop(true);
                    } catch (e) {
                      if (mounted) {
                        setState(() {
                          _deleting = false;
                          _errorText = e.toString();
                        });
                      }
                    }
                  },
            child: Text(_deleting ? 'Deleting...' : 'Soft Delete'),
          ),
        ],
      ),
    );
  }
}
