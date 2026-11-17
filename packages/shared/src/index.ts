import { z } from 'zod';

export const USER_ROLES = ['ADMIN', 'OPERATOR', 'VIEWER', 'INSPECTOR'] as const;
export type UserRole = (typeof USER_ROLES)[number];

export const SERIAL_STATUSES = ['AVAILABLE', 'DISPATCHED', 'QUARANTINED', 'DAMAGED'] as const;
export type SerialStatus = (typeof SERIAL_STATUSES)[number];

export const TRANSACTION_TYPES = ['INWARD', 'OUTWARD', 'RETURN', 'TRANSFER', 'ADJUSTMENT'] as const;
export type TransactionType = (typeof TRANSACTION_TYPES)[number];

export const TRANSACTION_STATUSES = ['DRAFT', 'PENDING_SYNC', 'POSTED', 'REJECTED', 'CANCELLED'] as const;
export type TransactionStatus = (typeof TRANSACTION_STATUSES)[number];

export const SOURCE_CHANNELS = ['SCANNER', 'CAMERA_SCAN', 'EXCEL_ACTION', 'MANUAL'] as const;
export type SourceChannel = (typeof SOURCE_CHANNELS)[number];

export const SYNC_STATUSES = ['LOCAL_SAVED', 'CLOUD_CONFIRMED', 'EXCEL_UPDATED', 'PENDING', 'REJECTED', 'CONFLICT'] as const;
export type SyncStatus = (typeof SYNC_STATUSES)[number];

export const ITEM_TYPES = ['SOLAR_PANEL', 'INVERTER'] as const;
export type ItemType = (typeof ITEM_TYPES)[number];

export const DCR_TYPES = ['DCR', 'NON_DCR'] as const;
export type DcrType = (typeof DCR_TYPES)[number];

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

// Normalization function:
// Strip non-printable control chars, trim, preserve exact case and leading zeros
export function normalizeSerial(raw: string): string {
  if (!raw) return '';
  return raw.replace(/[\r\n\x00-\x1F\x7F]/g, '').trim();
}

// Multi-Serial / Pallet QR Splitting Engine:
// Automatically detects and parses multiple serials separated by newlines, commas, semicolons, tabs, or pipes
export function splitPalletSerials(rawPayload: string): string[] {
  if (!rawPayload || !rawPayload.trim()) return [];

  // Split on newlines, carriage returns, commas, semicolons, tabs, and pipes
  const rawParts = rawPayload.split(/[\r\n,;\t|]+/);
  const result: string[] = [];
  const seen = new Set<string>();

  for (let part of rawParts) {
    let clean = normalizeSerial(part);
    if (!clean) continue;

    // Filter out obvious metadata headers or label text often found in pallet QR codes
    if (/^(PALLET|PALLET_NO|QTY|TOTAL|BATCH|MODEL|WATT|COUNT|NO|SR_NO|DATE|INVOICE):/i.test(clean)) {
      continue;
    }

    // Skip short noise strings (less than 3 characters) unless it's a valid ID
    if (clean.length < 3) continue;

    if (!seen.has(clean)) {
      seen.add(clean);
      result.push(clean);
    }
  }

  return result;
}

// Formula Injection Defense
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
  itemType: z.enum(['SOLAR_PANEL', 'INVERTER']).optional(),
  dcrType: z.enum(['DCR', 'NON_DCR']).optional(),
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
