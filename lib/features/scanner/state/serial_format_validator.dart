import 'package:equatable/equatable.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

enum FormatWarningKind {
  patternMismatch,
  batchLengthMismatch,
  prefixCollision,
}

class SerialFormatWarning extends Equatable {
  final String rawCode;
  final String? replaceId;
  final List<String> flaggedSerials;
  final FormatWarningKind kind;
  final String title;
  final String reason;
  final String scannedLabel;
  final String expectedLabel;
  final String shortBadge;
  final Map<String, String> warningsByNorm;

  const SerialFormatWarning({
    required this.rawCode,
    this.replaceId,
    required this.flaggedSerials,
    required this.kind,
    required this.title,
    required this.reason,
    required this.scannedLabel,
    required this.expectedLabel,
    this.shortBadge = 'Check format',
    required this.warningsByNorm,
  });

  bool get isMultiple => flaggedSerials.length > 1;
  String get primarySerial => flaggedSerials.first;

  @override
  List<Object?> get props => [
        rawCode,
        replaceId,
        flaggedSerials,
        kind,
        title,
        reason,
        scannedLabel,
        expectedLabel,
        shortBadge,
        warningsByNorm,
      ];
}

class _FormatRule {
  final RegExp pattern;
  final int expectedLength;
  final String expectedDescription;

  const _FormatRule({
    required this.pattern,
    required this.expectedLength,
    required this.expectedDescription,
  });
}

class _SingleSerialIssue {
  final FormatWarningKind kind;
  final String reason;
  final String scannedLabel;
  final String expectedLabel;
  final String shortBadge;

  const _SingleSerialIssue({
    required this.kind,
    required this.reason,
    required this.scannedLabel,
    required this.expectedLabel,
    required this.shortBadge,
  });
}

/// Validates scanned inward serials against verified brand/capacity patterns,
/// active batch length consistency, and staged prefix collisions.
class SerialFormatValidator {
  static final _adaniDcrRule = _FormatRule(
    pattern: RegExp(r'^MS\d{7}[A-Z]\d{4}$', caseSensitive: false),
    expectedLength: 14,
    expectedDescription: '14 chars · starts with MS',
  );

  static final _adaniNonDcrRule = _FormatRule(
    pattern: RegExp(r'^AI\d{7}[A-Z]\d{4}$', caseSensitive: false),
    expectedLength: 14,
    expectedDescription: '14 chars · starts with AI',
  );

  static final _adaniAnyRule = _FormatRule(
    pattern: RegExp(r'^(?:MS|AI)\d{7}[A-Z]\d{4}$', caseSensitive: false),
    expectedLength: 14,
    expectedDescription: '14 chars · starts with MS or AI',
  );

  static final _waareeRule = _FormatRule(
    pattern: RegExp(r'^WS\d{14}$', caseSensitive: false),
    expectedLength: 16,
    expectedDescription: '16 chars · starts with WS',
  );

  static final _apsPanelRule = _FormatRule(
    pattern: RegExp(r'^\d{8}[A-Z]\d{10}$', caseSensitive: false),
    expectedLength: 19,
    expectedDescription: '19 chars · 8 digits + letter + 10 digits',
  );

  static final _rayzonRule = _FormatRule(
    pattern: RegExp(r'^RSB[A-Z]\d[A-Z]\d{13}$', caseSensitive: false),
    expectedLength: 19,
    expectedDescription: '19 chars · starts with RSB',
  );

  static final _polycabInverterRule = _FormatRule(
    pattern: RegExp(r'^\d{4}-?\d{9}[A-Z]$', caseSensitive: false),
    expectedLength: 15,
    expectedDescription: '15 chars · XXXX-XXXXXXXXXP',
  );

  static final _vsole22Rule = _FormatRule(
    pattern: RegExp(r'^\d{6}[0-9A-F]{4}$', caseSensitive: false),
    expectedLength: 10,
    expectedDescription: '10 chars · 6 digits + 4 hex',
  );

  static final _vsole36Rule = _FormatRule(
    pattern: RegExp(r'^Y\d{3}[A-Z]\d{7}$', caseSensitive: false),
    expectedLength: 12,
    expectedDescription: '12 chars · starts with Y',
  );

