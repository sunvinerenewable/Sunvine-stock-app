import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/scanner_mode_controls.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

Widget buildDocumentFields({
  required BuildContext context,
  required ContinuousScannerState state,
  required ContinuousScannerCubit cubit,
  required TextEditingController challanCtrl,
  required TextEditingController vehicleCtrl,
  required String documentLabel,
}) {
  Widget field(
    TextEditingController controller,
    String label,
    String hint,
    ValueChanged<String> onChanged,
  ) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.label,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          enabled: !state.isSaving && !state.showMergeDialog,
          onChanged: onChanged,
          style: serialTextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: colors.label,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              fontSize: 12.5,
              fontFamily: 'sans-serif',
              color: colors.labelSecondary,
            ),
            suffixIcon: const ScannerKeyboardButton(),
            suffixIconConstraints: const BoxConstraints(),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            filled: true,
            fillColor: colors.bgSubtle,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.control),
              borderSide: BorderSide(color: colors.separator, width: 1),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.control),
              borderSide: BorderSide(color: colors.separator, width: 1),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.control),
              borderSide: BorderSide(color: colors.accentFill, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  return LayoutBuilder(
    builder: (context, constraints) {
      final sideBySide = constraints.maxWidth >= 240;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          SizedBox(
            width: sideBySide
                ? (constraints.maxWidth - 10) / 2
                : constraints.maxWidth,
            child: field(
              challanCtrl,
              documentLabel,
              'e.g. CH-9901',
              cubit.setChallanNo,
            ),
          ),
          SizedBox(
            width: sideBySide
                ? (constraints.maxWidth - 10) / 2
                : constraints.maxWidth,
            child: field(
              vehicleCtrl,
              'Vehicle No',
              'e.g. GJ03XX1234',
              cubit.setVehicleNo,
            ),
          ),
        ],
      );
    },
  );
}

Widget buildInwardConfig({
  required BuildContext context,
  required ContinuousScannerState state,
  required ContinuousScannerCubit cubit,
  required VoidCallback onProductTypeChanged,
  required TextEditingController supplierCtrl,
  required TextEditingController challanCtrl,
  required TextEditingController vehicleCtrl,
  required Future<List<PartyModel>>? suppliersFuture,
  required ValueChanged<Future<List<PartyModel>>?> onSuppliersFutureChanged,
}) {
  final colors = AppColors.of(context);
  final brands = BrandService().brandsFor(state.productType);
  final brand = BrandService()
      .getBrandByName(state.brand, productType: state.productType);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: AppSpace.xxs, bottom: AppSpace.xs),
        child: Text(
          'Inward Sub-Batch',
          style: AppType.footnote(
            color: colors.labelSecondary,
            weight: FontWeight.w600,
          ),
        ),
      ),
      StockCard(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final isPanel = state.productType == 'PANEL';
            final isCompulsoryDcr = isPanel &&
                (brand?.isCompulsoryDcr(state.wattageOrCap) ?? false);
            final isCompulsoryNonDcr = isPanel &&
                (brand?.isCompulsoryNonDcr(state.wattageOrCap) ?? false);
            final options = [
              (
                InwardSubBatch.dcrPallet,
                'DCR Pallet',
                isCompulsoryNonDcr ? 'Non-DCR Only' : 'Subsidy',
              ),
              (
                InwardSubBatch.nonDcrPallet,
                'Non-DCR Pallet',
                isCompulsoryDcr ? 'DCR Only' : 'Commercial',
              ),
              (
                InwardSubBatch.inverter,
                'Inverter Batch',
                'Inverters',
              ),
            ];
            final cards = [
              for (final (type, title, subtitle) in options)
                SubBatchPill(
                  title: title,
                  subtitle: subtitle,
                  isSelected: state.inwardSubBatch == type,
                  onTap: (type == InwardSubBatch.dcrPallet && isCompulsoryNonDcr) ||
                          (type == InwardSubBatch.nonDcrPallet && isCompulsoryDcr)
                      ? null
                      : () {
                          final product = cubit.state.productType;
                          cubit.setInwardSubBatch(type);
                          if (product != cubit.state.productType) {
                            onProductTypeChanged();
                          }
                        },
                ),
            ];

            final textScale = MediaQuery.textScalerOf(context).scale(11) / 11;
            if (constraints.maxWidth < 264 * textScale) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    cards[i],
                  ],
                ],
              );
            }

            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: cards[i]),
                  ],
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(11) / 11;
            final sideBySide = constraints.maxWidth >= 320 * textScale;

            final brandField = AppDropdown<String>(
              key: ValueKey('brand_${state.productType}_${brand?.name}'),
              label: 'Brand',
              hint: 'Select brand',
              value: brand?.name,
              options: brands.map((row) => row.name).toList(),
              enabled: brands.isNotEmpty && !state.isSaving && !state.isReading,
              onChanged: (value) {
                if (value != null) cubit.setBrand(value);
              },
            );

            final isInv = state.productType == 'INVERTER';
            final items = brand?.wattagesForProduct(state.productType) ??
                const <String>[];
            final currentWattage =
                items.contains(state.wattageOrCap) ? state.wattageOrCap : null;
            final wattField = AppDropdown<String>(
              key: ValueKey('${state.productType}_${brand?.name}_$currentWattage'),
              label: isInv ? 'Capacity' : 'Watt Pick',
              hint: isInv ? 'Select kW' : 'Select watt',
              value: currentWattage,
              options: items,
              searchable: false,
              enabled: items.isNotEmpty && !state.isSaving && !state.isReading,
              onChanged: (v) {
                if (v != null) cubit.setWattageOrCap(v);
              },
            );

            if (!sideBySide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  brandField,
                  const SizedBox(height: 12),
                  wattField,
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: brandField),
                const SizedBox(width: 10),
                Expanded(child: wattField),
              ],
            );
          },
        ),
        if (brands.isEmpty ||
            (state.brand.isNotEmpty &&
                (brand == null ||
                    (state.wattageOrCap.isNotEmpty &&
                        !state.hasInwardSpecification)))) ...[
          const SizedBox(height: 10),
          Text(
            brands.isEmpty
                ? 'No active brands available. Connect to sync the catalog or select another item type.'
                : 'The selected brand, capacity or pallet type is no longer valid. Select a valid specification before saving.',
            style: TextStyle(
              color: colors.danger,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 12),
        // Supplier Input (Manual typing + Saved Suppliers Autocomplete)
        FutureBuilder<List<PartyModel>>(
          future: suppliersFuture ??=
              context.read<SupabaseService>().getParties('SUPPLIER'),
          builder: (context, snapshot) {
            final names = (snapshot.data?.map((party) => party.name).toSet() ??
                    <String>{})
                .toList()
              ..sort();

            return _SupplierCombobox(
              controller: supplierCtrl,
              state: state,
              cubit: cubit,
              savedSuppliers: names,
            );
          },
        ),
        const SizedBox(height: 12),
        // Challan / PO No & Vehicle No side-by-side
        buildDocumentFields(
          context: context,
          state: state,
          cubit: cubit,
          challanCtrl: challanCtrl,
          vehicleCtrl: vehicleCtrl,
          documentLabel: 'Challan / PO No.',
        ),
      ],
    ),
      ),
    ],
  );
}

