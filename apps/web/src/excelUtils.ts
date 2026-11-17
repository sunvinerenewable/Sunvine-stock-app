import * as XLSX from 'xlsx';
import { LocalScanRecord } from './db';

export function exportScansToExcel(scans: LocalScanRecord[], customFilename?: string) {
  if (!scans || scans.length === 0) {
    alert('No scanned records available to export.');
    return;
  }

  const rows = scans.map((s, index) => ({
    'Sr No': index + 1,
    'Pallet ID': s.palletBatchId || '-',
    'Serial Number': s.normalizedSerial,
    'Item Type': s.itemType === 'SOLAR_PANEL' ? 'Solar Panel' : 'Inverter',
    'Brand': s.brandName || 'Sunvine Solar',
    'Capacity / Wattage': s.capacity || `${s.wattageWp}W`,
    'DCR Category': s.dcrType === 'DCR' ? 'DCR' : 'Non-DCR',
    'Transaction Mode': s.transactionType,
    'Status': s.syncStatus === 'CLOUD_CONFIRMED' ? 'Confirmed' : s.syncStatus,
    'Warehouse': s.warehouseName || 'Surat Central Warehouse',
    'Supplier / Party': s.partyName || '-',
    'Reference / Challan': s.referenceNo || '-',
    'Scan Channel': s.sourceChannel || 'SCANNER',
    'Timestamp (IST)': new Date(s.timestamp).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' }),
  }));

  const worksheet = XLSX.utils.json_to_sheet(rows);

  // Set column widths
  worksheet['!cols'] = [
    { wch: 6 },  // Sr No
    { wch: 18 }, // Pallet ID
    { wch: 24 }, // Serial Number
    { wch: 14 }, // Item Type
    { wch: 16 }, // Brand
    { wch: 18 }, // Capacity / Wattage
    { wch: 14 }, // DCR Category
    { wch: 16 }, // Transaction Mode
    { wch: 14 }, // Status
    { wch: 22 }, // Warehouse
    { wch: 24 }, // Supplier / Party
    { wch: 20 }, // Reference
    { wch: 14 }, // Scan Channel
    { wch: 22 }, // Timestamp (IST)
  ];

  const workbook = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(workbook, worksheet, 'Master Stock Scans');

  // Pallet Summary Sheet
  const palletGroups: Record<string, { palletId: string; brand: string; wattage: string; dcr: string; total: number }> = {};
  for (const s of scans) {
    const pid = s.palletBatchId || 'Loose Panels';
    if (!palletGroups[pid]) {
      palletGroups[pid] = {
        palletId: pid,
        brand: s.brandName,
        wattage: s.capacity,
        dcr: s.dcrType === 'DCR' ? 'DCR' : 'Non-DCR',
        total: 0,
      };
    }
    palletGroups[pid].total++;
  }

  const palletRows = Object.values(palletGroups).map((g, i) => ({
    'Sr No': i + 1,
    'Pallet ID': g.palletId,
    'Brand': g.brand,
    'Capacity / Wattage': g.wattage,
    'DCR Category': g.dcr,
    'Total Panels': g.total,
  }));

  const palletSheet = XLSX.utils.json_to_sheet(palletRows);
  palletSheet['!cols'] = [
    { wch: 6 },
    { wch: 20 },
    { wch: 16 },
    { wch: 18 },
    { wch: 14 },
    { wch: 14 },
  ];
  XLSX.utils.book_append_sheet(workbook, palletSheet, 'Pallet Summary');

  const dateStr = new Date().toISOString().slice(0, 10);
  const filename = customFilename || `SUNVINE_STOCK_SCANS_${dateStr}.xlsx`;

  XLSX.writeFile(workbook, filename);
}

export async function parseExcelToScans(file: File): Promise<any[]> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = (e) => {
      try {
        const data = new Uint8Array(e.target?.result as ArrayBuffer);
        const workbook = XLSX.read(data, { type: 'array' });
        const firstSheetName = workbook.SheetNames[0];
        const worksheet = workbook.Sheets[firstSheetName];
        const json = XLSX.utils.sheet_to_json(worksheet);
        resolve(json);
      } catch (err) {
        reject(err);
      }
    };
    reader.onerror = reject;
    reader.readAsArrayBuffer(file);
  });
}
