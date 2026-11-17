import React, { useState, useEffect, useRef } from 'react';
import {
  Sun,
  Barcode,
  Camera,
  ArrowDownLeft,
  ArrowUpRight,
  RotateCcw,
  Wifi,
  WifiOff,
  CheckCircle2,
  AlertTriangle,
  XCircle,
  Keyboard,
  LogOut,
  FileSpreadsheet,
  Download,
  Upload,
  Layers,
  Zap,
  Box,
  Copy,
  Check
} from 'lucide-react';
import { api } from './api';
import { localDb, LocalScanRecord } from './db';
import { CameraScannerModal } from './CameraScannerModal';
import { exportScansToExcel, parseExcelToScans } from './excelUtils';
import {
  normalizeSerial,
  splitPalletSerials,
  ItemType,
  DcrType,
  SyncStatus,
  TransactionType
} from '@sunvine/shared';

// Pre-defined master lists for quick selection
const PANEL_BRANDS = ['Sunvine Solar', 'Waaree', 'Goldi Solar', 'Adani Solar', 'Vikram Solar', 'Rayzon Solar'];
const INVERTER_BRANDS = ['Growatt', 'Sungrow', 'Deye', 'Solis', 'Havells', 'Polycab'];

const PANEL_WATTS = ['540W', '550W', '580W', '600W', '660W', '700W'];
const INVERTER_CAPACITIES = ['3kW', '5kW', '8kW', '10kW', '15kW', '20kW', '50kW', '100kW'];

const WAREHOUSES = ['Surat Central Warehouse', 'Ahmedabad Depot', 'Site Transit'];
const PARTIES = ['Sunvine Factory', 'Gujarat Clean Energy Distributors', 'Surat Rooftop Solar Pvt Ltd', 'Reliance Green Projects', 'Direct Customer'];

// Web Audio API feedback
function playFeedback(success: boolean) {
  try {
    const AudioContextClass = window.AudioContext || (window as any).webkitAudioContext;
    if (!AudioContextClass) return;
    const ctx = new AudioContextClass();
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.connect(gain);
    gain.connect(ctx.destination);

    if (success) {
      osc.type = 'sine';
      osc.frequency.setValueAtTime(1800, ctx.currentTime);
      gain.gain.setValueAtTime(0.12, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.01, ctx.currentTime + 0.12);
      osc.start();
      osc.stop(ctx.currentTime + 0.12);
      if (navigator.vibrate) navigator.vibrate(60);
    } else {
      osc.type = 'sawtooth';
      osc.frequency.setValueAtTime(320, ctx.currentTime);
      gain.gain.setValueAtTime(0.25, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.01, ctx.currentTime + 0.35);
      osc.start();
      osc.stop(ctx.currentTime + 0.35);
      if (navigator.vibrate) navigator.vibrate([100, 60, 100]);
    }
  } catch (e) {
    console.warn('Audio not allowed yet', e);
  }
}

