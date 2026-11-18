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
  Truck,
  QrCode,
  ShieldAlert,
  Unplug
} from 'lucide-react';
import { api } from './api';
import { localDb, LocalScanRecord } from './db';
import { CameraScannerModal } from './CameraScannerModal';
import { SplashScreen } from './SplashScreen';
import { exportScansToExcel, parseExcelToScans } from './excelUtils';
import {
  normalizeSerial,
  splitPalletSerials,
  ItemType,
  DcrType,
  SyncStatus
} from './shared';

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
  // Dynamic Brands & Wattages & Warehouses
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
  const [supplierOrParty, setSupplierOrParty] = useState('');
  const [referenceNo, setReferenceNo] = useState('');

  // Scanner Input & Gun State
  const [showSplash, setShowSplash] = useState(true);
  const [inputValue, setInputValue] = useState('');
  const [softKeyboard, setSoftKeyboard] = useState(false);
  const [isCameraOpen, setIsCameraOpen] = useState(false);
  const [cameraMode, setCameraMode] = useState<'INVENTORY' | 'GUN_PAIRING'>('INVENTORY');
  const [isOnline, setIsOnline] = useState(navigator.onLine);
  const [scans, setScans] = useState<LocalScanRecord[]>([]);
  const [lastMessage, setLastMessage] = useState<{ text: string; isError: boolean } | null>(null);
  const [copiedLink, setCopiedLink] = useState(false);

  // Bluetooth Gun State (Dual Connect: Bluetooth Search or Pairing QR Scan)
  const [deferredInstallPrompt, setDeferredInstallPrompt] = useState<any>(null);

  useEffect(() => {
    const handler = (e: any) => {
      e.preventDefault();
      setDeferredInstallPrompt(e);
    };
    window.addEventListener('beforeinstallprompt', handler);
    return () => window.removeEventListener('beforeinstallprompt', handler);
  }, []);

  const handleInstallPwa = async () => {
    if (!deferredInstallPrompt) return;
    deferredInstallPrompt.prompt();
    const { outcome } = await deferredInstallPrompt.userChoice;
    if (outcome === 'accepted') {
      setDeferredInstallPrompt(null);
    }
  };

  const [gunConnected, setGunConnected] = useState<boolean>(() => {
    const saved = localStorage.getItem('sunvine_gun_connected');
    return saved === 'true';
  });
  const [gunDeviceName, setGunDeviceName] = useState<string>(() => {
    return localStorage.getItem('sunvine_gun_name') || 'Bluetooth Scanner Gun';
  });
  const [gunDeviceId, setGunDeviceId] = useState<string>(() => {
    return localStorage.getItem('sunvine_gun_id') || 'BT-HID-DEVICE';
  });

  // Scan Verification State
  const [pendingSingleVerification, setPendingSingleVerification] = useState<{
    serial: string;
    source: 'SCANNER' | 'CAMERA_SCAN';
  } | null>(null);

  // Pallet Staging State (With Conflict Resolution)
  const [pendingPalletVerification, setPendingPalletVerification] = useState<{
    palletId: string;
    validSerials: string[];
    duplicateSerials: string[];
    selectedSerials: Set<string>;
    source: 'SCANNER' | 'CAMERA_SCAN';
  } | null>(null);

  // Modals
  const [showAddBrandModal, setShowAddBrandModal] = useState(false);
  const [newBrandName, setNewBrandName] = useState('');
  const [showAddWattModal, setShowAddWattModal] = useState(false);
  const [newWattValue, setNewWattValue] = useState('');
  const [showAddWarehouseModal, setShowAddWarehouseModal] = useState(false);
  const [newWarehouseName, setNewWarehouseName] = useState('');
  const [showBluetoothModal, setShowBluetoothModal] = useState(false);
  const [pairingScanInput, setPairingScanInput] = useState('');

  const inputRef = useRef<HTMLInputElement>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);

  // Focus scanner input if gun is connected
  useEffect(() => {
    if (gunConnected) {
      inputRef.current?.focus();
    }
  }, [gunConnected]);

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

  const handleBrandSelect = (e: React.ChangeEvent<HTMLSelectElement>) => {
    const val = e.target.value;
    if (val === '__ADD_NEW__') setShowAddBrandModal(true);
    else setBrand(val);
  };

  const handleWattageSelect = (e: React.ChangeEvent<HTMLSelectElement>) => {
    const val = e.target.value;
    if (val === '__ADD_NEW__') setShowAddWattModal(true);
    else setCapacity(val);
  };

  const handleWarehouseSelect = (e: React.ChangeEvent<HTMLSelectElement>) => {
    const val = e.target.value;
    if (val === '__ADD_NEW__') setShowAddWarehouseModal(true);
    else setWarehouse(val);
  };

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

  // Method A: Connect Gun via Web Bluetooth
  const connectBluetoothGunViaBT = async () => {
    try {
      if (!(navigator as any).bluetooth) {
        alert('Web Bluetooth is supported on Android Chrome. Please ensure Bluetooth is enabled.');
        return;
      }
      const device = await (navigator as any).bluetooth.requestDevice({
        acceptAllDevices: true,
      });

      const name = device.name || 'Bluetooth Barcode Gun';
      const id = device.id ? `ID: ${device.id.slice(0, 8)}` : 'Paired Device';

      setGunConnected(true);
      setGunDeviceName(name);
      setGunDeviceId(id);
      localStorage.setItem('sunvine_gun_connected', 'true');
      localStorage.setItem('sunvine_gun_name', name);
      localStorage.setItem('sunvine_gun_id', id);
      setShowBluetoothModal(false);
      setLastMessage({ text: `✓ Gun Connected: ${name}`, isError: false });
    } catch (err: any) {
      if (err.name !== 'NotFoundError') {
        console.warn('Bluetooth pairing failed', err);
      }
    }
  };

  // Connect Gun by Scanning Gun's QR Code or Serial
  const handleGunPairingScan = (scannedCode: string) => {
    const clean = scannedCode.trim();
    if (!clean) return;

    let detectedName = 'Bluetooth Gun';
    let detectedId = clean;

    const macMatch = clean.match(/([0-9A-Fa-f]{2}[:-]){5}([0-9A-Fa-f]{2})/);
    if (macMatch) {
      detectedId = macMatch[0].toUpperCase();
      detectedName = `Bluetooth Gun [${detectedId.slice(-5)}]`;
    } else if (/^[0-9A-Fa-f]{12}$/.test(clean)) {
      detectedId = clean.match(/.{2}/g)!.join(':').toUpperCase();
      detectedName = `Bluetooth Gun [${detectedId.slice(-5)}]`;
    } else {
      if (/netum/i.test(clean)) detectedName = 'Netum Barcode Gun';
      else if (/honeywell/i.test(clean)) detectedName = 'Honeywell Scanner';
      else if (/zebra/i.test(clean)) detectedName = 'Zebra Scanner';
      else if (/eyoyo/i.test(clean)) detectedName = 'Eyoyo Barcode Gun';
      else if (/trohestar/i.test(clean)) detectedName = 'Trohestar Scanner';
      else detectedName = `Scanner Gun (${clean.slice(0, 14)})`;

      detectedId = clean.length > 22 ? clean.slice(0, 22) + '...' : clean;
    }

    setGunConnected(true);
    setGunDeviceName(detectedName);
    setGunDeviceId(detectedId);
    localStorage.setItem('sunvine_gun_connected', 'true');
    localStorage.setItem('sunvine_gun_name', detectedName);
    localStorage.setItem('sunvine_gun_id', detectedId);
    setShowBluetoothModal(false);
    playFeedback(true);
    setLastMessage({ text: `✓ Bluetooth Gun Connected via QR: ${detectedName} (${detectedId})`, isError: false });

    setTimeout(() => {
      inputRef.current?.focus();
    }, 300);
  };

  const disconnectGun = () => {
    setGunConnected(false);
    localStorage.setItem('sunvine_gun_connected', 'false');
    setLastMessage({ text: 'Bluetooth Gun disconnected. Camera Scanner is now default.', isError: false });
  };

  // Main Scan Trigger (Smart Default: If Gun connected -> use Gun; If Gun NOT connected -> open Camera)
  const handleMainScanClick = () => {
    if (gunConnected) {
      // Gun is primary: focus input and prompt operator to pull gun trigger
      inputRef.current?.focus();
      setLastMessage({ text: '🔫 Gun is active: Point Bluetooth gun at barcode and pull trigger.', isError: false });
    } else {
      // Gun not connected: open mobile camera scanner by default!
      setCameraMode('INVENTORY');
      setIsCameraOpen(true);
    }
  };

  // Process Incoming Payload (from Gun or Camera)
  const handleIncomingScan = (rawPayload: string, source: 'SCANNER' | 'CAMERA_SCAN') => {
    if (!rawPayload || !rawPayload.trim()) return;

    // Auto-mark gun as connected if keystroke stream came from gun
    if (source === 'SCANNER' && !gunConnected) {
      setGunConnected(true);
      localStorage.setItem('sunvine_gun_connected', 'true');
    }

    const serials = splitPalletSerials(rawPayload);
    if (serials.length === 0) {
      playFeedback(false);
      setLastMessage({ text: 'Invalid barcode or blank scan.', isError: true });
      return;
    }

    // CASE 1: Single Serial Scan
    if (serials.length === 1) {
      const singleSerial = serials[0];
      // Check duplicate
      const isDup = scans.some(s => s.brandName === brand && s.normalizedSerial === singleSerial);
      if (isDup) {
        playFeedback(false);
        setLastMessage({ text: `⚠️ DUPLICATE REJECTED: Serial ${singleSerial} already scanned!`, isError: true });
        return;
      }

      // Show Single Verification Card
      setPendingSingleVerification({
        serial: singleSerial,
        source
      });
      return;
    }

    // CASE 2: Multi-Serial Pallet QR Scan (Contains 2 or 30+ panels)
    // Extract or auto-generate Pallet ID
    let extractedPalletId = `PL-${Date.now().toString().slice(-6)}`;
    const palletHeaderMatch = rawPayload.match(/PALLET[_A-Z0-9]*:\s*([A-Za-z0-9\-_]+)/i);
    if (palletHeaderMatch && palletHeaderMatch[1]) {
      extractedPalletId = palletHeaderMatch[1].trim();
    }

    // Check duplicates among existing stock
    const valid: string[] = [];
    const duplicates: string[] = [];
    const seenSet = new Set(scans.filter(s => s.brandName === brand).map(s => s.normalizedSerial));

    for (const sn of serials) {
      if (seenSet.has(sn)) {
        duplicates.push(sn);
      } else {
        valid.push(sn);
      }
    }

    // Open Pallet Staging Card with Conflict Resolution options
    setPendingPalletVerification({
      palletId: extractedPalletId,
      validSerials: valid,
      duplicateSerials: duplicates,
      selectedSerials: new Set(valid), // by default pre-select all valid
      source
    });
  };

  // Confirm Single Scan Insert
  const confirmSingleInsert = async () => {
    if (!pendingSingleVerification) return;

    const { serial, source } = pendingSingleVerification;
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
      retryCount: 0,
    };

    await localDb.scans.add(record);
    setScans(prev => [record, ...prev]);
    playFeedback(true);

    setLastMessage({ text: `✓ INSERTED: ${serial} (${brand} ${capacity})`, isError: false });
    setPendingSingleVerification(null);
    setInputValue('');
    if (gunConnected) inputRef.current?.focus();

    if (isOnline) syncScansToCloud([record]);
  };

  // Confirm Pallet Insert (Smart Partial Conflict Resolution)
  const confirmPalletInsert = async (serialsToInsert: string[], isQuarantine = false) => {
    if (!pendingPalletVerification) return;

    const { palletId, source } = pendingPalletVerification;
    const wattageVal = parseInt(capacity.replace(/\D/g, ''), 10) || 550;
    const newRecords: LocalScanRecord[] = [];

    for (const serial of serialsToInsert) {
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
        transactionType: isQuarantine ? 'RETURN' : mode,
        partyName: supplierOrParty || '-',
        referenceNo: referenceNo || undefined,
        timestamp: new Date().toISOString(),
        syncStatus: 'LOCAL_SAVED',
        sourceChannel: source,
        palletBatchId: palletId,
        retryCount: 0,
      };
      newRecords.push(record);
    }

    if (newRecords.length > 0) {
      await localDb.scans.bulkAdd(newRecords);
      setScans(prev => [...newRecords, ...prev]);
      playFeedback(true);

      const skippedCount = pendingPalletVerification.duplicateSerials.length;
      setLastMessage({
        text: `✓ INSERTED ${newRecords.length} PANELS UNDER PALLET "${palletId}"!` + (skippedCount > 0 ? ` (${skippedCount} duplicates skipped safely)` : ''),
        isError: false
      });
    }

    setPendingPalletVerification(null);
    setInputValue('');
    if (gunConnected) inputRef.current?.focus();

    if (isOnline && newRecords.length > 0) syncScansToCloud(newRecords);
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
      console.warn('Sync saved in IndexedDB', e);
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

  // Stock Summary calculations
  const totalStockCount = scans.length;
  const availableStockCount = scans.filter(s => s.syncStatus === 'LOCAL_SAVED' || s.syncStatus === 'CLOUD_CONFIRMED').length;

  if (showSplash) {
    return <SplashScreen onFinish={() => setShowSplash(false)} />;
  }

  return (
    <div className="min-h-screen bg-[#F8FAF9] flex flex-col max-w-lg mx-auto border-x border-gray-200">
      {/* Top Header Bar with Camera Notch & Status Bar Blank Space */}
      <header
        className="bg-white border-b border-gray-200 px-4 pb-3 sticky top-0 z-20 shadow-2xs"
        style={{
          paddingTop: 'max(env(safe-area-inset-top, 0px), 38px)'
        }}
      >
        <div className="flex items-center justify-between">
          <div
            className="flex items-center gap-2.5 cursor-pointer"
            onClick={() => setShowSplash(true)}
            title="Click to replay intro animation"
          >
            <img src="/sunvine-symbol.png" alt="Sunvine" className="h-7 w-auto object-contain" />
            <div>
              <h1 className="font-bold text-sm text-gray-900 leading-tight">Sunvine Renewable Energy</h1>
              <p className="text-[11px] text-gray-500 font-medium">Scanner Bridge • Stock Manager</p>
            </div>
          </div>

          <div className="flex items-center gap-2">
            {isOnline ? (
              <span className="flex items-center gap-1 text-[11px] text-green-700 bg-green-50 px-2 py-0.5 rounded-full font-medium border border-green-200">
                <Wifi className="w-3.5 h-3.5" /> Online
              </span>
            ) : (
              <span className="flex items-center gap-1 text-[11px] text-amber-700 bg-amber-50 px-2 py-0.5 rounded-full font-medium border border-amber-200">
                <WifiOff className="w-3.5 h-3.5" /> Offline
              </span>
            )}
          </div>
        </div>

        {/* Hotspot Direct Link Banner */}
        <div className="mt-2 py-1.5 px-2.5 bg-green-50 border border-green-200 rounded-lg flex items-center justify-between text-xs">
          <div className="truncate mr-2">
            <span className="text-gray-600">Hotspot URL: </span>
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

        {/* 📲 PWA 1-Click Mobile Install Banner */}
        {deferredInstallPrompt && (
          <div className="mt-2 py-1.5 px-3 bg-gradient-to-r from-emerald-600 to-green-700 text-white rounded-lg flex items-center justify-between text-xs shadow-sm">
            <span className="font-semibold flex items-center gap-1.5">
              📲 Install Sunvine App on Phone
            </span>
            <button
              onClick={handleInstallPwa}
              className="bg-white text-emerald-800 text-[11px] font-bold px-2.5 py-0.5 rounded shadow hover:bg-gray-100 transition"
            >
              Install
            </button>
          </div>
        )}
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

        {/* Brand & Capacity Selection (Clean Dropdown, "+ Add New" inside dropdown to eliminate accidental touch) */}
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
            {mode === 'OUTWARD' ? 'Customer / Dealer (Type Manually)' : 'Supplier / Source (Type Manually)'}
          </label>
          <input
            type="text"
            placeholder={mode === 'OUTWARD' ? 'Type Customer or Dealer Name...' : 'Type Supplier Name (e.g. Sunvine Factory, Waaree Ltd)...'}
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

      {/* Bluetooth Gun Live Details & Scanner Controls */}
      <div className="p-3 bg-white border-b border-gray-200 space-y-2.5">
        {/* Bluetooth Gun Card */}
        <div className="p-2.5 bg-gray-50 rounded-xl border border-gray-200 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <div className={`p-1.5 rounded-full ${gunConnected ? 'bg-green-100 text-green-700' : 'bg-gray-200 text-gray-500'}`}>
              <Bluetooth className="w-4 h-4" />
            </div>
            <div>
              <div className="text-xs font-bold text-gray-900 flex items-center gap-1.5">
                {gunConnected ? gunDeviceName : 'Bluetooth Gun: Not Connected'}
                <span className={`w-2 h-2 rounded-full ${gunConnected ? 'bg-green-500 animate-pulse' : 'bg-gray-400'}`} />
              </div>
              <div className="text-[10px] text-gray-500 font-mono">
                {gunConnected ? gunDeviceId : 'Using Mobile Camera by default'}
              </div>
            </div>
          </div>

          <div className="flex items-center gap-1.5">
            {gunConnected ? (
              <button
                onClick={disconnectGun}
                className="text-[11px] bg-red-50 hover:bg-red-100 text-red-700 border border-red-200 px-2.5 py-1 rounded-lg font-semibold flex items-center gap-1"
              >
                <Unplug className="w-3 h-3" /> Disconnect
              </button>
            ) : (
              <button
                onClick={() => setShowBluetoothModal(true)}
                className="text-[11px] bg-green-700 hover:bg-green-800 text-white px-2.5 py-1 rounded-lg font-semibold shadow-2xs flex items-center gap-1"
              >
                <Bluetooth className="w-3 h-3" /> Connect Gun
              </button>
            )}
          </div>
        </div>

        {/* Primary Scan Action Button (Smart Priority) */}
        {gunConnected ? (
          <div>
            <div className="flex items-center justify-between mb-1">
              <label className="text-xs font-bold text-green-800 flex items-center gap-1.5">
                <Barcode className="w-4 h-4 text-green-700" />
                Bluetooth Gun Active (Pull Trigger to Scan)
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
              placeholder="Point Bluetooth Gun & Pull Trigger (Single or Pallet QR)..."
              className="w-full p-3 border-2 border-green-700 rounded-lg text-sm font-mono bg-[#FAFDFB] focus:outline-none focus:ring-2 focus:ring-green-600"
              autoComplete="new-password"
              autoCorrect="off"
              autoCapitalize="off"
              spellCheck="false"
              inputMode={softKeyboard ? 'text' : 'none'}
              data-lpignore="true"
            />
          </div>
        ) : (
          <div>
            {/* If gun NOT connected -> Big Camera Button by default! */}
            <button
              onClick={() => {
                setCameraMode('INVENTORY');
                setIsCameraOpen(true);
              }}
              className="w-full py-3.5 bg-emerald-700 hover:bg-emerald-800 text-white text-sm font-extrabold rounded-xl flex items-center justify-center gap-2 shadow-md transition"
            >
              <Camera className="w-5 h-5" />
              Scan with Mobile Camera (QR / Barcode / Pallet)
            </button>

            {/* Optional manual fallback field */}
            <div className="mt-2 text-center">
              <span className="text-[11px] text-gray-400">or connect Bluetooth Gun above to scan with hardware gun</span>
            </div>
          </div>
        )}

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
          <Download className="w-4 h-4" /> Export Master Excel (.xlsx)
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
            {gunConnected ? 'Pull your Bluetooth Gun trigger to start scanning.' : 'Tap "Scan with Mobile Camera" to begin.'}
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
                      {s.palletBatchId}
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

      {/* ========================================================================= */}
      {/* 1. SINGLE SCAN VERIFICATION CARD MODAL (INSERT vs RETRY)                  */}
      {/* ========================================================================= */}
      {pendingSingleVerification && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-sm w-full p-5 shadow-2xl border border-gray-200">
            <div className="flex items-center justify-between pb-3 border-b border-gray-100">
              <span className="text-xs font-bold text-gray-500 uppercase flex items-center gap-1.5">
                <Barcode className="w-4 h-4 text-green-700" />
                Verify Scanned Serial
              </span>
              <span className="text-[10px] bg-green-100 text-green-800 font-bold px-2 py-0.5 rounded-full">
                {pendingSingleVerification.source === 'SCANNER' ? 'Bluetooth Gun' : 'Camera'}
              </span>
            </div>

            <div className="my-4 text-center">
              <div className="text-xs text-gray-500 mb-1">Panel Serial Number:</div>
              <div className="text-lg font-mono font-extrabold text-gray-900 bg-gray-50 py-2.5 px-3 rounded-lg border border-gray-200 break-all select-all">
                {pendingSingleVerification.serial}
              </div>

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

            <div className="grid grid-cols-2 gap-2 pt-2">
              <button
                onClick={() => {
                  setPendingSingleVerification(null);
                  setInputValue('');
                  if (gunConnected) inputRef.current?.focus();
                }}
                className="py-2.5 px-3 bg-gray-100 hover:bg-gray-200 text-gray-700 font-bold rounded-xl text-xs flex items-center justify-center gap-1.5 transition"
              >
                <RotateCcw className="w-4 h-4 text-red-500" />
                ✕ Retry / Rescan
              </button>

              <button
                onClick={confirmSingleInsert}
                className="py-2.5 px-3 bg-green-700 hover:bg-green-800 text-white font-bold rounded-xl text-xs flex items-center justify-center gap-1.5 shadow-md transition"
              >
                <CheckCircle2 className="w-4 h-4" />
                ✓ Insert / Save
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ========================================================================= */}
      {/* 2. PALLET STAGING CARD MODAL (SMART CONFLICT RESOLUTION: DUPLICATE SAFE)  */}
      {/* ========================================================================= */}
      {pendingPalletVerification && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-sm w-full p-5 shadow-2xl border border-gray-200 max-h-[90vh] flex flex-col">
            {/* Header */}
            <div className="flex items-center justify-between pb-3 border-b border-gray-100 shrink-0">
              <div className="flex items-center gap-1.5">
                <Layers className="w-5 h-5 text-purple-700" />
                <div>
                  <h3 className="font-bold text-sm text-gray-900 leading-tight">Pallet QR Staging Card</h3>
                  <p className="text-[10px] text-gray-500">Inspection & Conflict Resolution</p>
                </div>
              </div>
              <span className="text-xs bg-purple-100 text-purple-900 font-extrabold px-2.5 py-0.5 rounded-full">
                {pendingPalletVerification.validSerials.length + pendingPalletVerification.duplicateSerials.length} Panels
              </span>
            </div>

            {/* Pallet ID & Duplicates Alert */}
            <div className="py-2 shrink-0 space-y-2">
              <div>
                <label className="text-[10px] font-bold text-gray-500 uppercase block">Pallet ID / Batch Number</label>
                <input
                  type="text"
                  value={pendingPalletVerification.palletId}
                  onChange={e => {
                    const newId = e.target.value;
                    setPendingPalletVerification(prev => prev ? { ...prev, palletId: newId } : null);
                  }}
                  className="w-full text-xs font-mono font-bold p-1.5 border rounded bg-gray-50"
                />
              </div>

              {pendingPalletVerification.duplicateSerials.length > 0 ? (
                <div className="p-2 bg-amber-50 border border-amber-300 rounded-lg text-xs flex items-center gap-2">
                  <ShieldAlert className="w-4 h-4 text-amber-600 shrink-0" />
                  <div className="text-amber-800 text-[11px] leading-tight">
                    <strong>⚠️ {pendingPalletVerification.duplicateSerials.length} Duplicates Detected!</strong>
                    <div>You can skip duplicates and safely inward the remaining {pendingPalletVerification.validSerials.length} panels.</div>
                  </div>
                </div>
              ) : (
                <div className="p-1.5 bg-green-50 border border-green-200 rounded-lg text-xs text-green-800 flex items-center gap-1.5">
                  <CheckCircle2 className="w-3.5 h-3.5 text-green-600 shrink-0" />
                  <span>All {pendingPalletVerification.validSerials.length} panels are valid and ready to inward.</span>
                </div>
              )}
            </div>

            {/* Scrollable Serial Inspection Checklist */}
            <div className="flex-1 overflow-y-auto border rounded-lg bg-gray-50 p-2 my-1 space-y-1 text-xs">
              {/* Valid Panels */}
              {pendingPalletVerification.validSerials.map((sn, idx) => (
                <label key={sn} className="flex items-center justify-between p-1 rounded bg-white border border-gray-100 hover:bg-gray-50 cursor-pointer">
                  <div className="flex items-center gap-2">
                    <input
                      type="checkbox"
                      checked={pendingPalletVerification.selectedSerials.has(sn)}
                      onChange={e => {
                        const next = new Set(pendingPalletVerification.selectedSerials);
                        if (e.target.checked) next.add(sn);
                        else next.delete(sn);
                        setPendingPalletVerification(prev => prev ? { ...prev, selectedSerials: next } : null);
                      }}
                      className="rounded text-green-700"
                    />
                    <span className="font-mono text-gray-800">{idx + 1}. {sn}</span>
                  </div>
                  <span className="text-[10px] text-green-700 font-bold">Valid</span>
                </label>
              ))}

              {/* Duplicate Panels */}
              {pendingPalletVerification.duplicateSerials.map((sn, idx) => (
                <div key={sn} className="flex items-center justify-between p-1 rounded bg-red-50 border border-red-200">
                  <div className="flex items-center gap-2">
                    <span className="text-red-500 font-bold">✕</span>
                    <span className="font-mono text-red-900 line-through">{sn}</span>
                  </div>
                  <span className="text-[9px] bg-red-200 text-red-800 font-bold px-1.5 py-0.2 rounded">
                    Duplicate (Skipped)
                  </span>
                </div>
              ))}
            </div>

            {/* Action Buttons: Smart Options */}
            <div className="pt-2 shrink-0 space-y-1.5">
              {pendingPalletVerification.duplicateSerials.length > 0 ? (
                <button
                  onClick={() => {
                    const toInsert = Array.from(pendingPalletVerification.selectedSerials);
                    confirmPalletInsert(toInsert);
                  }}
                  className="w-full py-2.5 bg-green-700 hover:bg-green-800 text-white font-bold rounded-xl text-xs flex items-center justify-center gap-1.5 shadow-md"
                >
                  <CheckCircle2 className="w-4 h-4" />
                  ✓ Skip Duplicates & Insert {pendingPalletVerification.selectedSerials.size} Valid Panels
                </button>
              ) : (
                <button
                  onClick={() => {
                    confirmPalletInsert(pendingPalletVerification.validSerials);
                  }}
                  className="w-full py-2.5 bg-green-700 hover:bg-green-800 text-white font-bold rounded-xl text-xs flex items-center justify-center gap-1.5 shadow-md"
                >
                  <CheckCircle2 className="w-4 h-4" />
                  ✓ Insert Entire Pallet ({pendingPalletVerification.validSerials.length} Panels)
                </button>
              )}

              <div className="grid grid-cols-2 gap-2">
                <button
                  onClick={() => {
                    // Quarantine pallet
                    const toInsert = Array.from(pendingPalletVerification.selectedSerials);
                    confirmPalletInsert(toInsert, true);
                  }}
                  className="py-2 bg-amber-100 hover:bg-amber-200 text-amber-900 font-semibold rounded-lg text-xs"
                >
                  📦 Quarantine Pallet
                </button>

                <button
                  onClick={() => setPendingPalletVerification(null)}
                  className="py-2 bg-gray-100 hover:bg-gray-200 text-gray-700 font-semibold rounded-lg text-xs"
                >
                  ✕ Cancel / Rescan
                </button>
              </div>
            </div>
          </div>
        </div>
      )}

      {/* ========================================================================= */}
      {/* 3. DUAL BLUETOOTH GUN PAIRING MODAL (BT SEARCH & PAIRING QR CODE)         */}
      {/* ========================================================================= */}
      {showBluetoothModal && (
        <div className="fixed inset-0 z-50 bg-black/60 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl max-w-sm w-full p-5 shadow-xl border">
            <div className="flex items-center justify-between pb-3 border-b border-gray-100">
              <h3 className="font-bold text-sm text-gray-900 flex items-center gap-1.5">
                <Bluetooth className="w-4 h-4 text-blue-600" />
                Connect Bluetooth Scanner Gun
              </h3>
              <button onClick={() => setShowBluetoothModal(false)} className="text-gray-400 hover:text-gray-600">
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="my-3 space-y-3.5 text-xs">
              {/* Method 1: Scan Gun's QR Code with Phone Camera (PRIMARY) */}
              <div className="p-3.5 bg-emerald-50 border-2 border-emerald-400 rounded-xl space-y-2.5 shadow-sm">
                <div className="flex items-center gap-1.5 text-emerald-900 font-extrabold text-xs">
                  <Camera className="w-4 h-4 text-emerald-700" />
                  Method 1: Scan Gun's QR Code with Phone Camera
                </div>
                <p className="text-[11px] text-emerald-800 leading-snug">
                  Gun par lage hue QR Code ya Barcode sticker ko phone camera se scan karke gun ko turant connect karein:
                </p>
                <button
                  onClick={() => {
                    setCameraMode('GUN_PAIRING');
                    setShowBluetoothModal(false);
                    setIsCameraOpen(true);
                  }}
                  className="w-full py-2.5 bg-emerald-700 hover:bg-emerald-800 text-white font-bold rounded-lg text-xs flex items-center justify-center gap-2 shadow-sm transition"
                >
                  <Camera className="w-4 h-4" />
                  Open Camera to Scan Gun's QR
                </button>
              </div>

              {/* Method 2: Direct Web Bluetooth Search */}
              <div className="p-3 bg-blue-50 border border-blue-200 rounded-xl space-y-2">
                <strong className="text-blue-900 flex items-center gap-1.5">
                  <BluetoothSearching className="w-4 h-4 text-blue-700" />
                  Method 2: Direct Bluetooth Search
                </strong>
                <p className="text-[11px] text-blue-800">
                  Search nearby Bluetooth barcode scanners to pair directly without QR.
                </p>
                <button
                  onClick={connectBluetoothGunViaBT}
                  className="w-full py-2 bg-blue-600 hover:bg-blue-700 text-white font-bold rounded-lg text-xs flex items-center justify-center gap-1.5 shadow-sm"
                >
                  Search & Pair Bluetooth Gun
                </button>
              </div>

              {/* Method 3: Gun Pairing by Manual Serial or Trigger */}
              <div className="p-3 bg-gray-50 border border-gray-200 rounded-xl space-y-2">
                <strong className="text-gray-800 flex items-center gap-1.5">
                  <QrCode className="w-4 h-4 text-gray-700" />
                  Method 3: Enter Gun Serial or Pull Trigger
                </strong>
                <p className="text-[11px] text-gray-600">
                  Type gun serial/MAC manually or pull the gun trigger directly into this box:
                </p>
                <input
                  type="text"
                  placeholder="Enter gun serial or pull trigger..."
                  value={pairingScanInput}
                  onChange={e => {
                    const val = e.target.value;
                    setPairingScanInput(val);
                    if (val.trim().length >= 4) {
                      handleGunPairingScan(val);
                    }
                  }}
                  className="w-full p-2 border rounded-lg text-xs font-mono bg-white outline-none focus:ring-2 focus:ring-green-600"
                />
              </div>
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

      {/* Add Brand Modal */}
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

      {/* Add Wattage Modal */}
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

      {/* Add Warehouse Modal */}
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

      {/* Camera Scanner Modal Component */}
      <CameraScannerModal
        isOpen={isCameraOpen}
        onClose={() => {
          setIsCameraOpen(false);
          setCameraMode('INVENTORY');
        }}
        onScan={(text) => {
          setIsCameraOpen(false);
          if (cameraMode === 'GUN_PAIRING') {
            handleGunPairingScan(text);
          } else {
            handleIncomingScan(text, 'CAMERA_SCAN');
          }
          setCameraMode('INVENTORY');
        }}
        title={cameraMode === 'GUN_PAIRING' ? "Scan Gun's QR Code / Sticker" : 'Sunvine Live Camera Scanner'}
        instructionText={
          cameraMode === 'GUN_PAIRING'
            ? 'Point camera at the QR code / sticker on your Gun'
            : 'Align Barcode or Pallet QR inside square box'
        }
      />
    </div>
  );
}
