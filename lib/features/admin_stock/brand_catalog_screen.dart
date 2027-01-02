import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/shared/widgets/app_toast.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

typedef BrandUpsertCallback = Future<void> Function({
  required String name,
  required String productType,
  required List<String> dcrWattages,
  required List<String> nonDcrWattages,
  String? defaultCapacity,
  bool isActive,
});

typedef BrandSetActiveCallback = Future<void> Function({
  required String name,
  required bool isActive,
});

class BrandCatalogScreen extends StatefulWidget {
  const BrandCatalogScreen({
    super.key,
    this.loadBrands,
    this.onUpsertBrand,
    this.onSetBrandActive,
  });

  final Future<List<BrandModel>> Function()? loadBrands;
  final BrandUpsertCallback? onUpsertBrand;
  final BrandSetActiveCallback? onSetBrandActive;

  @override
  State<BrandCatalogScreen> createState() => _BrandCatalogScreenState();
}

class _BrandCatalogScreenState extends State<BrandCatalogScreen> {
  final _brandService = BrandService();
  final _searchCtrl = TextEditingController();

  List<BrandModel> _brands = const [];
  String _activeTab = 'PANEL';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchBrands();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchBrands() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final loader =
          widget.loadBrands ?? _brandService.fetchAllBrandsForAdmin;
      final list = await loader();
      if (!mounted) return;
      setState(() {
        _brands = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load brand catalog. Check connection and migration 052.';
      });
    }
  }

  List<String> _sortCaps(Iterable<String> caps) {
    final unique = caps.toSet().toList();
    double parseNum(String s) {
      final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(s);
      return m == null ? 0 : (double.tryParse(m.group(1)!) ?? 0);
    }

    unique.sort((a, b) {
      final diff = parseNum(a).compareTo(parseNum(b));
      return diff != 0 ? diff : a.compareTo(b);
    });
    return unique;
  }

  Future<void> _saveBrand({
    required String name,
    required String productType,
    required List<String> dcrWattages,
    required List<String> nonDcrWattages,
    String? defaultCapacity,
    bool isActive = true,
    String? successMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final upserter = widget.onUpsertBrand ?? _brandService.upsertBrand;
      await upserter(
        name: name,
        productType: productType,
        dcrWattages: _sortCaps(dcrWattages),
        nonDcrWattages: _sortCaps(nonDcrWattages),
        defaultCapacity: defaultCapacity,
        isActive: isActive,
      );
      await _fetchBrands();
      if (mounted && successMessage != null) {
        AppToast.success(context, successMessage);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(
          context,
          'Save failed. Ensure admin access and migration 052 is applied.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleActive(BrandModel brand, bool nextActive) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final setter = widget.onSetBrandActive ?? _brandService.setBrandActive;
      await setter(name: brand.name, isActive: nextActive);
      await _fetchBrands();
      if (mounted) {
        AppToast.success(
          context,
          '${brand.name} is now ${nextActive ? 'Active' : 'Hidden'}.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(context, 'Could not update brand visibility.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAddBrandDialog() async {
    final result = await showDialog<
        ({
          String name,
          String productType,
          String capacity,
          bool addDcr,
          bool addNonDcr,
        })>(
      context: context,
      builder: (_) => _AddBrandDialog(initialType: _activeTab),
    );
    if (result == null) return;

    final dcr =
        result.productType == 'PANEL' && result.addDcr ? [result.capacity] : <String>[];
    final nonDcr =
        result.productType == 'INVERTER' || result.addNonDcr ? [result.capacity] : <String>[];
    await _saveBrand(
      name: result.name,
      productType: result.productType,
      dcrWattages: dcr,
      nonDcrWattages: nonDcr,
      defaultCapacity: result.capacity,
      isActive: true,
      successMessage: 'Added ${result.name} (${result.capacity}).',
    );
    if (mounted) {
      setState(() => _activeTab = result.productType);
    }
  }

  Future<void> _openAddCapacityDialog(
    BrandModel brand,
    String initialTarget,
  ) async {
    final result = await showDialog<({String capacity, String target})>(
      context: context,
      builder: (_) => _AddCapacityDialog(
        brandName: brand.name,
        productType: brand.productType,
        initialTarget: initialTarget,
      ),
    );
    if (result == null) return;

    final isInverter = brand.productType == 'INVERTER';
    final nextDcr = [...brand.dcrWattages];
    final nextNonDcr = [...brand.nonDcrWattages];
    if (isInverter || result.target == 'NON_DCR') {
      nextNonDcr.add(result.capacity);
    } else if (result.target == 'DCR') {
      nextDcr.add(result.capacity);
    } else {
      nextDcr.add(result.capacity);
      nextNonDcr.add(result.capacity);
    }

    await _saveBrand(
      name: brand.name,
      productType: brand.productType,
      dcrWattages: nextDcr,
      nonDcrWattages: nextNonDcr,
      defaultCapacity: brand.defaultCapacity,
      isActive: brand.isActive,
      successMessage: 'Added ${result.capacity} to ${brand.name}.',
    );
  }

  Future<void> _confirmRemoveChip(
    BrandModel brand, {
    required bool isDcr,
    required String value,
  }) async {
    final colors = AppColors.of(context);
    final label = brand.productType == 'INVERTER'
        ? 'Capacity'
        : (isDcr ? 'DCR' : 'Non-DCR');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove Capacity?'),
        content: Text(
          'Remove $value from ${brand.name} ($label)? Already inwarded stock stays safe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final nextDcr = isDcr
        ? brand.dcrWattages.where((w) => w != value).toList()
        : [...brand.dcrWattages];
    final nextNonDcr = isDcr
        ? [...brand.nonDcrWattages]
        : brand.nonDcrWattages.where((w) => w != value).toList();

    await _saveBrand(
      name: brand.name,
      productType: brand.productType,
      dcrWattages: nextDcr,
      nonDcrWattages: nextNonDcr,
      defaultCapacity: brand.defaultCapacity,
      isActive: brand.isActive,
      successMessage: 'Removed $value from ${brand.name}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = _brands.where((b) {
      if (b.productType != _activeTab) return false;
      if (query.isEmpty) return true;
      return b.name.toLowerCase().contains(query) ||
          b.dcrWattages.any((w) => w.toLowerCase().contains(query)) ||
          b.nonDcrWattages.any((w) => w.toLowerCase().contains(query));
    }).toList();

    return Scaffold(
      backgroundColor: colors.bgGrouped,
      appBar: AppBar(
        backgroundColor: colors.bgCell,
        foregroundColor: colors.label,
        title: const Text('Brand & Wattage Catalog'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : _fetchBrands,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _openAddBrandDialog,
        backgroundColor: colors.accentFill,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Add Brand'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: colors.bgCell,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.separator),
                    ),
                    child: Row(
                      children: [
                        for (final opt in const [
                          ('PANEL', 'Panels'),
                          ('INVERTER', 'Inverters'),
                        ])
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _activeTab = opt.$1),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: _activeTab == opt.$1
                                      ? colors.accentFill
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Text(
                                  opt.$2,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: _activeTab == opt.$1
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
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search, size: 18),
                      hintText: 'Search brand or wattage (e.g. Waaree, 590W)',
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 16),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.danger),
                            ),
                          ),
                        )
                      : filtered.isEmpty
                          ? Center(
                              child: Text(
                                'No matching brands found.',
                                style: TextStyle(color: colors.labelSecondary),
                              ),
                            )
                          : ListView.separated(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 4, 16, 92),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, index) =>
                                  _buildBrandCard(filtered[index], colors),
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBrandCard(BrandModel brand, AppColors colors) {
    final isPanel = brand.productType == 'PANEL';
    return Opacity(
      opacity: brand.isActive ? 1.0 : 0.65,
      child: StockCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          brand.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: colors.label,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: brand.isActive
                              ? colors.accentTint
                              : colors.warningTint,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          brand.isActive ? 'Active' : 'Hidden',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: brand.isActive
                                ? colors.accentText
                                : colors.warning,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: brand.isActive,
                  onChanged: _busy ? null : (v) => _toggleActive(brand, v),
                ),
              ],
            ),
            if (isPanel) ...[
              const SizedBox(height: 8),
              _buildChipSection(
                title: 'DCR Wattages',
                addLabel: '+ Add DCR',
                values: brand.dcrWattages,
                onAdd: () => _openAddCapacityDialog(brand, 'DCR'),
                onRemove: (v) => _confirmRemoveChip(brand, isDcr: true, value: v),
                colors: colors,
              ),
              const SizedBox(height: 10),
              _buildChipSection(
                title: 'Non-DCR Wattages',
                addLabel: '+ Add Non-DCR',
                values: brand.nonDcrWattages,
                onAdd: () => _openAddCapacityDialog(brand, 'NON_DCR'),
                onRemove: (v) =>
                    _confirmRemoveChip(brand, isDcr: false, value: v),
                colors: colors,
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _openAddCapacityDialog(brand, 'BOTH'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('+ Both (DCR & Non-DCR)'),
              ),
            ] else ...[
              const SizedBox(height: 8),
              _buildChipSection(
                title: 'Capacities (kW)',
                addLabel: '+ Add kW',
                values: brand.nonDcrWattages,
                onAdd: () => _openAddCapacityDialog(brand, 'NON_DCR'),
                onRemove: (v) =>
                    _confirmRemoveChip(brand, isDcr: false, value: v),
                colors: colors,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildChipSection({
    required String title,
    required String addLabel,
    required List<String> values,
    required VoidCallback onAdd,
    required ValueChanged<String> onRemove,
    required AppColors colors,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.labelSecondary,
                ),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : onAdd,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 28),
              ),
              child: Text(
                addLabel,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        if (values.isEmpty)
          Text(
            'None',
            style: TextStyle(fontSize: 12, color: colors.labelSecondary),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final val in values)
                InputChip(
                  label: Text(
                    val,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                  deleteIcon: const Icon(Icons.close, size: 15),
                  onDeleted: _busy ? null : () => onRemove(val),
                ),
            ],
          ),
      ],
    );
  }
}

class _AddBrandDialog extends StatefulWidget {
  const _AddBrandDialog({required this.initialType});

  final String initialType;

  @override
  State<_AddBrandDialog> createState() => _AddBrandDialogState();
}

class _AddBrandDialogState extends State<_AddBrandDialog> {
  final _nameCtrl = TextEditingController();
  final _capCtrl = TextEditingController();
  late String _productType = widget.initialType;
  bool _addDcr = true;
  bool _addNonDcr = true;
  String? _formError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _capCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final isPanel = _productType == 'PANEL';
    final fmt = BrandService.formatCatalogCapacity(_capCtrl.text, _productType);
    if (name.isEmpty) {
      setState(() => _formError = 'Enter a brand name.');
      return;
    }
    if (fmt == null) {
      setState(() => _formError = isPanel
          ? 'Enter a valid wattage (e.g. 590).'
          : 'Enter a valid capacity (e.g. 2.2 or 15).');
      return;
    }
    if (isPanel && !_addDcr && !_addNonDcr) {
      setState(() => _formError = 'Select DCR, Non-DCR, or both.');
      return;
    }
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop((
      name: name,
      productType: _productType,
      capacity: fmt,
      addDcr: _addDcr,
      addNonDcr: _addNonDcr,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isPanel = _productType == 'PANEL';
    final unit = isPanel ? 'W' : 'kW';
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.separator),
      ),
      title: const Text('Add New Brand'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: colors.bgSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.separator),
              ),
              child: Row(
                children: [
                  for (final opt in const [
                    ('PANEL', 'Panel'),
                    ('INVERTER', 'Inverter'),
                  ])
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _productType = opt.$1;
                          _formError = null;
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: _productType == opt.$1
                                ? colors.accentFill
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            opt.$2,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: _productType == opt.$1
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
            const SizedBox(height: 14),
            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) {
                if (_formError != null) setState(() => _formError = null);
              },
              decoration: const InputDecoration(
                labelText: 'Brand Name',
                hintText: 'e.g. Luminous Solar',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _capCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) {
                if (_formError != null) setState(() => _formError = null);
              },
              decoration: InputDecoration(
                labelText: isPanel ? 'Wattage' : 'Capacity',
                hintText: isPanel ? '590' : '15 or 2.2',
                suffixText: unit,
                suffixStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: colors.accentText,
                ),
              ),
            ),
            if (isPanel) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  FilterChip(
                    label: const Text('DCR'),
                    selected: _addDcr,
                    selectedColor: colors.accentTint,
                    checkmarkColor: colors.accentText,
                    onSelected: (v) => setState(() {
                      _addDcr = v;
                      _formError = null;
                    }),
                  ),
                  FilterChip(
                    label: const Text('Non-DCR'),
                    selected: _addNonDcr,
                    selectedColor: colors.accentTint,
                    checkmarkColor: colors.accentText,
                    onSelected: (v) => setState(() {
                      _addNonDcr = v;
                      _formError = null;
                    }),
                  ),
                ],
              ),
            ],
            if (_formError != null) ...[
              const SizedBox(height: 10),
              Text(
                _formError!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.danger,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            FocusScope.of(context).unfocus();
            Navigator.of(context).pop();
          },
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.accentFill,
            foregroundColor: Colors.white,
          ),
          onPressed: _submit,
          child: const Text('Save Brand'),
        ),
      ],
    );
  }
}

