import { z } from 'zod';

export const USER_ROLES = ['ADMIN', 'OPERATOR', 'VIEWER', 'INSPECTOR'] as const;
export type UserRole = (typeof USER_ROLES)[number];

export const SERIAL_STATUSES = ['AVAILABLE', 'DISPATCHED', 'QUARANTINED', 'DAMAGED'] as const;
export type SerialStatus = (typeof SERIAL_STATUSES)[number];

export const TRANSACTION_TYPES = ['INWARD', 'OUTWARD', 'RETURN', 'TRANSFER', 'ADJUSTMENT'] as const;
export type TransactionType = (typeof TRANSACTION_TYPES)[number];

export const TRANSACTION_STATUSES = ['DRAFT', 'PENDING_SYNC', 'POSTED', 'REJECTED', 'CANCELLED'] as const;
export type TransactionStatus = (typeof TRANSACTION_STATUSES)[number];

export const SOURCE_CHANNELS = ['SCANNER', 'EXCEL_ACTION', 'MANUAL'] as const;
export type SourceChannel = (typeof SOURCE_CHANNELS)[number];

export const SYNC_STATUSES = ['LOCAL_SAVED', 'CLOUD_CONFIRMED', 'EXCEL_UPDATED', 'PENDING', 'REJECTED', 'CONFLICT'] as const;
export type SyncStatus = (typeof SYNC_STATUSES)[number];

export const EXCEL_ACTION_TYPES = ['INWARD', 'OUTWARD', 'RETURN'] as const;
export type ExcelActionType = (typeof EXCEL_ACTION_TYPES)[number];

export const EXCEL_ACTION_STATUSES = ['PENDING', 'PROCESSED', 'REJECTED'] as const;
export type ExcelActionStatus = (typeof EXCEL_ACTION_STATUSES)[number];

// Standard Error Codes
export const ERROR_CODES = {
  DUPLICATE_SERIAL: 'DUPLICATE_SERIAL',
  STOCK_UNAVAILABLE: 'STOCK_UNAVAILABLE',
  OFFLINE_PROVISIONAL: 'OFFLINE_PROVISIONAL',
  EXCEL_CONFLICT: 'EXCEL_CONFLICT',
  AUTH_EXPIRED: 'AUTH_EXPIRED',
  INVALID_SCAN: 'INVALID_SCAN',
  RETRYABLE_SYNC_FAILURE: 'RETRYABLE_SYNC_FAILURE',
  SERIAL_NOT_FOUND: 'SERIAL_NOT_FOUND',
  INVALID_WAREHOUSE: 'INVALID_WAREHOUSE',
  INVALID_BRAND_MODEL: 'INVALID_BRAND_MODEL',
  UNAUTHORIZED: 'UNAUTHORIZED',
  VALIDATION_ERROR: 'VALIDATION_ERROR',
} as const;

export type ErrorCode = (typeof ERROR_CODES)[keyof typeof ERROR_CODES];

// Normalization function per Master Plan:
// "Capture keyboard input into dedicated scan field; Enter ends a scan; ignore empty Enter;
// normalize only safe whitespace and line endings. Do not strip leading zeroes or arbitrarily change case unless a confirmed brand-specific rule allows it.
// Preserve raw input for audit and normalized comparison value."
export function normalizeSerial(raw: string): string {
  if (!raw) return '';
  // Strip null bytes, carriage returns, newlines, and trailing/leading spaces while preserving exact case and leading zeros
  return raw.replace(/[\r\n\x00-\x1F\x7F]/g, '').trim();
}

// Formula Injection Sanitization per Master Plan Section 7:
// "Treat spreadsheet cells as untrusted; prevent formula injection in exported user-controlled text
// (including values beginning `=`, `+`, `-`, `@`), and never execute macros."
export function sanitizeForExcel(value: string | null | undefined): string {
  if (value === null || value === undefined) return '';
  const str = String(value);
  if (/^[=+\-@\t\r]/.test(str)) {
    return `'${str}`;
  }
  return str;
}