  static _FormatRule? _ruleFor({
    required String productType,
    required String brand,
    required String dcrType,
    required String wattageOrCap,
  }) {
    final normalizedBrand = brand.trim().toLowerCase();
    final normalizedType = productType.trim().toUpperCase();
    final normalizedCap = wattageOrCap.trim().toLowerCase().replaceAll(' ', '');
    final isDcr = dcrType.trim().toUpperCase() == 'DCR';

    if (normalizedType == 'PANEL') {
      if (normalizedBrand == 'adani solar') {
        if (normalizedCap == '630w' && !isDcr) return _adaniNonDcrRule;
        if (isDcr &&
            const {'535w', '540w', '545w', '550w', '555w'}
                .contains(normalizedCap)) {
          return _adaniDcrRule;
        }
        return _adaniAnyRule;
      }
      if (normalizedBrand == 'waaree') return _waareeRule;
      if (normalizedBrand == 'aps') return _apsPanelRule;
      if (normalizedBrand == 'rayzon solar') return _rayzonRule;
      return null;
    }

    if (normalizedType == 'INVERTER') {
      if (normalizedBrand == 'polycab') return _polycabInverterRule;
      if (normalizedBrand == 'vsole') {
        if (normalizedCap == '2.2kw') return _vsole22Rule;
        if (normalizedCap == '3.6kw') return _vsole36Rule;
      }
    }

    return null;
  }

  static String _lengthText(int length) =>
      '$length ${length == 1 ? 'char' : 'chars'}';

  static String _specLabel(ContinuousScannerState state) {
    final parts = <String>[
      if (state.brand.trim().isNotEmpty) state.brand.trim(),
      if (state.wattageOrCap.trim().isNotEmpty) state.wattageOrCap.trim(),
    ];
    return parts.isEmpty ? 'this batch' : parts.join(' ');
  }

