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

  var itemType = batch.itemType.isEmpty ? 'PANEL' : batch.itemType;
  var brand = batch.brand;
  var wattage = batch.wattageOrCapacity;
  var dcrType = itemType == 'INVERTER'
      ? 'NON_DCR'
      : (batch.dcrType.isEmpty ? 'DCR' : batch.dcrType);
  final supplierCtrl = TextEditingController(text: batch.supplierName);
  final challanCtrl = TextEditingController(text: batch.challanNo ?? '');
  final vehicleCtrl = TextEditingController(text: batch.vehicleNo ?? '');
  final remarksCtrl = TextEditingController(text: batch.remarks ?? '');
  final reasonCtrl = TextEditingController();
  var saving = false;
  String? errorText;

  final updated = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final colors = AppColors.of(ctx);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit Inward Batch (${batch.availableCount} Available)',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.label,
                  ),
                ),
                if (batch.dispatchedCount > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${batch.dispatchedCount} dispatched item(s) will remain untouched.',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _CatalogSpecFields(
                  itemType: itemType,
                  brand: brand,
                  wattage: wattage,
                  dcrType: dcrType,
                  onItemTypeChanged: (v) => setState(() {
                    itemType = v;
                    if (v == 'INVERTER') dcrType = 'NON_DCR';
                    final list = BrandService().brandsFor(v);
                    if (list.isNotEmpty && !list.any((b) => b.name == brand)) {
                      brand = list.first.name;
                    }
                  }),
                  onBrandChanged: (v) => setState(() {
                    brand = v;
                    final b =
                        BrandService().getBrandByName(v, productType: itemType);
                    final watts = b?.wattagesForProduct(itemType) ?? [];
                    if (watts.isNotEmpty && !watts.contains(wattage)) {
                      wattage = watts.first;
                    }
                  }),
                  onWattageChanged: (v) => setState(() => wattage = v),
                  onDcrChanged: (v) => setState(() => dcrType = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: supplierCtrl,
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
                        controller: challanCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Challan No',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: vehicleCtrl,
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
                  controller: remarksCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Remarks',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                _ReasonField(
                  controller: reasonCtrl,
                  chips: _editReasonChips,
                  label: 'Edit Reason (optional)',
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(errorText!,
                      style: TextStyle(color: colors.danger, fontSize: 13)),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          setState(() {
                            saving = true;
                            errorText = null;
                          });
                          try {
                            await service.updateInwardBatch(
                              batchId: batch.batchId,
                              brand: brand,
                              itemType: itemType,
                              wattageOrCapacity: wattage,
                              dcrType: dcrType,
                              supplierName: supplierCtrl.text.trim(),
                              challanNo: challanCtrl.text.trim(),
                              vehicleNo: vehicleCtrl.text.trim(),
                              remarks: remarksCtrl.text.trim(),
                              reason: reasonCtrl.text.trim(),
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop(true);
                          } catch (e) {
                            if (ctx.mounted) {
                              setState(() {
                                saving = false;
                                errorText = e.toString();
                              });
                            }
                          }
                        },
                  child: Text(saving ? 'Saving...' : 'Save Batch Changes'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  supplierCtrl.dispose();
  challanCtrl.dispose();
  vehicleCtrl.dispose();
  remarksCtrl.dispose();
  reasonCtrl.dispose();
  return updated == true;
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

  var itemType = item.itemType.isEmpty ? 'PANEL' : item.itemType;
  var brand = item.brand;
  var wattage = item.wattageOrCapacity;
  var dcrType = itemType == 'INVERTER'
      ? 'NON_DCR'
      : (item.dcrType.isEmpty ? 'DCR' : item.dcrType);
  final serialCtrl = TextEditingController(text: item.serialRaw);
  final supplierCtrl = TextEditingController(text: item.inwardSupplier ?? '');
  final challanCtrl = TextEditingController(text: item.inwardChallan ?? '');
  final reasonCtrl = TextEditingController();
  var saving = false;
  String? errorText;

  final updated = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final colors = AppColors.of(ctx);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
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
                  controller: serialCtrl,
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
                  itemType: itemType,
                  brand: brand,
                  wattage: wattage,
                  dcrType: dcrType,
                  onItemTypeChanged: (v) => setState(() {
                    itemType = v;
                    if (v == 'INVERTER') dcrType = 'NON_DCR';
                  }),
                  onBrandChanged: (v) => setState(() {
                    brand = v;
                    final b =
                        BrandService().getBrandByName(v, productType: itemType);
                    final watts = b?.wattagesForProduct(itemType) ?? [];
                    if (watts.isNotEmpty && !watts.contains(wattage)) {
                      wattage = watts.first;
                    }
                  }),
                  onWattageChanged: (v) => setState(() => wattage = v),
                  onDcrChanged: (v) => setState(() => dcrType = v),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: supplierCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Supplier',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: challanCtrl,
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
                  controller: reasonCtrl,
                  chips: _editReasonChips,
                  label: 'Edit Reason (optional)',
                ),
                if (errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(errorText!,
                      style: TextStyle(color: colors.danger, fontSize: 13)),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          setState(() {
                            saving = true;
                            errorText = null;
                          });
                          try {
                            await service.updateStockItem(
                              stockId: stockId,
                              serialRaw: serialCtrl.text,
                              brand: brand,
                              itemType: itemType,
                              wattageOrCapacity: wattage,
                              dcrType: dcrType,
                              inwardSupplier: supplierCtrl.text.trim(),
                              inwardChallan: challanCtrl.text.trim(),
                              reason: reasonCtrl.text.trim(),
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop(true);
                          } catch (e) {
                            if (ctx.mounted) {
                              setState(() {
                                saving = false;
                                errorText = e.toString();
                              });
                            }
                          }
                        },
                  child: Text(saving ? 'Saving...' : 'Save Item Changes'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  serialCtrl.dispose();
  supplierCtrl.dispose();
  challanCtrl.dispose();
  reasonCtrl.dispose();
  return updated == true;
}

Future<bool> showSoftDeleteConfirmSheet({
  required BuildContext context,
  required AdminStockService service,
  required String title,
  required String summary,
  String? batchId,
  String? stockId,
}) async {
  final reasonCtrl = TextEditingController();
  var deleting = false;
  String? errorText;

  final deleted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final colors = AppColors.of(ctx);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.danger,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$summary\nSoft-deleted items move to the Deleted tab and can be restored anytime.',
                style: TextStyle(fontSize: 13, color: colors.labelSecondary),
              ),
              const SizedBox(height: 12),
              _ReasonField(
                controller: reasonCtrl,
                chips: _deleteReasonChips,
                label: 'Delete Reason (optional)',
              ),
              if (errorText != null) ...[
                const SizedBox(height: 8),
                Text(errorText!,
                    style: TextStyle(color: colors.danger, fontSize: 13)),
              ],
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.danger,
                ),
                onPressed: deleting
                    ? null
                    : () async {
                        setState(() {
                          deleting = true;
                          errorText = null;
                        });
                        try {
                          await service.softDeleteStock(
                            batchId: batchId,
                            stockId: stockId,
                            reason: reasonCtrl.text.trim(),
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop(true);
                        } catch (e) {
                          if (ctx.mounted) {
                            setState(() {
                              deleting = false;
                              errorText = e.toString();
                            });
                          }
                        }
                      },
                child: Text(deleting ? 'Deleting...' : 'Soft Delete'),
              ),
            ],
          ),
        );
      },
    ),
  );

  reasonCtrl.dispose();
  return deleted == true;
}
