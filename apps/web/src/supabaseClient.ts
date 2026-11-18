import { createClient, SupabaseClient } from '@supabase/supabase-js';
import { localDb, InventoryStockItem, PartyRecord, DispatchSessionRecord, DispatchItemRecord } from './db';
import { normalizeSerial, ItemType, DcrType } from './shared';

// Environment variables or fallback local mode
const SUPABASE_URL = (import.meta as any).env?.VITE_SUPABASE_URL || '';
const SUPABASE_ANON_KEY = (import.meta as any).env?.VITE_SUPABASE_ANON_KEY || '';

export const isSupabaseConfigured = Boolean(SUPABASE_URL && SUPABASE_ANON_KEY);

export const supabase: SupabaseClient | null = isSupabaseConfigured
  ? createClient(SUPABASE_URL, SUPABASE_ANON_KEY)
  : null;

/**
 * 1. Live Serial Status Check (Instant verification while scanning)
 */
export async function checkSerialStatus(rawSerial: string): Promise<{
  status: 'AVAILABLE' | 'DISPATCHED' | 'QUARANTINED' | 'NOT_FOUND';
  item?: InventoryStockItem;
}> {
  const norm = normalizeSerial(rawSerial);
  if (!norm) return { status: 'NOT_FOUND' };

  // Check 1: Live Supabase if connected
  if (supabase) {
    try {
      const { data, error } = await supabase
        .from('inventory_stock')
        .select('*')
        .eq('serial_normalized', norm)
        .maybeSingle();

      if (!error && data) {
        const item: InventoryStockItem = {
          id: data.serial_normalized,
          serialRaw: data.serial_raw || norm,
          serialNormalized: data.serial_normalized,
          itemType: data.item_type || 'PANEL',
          brandName: data.brand || 'Sunvine Solar',
          wattageOrCapacity: data.wattage_or_capacity || '550W',
          wattageWp: data.wattage_wp || 550,
          dcrType: data.dcr_type || 'DCR',
          status: data.status || 'AVAILABLE',
          inwardDate: data.inward_date || new Date().toISOString().split('T')[0],
          inwardSupplier: data.inward_supplier,
          inwardChallan: data.inward_challan,
          outwardDate: data.outward_date,
          outwardParty: data.outward_party,
          outwardChallan: data.outward_challan,
          outwardVehicle: data.outward_vehicle,
          syncedToCloud: true,
          updatedAt: data.updated_at || new Date().toISOString()
        };
        // Update local cache
        await localDb.inventoryStock.put(item);
        return { status: item.status, item };
      }
    } catch (e) {
      console.warn('Supabase online check failed, using local cache', e);
    }
  }

  // Check 2: Local Dexie Cache (Offline Shield)
  const cached = await localDb.inventoryStock.get(norm);
  if (cached) {
    return { status: cached.status, item: cached };
  }

  return { status: 'NOT_FOUND' };
}

/**
 * 2. Inward Sub-Batch Commit (Saves directly to Supabase + local cache)
 */
export async function commitInwardBatch(items: {
  rawSerial: string;
  itemType: ItemType;
  brandName: string;
  wattageOrCapacity: string;
  wattageWp: number;
  dcrType: DcrType;
  supplierName: string;
  challanNo?: string;
}[]): Promise<{ count: number; addedSerials: string[] }> {
  const today = new Date().toISOString().split('T')[0];
  const now = new Date().toISOString();
  const addedSerials: string[] = [];

  const stockRecords: InventoryStockItem[] = items.map(item => {
    const norm = normalizeSerial(item.rawSerial);
    addedSerials.push(norm);
    return {
      id: norm,
      serialRaw: item.rawSerial.trim(),
      serialNormalized: norm,
      itemType: item.itemType,
      brandName: item.brandName,
      wattageOrCapacity: item.wattageOrCapacity,
      wattageWp: item.wattageWp,
      dcrType: item.dcrType,
      status: 'AVAILABLE',
      inwardDate: today,
      inwardSupplier: item.supplierName,
      inwardChallan: item.challanNo,
      syncedToCloud: Boolean(supabase),
      updatedAt: now
    };
  });

  // 1. Write to local Dexie immediately
  await localDb.inventoryStock.bulkPut(stockRecords);

  // 2. Sync to Supabase in background if connected
  if (supabase) {
    try {
      const payload = stockRecords.map(r => ({
        serial_raw: r.serialRaw,
        serial_normalized: r.serialNormalized,
        item_type: r.itemType,
        brand: r.brandName,
        wattage_or_capacity: r.wattageOrCapacity,
        wattage_wp: r.wattageWp,
        dcr_type: r.dcrType,
        status: 'AVAILABLE',
        inward_date: r.inwardDate,
        inward_supplier: r.inwardSupplier,
        inward_challan: r.inwardChallan,
        updated_at: now
      }));
      await supabase.from('inventory_stock').upsert(payload, { onConflict: 'serial_normalized' });
    } catch (e) {
      console.warn('Failed to sync inward batch to Supabase', e);
    }
  }

  return { count: stockRecords.length, addedSerials };
}