  static int? _dominantBatchLength({
    required List<Map<String, dynamic>> stagingItems,
    required String productType,
    required String brand,
    required String wattageOrCap,
    String? excludeId,
  }) {
    final counts = <int, int>{};
    for (final item in stagingItems) {
      if (excludeId != null && item['id'] == excludeId) continue;
      final itemType = (item['itemType'] as String? ?? '').toUpperCase();
      final itemBrand = (item['brand'] as String? ?? '').trim().toLowerCase();
      final itemCap =
          (item['wattageOrCapacity'] as String? ?? '').trim().toLowerCase();
      if (itemType != productType.toUpperCase() ||
          itemBrand != brand.trim().toLowerCase() ||
          itemCap != wattageOrCap.trim().toLowerCase()) {
        continue;
      }
      final raw = (item['rawSerial'] as String? ??
              item['serialNormalized'] as String? ??
              '')
          .trim();
      if (raw.isEmpty) continue;
      counts[raw.length] = (counts[raw.length] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;

    int? winnerLen;
    var winnerCount = 0;
    var tie = false;
    counts.forEach((len, count) {
      if (count > winnerCount) {
        winnerLen = len;
        winnerCount = count;
        tie = false;
      } else if (count == winnerCount) {
        tie = true;
      }
    });
    return tie ? null : winnerLen;
  }

  static String? _findPrefixCollision({
    required String raw,
    required List<Map<String, dynamic>> stagingItems,
    required bool checkLongerMatches,
    String? excludeId,
  }) {
    final upper = raw.toUpperCase();
    for (final item in stagingItems) {
      if (excludeId != null && item['id'] == excludeId) continue;
      final existingRaw = (item['rawSerial'] as String? ??
              item['serialNormalized'] as String? ??
              '')
          .trim();
      final existingUpper = existingRaw.toUpperCase();
      if (existingUpper.isEmpty || existingUpper == upper) continue;
      if (existingUpper.startsWith(upper) ||
          (checkLongerMatches && upper.startsWith(existingUpper))) {
        return existingRaw;
      }
    }
    return null;
  }

  static _SingleSerialIssue? _inspectSingle({
    required String raw,
    required ContinuousScannerState state,
    String? replaceId,
    int? dominantLen,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final hasBrand = state.brand.trim().isNotEmpty;
    final spec = _specLabel(state);

    // 1. Exact prefix overlap against an already staged serial (catches truncated duplicates).
    final collision = _findPrefixCollision(
      raw: trimmed,
      stagingItems: state.stagingItems,
      checkLongerMatches: hasBrand,
      excludeId: replaceId,
    );
    if (collision != null) {
      final isShorter = trimmed.length < collision.length;
      return _SingleSerialIssue(
        kind: FormatWarningKind.prefixCollision,
        reason: isShorter
            ? 'This serial looks like a cut-off copy of an earlier scan in this batch.'
            : 'An earlier scan in this batch looks like a cut-off copy of this serial.',
        scannedLabel: '$trimmed (${_lengthText(trimmed.length)})',
        expectedLabel: '$collision (${_lengthText(collision.length)})',
        shortBadge: 'Prefix match',
      );
    }

    if (!hasBrand) return null;

    // 2. Verified brand/capacity pattern check.
    final rule = _ruleFor(
      productType: state.productType,
      brand: state.brand,
      dcrType: state.dcrType,
      wattageOrCap: state.wattageOrCap,
    );
    if (rule != null && !rule.pattern.hasMatch(trimmed)) {
      final isShorter = trimmed.length < rule.expectedLength;
      return _SingleSerialIssue(
        kind: FormatWarningKind.patternMismatch,
        reason: isShorter
            ? 'This scan may be cropped for $spec. Rescan the full barcode or keep it anyway.'
            : 'This scan does not match the usual $spec format. Check the label before keeping it.',
        scannedLabel: _lengthText(trimmed.length),
        expectedLabel: rule.expectedDescription,
        shortBadge: 'Check format',
      );
    }

    // 3. Batch length consistency check (protects low-sample or newly added brands/wattages).
    if (rule == null && dominantLen != null && trimmed.length != dominantLen) {
      final isShorter = trimmed.length < dominantLen;
      return _SingleSerialIssue(
        kind: FormatWarningKind.batchLengthMismatch,
        reason: isShorter
            ? 'This serial is shorter than the other $spec scans in this batch.'
            : 'This serial is longer than the other $spec scans in this batch.',
        scannedLabel: _lengthText(trimmed.length),
        expectedLabel: '${_lengthText(dominantLen)} in current batch',
        shortBadge: 'Length differs',
      );
    }

    return null;
  }

  /// Checks inward serial(s) before staging. Returns `null` when all serials
  /// look valid or when scanning in outward mode.
  static SerialFormatWarning? validateInward({
    required String rawCode,
    required List<String> lines,
    required ContinuousScannerState state,
    required String Function(String raw) normalizeSerial,
    String? replaceId,
  }) {
    if (state.scanMode != ScanMode.inward || lines.isEmpty) return null;

    final dominantLen = _dominantBatchLength(
      stagingItems: state.stagingItems,
      productType: state.productType,
      brand: state.brand,
      wattageOrCap: state.wattageOrCap,
      excludeId: replaceId,
    );

    final flagged = <String>[];
    final warningsByNorm = <String, String>{};
    _SingleSerialIssue? firstIssue;

    for (final line in lines) {
      final norm = normalizeSerial(line);
      if (norm.isEmpty) continue;
      final normKey = SupabaseService.canonicalSerialKey(norm);
      final alreadyInTray = state.stagingItems.any((i) =>
          i['id'] != replaceId &&
          SupabaseService.canonicalSerialKey(
                i['serialNormalized'] as String? ?? '',
              ) ==
              normKey);
      if (alreadyInTray) continue;

      final issue = _inspectSingle(
        raw: line,
        state: state,
        replaceId: replaceId,
        dominantLen: dominantLen,
      );
      if (issue != null) {
        flagged.add(line);
        warningsByNorm[norm] = issue.shortBadge;
        firstIssue ??= issue;
      }
    }

    if (flagged.isEmpty || firstIssue == null) return null;

    final isMulti = flagged.length > 1;
    final title =
        isMulti ? 'Check ${flagged.length} barcodes' : 'Check barcode';
    final reason = isMulti
        ? '${flagged.length} scans in this QR code do not match the expected format for ${_specLabel(state)}.'
        : firstIssue.reason;

    return SerialFormatWarning(
      rawCode: rawCode,
      replaceId: replaceId,
      flaggedSerials: flagged,
      kind: firstIssue.kind,
      title: title,
      reason: reason,
      scannedLabel: firstIssue.scannedLabel,
      expectedLabel: firstIssue.expectedLabel,
      shortBadge: firstIssue.shortBadge,
      warningsByNorm: warningsByNorm,
    );
  }
}
