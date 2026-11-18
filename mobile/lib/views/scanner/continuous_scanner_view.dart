import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../config/theme.dart';
import '../../../blocs/scanner/continuous_scanner_cubit.dart';
import '../../../blocs/scanner/continuous_scanner_state.dart';
import '../../../blocs/party/party_cubit.dart';
import '../../../blocs/party/party_state.dart';
import 'widgets/pallet_progress_bar.dart';
import 'widgets/staging_tray_list.dart';
import 'modals/outward_merge_dialog.dart';

class ContinuousScannerView extends StatefulWidget {
  const ContinuousScannerView({super.key});

  @override
  State<ContinuousScannerView> createState() => _ContinuousScannerViewState();
}

class _ContinuousScannerViewState extends State<ContinuousScannerView> {
  final MobileScannerController _cameraController = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
    torchEnabled: false,
  );

  final TextEditingController _manualInputCtrl = TextEditingController();
  bool _torchOn = false;

  @override
  void initState() {
    super.initState();
    context.read<PartyCubit>().loadParties('CUSTOMER');
  }

  @override
  void dispose() {
    _cameraController.dispose();
    _manualInputCtrl.dispose();
    super.dispose();
  }

  void _onBarcodeDetected(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final code = barcode.rawValue;
      if (code != null && code.trim().isNotEmpty) {
        context.read<ContinuousScannerCubit>().processBarcode(code);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ContinuousScannerCubit, ContinuousScannerState>(
      listener: (context, state) {
        if (state.showMergeDialog) {
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (_) => OutwardMergeDialog(
              partyName: state.customerName,
              existingSessions: state.existingTodayDispatches,
              newItemsCount: state.stagingItems.length,
              onMergeSelected: () {
                Navigator.of(context).pop();
                context
                    .read<ContinuousScannerCubit>()
                    .executeOutwardSave(mergeWithPrevious: true);
              },
              onSeparateSelected: () {
                Navigator.of(context).pop();
                context
                    .read<ContinuousScannerCubit>()
                    .executeOutwardSave(mergeWithPrevious: false);
              },
              onDismiss: () {
                Navigator.of(context).pop();
                context.read<ContinuousScannerCubit>().dismissMergeDialog();
              },
            ),
          );
        }
      },
      builder: (context, state) {
        final cubit = context.read<ContinuousScannerCubit>();

        return SingleChildScrollView(
          padding: const EdgeInsets.only(
            top: 12,
            left: 16,
            right: 16,
            bottom: 110,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Mode Switcher (Outward vs Inward)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ModeSwitchButton(
                        label: 'Outward (Party Sale)',
                        icon: LucideIcons.arrowUpRight,
                        isSelected: state.scanMode == ScanMode.outward,
                        activeColor: AppTheme.primaryGreen,
                        onTap: () => cubit.setScanMode(ScanMode.outward),
                      ),
                    ),
                    Expanded(
                      child: _ModeSwitchButton(
                        label: 'Inward (Purchase Stock)',
                        icon: LucideIcons.arrowDownLeft,
                        isSelected: state.scanMode == ScanMode.inward,
                        activeColor: Colors.blue.shade700,
                        onTap: () => cubit.setScanMode(ScanMode.inward),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Configuration Card
              if (state.scanMode == ScanMode.inward)
                _buildInwardConfig(state, cubit)
              else
                _buildOutwardConfig(state, cubit),

              const SizedBox(height: 14),

              // Camera Viewport
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  height: 220,
                  color: Colors.black,
                  child: Stack(
                    children: [
                      MobileScanner(
                        controller: _cameraController,
                        onDetect: _onBarcodeDetected,
                      ),

                      // Floating Torch & Flip Controls
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Row(
                          children: [
                            IconButton(
                              style: IconButton.styleFrom(
                                backgroundColor: _torchOn
                                    ? Colors.amber
                                    : Colors.black.withOpacity(0.5),
                                foregroundColor:
                                    _torchOn ? Colors.black : Colors.white,
                              ),
                              icon: const Icon(LucideIcons.flashlight, size: 18),
                              onPressed: () {
                                _cameraController.toggleTorch();
                                setState(() => _torchOn = !_torchOn);
                              },
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black.withOpacity(0.5),
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(LucideIcons.refreshCw, size: 18),
                              onPressed: () => _cameraController.switchCamera(),
                            ),
                          ],
                        ),
                      ),

                      // Continuous Scanner Indicator
                      Positioned(
                        bottom: 10,
                        left: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: const [
                              CircleAvatar(
                                radius: 4,
                                backgroundColor: AppTheme.accentLime,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Continuous Camera Active',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // Instant Alert Toast
              if (state.lastAlert != null) ...[
                _buildAlertBanner(state.lastAlert!),
                const SizedBox(height: 10),
              ],

              // Manual Input Box (or Gun Barcode Field)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _manualInputCtrl,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        hintText: 'Manual serial or Bluetooth Gun scan...',
                        hintStyle: const TextStyle(fontSize: 11),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: AppTheme.cardBorder),
                        ),
                      ),
                      onSubmitted: (val) {
                        if (val.trim().isNotEmpty) {
                          cubit.processBarcode(val);
                          _manualInputCtrl.clear();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.textDark,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                    ),
                    onPressed: () {
                      final val = _manualInputCtrl.text;
                      if (val.trim().isNotEmpty) {
                        cubit.processBarcode(val);
                        _manualInputCtrl.clear();
                      }
                    },
                    child: const Icon(LucideIcons.plus, size: 18),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Pallet Progress Bar
              PalletProgressBar(
                currentCount: state.stagingItems.length,
                targetCapacity: state.palletCapacity,
                label: state.scanMode == ScanMode.inward
                    ? 'Pallet Progress (${state.brand})'
                    : 'Outward Dispatch Tray',
              ),

              const SizedBox(height: 14),

              // Staging Tray List
              StagingTrayList(
                items: state.stagingItems,
                onRemoveItem: cubit.removeItem,
                onClearAll: cubit.clearStaging,
              ),

              const SizedBox(height: 16),

              // Save Action Button
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: state.scanMode == ScanMode.inward
                        ? Colors.blue.shade700
                        : AppTheme.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 3,
                  ),
                  onPressed: state.isSaving || state.stagingItems.isEmpty
                      ? null
                      : () async {
                          if (state.scanMode == ScanMode.inward) {
                            await cubit.saveInwardBatch();
                          } else {
                            if (state.customerName.trim().isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Please select Customer Name!')),
                              );
                              return;
                            }
                            final existing =
                                await cubit.checkOutwardSavePrerequisites();
                            if (existing.isEmpty) {
                              await cubit.executeOutwardSave(
                                  mergeWithPrevious: false);
                            }
                          }
                        },
                  icon: state.isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.save, size: 20),
                  label: Text(
                    state.scanMode == ScanMode.inward
                        ? 'Save Inward Batch (${state.stagingItems.length} Items) to Supabase'
                        : 'Save & Complete Dispatch (${state.stagingItems.length} Items)',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInwardConfig(
      ContinuousScannerState state, ContinuousScannerCubit cubit) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'INWARD SUB-BATCH TYPE',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: AppTheme.textMuted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _SubBatchPill(
                  title: '✓ DCR Pallet',
                  subtitle: 'Subsidy Approved',
                  isSelected: state.inwardSubBatch == InwardSubBatch.dcrPallet,
                  onTap: () => cubit.setInwardSubBatch(InwardSubBatch.dcrPallet),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SubBatchPill(
                  title: 'Non-DCR Pallet',
                  subtitle: 'Commercial',
                  isSelected:
                      state.inwardSubBatch == InwardSubBatch.nonDcrPallet,
                  onTap: () =>
                      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SubBatchPill(
                  title: 'Inverter Batch',
                  subtitle: 'Inverters',
                  isSelected: state.inwardSubBatch == InwardSubBatch.inverter,
                  onTap: () => cubit.setInwardSubBatch(InwardSubBatch.inverter),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: state.brand,
                  decoration: const InputDecoration(
                    labelText: 'Brand',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(),
                  ),
                  items: ['Sunvine Solar', 'Waaree', 'Adani', 'Goldi', 'Vikram', 'Growatt', 'Sungrow']
                      .map((b) => DropdownMenuItem(value: b, child: Text(b, style: const TextStyle(fontSize: 12))))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) cubit.setBrand(v);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: state.wattageOrCap,
                  decoration: const InputDecoration(
                    labelText: 'Wattage/Cap',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(),
                  ),
                  items: (state.inwardSubBatch == InwardSubBatch.inverter
                          ? ['3kW', '5kW', '8kW', '10kW', '15kW', '20kW']
                          : ['540W', '550W', '580W', '600W'])
                      .map((w) => DropdownMenuItem(value: w, child: Text(w, style: const TextStyle(fontSize: 12))))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) cubit.setWattageOrCap(v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            initialValue: state.challanNo,
            onChanged: cubit.setChallanNo,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            decoration: const InputDecoration(
              labelText: 'Inward Challan / PO No.',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOutwardConfig(
      ContinuousScannerState state, ContinuousScannerCubit cubit) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'OUTWARD DISPATCH DETAILS',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: AppTheme.textMuted),
          ),
          const SizedBox(height: 8),

          // Party Dropdown
          BlocBuilder<PartyCubit, PartyState>(
            builder: (context, partyState) {
              final parties = partyState is PartyLoaded
                  ? partyState.parties.map((p) => p.name).toList()
                  : ['Surat Solar Energy', 'Tata Power Hub', 'Adani Solar Dealer'];

              return DropdownButtonFormField<String>(
                value: state.customerName.isNotEmpty ? state.customerName : null,
                hint: const Text('Select Customer / Party Name *', style: TextStyle(fontSize: 12)),
                decoration: const InputDecoration(
                  labelText: 'Customer Name *',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(),
                ),
                items: parties
                    .map((p) => DropdownMenuItem(value: p, child: Text(p, style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged: (v) {
                  if (v != null) cubit.setCustomerName(v);
                },
              );
            },
          ),

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: TextFormField(
                  initialValue: state.challanNo,
                  onChanged: cubit.setChallanNo,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    labelText: 'Challan / Inv No',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  initialValue: state.vehicleNo,
                  onChanged: cubit.setVehicleNo,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    labelText: 'Vehicle No',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAlertBanner(ScanAlert alert) {
    Color bg = const Color(0xFFF0FDF4);
    Color border = const Color(0xFFBBF7D0);
    Color textCol = const Color(0xFF14532D);
    IconData icon = LucideIcons.checkCircle2;

    if (alert.type == AlertType.warning) {
      bg = Colors.amber.shade50;
      border = Colors.amber.shade200;
      textCol = Colors.amber.shade900;
      icon = LucideIcons.alertTriangle;
    } else if (alert.type == AlertType.error) {
      bg = const Color(0xFFFFF1F2);
      border = const Color(0xFFFECDD3);
      textCol = const Color(0xFF881337);
      icon = LucideIcons.alertCircle;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: textCol),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              alert.message,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: textCol,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeSwitchButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final Color activeColor;
  final VoidCallback onTap;

  const _ModeSwitchButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: activeColor.withOpacity(0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: isSelected ? Colors.white : AppTheme.textMuted),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isSelected ? Colors.white : AppTheme.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubBatchPill extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  const _SubBatchPill({
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryGreen.withOpacity(0.1) : AppTheme.surfaceLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppTheme.primaryGreen : AppTheme.cardBorder,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isSelected ? AppTheme.darkGreen : AppTheme.textDark,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 9, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
