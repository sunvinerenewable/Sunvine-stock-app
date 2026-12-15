import 'package:equatable/equatable.dart';

class StockAuditLogModel extends Equatable {
  final String id;
  final String action;
  final String? batchId;
  final String? stockId;
  final String? serialRaw;
  final int affectedCount;
  final int skippedDispatchedCount;
  final Map<String, dynamic>? oldValues;
  final Map<String, dynamic>? newValues;
  final String? reason;
  final String? actorEmail;
  final DateTime? createdAt;

  const StockAuditLogModel({
    required this.id,
    required this.action,
    this.batchId,
    this.stockId,
    this.serialRaw,
    required this.affectedCount,
    required this.skippedDispatchedCount,
    this.oldValues,
    this.newValues,
    this.reason,
    this.actorEmail,
    this.createdAt,
  });

  factory StockAuditLogModel.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? asMap(Object? raw) =>
        raw is Map ? Map<String, dynamic>.from(raw) : null;

    return StockAuditLogModel(
      id: json['id'] as String? ?? '',
      action: json['action'] as String? ?? '',
      batchId: json['batch_id'] as String?,
      stockId: json['stock_id'] as String?,
      serialRaw: json['serial_raw'] as String?,
      affectedCount: (json['affected_count'] as num?)?.toInt() ?? 0,
      skippedDispatchedCount:
          (json['skipped_dispatched_count'] as num?)?.toInt() ?? 0,
      oldValues: asMap(json['old_values']),
      newValues: asMap(json['new_values']),
      reason: json['reason'] as String?,
      actorEmail: json['actor_email'] as String?,
      createdAt: json['created_at'] is String
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
    );
  }

  @override
  List<Object?> get props => [
        id,
        action,
        batchId,
        stockId,
        serialRaw,
        affectedCount,
        skippedDispatchedCount,
        oldValues,
        newValues,
        reason,
        actorEmail,
        createdAt,
      ];
}
