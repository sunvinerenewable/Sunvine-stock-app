import Dexie, { type Table } from 'dexie';
import { SyncStatus, ItemType, DcrType, SourceChannel } from '@sunvine/shared';

export interface LocalScanRecord {
  clientEventId: string;
  rawSerial: string;
  normalizedSerial: string;
  itemType: ItemType;
  brandId: string;
  brandName: string;
  panelModelId: string;
  capacity: string;
  wattageWp: number;
  dcrType: DcrType;
  warehouseId: string;
  warehouseName: string;
  transactionType: 'INWARD' | 'OUTWARD' | 'RETURN';
  partyId?: string;
  partyName?: string;
  referenceNo?: string;
  timestamp: string;
  syncStatus: SyncStatus;
  sourceChannel: SourceChannel;
  palletBatchId?: string;
  errorCode?: string;
  errorMessage?: string;
  retryCount: number;
}

export class SunvineLocalDatabase extends Dexie {
  scans!: Table<LocalScanRecord, string>;

  constructor() {
    super('SunvineScannerDB');
    this.version(2).stores({
      scans: 'clientEventId, normalizedSerial, itemType, brandName, dcrType, transactionType, syncStatus, timestamp, palletBatchId',
    });
  }
}

export const localDb = new SunvineLocalDatabase();
