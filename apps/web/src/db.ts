import Dexie, { type Table } from 'dexie';
import { SyncStatus, ItemType, DcrType, SourceChannel } from './shared';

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

export interface InventoryStockItem {
  id: string; // serial_normalized or uuid
  serialRaw: string;
  serialNormalized: string;
  itemType: ItemType; // 'PANEL' | 'INVERTER'
  brandName: string;
  wattageOrCapacity: string; // e.g. "550W" or "5kW"
  wattageWp: number;
  dcrType: DcrType; // 'DCR' | 'NON_DCR'
  status: 'AVAILABLE' | 'DISPATCHED' | 'QUARANTINED' | 'DAMAGED';
  inwardDate: string;
  inwardSupplier?: string;
  inwardChallan?: string;
  outwardDate?: string;
  outwardParty?: string;
  outwardChallan?: string;
  outwardVehicle?: string;
  syncedToCloud: boolean;
  updatedAt: string;
}

export interface PartyRecord {
  id: string;
  name: string;
  phone?: string;
  city?: string;
  partyType: 'CUSTOMER' | 'SUPPLIER';
  createdAt: string;
}

export interface DispatchSessionRecord {
  id: string; // e.g. "DS-20261118-001"
  partyName: string;
  dispatchDate: string; // YYYY-MM-DD
  totalPanels: number;
  totalInverters: number;
  challanNo?: string;
  vehicleNo?: string;
  notes?: string;
  createdAt: string;
}

export interface DispatchItemRecord {
  id: string;
  sessionId: string;
  serialNormalized: string;
  serialRaw: string;
  itemType: ItemType;
  brandName: string;
  wattageOrCapacity: string;
  dcrType: DcrType;
  scannedAt: string;
}

export class SunvineLocalDatabase extends Dexie {
  scans!: Table<LocalScanRecord, string>;
  inventoryStock!: Table<InventoryStockItem, string>;
  parties!: Table<PartyRecord, string>;
  dispatchSessions!: Table<DispatchSessionRecord, string>;
  dispatchItems!: Table<DispatchItemRecord, string>;

  constructor() {
    super('SunvineScannerDB');
    this.version(3).stores({
      scans: 'clientEventId, normalizedSerial, itemType, brandName, dcrType, transactionType, syncStatus, timestamp, palletBatchId',
      inventoryStock: 'serialNormalized, serialRaw, itemType, brandName, dcrType, status, inwardDate, outwardDate, outwardParty',
      parties: 'id, name, partyType',
      dispatchSessions: 'id, partyName, dispatchDate, createdAt',
      dispatchItems: 'id, sessionId, serialNormalized, itemType, brandName'
    });
  }
}

export const localDb = new SunvineLocalDatabase();

// Seed initial parties and suppliers if not exists
export async function seedInitialDataIfNeeded() {
  const partyCount = await localDb.parties.count();
  if (partyCount === 0) {
    const initialParties: PartyRecord[] = [
      { id: 'p1', name: 'Ramesh Solar Energy', phone: '+91 98250 11223', city: 'Surat', partyType: 'CUSTOMER', createdAt: new Date().toISOString() },
      { id: 'p2', name: 'Gujarat Green Power Ltd', phone: '+91 98251 22334', city: 'Ahmedabad', partyType: 'CUSTOMER', createdAt: new Date().toISOString() },
      { id: 'p3', name: 'Saurashtra Sun Infra', phone: '+91 98252 33445', city: 'Rajkot', partyType: 'CUSTOMER', createdAt: new Date().toISOString() },
      { id: 'p4', name: 'Surat Solar Solutions', phone: '+91 98253 44556', city: 'Surat', partyType: 'CUSTOMER', createdAt: new Date().toISOString() },
      { id: 'p5', name: 'Shreeji Renewable Energy', phone: '+91 98254 55667', city: 'Vadodara', partyType: 'CUSTOMER', createdAt: new Date().toISOString() },
      { id: 'p6', name: 'Patel Solar Traders', phone: '+91 98255 66778', city: 'Mehsana', partyType: 'CUSTOMER', createdAt: new Date().toISOString() },
      { id: 'p7', name: 'Maruti Solar EPC', phone: '+91 98256 77889', city: 'Bhavnagar', partyType: 'CUSTOMER', createdAt: new Date().toISOString() },
      // Suppliers
      { id: 's1', name: 'Waaree Energies Ltd', phone: '+91 22 6644 4444', city: 'Mumbai', partyType: 'SUPPLIER', createdAt: new Date().toISOString() },
      { id: 's2', name: 'Adani Solar (Mundra)', phone: '+91 79 2656 5555', city: 'Mundra', partyType: 'SUPPLIER', createdAt: new Date().toISOString() },
      { id: 's3', name: 'Sunvine Solar Factory', phone: '+91 261 245 6789', city: 'Surat', partyType: 'SUPPLIER', createdAt: new Date().toISOString() },
      { id: 's4', name: 'Goldi Solar Pvt Ltd', phone: '+91 261 710 5555', city: 'Pipodara', partyType: 'SUPPLIER', createdAt: new Date().toISOString() },
      { id: 's5', name: 'Vikram Solar Ltd', phone: '+91 33 2230 7299', city: 'Kolkata', partyType: 'SUPPLIER', createdAt: new Date().toISOString() },
      { id: 's6', name: 'Growatt New Energy', phone: '+91 124 400 8888', city: 'Gurugram', partyType: 'SUPPLIER', createdAt: new Date().toISOString() },
      { id: 's7', name: 'Deye Inverter Technology', phone: '+91 11 4100 9999', city: 'New Delhi', partyType: 'SUPPLIER', createdAt: new Date().toISOString() }
    ];
    await localDb.parties.bulkAdd(initialParties);
  }
}