Widget buildOutwardConfig({
  required BuildContext context,
  required ContinuousScannerState state,
  required ContinuousScannerCubit cubit,
  required TextEditingController customerCtrl,
  required TextEditingController challanCtrl,
  required TextEditingController vehicleCtrl,
  required TextEditingController locationCtrl,
}) {
  final colors = AppColors.of(context);
  return StockCard(
    width: double.infinity,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Outward Dispatch Details',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.labelSecondary,
          ),
        ),
        const SizedBox(height: 10),

        // Customer Name Text Field
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Customer / Party Name *',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: customerCtrl,
              enabled: !state.isSaving && !state.showMergeDialog,
              onChanged: cubit.setCustomerName,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
              decoration: InputDecoration(
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                hintText: 'Enter customer or company name',
                hintStyle: TextStyle(
                  fontSize: 13,
                  color: colors.labelSecondary,
                ),
                isDense: true,
                prefixIcon: Icon(
                  LucideIcons.userCheck,
                  size: 17,
                  color: colors.labelSecondary,
                ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                filled: true,
                fillColor: colors.bgSubtle,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.separator, width: 1),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.separator, width: 1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.accentFill, width: 1.5),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        buildDocumentFields(
          context: context,
          state: state,
          cubit: cubit,
          challanCtrl: challanCtrl,
          vehicleCtrl: vehicleCtrl,
          documentLabel: 'Challan / Inv No',
        ),

        const SizedBox(height: 12),

        // Location Text Field (Optional)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Location (Optional)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: locationCtrl,
              enabled: !state.isSaving && !state.showMergeDialog,
              onChanged: cubit.setLocation,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
              decoration: InputDecoration(
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                hintText: 'e.g. Rajkot Site, Godown B',
                hintStyle: TextStyle(
                  fontSize: 12.5,
                  color: colors.labelSecondary,
                ),
                isDense: true,
                prefixIcon: Icon(
                  LucideIcons.mapPin,
                  size: 17,
                  color: colors.labelSecondary,
                ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                filled: true,
                fillColor: colors.bgSubtle,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.separator, width: 1),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.separator, width: 1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.accentFill, width: 1.5),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SupplierCombobox extends StatefulWidget {
  final TextEditingController controller;
  final ContinuousScannerState state;
  final ContinuousScannerCubit cubit;
  final List<String> savedSuppliers;

  const _SupplierCombobox({
    required this.controller,
    required this.state,
    required this.cubit,
    required this.savedSuppliers,
  });

  @override
  State<_SupplierCombobox> createState() => _SupplierComboboxState();
}