/**
 * 3. Outward Dispatch Batch Commit
 */
export async function commitOutwardDispatch(params: {
  partyName: string;
  challanNo?: string;
  vehicleNo?: string;
  items: {
    rawSerial: string;
    itemType: ItemType;
    brandName: string;
    wattageOrCapacity: string;
    dcrType: DcrType;
  }[];
}): Promise<{ session: DispatchSessionRecord; count: number }> {
  const today = new Date().toISOString().split('T')[0];
  const now = new Date().toISOString();
  const sessionId = 'DS-' + Date.now().toString().slice(-6);

  let totalPanels = 0;
  let totalInverters = 0;

  const dispatchItems: DispatchItemRecord[] = [];
  const updatedStockItems: InventoryStockItem[] = [];

  for (const item of params.items) {
    const norm = normalizeSerial(item.rawSerial);
    if (item.itemType === 'PANEL') totalPanels++;
    else totalInverters++;

    dispatchItems.push({
      id: `${sessionId}-${norm}`,
      sessionId: sessionId,
      serialNormalized: norm,
      serialRaw: item.rawSerial.trim(),
      itemType: item.itemType,
      brandName: item.brandName,
      wattageOrCapacity: item.wattageOrCapacity,
      dcrType: item.dcrType,
      scannedAt: now
    });

    // Mark as DISPATCHED in local stock
    const existing = await localDb.inventoryStock.get(norm);
    updatedStockItems.push({
      id: norm,
      serialRaw: item.rawSerial.trim(),
      serialNormalized: norm,
      itemType: item.itemType,
      brandName: item.brandName,
      wattageOrCapacity: item.wattageOrCapacity,
      wattageWp: existing?.wattageWp || 550,
      dcrType: item.dcrType,
      status: 'DISPATCHED',
      inwardDate: existing?.inwardDate || today,
      inwardSupplier: existing?.inwardSupplier,
      outwardDate: today,
      outwardParty: params.partyName,
      outwardChallan: params.challanNo,
      outwardVehicle: params.vehicleNo,
      syncedToCloud: Boolean(supabase),
      updatedAt: now
    });
  }

  const sessionRecord: DispatchSessionRecord = {
    id: sessionId,
    partyName: params.partyName,
    dispatchDate: today,
    totalPanels,
    totalInverters,
    challanNo: params.challanNo,
    vehicleNo: params.vehicleNo,
    createdAt: now
  };

  // 1. Commit to Dexie
  await localDb.dispatchSessions.put(sessionRecord);
  await localDb.dispatchItems.bulkPut(dispatchItems);
  await localDb.inventoryStock.bulkPut(updatedStockItems);

  // 2. Sync to Supabase if connected
  if (supabase) {
    try {
      // Upsert dispatch session
      await supabase.from('dispatch_sessions').insert([{
        id: sessionRecord.id,
        party_name: sessionRecord.partyName,
        dispatch_date: sessionRecord.dispatchDate,
        total_panels: sessionRecord.totalPanels,
        total_inverters: sessionRecord.totalInverters,
        challan_no: sessionRecord.challanNo,
        vehicle_no: sessionRecord.vehicleNo,
        created_at: sessionRecord.createdAt
      }]);

      // Update inventory stock status to DISPATCHED
      const stockPayload = updatedStockItems.map(r => ({
        serial_normalized: r.serialNormalized,
        status: 'DISPATCHED',
        outward_date: r.outwardDate,
        outward_party: r.outwardParty,
        outward_challan: r.outwardChallan,
        outward_vehicle: r.outwardVehicle,
        updated_at: now
      }));
      await supabase.from('inventory_stock').upsert(stockPayload, { onConflict: 'serial_normalized' });
    } catch (e) {
      console.warn('Failed to sync outward to Supabase', e);
    }
  }

  return { session: sessionRecord, count: params.items.length };
}

