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
  Keyboard,
  Download,
  Upload,
  Layers,
  Zap,
  Box,
  Copy,
  Check,
  Plus,
  Bluetooth,
  BluetoothSearching,
  CheckCircle,
  X,
  Truck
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
  SyncStatus
} from '@sunvine/shared';

// Initial master lists
const DEFAULT_PANEL_BRANDS = ['Sunvine Solar', 'Waaree', 'Goldi Solar', 'Adani Solar', 'Vikram Solar', 'Rayzon Solar'];
const DEFAULT_INVERTER_BRANDS = ['Growatt', 'Sungrow', 'Deye', 'Solis', 'Havells', 'Polycab'];

const DEFAULT_PANEL_WATTS = ['540W', '545W', '550W', '575W', '580W', '585W', '590W', '600W', '660W', '700W'];
const DEFAULT_INVERTER_CAPACITIES = ['3kW', '5kW', '6kW', '8kW', '10kW', '15kW', '20kW', '25kW', '30kW', '50kW', '100kW'];

const DEFAULT_WAREHOUSES = ['Surat Central Warehouse', 'Ahmedabad Depot', 'Site Transit'];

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
    console.warn('Audio/Haptic not allowed yet', e);
  }
}

export function App() {
  // Dynamic Brands & Wattages & Warehouses (persisted in localStorage)
  const [panelBrands, setPanelBrands] = useState<string[]>(() => {
    const saved = localStorage.getItem('sunvine_panel_brands');
    return saved ? JSON.parse(saved) : DEFAULT_PANEL_BRANDS;
  });
  const [inverterBrands, setInverterBrands] = useState<string[]>(() => {
    const saved = localStorage.getItem('sunvine_inverter_brands');
    return saved ? JSON.parse(saved) : DEFAULT_INVERTER_BRANDS;
  });
  const [panelWatts, setPanelWatts] = useState<string[]>(() => {
    const saved = localStorage.getItem('sunvine_panel_watts');
    return saved ? JSON.parse(saved) : DEFAULT_PANEL_WATTS;
  });
  const [inverterCapacities, setInverterCapacities] = useState<string[]>(() => {
    const saved = localStorage.getItem('sunvine_inverter_capacities');
    return saved ? JSON.parse(saved) : DEFAULT_INVERTER_CAPACITIES;
  });
  const [warehouses, setWarehouses] = useState<string[]>(() => {
    const saved = localStorage.getItem('sunvine_warehouses');
    return saved ? JSON.parse(saved) : DEFAULT_WAREHOUSES;
  });

  // Pre-Scan Attributes
  const [itemType, setItemType] = useState<ItemType>('SOLAR_PANEL');
  const [brand, setBrand] = useState(panelBrands[0] || 'Sunvine Solar');
  const [capacity, setCapacity] = useState(panelWatts[2] || '550W');
  const [dcrType, setDcrType] = useState<DcrType>('DCR');
  const [warehouse, setWarehouse] = useState(warehouses[0] || 'Surat Central Warehouse');
  const [mode, setMode] = useState<'INWARD' | 'OUTWARD' | 'RETURN'>('INWARD');

  // Supplier / Party: Manually typed text input (no restrictive dropdown)
  const [supplierOrParty, setSupplierOrParty] = useState('');
  const [referenceNo, setReferenceNo] = useState('');

  // Scanner Input & Gun State
  const [inputValue, setInputValue] = useState('');
  const [softKeyboard, setSoftKeyboard] = useState(false);
  const [isCameraOpen, setIsCameraOpen] = useState(false);
  const [isOnline, setIsOnline] = useState(navigator.onLine);
  const [scans, setScans] = useState<LocalScanRecord[]>([]);
  const [lastMessage, setLastMessage] = useState<{ text: string; isError: boolean } | null>(null);
  const [copiedLink, setCopiedLink] = useState(false);

  // Bluetooth Gun Details & Name
  const [gunDevice, setGunDevice] = useState<{ name: string; id: string; connected: boolean }>(() => {
    const saved = localStorage.getItem('sunvine_gun_device');
    return saved ? JSON.parse(saved) : { name: 'Bluetooth Scanner Gun (HID)', id: 'Ready (Pair in Android/PC BT Settings)', connected: false };
  });

  // Scan Verification Popup State (Single Scan & Pallet QR)
  const [pendingVerification, setPendingVerification] = useState<{
    serials: string[];
    isPallet: boolean;
    source: 'SCANNER' | 'CAMERA_SCAN';
  } | null>(null);

  // Modals for Adding Brand, Wattage, Warehouse
  const [showAddBrandModal, setShowAddBrandModal] = useState(false);
  const [newBrandName, setNewBrandName] = useState('');
  const [showAddWattModal, setShowAddWattModal] = useState(false);
  const [newWattValue, setNewWattValue] = useState('');
  const [showAddWarehouseModal, setShowAddWarehouseModal] = useState(false);
  const [newWarehouseName, setNewWarehouseName] = useState('');
  const [showBluetoothModal, setShowBluetoothModal] = useState(false);

  const inputRef = useRef<HTMLInputElement>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);

  // Initial focus on mount
  useEffect(() => {
    inputRef.current?.focus();
  }, []);

  // Load history from IndexedDB on startup
  useEffect(() => {
    localDb.scans.orderBy('timestamp').reverse().limit(100).toArray().then(items => {
      setScans(items);
    });
  }, []);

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
  }, []);

  // Handle Item Category Switch
  const handleItemTypeChange = (type: ItemType) => {
    setItemType(type);
    if (type === 'SOLAR_PANEL') {
      setBrand(panelBrands[0] || 'Sunvine Solar');
      setCapacity(panelWatts[0] || '550W');
    } else {
      setBrand(inverterBrands[0] || 'Growatt');
      setCapacity(inverterCapacities[0] || '5kW');
    }
  };

  // Dropdown change handlers with "+ Add New" inside dropdown
  const handleBrandSelect = (e: React.ChangeEvent<HTMLSelectElement>) => {
    const val = e.target.value;
    if (val === '__ADD_NEW__') {
      setShowAddBrandModal(true);
    } else {
      setBrand(val);
    }
  };

  const handleWattageSelect = (e: React.ChangeEvent<HTMLSelectElement>) => {
    const val = e.target.value;
    if (val === '__ADD_NEW__') {
      setShowAddWattModal(true);
    } else {
      setCapacity(val);
    }
  };

  const handleWarehouseSelect = (e: React.ChangeEvent<HTMLSelectElement>) => {
    const val = e.target.value;
    if (val === '__ADD_NEW__') {
      setShowAddWarehouseModal(true);
    } else {
      setWarehouse(val);
    }
  };

  // Create Brand
  const handleCreateBrand = () => {
    const trimmed = newBrandName.trim();
    if (!trimmed) return;

    if (itemType === 'SOLAR_PANEL') {
      if (!panelBrands.includes(trimmed)) {
        const updated = [...panelBrands, trimmed];
        setPanelBrands(updated);
        localStorage.setItem('sunvine_panel_brands', JSON.stringify(updated));
      }
    } else {
      if (!inverterBrands.includes(trimmed)) {
        const updated = [...inverterBrands, trimmed];
        setInverterBrands(updated);
        localStorage.setItem('sunvine_inverter_brands', JSON.stringify(updated));
      }
    }

    setBrand(trimmed);
    setNewBrandName('');
    setShowAddBrandModal(false);
  };

  // Create Wattage
  const handleCreateWattage = () => {
    const trimmed = newWattValue.trim();
    if (!trimmed) return;

    if (itemType === 'SOLAR_PANEL') {
      const formatted = trimmed.toUpperCase().endsWith('W') ? trimmed.toUpperCase() : `${trimmed}W`;
      if (!panelWatts.includes(formatted)) {
        const updated = [...panelWatts, formatted];
        setPanelWatts(updated);
        localStorage.setItem('sunvine_panel_watts', JSON.stringify(updated));
      }
      setCapacity(formatted);
    } else {
      const formatted = trimmed.toUpperCase().endsWith('KW') ? trimmed.toUpperCase() : `${trimmed}kW`;
      if (!inverterCapacities.includes(formatted)) {
        const updated = [...inverterCapacities, formatted];
        setInverterCapacities(updated);
        localStorage.setItem('sunvine_inverter_capacities', JSON.stringify(updated));
      }
      setCapacity(formatted);
    }

    setNewWattValue('');
    setShowAddWattModal(false);
  };

  // Create Warehouse
  const handleCreateWarehouse = () => {
    const trimmed = newWarehouseName.trim();
    if (!trimmed) return;

    if (!warehouses.includes(trimmed)) {
      const updated = [...warehouses, trimmed];
      setWarehouses(updated);
      localStorage.setItem('sunvine_warehouses', JSON.stringify(updated));
    }
    setWarehouse(trimmed);
    setNewWarehouseName('');
    setShowAddWarehouseModal(false);
  };

  // Connect Web Bluetooth Device (Shows real Gun Name & ID)
  const connectBluetoothGun = async () => {
    try {
      if (!(navigator as any).bluetooth) {
        alert('Web Bluetooth is supported on Android Chrome and Desktop Chrome. If paired via Android Settings, gun types directly as HID keyboard.');
        return;
      }
      const device = await (navigator as any).bluetooth.requestDevice({
        acceptAllDevices: true,
      });

      const gunInfo = {
        name: device.name || 'Bluetooth Barcode Scanner',
        id: device.id ? `ID: ${device.id.slice(0, 10)}...` : 'Paired via Bluetooth',
        connected: true,
      };

      setGunDevice(gunInfo);
      localStorage.setItem('sunvine_gun_device', JSON.stringify(gunInfo));
      setShowBluetoothModal(false);
    } catch (err: any) {
      if (err.name !== 'NotFoundError') {
        console.warn('Bluetooth connection dismissed or failed', err);
      }
    }
  };

  // Step 1: Scan Received -> Open Verification Card
  const handleIncomingScan = (rawPayload: string, source: 'SCANNER' | 'CAMERA_SCAN') => {
    if (!rawPayload || !rawPayload.trim()) return;

    // Mark gun as connected and receiving data
    setGunDevice(prev => ({ ...prev, connected: true }));

    // Extract serial numbers (splits pallet QRs by newline, comma, tab, etc.)
    const serials = splitPalletSerials(rawPayload);
    if (serials.length === 0) {
      playFeedback(false);
      setLastMessage({ text: 'Invalid barcode or blank scan.', isError: true });
      return;
    }

    // Check duplicate against current local session & IndexedDB
    const existing = scans.find(s => s.brandName === brand && serials.includes(s.normalizedSerial));
    if (existing) {
      playFeedback(false);
      setLastMessage({
        text: `⚠️ DUPLICATE REJECTED: Serial "${existing.normalizedSerial}" is already scanned!`,
        isError: true
      });
      return;
    }

    // Open Verification Popup Card
    setPendingVerification({
      serials,
      isPallet: serials.length > 1,
      source
    });
  };

  // Step 2: Operator Confirms "INSERT" on Verification Card
  const confirmInsert = async () => {
    if (!pendingVerification) return;

    const { serials, isPallet, source } = pendingVerification;
    const palletBatchId = isPallet ? `PALLET-${Date.now().toString().slice(-6)}` : undefined;

    const newRecords: LocalScanRecord[] = [];
    let added = 0;

    for (const serial of serials) {
      const wattageVal = parseInt(capacity.replace(/\D/g, ''), 10) || 550;
      const record: LocalScanRecord = {
        clientEventId: crypto.randomUUID(),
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
        partyName: supplierOrParty || '-',
        referenceNo: referenceNo || undefined,
        timestamp: new Date().toISOString(),
        syncStatus: 'LOCAL_SAVED',
        sourceChannel: source,
        palletBatchId,
        retryCount: 0,
      };

      newRecords.push(record);
      added++;
    }

    // Commit to IndexedDB
    await localDb.scans.bulkAdd(newRecords);
    setScans(prev => [...newRecords, ...prev]);
    playFeedback(true);

    setLastMessage({
      text: isPallet
        ? `✓ INSERTED ${added} PALLET SERIALS INTO INDIVIDUAL ROWS!`
        : `✓ INSERTED: ${newRecords[0].normalizedSerial} (${brand} ${capacity})`,
      isError: false
    });

    setPendingVerification(null);
    setInputValue('');
    inputRef.current?.focus();

    // Trigger cloud sync if online
    if (isOnline) {
      syncScansToCloud(newRecords);
    }
  };

  // Step 3: Operator Chooses "RETRY / RESCAN"
  const cancelAndRetry = () => {
    setPendingVerification(null);
    setInputValue('');
    setLastMessage({ text: 'Scan cancelled. Ready for rescan.', isError: false });
    inputRef.current?.focus();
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

      const res = await api.syncBatch({
        organizationId: '00000000-0000-0000-0000-000000000001',
        deviceId: 'MOBILE-DEVICE-SESSION',
        operatorId: '10000000-0000-0000-0000-000000000002',
        transactionType: mode,
        referenceNo: referenceNo || undefined,
        items,
      });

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
      <header className="bg-white border-b border-gray-200 px-4 py-3 sticky top-0 z-20 shadow-2xs">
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
              <span className="flex items-center gap-1 text-[11px] text-green-700 bg-green-50 px-2 py-0.5 rounded-full font-medium border border-green-200">
                <Wifi className="w-3.5 h-3.5" /> Online
              </span>
            ) : (
              <span className="flex items-center gap-1 text-[11px] text-amber-700 bg-amber-50 px-2 py-0.5 rounded-full font-medium border border-amber-200">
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
        {/* Product Type: Solar Panel vs Inverter */}
        <div>
          <label className="text-[11px] font-bold text-gray-500 uppercase block mb-1">Item Category</label>
          <div className="grid grid-cols-2 gap-2">
            <button
              onClick={() => handleItemTypeChange('SOLAR_PANEL')}
              className={`py-2 px-3 rounded-lg text-xs font-bold flex items-center justify-center gap-1.5 border transition ${
                itemType === 'SOLAR_PANEL'
                  ? 'bg-green-700 text-white border-green-700 shadow-xs'
                  : 'bg-gray-50 text-gray-700 border-gray-200'
              }`}
            >
              <Zap className="w-4 h-4" /> Solar Panel
            </button>
            <button
              onClick={() => handleItemTypeChange('INVERTER')}
              className={`py-2 px-3 rounded-lg text-xs font-bold flex items-center justify-center gap-1.5 border transition ${
                itemType === 'INVERTER'
                  ? 'bg-green-700 text-white border-green-700 shadow-xs'
                  : 'bg-gray-50 text-gray-700 border-gray-200'
              }`}
            >
              <Box className="w-4 h-4" /> Inverter
            </button>
          </div>
        </div>

        {/* Brand & Capacity Selection (Clean Dropdown, "+ Add New" inside dropdown to prevent accidental clicks) */}
        <div className="grid grid-cols-2 gap-2">
          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase block mb-1">Brand</label>
            <select
              value={brand}
              onChange={handleBrandSelect}
              className="w-full text-xs p-2 border rounded-lg bg-white font-medium"
            >
              {(itemType === 'SOLAR_PANEL' ? panelBrands : inverterBrands).map(b => (
                <option key={b} value={b}>{b}</option>
              ))}
              <option disabled>──────────</option>
              <option value="__ADD_NEW__" className="font-bold text-green-700">+ Add New Brand...</option>
            </select>
          </div>

          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase block mb-1">
              {itemType === 'SOLAR_PANEL' ? 'Wattage (Wp)' : 'Capacity (kW)'}
            </label>
            <select
              value={capacity}
              onChange={handleWattageSelect}
              className="w-full text-xs p-2 border rounded-lg bg-white font-medium"
            >
              {(itemType === 'SOLAR_PANEL' ? panelWatts : inverterCapacities).map(w => (
                <option key={w} value={w}>{w}</option>
              ))}
              <option disabled>──────────</option>
              <option value="__ADD_NEW__" className="font-bold text-green-700">+ Add New Wattage...</option>
            </select>
          </div>
        </div>

        {/* DCR vs Non-DCR */}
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

        {/* Warehouse Selection */}
        <div>
          <label className="text-[11px] font-semibold text-gray-500 uppercase block mb-1">Warehouse / Location</label>
          <select
            value={warehouse}
            onChange={handleWarehouseSelect}
            className="w-full text-xs p-2 border rounded-lg bg-white font-medium"
          >
            {warehouses.map(w => (
              <option key={w} value={w}>{w}</option>
            ))}
            <option disabled>──────────</option>
            <option value="__ADD_NEW__" className="font-bold text-green-700">+ Add New Warehouse...</option>
          </select>
        </div>

        {/* Supplier / Party: Manual Freeform Text Input (NO RESTRICTIVE DROPDOWN) */}
        <div>
          <label className="text-[11px] font-semibold text-gray-500 uppercase block mb-1 flex items-center gap-1">
            <Truck className="w-3.5 h-3.5 text-gray-600" />
            {mode === 'OUTWARD' ? 'Customer / Dealer Name (Type Manually)' : 'Supplier / Source (Type Manually)'}
          </label>
          <input
            type="text"
            placeholder={mode === 'OUTWARD' ? 'Type Customer or Dealer Name...' : 'Type Supplier Name (e.g. Sunvine Module Factory)...'}
            value={supplierOrParty}
            onChange={e => setSupplierOrParty(e.target.value)}
            className="w-full text-xs p-2 border rounded-lg font-medium bg-white"
          />
        </div>

        <div>
          <label className="text-[11px] font-semibold text-gray-500 uppercase block mb-1">Reference / PO / Challan / Batch No.</label>
          <input
            type="text"
            placeholder="e.g. GRN-2026-001, INV-8801, PO-1044"
            value={referenceNo}
            onChange={e => setReferenceNo(e.target.value)}
            className="w-full text-xs p-2 border rounded-lg font-mono bg-white"
          />
        </div>
      </div>

      {/* Dual Scanner Controls & Detailed Bluetooth Gun Status */}
      <div className="p-3 bg-white border-b border-gray-200 space-y-2.5">
        {/* Bluetooth Gun Live Details Card */}
        <div className="p-2.5 bg-gray-50 rounded-xl border border-gray-200 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <div className={`p-1.5 rounded-full ${gunDevice.connected ? 'bg-green-100 text-green-700' : 'bg-gray-200 text-gray-500'}`}>
              <Bluetooth className="w-4 h-4" />
            </div>
            <div>
              <div className="text-xs font-bold text-gray-900 flex items-center gap-1.5">
                {gunDevice.name}
                <span className={`w-2 h-2 rounded-full ${gunDevice.connected ? 'bg-green-500 animate-pulse' : 'bg-amber-400'}`} />
              </div>
              <div className="text-[10px] text-gray-500 font-mono">
                {gunDevice.id}
              </div>
            </div>
          </div>

          <button
            onClick={() => setShowBluetoothModal(true)}
            className="text-[11px] bg-white hover:bg-gray-100 border border-gray-300 text-gray-700 px-2.5 py-1 rounded-lg font-semibold shadow-2xs"
          >
            Pair Gun
          </button>
        </div>

        <div className="flex items-center justify-between">
          <label className="text-xs font-bold text-gray-900 flex items-center gap-1.5">
            <Barcode className="w-4 h-4 text-green-700" />
            Active Scan Input (Point Gun & Pull Trigger)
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
          name="barcode_scanner_field"
          id="barcode_scanner_field"
          type="text"
          value={inputValue}
          onChange={e => setInputValue(e.target.value)}
          onKeyDown={e => {
            if (e.key === 'Enter') {
              e.preventDefault();
              const val = inputValue.trim();
              if (val.length >= 2) {
                handleIncomingScan(val, 'SCANNER');
              }
            }
          }}
          placeholder="Pull Bluetooth Gun trigger or scan pallet QR..."
          className="w-full p-3 border-2 border-green-700 rounded-lg text-sm font-mono bg-[#FAFDFB] focus:outline-none focus:ring-2 focus:ring-green-600"
          autoComplete="new-password"
          autoCorrect="off"
          autoCapitalize="off"
          spellCheck="false"
          inputMode={softKeyboard ? 'text' : 'none'}
          data-lpignore="true"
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
          onChange={async (e) => {
            const file = e.target.files?.[0];
            if (!file) return;
            const rows = await parseExcelToScans(file);
            alert(`Parsed ${rows.length} rows from Excel.`);
          }}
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
              className="p-2.5 bg-white rounded-lg border border-gray-200 text-xs flex items-center justify-between shadow-2xs"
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
                  {s.warehouseName} {s.partyName && s.partyName !== '-' ? `• ${s.partyName}` : ''} • {new Date(s.timestamp).toLocaleTimeString()}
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

      {/* ========================================================= */}
      {/* 1. SINGLE SCAN VERIFICATION CARD MODAL (INSERT vs RETRY)  */}
      {/* ========================================================= */}
      {pendingVerification && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-xs flex items-center justify-center p-4 animate-in fade-in duration-150">
          <div className="bg-white rounded-2xl max-w-sm w-full p-5 shadow-2xl border border-gray-200">
            <div className="flex items-center justify-between pb-3 border-b border-gray-100">
              <span className="text-xs font-bold text-gray-500 uppercase flex items-center gap-1.5">
                <Barcode className="w-4 h-4 text-green-700" />
                {pendingVerification.isPallet ? 'Pallet QR Detected' : 'Scanned Serial Verification'}
              </span>
              <span className="text-[10px] bg-green-100 text-green-800 font-bold px-2 py-0.5 rounded-full">
                {pendingVerification.source === 'SCANNER' ? 'Bluetooth Gun' : 'Camera'}
              </span>
            </div>

            {/* Scanned Serial Highlight */}
            <div className="my-4 text-center">
              {pendingVerification.isPallet ? (
                <div>
                  <div className="text-xs text-gray-500 mb-1">Total Pallet Serials Extracted:</div>
                  <div className="text-2xl font-mono font-extrabold text-green-800">
                    {pendingVerification.serials.length} Panels
                  </div>
                  <div className="mt-2 max-h-32 overflow-y-auto text-left bg-gray-50 p-2 rounded border font-mono text-[11px] space-y-1">
                    {pendingVerification.serials.map((sn, i) => (
                      <div key={i} className="truncate text-gray-700">
                        {i + 1}. {sn}
                      </div>
                    ))}
                  </div>
                </div>
              ) : (
                <div>
                  <div className="text-xs text-gray-500 mb-1">Verify Serial Number:</div>
                  <div className="text-lg font-mono font-extrabold text-gray-900 bg-gray-50 py-2.5 px-3 rounded-lg border border-gray-200 break-all select-all">
                    {pendingVerification.serials[0]}
                  </div>
                </div>
              )}

              {/* Attributes Summary Preview */}
              <div className="mt-3 grid grid-cols-2 gap-2 text-left text-xs bg-[#FAFDFB] p-2.5 rounded-lg border border-gray-200">
                <div>
                  <span className="text-gray-400 block text-[10px]">BRAND & RATING</span>
                  <strong className="text-gray-800">{brand} ({capacity})</strong>
                </div>
                <div>
                  <span className="text-gray-400 block text-[10px]">DCR CATEGORY</span>
                  <strong className={dcrType === 'DCR' ? 'text-emerald-700' : 'text-blue-700'}>
                    {dcrType === 'DCR' ? '✓ DCR Approved' : 'Non-DCR'}
                  </strong>
                </div>
                <div>
                  <span className="text-gray-400 block text-[10px]">WAREHOUSE</span>
                  <span className="text-gray-700 text-[11px] truncate block">{warehouse}</span>
                </div>
                <div>
                  <span className="text-gray-400 block text-[10px]">SUPPLIER / PARTY</span>
                  <span className="text-gray-700 text-[11px] truncate block">{supplierOrParty || '-'}</span>
                </div>
              </div>
            </div>

            {/* Action Buttons: INSERT vs RETRY */}
            <div className="grid grid-cols-2 gap-2 pt-2">
              <button
                onClick={cancelAndRetry}
                className="py-2.5 px-3 bg-gray-100 hover:bg-gray-200 text-gray-700 font-bold rounded-xl text-xs flex items-center justify-center gap-1.5 transition"
              >
                <RotateCcw className="w-4 h-4 text-red-500" />
                ✕ Retry / Rescan
              </button>

              <button
                onClick={confirmInsert}
                className="py-2.5 px-3 bg-green-700 hover:bg-green-800 text-white font-bold rounded-xl text-xs flex items-center justify-center gap-1.5 shadow-md transition"
              >
                <CheckCircle2 className="w-4 h-4" />
                ✓ Insert / Save
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ========================================================= */}
      {/* 2. ADD NEW BRAND MODAL                                    */}
      {/* ========================================================= */}
      {showAddBrandModal && (
        <div className="fixed inset-0 z-50 bg-black/60 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-xs w-full p-4 shadow-xl border">
            <h3 className="font-bold text-sm text-gray-900 mb-1">Create New Brand</h3>
            <p className="text-xs text-gray-500 mb-3">
              Enter brand name for {itemType === 'SOLAR_PANEL' ? 'Solar Panels' : 'Inverters'}.
            </p>
            <input
              type="text"
              placeholder="e.g. Tata Power Solar, Loom Solar"
              value={newBrandName}
              onChange={e => setNewBrandName(e.target.value)}
              className="w-full p-2 border rounded-lg text-xs font-medium mb-3 focus:ring-2 focus:ring-green-600 outline-none"
              autoFocus
            />
            <div className="flex justify-end gap-2">
              <button
                onClick={() => setShowAddBrandModal(false)}
                className="py-1.5 px-3 text-xs text-gray-600 bg-gray-100 rounded-lg font-medium"
              >
                Cancel
              </button>
              <button
                onClick={handleCreateBrand}
                className="py-1.5 px-4 text-xs text-white bg-green-700 rounded-lg font-bold hover:bg-green-800"
              >
                Add Brand
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ========================================================= */}
      {/* 3. ADD NEW WATTAGE / CAPACITY MODAL                       */}
      {/* ========================================================= */}
      {showAddWattModal && (
        <div className="fixed inset-0 z-50 bg-black/60 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-xs w-full p-4 shadow-xl border">
            <h3 className="font-bold text-sm text-gray-900 mb-1">
              Create New {itemType === 'SOLAR_PANEL' ? 'Wattage' : 'Capacity'}
            </h3>
            <p className="text-xs text-gray-500 mb-3">
              Enter {itemType === 'SOLAR_PANEL' ? 'watts (e.g. 585W, 620W)' : 'kW (e.g. 12kW, 60kW)'}.
            </p>
            <input
              type="text"
              placeholder={itemType === 'SOLAR_PANEL' ? 'e.g. 585W' : 'e.g. 12kW'}
              value={newWattValue}
              onChange={e => setNewWattValue(e.target.value)}
              className="w-full p-2 border rounded-lg text-xs font-medium mb-3 focus:ring-2 focus:ring-green-600 outline-none"
              autoFocus
            />
            <div className="flex justify-end gap-2">
              <button
                onClick={() => setShowAddWattModal(false)}
                className="py-1.5 px-3 text-xs text-gray-600 bg-gray-100 rounded-lg font-medium"
              >
                Cancel
              </button>
              <button
                onClick={handleCreateWattage}
                className="py-1.5 px-4 text-xs text-white bg-green-700 rounded-lg font-bold hover:bg-green-800"
              >
                Add Value
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ========================================================= */}
      {/* 4. ADD NEW WAREHOUSE MODAL                                */}
      {/* ========================================================= */}
      {showAddWarehouseModal && (
        <div className="fixed inset-0 z-50 bg-black/60 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-xs w-full p-4 shadow-xl border">
            <h3 className="font-bold text-sm text-gray-900 mb-1">Add New Warehouse</h3>
            <p className="text-xs text-gray-500 mb-3">Enter warehouse or site location name.</p>
            <input
              type="text"
              placeholder="e.g. Surat Main Hub, Vadodara Depot"
              value={newWarehouseName}
              onChange={e => setNewWarehouseName(e.target.value)}
              className="w-full p-2 border rounded-lg text-xs font-medium mb-3 focus:ring-2 focus:ring-green-600 outline-none"
              autoFocus
            />
            <div className="flex justify-end gap-2">
              <button
                onClick={() => setShowAddWarehouseModal(false)}
                className="py-1.5 px-3 text-xs text-gray-600 bg-gray-100 rounded-lg font-medium"
              >
                Cancel
              </button>
              <button
                onClick={handleCreateWarehouse}
                className="py-1.5 px-4 text-xs text-white bg-green-700 rounded-lg font-bold hover:bg-green-800"
              >
                Add Warehouse
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ========================================================= */}
      {/* 5. BLUETOOTH GUN PAIRING & STATUS MODAL                   */}
      {/* ========================================================= */}
      {showBluetoothModal && (
        <div className="fixed inset-0 z-50 bg-black/60 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-sm w-full p-5 shadow-xl border">
            <div className="flex items-center justify-between pb-3 border-b border-gray-100">
              <h3 className="font-bold text-sm text-gray-900 flex items-center gap-1.5">
                <Bluetooth className="w-4 h-4 text-blue-600" />
                Bluetooth Scanner Gun Setup
              </h3>
              <button onClick={() => setShowBluetoothModal(false)} className="text-gray-400 hover:text-gray-600">
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="my-3 space-y-3 text-xs text-gray-600">
              <div className="p-2.5 bg-blue-50 border border-blue-200 rounded-lg">
                <strong className="text-blue-900 block mb-0.5">Device Name / ID:</strong>
                <span className="font-mono text-[11px] text-blue-800 font-semibold">{gunDevice.name}</span>
                <span className="block text-[10px] text-blue-600 font-mono mt-0.5">{gunDevice.id}</span>
              </div>

              <div className="space-y-1.5 bg-gray-50 p-2.5 rounded-lg border">
                <strong className="text-gray-800 block text-xs">How to pair on Android Phone:</strong>
                <p>1. Gun ka Bluetooth switch on karein.</p>
                <p>2. Phone ki <strong>Bluetooth Settings</strong> me jakar gun ko pair karein.</p>
                <p>3. Paired hone ke baad gun HID Keyboard ban jati hai aur scanner ready rehta hai.</p>
              </div>

              <button
                onClick={connectBluetoothGun}
                className="w-full py-2.5 bg-blue-600 hover:bg-blue-700 text-white font-bold rounded-lg text-xs flex items-center justify-center gap-1.5 shadow-sm"
              >
                <BluetoothSearching className="w-4 h-4" />
                Search & Connect via Web Bluetooth
              </button>
            </div>

            <button
              onClick={() => setShowBluetoothModal(false)}
              className="w-full py-2 bg-gray-100 hover:bg-gray-200 text-gray-700 rounded-lg text-xs font-bold"
            >
              Close
            </button>
          </div>
        </div>
      )}

      {/* Camera Scanner Modal Component */}
      <CameraScannerModal
        isOpen={isCameraOpen}
        onClose={() => setIsCameraOpen(false)}
        onScan={(text) => {
          setIsCameraOpen(false);
          handleIncomingScan(text, 'CAMERA_SCAN');
        }}
      />
    </div>
  );
}