export function App() {
  // Pre-Scan Attributes
  const [itemType, setItemType] = useState<ItemType>('SOLAR_PANEL');
  const [brand, setBrand] = useState('Sunvine Solar');
  const [capacity, setCapacity] = useState('550W');
  const [dcrType, setDcrType] = useState<DcrType>('DCR');
  const [warehouse, setWarehouse] = useState(WAREHOUSES[0]);
  const [mode, setMode] = useState<'INWARD' | 'OUTWARD' | 'RETURN'>('INWARD');
  const [party, setParty] = useState(PARTIES[0]);
  const [referenceNo, setReferenceNo] = useState('');

  // Scanner Input State
  const [inputValue, setInputValue] = useState('');
  const [softKeyboard, setSoftKeyboard] = useState(false);
  const [isCameraOpen, setIsCameraOpen] = useState(false);
  const [isOnline, setIsOnline] = useState(navigator.onLine);
  const [scans, setScans] = useState<LocalScanRecord[]>([]);
  const [lastMessage, setLastMessage] = useState<{ text: string; isError: boolean; count?: number } | null>(null);
  const [copiedLink, setCopiedLink] = useState(false);

  const inputRef = useRef<HTMLInputElement>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);

  // Keep scanner focused
  useEffect(() => {
    const keepFocus = () => {
      if (!isCameraOpen && document.activeElement !== inputRef.current && document.activeElement?.tagName !== 'INPUT' && document.activeElement?.tagName !== 'SELECT') {
        inputRef.current?.focus();
      }
    };
    const timer = setInterval(keepFocus, 1200);
    window.addEventListener('click', keepFocus);
    return () => {
      clearInterval(timer);
      window.removeEventListener('click', keepFocus);
    };
  }, [isCameraOpen]);

  // Online / Offline listener
  useEffect(() => {
    const handleOnline = () => { setIsOnline(true); triggerSync(); };
    const handleOffline = () => setIsOnline(false);
    window.addEventListener('online', handleOnline);
    window.addEventListener('offline', handleOffline);
    return () => {
      window.removeEventListener('online', handleOnline);
      window.removeEventListener('offline', handleOffline);
    };
  }, [brand, capacity, warehouse, dcrType]);

  // Load history from IndexedDB on startup
  useEffect(() => {
    localDb.scans.orderBy('timestamp').reverse().limit(100).toArray().then(items => {
      setScans(items);
    });
  }, []);

  // Update default brand & capacity when itemType changes
  const handleItemTypeChange = (type: ItemType) => {
    setItemType(type);
    if (type === 'SOLAR_PANEL') {
      setBrand(PANEL_BRANDS[0]);
      setCapacity('550W');
    } else {
      setBrand(INVERTER_BRANDS[0]);
      setCapacity('5kW');
    }
  };

  // Main Scan Processing Engine: Handles Single Barcode AND Multi-Serial Pallet QR
  const processScannedPayload = async (rawPayload: string, source: 'SCANNER' | 'CAMERA_SCAN') => {
    if (!rawPayload || !rawPayload.trim()) return;

    // Split on newlines, commas, semicolons, tabs, etc.
    const extractedSerials = splitPalletSerials(rawPayload);
    if (extractedSerials.length === 0) {
      playFeedback(false);
      setLastMessage({ text: 'No valid serial numbers detected in scan.', isError: true });
      return;
    }

    const isPallet = extractedSerials.length > 1;
    const palletBatchId = isPallet ? `PALLET-${Date.now().toString().slice(-6)}` : undefined;

    let addedCount = 0;
    let dupCount = 0;
    const newRecords: LocalScanRecord[] = [];

    // Check duplicates against current session
    const seenInSession = new Set(scans.map(s => `${s.brandName}::${s.normalizedSerial}`));

    for (const serial of extractedSerials) {
      const key = `${brand}::${serial}`;
      if (seenInSession.has(key)) {
        dupCount++;
        continue;
      }
      seenInSession.add(key);

      const clientEventId = crypto.randomUUID();
      const wattageVal = parseInt(capacity.replace(/\D/g, ''), 10) || 550;

      const record: LocalScanRecord = {
        clientEventId,
        rawSerial: serial,
        normalizedSerial: serial,
        itemType,
        brandId: '00000000-0000-0000-0000-000000000001',
        brandName: brand,
        panelModelId: '00000000-0000-0000-0000-000000000001',
        capacity,
        wattageWp: wattageVal,
        dcrType,
        warehouseId: '00000000-0000-0000-0000-000000000001',
        warehouseName: warehouse,
        transactionType: mode,
        partyId: undefined,
        partyName: party,
        referenceNo: referenceNo || undefined,
        timestamp: new Date().toISOString(),
        syncStatus: 'LOCAL_SAVED',
        sourceChannel: source,
        palletBatchId,
        retryCount: 0,
      };

      newRecords.push(record);
      addedCount++;
    }

    if (newRecords.length > 0) {
      // 1. Commit to IndexedDB first (Offline Guaranteed)
      await localDb.scans.bulkAdd(newRecords);
      setScans(prev => [...newRecords, ...prev]);
      playFeedback(true);

      if (isPallet) {
        setLastMessage({
          text: `PALLET QR DETECTED: ${addedCount} serials split & saved into individual rows! (${dupCount} duplicates skipped)`,
          isError: false,
          count: addedCount
        });
      } else {
        setLastMessage({
          text: `SAVED: ${newRecords[0].normalizedSerial} (${brand} ${capacity} ${dcrType})`,
          isError: false
        });
      }

      // 2. Background cloud sync if online
      if (isOnline) {
        syncScansToCloud(newRecords);
      }
    } else {
      playFeedback(false);
      setLastMessage({
        text: `ALL ${dupCount} SERIAL(S) WERE DUPLICATES in current session!`,
        isError: true
      });
    }
  };

  const syncScansToCloud = async (records: LocalScanRecord[]) => {
    try {
      const items = records.map(r => ({
        clientEventId: r.clientEventId,
        rawSerial: r.rawSerial,
        normalizedSerial: r.normalizedSerial,
        brandId: r.brandId,
        panelModelId: r.panelModelId,
        wattageWp: r.wattageWp,
        warehouseId: r.warehouseId,
        timestamp: r.timestamp,
        itemType: r.itemType,
        dcrType: r.dcrType,
      }));

      // Call API if server is up
      const res = await api.syncBatch({
        organizationId: '00000000-0000-0000-0000-000000000001',
        deviceId: 'MOBILE-DEVICE-SESSION',
        operatorId: '10000000-0000-0000-0000-000000000002',
        transactionType: mode,
        referenceNo: referenceNo || undefined,
        items,
      });

      // Update sync statuses
      const updated = records.map(r => {
        const found = res.results.find(resItem => resItem.clientEventId === r.clientEventId);
        return {
          ...r,
          syncStatus: (found?.status === 'ACCEPTED' ? 'CLOUD_CONFIRMED' : 'REJECTED') as SyncStatus,
        };
      });

      for (const u of updated) {
        await localDb.scans.update(u.clientEventId, { syncStatus: u.syncStatus });
      }

      setScans(prev =>
        prev.map(s => {
          const u = updated.find(x => x.clientEventId === s.clientEventId);
          return u ? { ...s, syncStatus: u.syncStatus } : s;
        })
      );
    } catch (e) {
      console.warn('Sync delayed, saved locally in IndexedDB', e);
    }
  };

  const triggerSync = async () => {
    const pending = await localDb.scans.where('syncStatus').equals('LOCAL_SAVED').toArray();
    if (pending.length > 0) {
      await syncScansToCloud(pending);
    }
  };

  const handleImportExcel = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;

    try {
      const rows = await parseExcelToScans(file);
      if (!rows || rows.length === 0) {
        alert('Uploaded Excel file has no rows.');
        return;
      }

      let importedCount = 0;
      const importedRecords: LocalScanRecord[] = [];

      for (const r of rows) {
        const serial = String(r['Serial Number'] || r['serial'] || r['Serial'] || '').trim();
        if (!serial) continue;

        const clean = normalizeSerial(serial);
        const record: LocalScanRecord = {
          clientEventId: crypto.randomUUID(),
          rawSerial: clean,
          normalizedSerial: clean,
          itemType: (r['Item Type']?.toLowerCase().includes('inverter') ? 'INVERTER' : 'SOLAR_PANEL') as ItemType,
          brandId: '00000000-0000-0000-0000-000000000001',
          brandName: r['Brand'] || brand,
          panelModelId: '00000000-0000-0000-0000-000000000001',
          capacity: r['Capacity / Wattage'] || capacity,
          wattageWp: 550,
          dcrType: (r['DCR Category']?.toUpperCase() === 'NON-DCR' ? 'NON_DCR' : 'DCR') as DcrType,
          warehouseId: '00000000-0000-0000-0000-000000000001',
          warehouseName: r['Warehouse'] || warehouse,
          transactionType: mode,
          partyName: r['Party / Dealer'] || party,
          referenceNo: r['Reference / Challan'] || referenceNo,
          timestamp: new Date().toISOString(),
          syncStatus: 'LOCAL_SAVED',
          sourceChannel: 'EXCEL_ACTION',
          retryCount: 0,
        };

        importedRecords.push(record);
        importedCount++;
      }

      if (importedRecords.length > 0) {
        await localDb.scans.bulkAdd(importedRecords);
        setScans(prev => [...importedRecords, ...prev]);
        alert(`Successfully imported ${importedCount} items from Excel into local stock!`);
      }
    } catch (err: any) {
      alert(`Excel import failed: ${err.message}`);
    }
  };

  const copyMobileLink = () => {
    const url = 'http://10.164.38.32:3000';
    navigator.clipboard.writeText(url).then(() => {
      setCopiedLink(true);
      setTimeout(() => setCopiedLink(false), 2500);
    });
  };

  return (
    <div className="min-h-screen bg-[#F8FAF9] flex flex-col max-w-lg mx-auto border-x border-gray-200">
      {/* Top Header */}
      <header className="bg-white border-b border-gray-200 px-4 py-3 sticky top-0 z-20">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2">
            <Sun className="w-6 h-6 text-green-700" />
            <div>
              <h1 className="font-bold text-sm text-gray-900 leading-tight">Sunvine Renewable Energy</h1>
              <p className="text-[11px] text-gray-500 font-medium">Scanner Bridge • Mobile & PC Ready</p>
            </div>
          </div>

          <div className="flex items-center gap-2">
            {isOnline ? (
              <span className="flex items-center gap-1 text-[11px] text-green-700 bg-green-50 px-2 py-0.5 rounded-full font-medium">
                <Wifi className="w-3.5 h-3.5" /> Online
              </span>
            ) : (
              <span className="flex items-center gap-1 text-[11px] text-amber-700 bg-amber-50 px-2 py-0.5 rounded-full font-medium">
                <WifiOff className="w-3.5 h-3.5" /> Offline Mode
              </span>
            )}
          </div>
        </div>

        {/* Hotspot Direct Link Banner */}
        <div className="mt-2 py-1.5 px-2.5 bg-green-50 border border-green-200 rounded-lg flex items-center justify-between text-xs">
          <div className="truncate mr-2">
            <span className="text-gray-600">Phone Hotspot Link: </span>
            <strong className="text-green-800 font-mono">http://10.164.38.32:3000</strong>
          </div>
          <button
            onClick={copyMobileLink}
            className="flex items-center gap-1 text-[11px] bg-green-700 hover:bg-green-800 text-white px-2 py-0.5 rounded font-semibold shrink-0"
          >
            {copiedLink ? <Check className="w-3 h-3" /> : <Copy className="w-3 h-3" />}
            {copiedLink ? 'Copied' : 'Copy'}
          </button>
        </div>
      </header>

      {/* Mode Selector */}
      <div className="bg-white px-3 py-2 border-b border-gray-200 grid grid-cols-3 gap-2">
        <button
          onClick={() => setMode('INWARD')}
          className={`flex items-center justify-center gap-1.5 py-2 rounded-lg text-xs font-semibold transition ${
            mode === 'INWARD' ? 'bg-green-700 text-white shadow-sm' : 'bg-gray-100 text-gray-600'
          }`}
        >
          <ArrowDownLeft className="w-4 h-4" /> Inward
        </button>

        <button
          onClick={() => setMode('OUTWARD')}
          className={`flex items-center justify-center gap-1.5 py-2 rounded-lg text-xs font-semibold transition ${
            mode === 'OUTWARD' ? 'bg-green-700 text-white shadow-sm' : 'bg-gray-100 text-gray-600'
          }`}
        >
          <ArrowUpRight className="w-4 h-4" /> Outward
        </button>

        <button
          onClick={() => setMode('RETURN')}
          className={`flex items-center justify-center gap-1.5 py-2 rounded-lg text-xs font-semibold transition ${
            mode === 'RETURN' ? 'bg-green-700 text-white shadow-sm' : 'bg-gray-100 text-gray-600'
          }`}
        >
          <RotateCcw className="w-4 h-4" /> Return
        </button>
      </div>

      {/* Pre-Scan Configuration Card */}
      <div className="bg-white p-3 border-b border-gray-200 space-y-2.5">
        {/* Product Type Toggle: Solar Panel vs Inverter */}
        <div>
          <label className="text-[11px] font-bold text-gray-500 uppercase block mb-1">Item Category</label>
          <div className="grid grid-cols-2 gap-2">
            <button
              onClick={() => handleItemTypeChange('SOLAR_PANEL')}
              className={`py-2 px-3 rounded-lg text-xs font-bold flex items-center justify-center gap-1.5 border transition ${
                itemType === 'SOLAR_PANEL'
                  ? 'bg-green-700 text-white border-green-700'
                  : 'bg-gray-50 text-gray-700 border-gray-200'
              }`}
            >
              <Zap className="w-4 h-4" /> Solar Panel
            </button>
            <button
              onClick={() => handleItemTypeChange('INVERTER')}
              className={`py-2 px-3 rounded-lg text-xs font-bold flex items-center justify-center gap-1.5 border transition ${
                itemType === 'INVERTER'
                  ? 'bg-green-700 text-white border-green-700'
                  : 'bg-gray-50 text-gray-700 border-gray-200'
              }`}
            >
              <Box className="w-4 h-4" /> Inverter
            </button>
          </div>
        </div>

        {/* Brand & Capacity Selection */}
        <div className="grid grid-cols-2 gap-2">
          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase">Brand</label>
            <select
              value={brand}
              onChange={e => setBrand(e.target.value)}
              className="w-full text-xs p-2 border rounded-lg bg-white font-medium"
            >
              {(itemType === 'SOLAR_PANEL' ? PANEL_BRANDS : INVERTER_BRANDS).map(b => (
                <option key={b} value={b}>{b}</option>
              ))}
            </select>
          </div>

          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase">
              {itemType === 'SOLAR_PANEL' ? 'Wattage (Wp)' : 'Capacity (kW)'}
            </label>
            <select
              value={capacity}
              onChange={e => setCapacity(e.target.value)}
              className="w-full text-xs p-2 border rounded-lg bg-white font-medium"
            >
              {(itemType === 'SOLAR_PANEL' ? PANEL_WATTS : INVERTER_CAPACITIES).map(w => (
                <option key={w} value={w}>{w}</option>
              ))}
            </select>
          </div>
        </div>

        {/* DCR vs Non-DCR Selector */}
        <div>
          <label className="text-[11px] font-bold text-gray-500 uppercase block mb-1">
            DCR Category (Subsidy vs Non-Subsidy)
          </label>
          <div className="grid grid-cols-2 gap-2">
            <button
              onClick={() => setDcrType('DCR')}
              className={`py-1.5 px-3 rounded-lg text-xs font-bold border transition ${
                dcrType === 'DCR'
                  ? 'bg-emerald-600 text-white border-emerald-600 shadow-xs'
                  : 'bg-gray-50 text-gray-700 border-gray-200'
              }`}
            >
              ✓ DCR (Subsidy Approved)
            </button>
            <button
              onClick={() => setDcrType('NON_DCR')}
              className={`py-1.5 px-3 rounded-lg text-xs font-bold border transition ${
                dcrType === 'NON_DCR'
                  ? 'bg-blue-600 text-white border-blue-600 shadow-xs'
                  : 'bg-gray-50 text-gray-700 border-gray-200'
              }`}
            >
              Non-DCR (Commercial)
            </button>
          </div>
        </div>

        {/* Warehouse & Party / Reference */}
        <div className="grid grid-cols-2 gap-2">
          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase">Warehouse</label>
            <select
              value={warehouse}
              onChange={e => setWarehouse(e.target.value)}
              className="w-full text-xs p-2 border rounded-lg bg-white font-medium"
            >
              {WAREHOUSES.map(w => (
                <option key={w} value={w}>{w}</option>
              ))}
            </select>
          </div>

          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase">
              {mode === 'OUTWARD' ? 'Party / Dealer' : 'Source / Supplier'}
            </label>
            <select
              value={party}
              onChange={e => setParty(e.target.value)}
              className="w-full text-xs p-2 border rounded-lg bg-white font-medium"
            >
              {PARTIES.map(p => (
                <option key={p} value={p}>{p}</option>
              ))}
            </select>
          </div>
        </div>

        <div>
          <label className="text-[11px] font-semibold text-gray-500 uppercase">Reference / Batch / PO / Challan</label>
          <input
            type="text"
            placeholder="e.g. GRN-2026-001 or INV-8801"
            value={referenceNo}
            onChange={e => setReferenceNo(e.target.value)}
            className="w-full text-xs p-2 border rounded-lg font-mono"
          />
        </div>
      </div>

      {/* Dual Scanner Controls: Bluetooth Gun + Camera Scanner */}
      <div className="p-3 bg-white border-b border-gray-200 space-y-2">
        <div className="flex items-center justify-between">
          <label className="text-xs font-bold text-gray-900 flex items-center gap-1.5">
            <Barcode className="w-4 h-4 text-green-700" />
            Scanner Gun Ready (Auto-focused)
          </label>
          <button
            onClick={() => {
              setSoftKeyboard(v => !v);
              inputRef.current?.focus();
            }}
            className="text-[11px] text-gray-600 bg-gray-100 hover:bg-gray-200 px-2 py-0.5 rounded flex items-center gap-1"
          >
            <Keyboard className="w-3.5 h-3.5" />
            {softKeyboard ? 'Hide Soft Keyboard' : 'Manual Keyboard'}
          </button>
        </div>

        {/* Barcode Gun Input (With Pallet QR Detection) */}
        <input
          ref={inputRef}
          type="text"
          value={inputValue}
          onChange={e => setInputValue(e.target.value)}
          onKeyDown={e => {
            if (e.key === 'Enter') {
              e.preventDefault();
              processScannedPayload(inputValue, 'SCANNER');
              setInputValue('');
            }
          }}
          placeholder="Point Bluetooth Gun & Pull Trigger (Single or Pallet QR)..."
          className="w-full p-3 border-2 border-green-700 rounded-lg text-sm font-mono bg-[#FAFDFB] focus:outline-none focus:ring-2 focus:ring-green-600"
          autoComplete="off"
          autoCorrect="off"
          autoCapitalize="off"
          spellCheck="false"
          inputMode={softKeyboard ? 'text' : 'none'}
        />

        {/* Live Camera Scanner Button */}
        <button
          onClick={() => setIsCameraOpen(true)}
          className="w-full py-2.5 bg-emerald-700 hover:bg-emerald-800 text-white text-xs font-bold rounded-lg flex items-center justify-center gap-2 shadow-sm transition"
        >
          <Camera className="w-4 h-4" />
          Scan with Mobile Camera (QR / Barcode / Pallet)
        </button>

        {/* Status Alert Banner */}
        {lastMessage && (
          <div
            className={`p-2.5 rounded-lg text-xs font-semibold flex items-center gap-2 ${
              lastMessage.isError
                ? 'bg-red-50 text-red-700 border border-red-200'
                : 'bg-green-50 text-green-800 border border-green-200'
            }`}
          >
            {lastMessage.isError ? (
              <AlertTriangle className="w-4 h-4 shrink-0" />
            ) : (
              <CheckCircle2 className="w-4 h-4 shrink-0" />
            )}
            <div className="leading-tight">{lastMessage.text}</div>
          </div>
        )}
      </div>

      {/* Excel Mobile-to-PC Import & Export Bar */}
      <div className="bg-[#FAFDFB] border-b border-gray-200 p-3 flex items-center justify-between gap-2">
        <button
          onClick={() => exportScansToExcel(scans)}
          className="flex-1 py-2 px-3 bg-green-700 hover:bg-green-800 text-white rounded-lg text-xs font-bold flex items-center justify-center gap-1.5 shadow-xs"
        >
          <Download className="w-4 h-4" /> Export to Excel (.xlsx)
        </button>

        <button
          onClick={() => fileInputRef.current?.click()}
          className="py-2 px-3 bg-white hover:bg-gray-50 border border-gray-300 text-gray-700 rounded-lg text-xs font-bold flex items-center justify-center gap-1.5"
        >
          <Upload className="w-4 h-4" /> Import Excel
        </button>

        <input
          type="file"
          ref={fileInputRef}
          onChange={handleImportExcel}
          accept=".xlsx,.xls,.csv"
          className="hidden"
        />
      </div>

      {/* Session History & Scanned Serials List */}
      <div className="flex-1 overflow-y-auto p-3 space-y-2">
        <div className="flex items-center justify-between text-xs text-gray-500 font-semibold mb-1">
          <span>Recorded Serials ({scans.length})</span>
          {scans.length > 0 && (
            <button
              onClick={async () => {
                if (confirm('Clear all local scans from this device?')) {
                  await localDb.scans.clear();
                  setScans([]);
                }
              }}
              className="text-[11px] text-red-500 hover:text-red-700"
            >
              Clear All
            </button>
          )}
        </div>

        {scans.length === 0 ? (
          <div className="text-center py-12 text-gray-400 text-xs">
            <Layers className="w-8 h-8 mx-auto mb-2 text-gray-300" />
            No panels or inverters recorded yet.<br />
            Scan with your Bluetooth gun or tap "Scan with Mobile Camera".
          </div>
        ) : (
          scans.map((s, idx) => (
            <div
              key={s.clientEventId || idx}
              className={`p-2.5 bg-white rounded-lg border text-xs flex items-center justify-between shadow-2xs ${
                s.syncStatus === 'REJECTED'
                  ? 'border-red-200 bg-red-50/40'
                  : 'border-gray-200'
              }`}
            >
              <div>
                <div className="font-mono font-bold text-gray-900 text-sm flex items-center gap-1.5">
                  {s.normalizedSerial}
                  {s.palletBatchId && (
                    <span className="text-[9px] bg-purple-100 text-purple-800 font-sans px-1.5 py-0.2 rounded font-bold">
                      PALLET
                    </span>
                  )}
                </div>
                <div className="text-[11px] text-gray-500 mt-0.5">
                  {s.brandName} • {s.capacity} • <span className={s.dcrType === 'DCR' ? 'text-emerald-700 font-semibold' : 'text-blue-700 font-semibold'}>{s.dcrType === 'DCR' ? 'DCR' : 'Non-DCR'}</span>
                </div>
                <div className="text-[10px] text-gray-400">
                  {s.warehouseName} • {new Date(s.timestamp).toLocaleTimeString()} • {s.sourceChannel}
                </div>
              </div>

              <div className="text-right">
                <span className={`px-2 py-0.5 text-[10px] font-bold rounded-full ${
                  s.syncStatus === 'CLOUD_CONFIRMED'
                    ? 'bg-green-100 text-green-800'
                    : 'bg-blue-100 text-blue-800'
                }`}>
                  {s.syncStatus === 'CLOUD_CONFIRMED' ? 'CONFIRMED' : 'LOCAL SAVED'}
                </span>
                <div className="text-[10px] text-gray-500 mt-1">{s.transactionType}</div>
              </div>
            </div>
          ))
        )}
      </div>

      {/* Camera Scanner Modal Component */}
      <CameraScannerModal
        isOpen={isCameraOpen}
        onClose={() => setIsCameraOpen(false)}
        onScan={(text) => {
          processScannedPayload(text, 'CAMERA_SCAN');
        }}
      />
    </div>
  );
}
