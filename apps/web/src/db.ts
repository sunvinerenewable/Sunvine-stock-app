import Dexie, { type Table } from 'dexie';
import { SyncStatus } from '@sunvine/shared';

export interface LocalScanRecord {
  clientEventId: string;
  rawSerial: string;
  normalizedSerial: string;
  brandId: string;
  panelModelId: string;
  wattageWp: number;
  warehouseId: string;
  transactionType: 'INWARD' | 'OUTWARD' | 'RETURN';
  partyId?: string;
  referenceNo?: string;
  timestamp: string;
  syncStatus: SyncStatus;
  errorCode?: string;
  errorMessage?: string;
  retryCount: number;
}

export class SunvineLocalDatabase extends Dexie {
  scans!: Table<LocalScanRecord, string>;

  constructor() {
    super('SunvineScannerDB');
    this.version(1).stores({
      scans: 'clientEventId, normalizedSerial, brandId, transactionType, syncStatus, timestamp',
    });
  }
}

export const localDb = new SunvineLocalDatabase();