class _SupplierComboboxState extends State<_SupplierCombobox> {
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final names = widget.savedSuppliers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Supplier Name (Optional)',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.label,
                ),
              ),
            ),
            if (names.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: 'Select from saved suppliers',
                elevation: 4,
                color: colors.bgCell,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  side: BorderSide(color: colors.separator),
                ),
                onSelected: (selected) {
                  widget.controller.text = selected;
                  widget.cubit.setSupplierName(selected);
                },
                itemBuilder: (ctx) => [
                  for (final n in names)
                    PopupMenuItem(
                      value: n,
                      height: 44,
                      child: Row(
                        children: [
                          Icon(LucideIcons.truck,
                              size: 14, color: colors.accentText),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              n,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: colors.label,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.history,
                          size: 12, color: colors.accentText),
                      const SizedBox(width: 4),
                      Text(
                        'Saved',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.accentText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        RawAutocomplete<String>(
          textEditingController: widget.controller,
          focusNode: _focusNode,
          optionsBuilder: (TextEditingValue textEditingValue) {
            if (names.isEmpty) return const Iterable<String>.empty();
            final q = textEditingValue.text.trim().toLowerCase();
            if (q.isEmpty) return const Iterable<String>.empty();
            return names.where((name) => name.toLowerCase().contains(q));
          },
          onSelected: (String selection) {
            widget.controller.text = selection;
            widget.cubit.setSupplierName(selection);
          },
          fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
            return TextFormField(
              controller: controller,
              focusNode: focusNode,
              enabled: !widget.state.isSaving && !widget.state.showMergeDialog,
              onChanged: widget.cubit.setSupplierName,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                hintText: names.isEmpty
                    ? 'Enter supplier name (saved automatically)'
                    : 'Type supplier or choose saved…',
                hintStyle: TextStyle(
                  fontSize: 12.5,
                  color: colors.labelSecondary,
                ),
                prefixIcon: Icon(LucideIcons.truck,
                    size: 17, color: colors.labelSecondary),
                suffixIcon: controller.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear supplier',
                        icon: Icon(LucideIcons.x,
                            size: 15, color: colors.labelSecondary),
                        onPressed: () {
                          controller.clear();
                          widget.cubit.setSupplierName('');
                        },
                      )
                    : (names.isNotEmpty
                        ? PopupMenuButton<String>(
                            icon: Icon(LucideIcons.chevronDown,
                                size: 17, color: colors.labelSecondary),
                            tooltip: 'Saved suppliers',
                            elevation: 4,
                            color: colors.bgCell,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.control),
                              side: BorderSide(color: colors.separator),
                            ),
                            onSelected: (s) {
                              controller.text = s;
                              widget.cubit.setSupplierName(s);
                            },
                            itemBuilder: (ctx) => [
                              for (final n in names)
                                PopupMenuItem(
                                  value: n,
                                  height: 44,
                                  child: Text(
                                    n,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.label,
                                    ),
                                  ),
                                ),
                            ],
                          )
                        : const ScannerKeyboardButton()),
                suffixIconConstraints:
                    const BoxConstraints(minWidth: 44, minHeight: 44),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                filled: true,
                fillColor: colors.bgSubtle,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.separator, width: 1),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.separator, width: 1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  borderSide: BorderSide(color: colors.accentFill, width: 1.5),
                ),
              ),
            );
          },
          optionsViewBuilder: (context, onSelected, options) {
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 6,
                color: colors.bgCell,
                borderRadius: BorderRadius.circular(AppRadius.control),
                child: Container(
                  constraints: const BoxConstraints(
                    maxHeight: 200,
                    maxWidth: 320,
                  ),
                  decoration: BoxDecoration(
                    color: colors.bgCell,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(color: colors.separator),
                  ),
                  child: ListView.separated(
                    padding: const EdgeInsets.all(4),
                    shrinkWrap: true,
                    itemCount: options.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: colors.separator),
                    itemBuilder: (context, index) {
                      final option = options.elementAt(index);
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onSelected(option),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 10),
                            child: Row(
                              children: [
                                Icon(LucideIcons.truck,
                                    size: 14, color: colors.accentText),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    option,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.label,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