/**
 * 4. Check for Existing Dispatches of Same Party on Same Date (for Smart Merge)
 */
export async function getExistingDispatchesForPartyToday(partyName: string, dateStr: string): Promise<DispatchSessionRecord[]> {
  const normalizedTarget = partyName.trim().toLowerCase();
  const allSessions = await localDb.dispatchSessions.where('dispatchDate').equals(dateStr).toArray();
  return allSessions.filter(s => s.partyName.trim().toLowerCase() === normalizedTarget);
}

/**
 * 5. Fetch Full Dispatch Items for Merged Sheet Generation
 */
export async function getDispatchItemsForSessions(sessionIds: string[]): Promise<DispatchItemRecord[]> {
  const items: DispatchItemRecord[] = [];
  for (const sid of sessionIds) {
    const list = await localDb.dispatchItems.where('sessionId').equals(sid).toArray();
    items.push(...list);
  }
  return items;
}

/**
 * 6. Live Stock Summary Statistics for Dashboard
 */
export async function getLiveStockSummary() {
  const stock = await localDb.inventoryStock.toArray();

  let totalPanels = 0;
  let totalInverters = 0;
  let availablePanels = 0;
  let availableInverters = 0;
  let dispatchedPanels = 0;
  let dispatchedInverters = 0;

  const brandStats: Record<string, {
    panels: Record<string, number>;
    inverters: Record<string, number>;
    dcrCount: number;
    nonDcrCount: number;
    availableCount: number;
    dispatchedCount: number;
  }> = {};

  for (const item of stock) {
    const isPanel = item.itemType === 'PANEL';
    const isAvail = item.status === 'AVAILABLE';

    if (isPanel) {
      totalPanels++;
      if (isAvail) availablePanels++;
      else dispatchedPanels++;
    } else {
      totalInverters++;
      if (isAvail) availableInverters++;
      else dispatchedInverters++;
    }

    const b = item.brandName || 'Sunvine Solar';
    if (!brandStats[b]) {
      brandStats[b] = {
        panels: {},
        inverters: {},
        dcrCount: 0,
        nonDcrCount: 0,
        availableCount: 0,
        dispatchedCount: 0
      };
    }

    if (isAvail) {
      brandStats[b].availableCount++;
      if (isPanel) {
        const w = item.wattageOrCapacity || '550W';
        brandStats[b].panels[w] = (brandStats[b].panels[w] || 0) + 1;
        if (item.dcrType === 'DCR') brandStats[b].dcrCount++;
        else brandStats[b].nonDcrCount++;
      } else {
        const cap = item.wattageOrCapacity || '5kW';
        brandStats[b].inverters[cap] = (brandStats[b].inverters[cap] || 0) + 1;
      }
    } else {
      brandStats[b].dispatchedCount++;
    }
  }

  return {
    totalPanels,
    totalInverters,
    availablePanels,
    availableInverters,
    dispatchedPanels,
    dispatchedInverters,
    brandStats
  };
}

/**
 * 7. Party Management (Search, List & Inline Add)
 */
export async function getPartiesList(type?: 'CUSTOMER' | 'SUPPLIER'): Promise<PartyRecord[]> {
  if (type) {
    return await localDb.parties.where('partyType').equals(type).toArray();
  }
  return await localDb.parties.toArray();
}

export async function addPartyQuick(name: string, partyType: 'CUSTOMER' | 'SUPPLIER', phone?: string, city?: string): Promise<PartyRecord> {
  const newParty: PartyRecord = {
    id: 'p-' + Date.now().toString().slice(-6),
    name: name.trim(),
    partyType,
    phone: phone?.trim(),
    city: city?.trim(),
    createdAt: new Date().toISOString()
  };
  await localDb.parties.put(newParty);

  if (supabase) {
    try {
      await supabase.from('parties').insert([{
        id: newParty.id,
        name: newParty.name,
        party_type: newParty.partyType,
        phone: newParty.phone,
        city: newParty.city,
        created_at: newParty.createdAt
      }]);
    } catch (e) {
      console.warn('Failed to sync new party to Supabase', e);
    }
  }

  return newParty;
}
