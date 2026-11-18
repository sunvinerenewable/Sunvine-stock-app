import ExcelJS from 'exceljs';
import { DispatchItemRecord, DispatchSessionRecord } from './db';

export async function generateDispatchExcel(params: {
  partyName: string;
  dispatchDate: string;
  challanNo?: string;
  vehicleNo?: string;
  sessions?: DispatchSessionRecord[];
  items: DispatchItemRecord[];
  isMerged?: boolean;
}): Promise<Blob> {
  const workbook = new ExcelJS.Workbook();
  workbook.creator = 'Sunvine Scanner Bridge';
  workbook.created = new Date();

  const panels = params.items.filter(i => i.itemType === 'PANEL');
  const inverters = params.items.filter(i => i.itemType === 'INVERTER');

  // --- SHEET 1: DISPATCH OVERVIEW & SERIALS ---
  const sheet = workbook.addWorksheet('Dispatch Summary & Serials', {
    views: [{ showGridLines: true }]
  });

  // 1. Company Header
  sheet.addRow(['SUNVINE RENEWABLE ENERGY']);
  sheet.addRow(['Mobile Barcode Scanner Dispatch Challan']);
  sheet.addRow([]);

  // Title styling
  sheet.getCell('A1').font = { name: 'Calibri', size: 16, bold: true, color: { argb: 'FF16803C' } };
  sheet.getCell('A2').font = { name: 'Calibri', size: 11, italic: true, color: { argb: 'FF555555' } };

  // 2. Metadata Table
  sheet.addRow(['Customer / Party Name:', params.partyName, '', 'Dispatch Date:', params.dispatchDate]);
  sheet.addRow(['Challan / Invoice No:', params.challanNo || 'N/A', '', 'Vehicle Number:', params.vehicleNo || 'N/A']);
  sheet.addRow(['Total Panels Dispatched:', panels.length, '', 'Total Inverters Dispatched:', inverters.length]);
  sheet.addRow(['Batch Status:', params.isMerged ? 'MERGED MULTI-BATCH DISPATCH' : 'SINGLE DISPATCH SESSION']);
  sheet.addRow([]);

  for (let r = 4; r <= 7; r++) {
    sheet.getCell(`A${r}`).font = { bold: true };
    sheet.getCell(`D${r}`).font = { bold: true };
  }

  // 3. Serial Number Columns
  const headerRow = sheet.addRow([
    'Sr No.',
    'Serial Number',
    'Item Type',
    'Brand',
    'Wattage / Capacity',
    'DCR Category',
    'Scan Timestamp'
  ]);

  headerRow.eachCell((cell) => {
    cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
    cell.fill = {
      type: 'pattern',
      pattern: 'solid',
      fgColor: { argb: 'FF16803C' }
    };
    cell.alignment = { horizontal: 'center', vertical: 'middle' };
  });

  // Populate items
  params.items.forEach((item, index) => {
    const row = sheet.addRow([
      index + 1,
      item.serialNormalized,
      item.itemType,
      item.brandName,
      item.wattageOrCapacity,
      item.dcrType === 'DCR' ? 'DCR (Subsidy Approved)' : 'Non-DCR (Commercial)',
      new Date(item.scannedAt).toLocaleTimeString()
    ]);

    // Zebra striping
    if (index % 2 === 1) {
      row.eachCell((cell) => {
        cell.fill = {
          type: 'pattern',
          pattern: 'solid',
          fgColor: { argb: 'FFF9FAF9' }
        };
      });
    }
  });

  // Auto-fit columns
  sheet.columns = [
    { key: 'sr', width: 8 },
    { key: 'serial', width: 28 },
    { key: 'type', width: 14 },
    { key: 'brand', width: 20 },
    { key: 'wattage', width: 18 },
    { key: 'dcr', width: 26 },
    { key: 'time', width: 18 }
  ];

  // --- SHEET 2: INVERTERS (If present and merged) ---
  if (inverters.length > 0 && panels.length > 0) {
    const invSheet = workbook.addWorksheet('Inverters Detail', { views: [{ showGridLines: true }] });
    invSheet.addRow(['INVERTERS DISPATCH DETAIL - ' + params.partyName]);
    invSheet.getCell('A1').font = { bold: true, size: 14, color: { argb: 'FF16803C' } };
    invSheet.addRow([]);

    const invHeader = invSheet.addRow(['Sr No.', 'Inverter Serial No', 'Brand', 'Capacity', 'Dispatch Time']);
    invHeader.eachCell(cell => {
      cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF2563EB' } };
    });

    inverters.forEach((inv, idx) => {
      invSheet.addRow([
        idx + 1,
        inv.serialNormalized,
        inv.brandName,
        inv.wattageOrCapacity,
        new Date(inv.scannedAt).toLocaleTimeString()
      ]);
    });

    invSheet.columns = [
      { width: 8 },
      { width: 30 },
      { width: 20 },
      { width: 18 },
      { width: 20 }
    ];
  }

  const buffer = await workbook.xlsx.writeBuffer();
  return new Blob([buffer], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
}

/**
 * 1. Manual File Download trigger
 */
export function triggerFileDownload(blob: Blob, fileName: string) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = fileName;
  document.body.appendChild(a);
  a.click();
  setTimeout(() => {
    document.body.removeChild(a);
    URL.revokeObjectURL(url);
  }, 300);
}

/**
 * 2. 1-Click WhatsApp / Drive / Device Share trigger
 */
export async function triggerFileShare(blob: Blob, fileName: string, textSummary: string): Promise<boolean> {
  const file = new File([blob], fileName, { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });

  // Native Web Share API with File support
  if (navigator.canShare && navigator.canShare({ files: [file] })) {
    try {
      await navigator.share({
        title: 'Sunvine Dispatch Challan: ' + fileName,
        text: textSummary,
        files: [file]
      });
      return true;
    } catch (e: any) {
      if (e.name !== 'AbortError') {
        console.warn('Native share failed, downloading instead', e);
      }
    }
  }

  // Fallback: Download file directly and prompt user
  triggerFileDownload(blob, fileName);
  return false;
}