// Validation schemas
export const OrganizationSchema = z.object({
  id: z.string().uuid(),
  name: z.string().min(1),
  code: z.string().min(1),
  createdAt: z.string().datetime(),
  updatedAt: z.string().datetime(),
});

export const BrandSchema = z.object({
  id: z.string().uuid(),
  organizationId: z.string().uuid(),
  name: z.string().min(1),
  active: z.boolean().default(true),
});

export const PanelModelSchema = z.object({
  id: z.string().uuid(),
  organizationId: z.string().uuid(),
  brandId: z.string().uuid(),
  modelCode: z.string().min(1),
  wattageWp: z.number().int().positive(),
  active: z.boolean().default(true),
});

export const WarehouseSchema = z.object({
  id: z.string().uuid(),
  organizationId: z.string().uuid(),
  code: z.string().min(1),
  name: z.string().min(1),
  active: z.boolean().default(true),
});

export const PartySchema = z.object({
  id: z.string().uuid(),
  organizationId: z.string().uuid(),
  name: z.string().min(1),
  partyType: z.enum(['SUPPLIER', 'DEALER', 'CUSTOMER']),
  active: z.boolean().default(true),
});

export const ScanBatchContextSchema = z.object({
  brandId: z.string().uuid(),
  panelModelId: z.string().uuid(),
  wattageWp: z.number().int().positive(),
  warehouseId: z.string().uuid(),
  supplierOrPartyId: z.string().uuid().optional(),
  referenceNo: z.string().optional(),
  date: z.string().optional(),
});

export const ScanItemSchema = z.object({
  clientEventId: z.string().uuid(),
  rawSerial: z.string().min(1),
  normalizedSerial: z.string().min(1),
  brandId: z.string().uuid(),
  panelModelId: z.string().uuid(),
  wattageWp: z.number().int().positive(),
  warehouseId: z.string().uuid(),
  timestamp: z.string().datetime(),
  overrideNote: z.string().optional(),
});

export const ScanEventBatchRequestSchema = z.object({
  organizationId: z.string().uuid(),
  deviceId: z.string(),
  operatorId: z.string().uuid(),
  transactionType: z.enum(['INWARD', 'OUTWARD', 'RETURN']),
  partyId: z.string().uuid().optional(),
  referenceNo: z.string().optional(),
  items: z.array(ScanItemSchema),
});

export const ScanEventResultSchema = z.object({
  clientEventId: z.string().uuid(),
  rawSerial: z.string(),
  normalizedSerial: z.string(),
  status: z.enum(['ACCEPTED', 'PROVISIONAL', 'DUPLICATE', 'CONFLICT', 'REJECTED']),
  errorCode: z.string().optional(),
  errorMessage: z.string().optional(),
  serialId: z.string().uuid().optional(),
});

export const ScanBatchResponseSchema = z.object({
  batchId: z.string().uuid(),
  total: z.number(),
  acceptedCount: z.number(),
  provisionalCount: z.number(),
  duplicateCount: z.number(),
  conflictCount: z.number(),
  rejectedCount: z.number(),
  results: z.array(ScanEventResultSchema),
});

export type Organization = z.infer<typeof OrganizationSchema>;
export type Brand = z.infer<typeof BrandSchema>;
export type PanelModel = z.infer<typeof PanelModelSchema>;
export type Warehouse = z.infer<typeof WarehouseSchema>;
export type Party = z.infer<typeof PartySchema>;
export type ScanBatchContext = z.infer<typeof ScanBatchContextSchema>;
export type ScanItem = z.infer<typeof ScanItemSchema>;
export type ScanEventBatchRequest = z.infer<typeof ScanEventBatchRequestSchema>;
export type ScanEventResult = z.infer<typeof ScanEventResultSchema>;
export type ScanBatchResponse = z.infer<typeof ScanBatchResponseSchema>;
