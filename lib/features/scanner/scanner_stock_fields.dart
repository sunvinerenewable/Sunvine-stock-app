import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/scanner_mode_controls.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

void showAddBrandDialog({
  required BuildContext context,
  required ContinuousScannerCubit cubit,
  required String currentType,
  required VoidCallback onBrandAdded,
}) {
  final nameCtrl = TextEditingController();
  final capCtrl =
      TextEditingController(text: currentType == 'INVERTER' ? '5kW' : '550W');
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Add Brand',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              suffixIcon: ScannerKeyboardButton(),
              suffixIconConstraints: BoxConstraints(),
              labelText: 'Brand Name',
              hintText: 'e.g. Waaree energies',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: capCtrl,
            decoration: InputDecoration(
              suffixIcon: const ScannerKeyboardButton(),
              suffixIconConstraints: const BoxConstraints(),
              labelText: currentType == 'INVERTER' ? 'Capacity' : 'Wattage',
              hintText: currentType == 'INVERTER' ? 'e.g. 5kW' : 'e.g. 550W',
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryGreen,
            foregroundColor: Colors.white,
          ),
          onPressed: () async {
            final name = nameCtrl.text.trim();
            if (name.isNotEmpty) {
              final created = await BrandService().addBrand(
                name: name,
                productType: currentType,
                defaultCapacity: capCtrl.text.trim(),
              );
              cubit.setBrand(created.name);
              if (ctx.mounted) Navigator.pop(ctx);
              onBrandAdded();
            }
          },
          child: const Text('Add'),
        ),
      ],
    ),
  );
}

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppTheme.textDark,
          ),
        ),
        const SizedBox(height: 5),
        TextFormField(
          controller: controller,
          enabled: !state.isSaving && !state.showMergeDialog,
          onChanged: onChanged,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFamily: 'monospace',
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(
              fontSize: 11.5,
              fontFamily: 'sans-serif',
              color: AppTheme.textMuted,
            ),
            suffixIcon: const ScannerKeyboardButton(),
            suffixIconConstraints: const BoxConstraints(),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10.5),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide:
                  const BorderSide(color: AppTheme.cardBorder, width: 1.2),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide:
                  const BorderSide(color: AppTheme.cardBorder, width: 1.2),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide:
                  const BorderSide(color: AppTheme.primaryGreen, width: 1.5),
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
  required TextEditingController challanCtrl,
  required TextEditingController vehicleCtrl,
  required Future<List<BrandModel>>? brandsFuture,
  required ValueChanged<Future<List<BrandModel>>?> onBrandsFutureChanged,
  required Future<List<PartyModel>>? suppliersFuture,
  required ValueChanged<Future<List<PartyModel>>?> onSuppliersFutureChanged,
  required VoidCallback onAddBrandTap,
}) {
  return StockCard(
    width: double.infinity,
    shadowOpacity: 0.02,
    shadowBlurRadius: 10,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'INWARD SUB-BATCH TYPE',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: AppTheme.textMuted,
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const options = [
              (InwardSubBatch.dcrPallet, 'DCR Pallet', 'Subsidy Approved'),
              (InwardSubBatch.nonDcrPallet, 'Non-DCR Pallet', 'Commercial'),
              (InwardSubBatch.inverter, 'Inverter Batch', 'Inverters'),
            ];
            final cards = [
              for (final (type, title, subtitle) in options)
                SubBatchPill(
                  title: title,
                  subtitle: subtitle,
                  isSelected: state.inwardSubBatch == type,
                  onTap: () {
                    final previousProduct = cubit.state.productType;
                    cubit.setInwardSubBatch(type);
                    final product = cubit.state.productType;
                    if (product != previousProduct) {
                      onBrandsFutureChanged(
                          BrandService().getBrands(productType: product));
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
            final textScale =
                MediaQuery.textScalerOf(context).scale(11) / 11;
            final sideBySide = constraints.maxWidth >= 280 * textScale;

            final effectiveBrandsFuture = brandsFuture ??
                BrandService().getBrands(productType: state.productType);

            final brandField = FutureBuilder<List<BrandModel>>(
              future: effectiveBrandsFuture,
              builder: (context, snapshot) {
                final brandList =
                    snapshot.data ?? BrandService.defaultBrands;
                final names = brandList.map((b) => b.name).toSet();
                if (state.brand.isNotEmpty) names.add(state.brand);
                final currentBrand =
                    names.contains(state.brand) ? state.brand : names.first;

                return AppDropdown<String>(
                  key: ValueKey('${state.productType}_$currentBrand'),
                  label: 'Brand',
                  headerTrailing: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: onAddBrandTap,
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: 4, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.plus,
                                size: 11, color: AppTheme.primaryGreen),
                            SizedBox(width: 2),
                            Text(
                              'Add',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.primaryGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  value: currentBrand,
                  options: names.toList(),
                  enabled: !state.isSaving && !state.isReading,
                  onChanged: (v) {
                    if (v != null) cubit.setBrand(v);
                  },
                );
              },
            );

            final isInv = state.productType == 'INVERTER';
            final wattageItems = isInv
                ? ['3kW', '5kW', '8kW', '10kW', '15kW', '20kW']
                : ['540W', '545W', '550W', '580W', '600W'];
            final items = <String>{
              ...wattageItems,
              if (state.wattageOrCap.isNotEmpty) state.wattageOrCap,
            }.toList();
            final currentWattage = items.contains(state.wattageOrCap)
                ? state.wattageOrCap
                : items.first;

            final wattField = AppDropdown<String>(
              key: ValueKey('${state.productType}_$currentWattage'),
              label: isInv ? 'Capacity' : 'Watt Pick',
              value: currentWattage,
              options: items,
              searchable: false,
              enabled: !state.isSaving && !state.isReading,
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
                Expanded(flex: 3, child: brandField),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: wattField),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        // Supplier Selector
        FutureBuilder<List<PartyModel>>(
          future: suppliersFuture ??=
              context.read<SupabaseService>().getParties('SUPPLIER'),
          builder: (context, snapshot) {
            final names =
                snapshot.data?.map((party) => party.name).toSet() ??
                    <String>{};
            final hintText = names.isEmpty
                ? (snapshot.connectionState == ConnectionState.waiting
                    ? 'Loading suppliers...'
                    : 'No suppliers listed (Optional)')
                : 'Select Supplier';
            return AppDropdown<String>(
              label: 'Supplier Name (Optional)',
              value: names.contains(state.supplierName)
                  ? state.supplierName
                  : null,
              hint: hintText,
              options: names.toList(),
              searchable: true,
              searchHint: 'Search supplier...',
              enabled: !state.isSaving && names.isNotEmpty,
              onChanged: (name) {
                if (name != null) cubit.setSupplierName(name);
              },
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
  );
}

Widget buildOutwardConfig({
  required BuildContext context,
  required ContinuousScannerState state,
  required ContinuousScannerCubit cubit,
  required TextEditingController customerCtrl,
  required TextEditingController challanCtrl,
  required TextEditingController vehicleCtrl,
}) {
  return StockCard(
    width: double.infinity,
    shadowOpacity: 0.02,
    shadowBlurRadius: 10,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'OUTWARD DISPATCH DETAILS',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: AppTheme.textMuted,
          ),
        ),
        const SizedBox(height: 10),

        // Customer Name Text Field
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Customer / Party Name *',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.textDark,
              ),
            ),
            const SizedBox(height: 5),
            TextFormField(
              controller: customerCtrl,
              enabled: !state.isSaving && !state.showMergeDialog,
              onChanged: cubit.setCustomerName,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                hintText: 'Enter customer or company name',
                hintStyle:
                    const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                isDense: true,
                prefixIcon: const Icon(LucideIcons.userCheck,
                    size: 16, color: AppTheme.textMuted),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                      color: AppTheme.cardBorder, width: 1.2),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                      color: AppTheme.cardBorder, width: 1.2),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                      color: AppTheme.primaryGreen, width: 1.5),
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
      ],
    ),
  );
}