class _AddCapacityDialog extends StatefulWidget {
  const _AddCapacityDialog({
    required this.brandName,
    required this.productType,
    required this.initialTarget,
  });

  final String brandName;
  final String productType;
  final String initialTarget;

  @override
  State<_AddCapacityDialog> createState() => _AddCapacityDialogState();
}

class _AddCapacityDialogState extends State<_AddCapacityDialog> {
  final _capCtrl = TextEditingController();
  late String _target =
      widget.productType == 'INVERTER' ? 'NON_DCR' : widget.initialTarget;

  @override
  void dispose() {
    _capCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isInverter = widget.productType == 'INVERTER';
    final unit = isInverter ? 'kW' : 'W';
    final preview =
        BrandService.formatCatalogCapacity(_capCtrl.text, widget.productType);

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.separator),
      ),
      title: Text(
        isInverter
            ? 'Add Capacity · ${widget.brandName}'
            : 'Add Wattage · ${widget.brandName}',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _capCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: isInverter ? 'Capacity' : 'Wattage',
              hintText: isInverter ? '15 or 2.2' : '590',
              suffixText: unit,
              suffixStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: colors.accentText,
              ),
            ),
          ),
          if (!isInverter) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: colors.bgSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.separator),
              ),
              child: Row(
                children: [
                  for (final opt in const [
                    ('DCR', 'DCR'),
                    ('NON_DCR', 'Non-DCR'),
                    ('BOTH', 'Both'),
                  ])
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _target = opt.$1),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: _target == opt.$1
                                ? colors.accentFill
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            opt.$2,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: _target == opt.$1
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
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            FocusScope.of(context).unfocus();
            Navigator.of(context).pop();
          },
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.accentFill,
            foregroundColor: Colors.white,
          ),
          onPressed: preview == null
              ? null
              : () {
                  FocusScope.of(context).unfocus();
                  Navigator.of(context).pop((capacity: preview, target: _target));
                },
          child: Text(preview == null ? 'Add' : 'Add $preview'),
        ),
      ],
    );
  }
}
