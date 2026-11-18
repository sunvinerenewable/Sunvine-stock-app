import React, { useState, useEffect, useRef } from 'react';
import { 
  Html5Qrcode, 
  Html5QrcodeSupportedFormats 
} from 'html5-qrcode';
import { 
  ArrowDownLeft, 
  ArrowUpRight, 
  Flashlight, 
  RefreshCw, 
  Trash2, 
  CheckCircle2, 
  AlertCircle, 
  AlertTriangle, 
  Save, 
  Boxes, 
  Zap, 
  Plus, 
  FileSpreadsheet, 
  ChevronDown,
  Layers,
  Camera
} from 'lucide-react';
import { PartySelector } from './PartySelector';
import { 
  checkSerialStatus, 
  commitInwardBatch, 
  commitOutwardDispatch, 
  getExistingDispatchesForPartyToday,
  getDispatchItemsForSessions
} from './supabaseClient';
import { ItemType, DcrType, normalizeSerial } from './shared';
import { OutwardMergeModal } from './OutwardMergeModal';
import { generateDispatchExcel, triggerFileDownload, triggerFileShare } from './excelExportHelper';
import { DispatchSessionRecord } from './db';

interface ScannedStagingItem {
  id: string;
  rawSerial: string;
  serialNormalized: string;
  itemType: ItemType;
  brandName: string;
  wattageOrCapacity: string;
  wattageWp: number;
  dcrType: DcrType;
  scannedAt: string;
  stockStatus?: 'AVAILABLE' | 'DISPATCHED' | 'NOT_FOUND';
  warningMessage?: string;
}

export function ContinuousScanner({ onStockUpdated }: { onStockUpdated?: () => void }) {
  const [scanMode, setScanMode] = useState<'INWARD' | 'OUTWARD'>('OUTWARD');
  
  // Camera state
  const [isCameraActive, setIsCameraActive] = useState<boolean>(true);
  const [cameras, setCameras] = useState<any[]>([]);
  const [currentCameraId, setCurrentCameraId] = useState<string>('');
  const [torchOn, setTorchOn] = useState<boolean>(false);
  const [cameraError, setCameraError] = useState<string>('');
  const scannerRef = useRef<Html5Qrcode | null>(null);
  const lastScannedTimeRef = useRef<Record<string, number>>({});

  // Inward configuration
  const [inwardSubBatch, setInwardSubBatch] = useState<'DCR_PALLET' | 'NON_DCR_PALLET' | 'INVERTER'>('DCR_PALLET');
  const [brand, setBrand] = useState('Sunvine Solar');
  const [wattageOrCap, setWattageOrCap] = useState('550W');
  const [supplierName, setSupplierName] = useState('Sunvine Factory Surat');
  const [inwardChallan, setInwardChallan] = useState('');
  const [palletCapacity, setPalletCapacity] = useState(36);

  // Outward configuration
  const [customerName, setCustomerName] = useState('');
  const [outwardChallan, setOutwardChallan] = useState('');
  const [vehicleNo, setVehicleNo] = useState('');

  // Staging list
  const [stagingItems, setStagingItems] = useState<ScannedStagingItem[]>([]);
  const [lastScanAlert, setLastScanAlert] = useState<{
    type: 'SUCCESS' | 'WARNING' | 'ERROR';
    text: string;
  } | null>(null);

  // Manual input
  const [manualInput, setManualInput] = useState('');

  // Modals
  const [showMergeModal, setShowMergeModal] = useState(false);
  const [existingTodaySessions, setExistingTodaySessions] = useState<DispatchSessionRecord[]>([]);
  const [isSaving, setIsSaving] = useState(false);
  const [directSuccessResult, setDirectSuccessResult] = useState<{
    blob: Blob;
    fileName: string;
    summary: string;
  } | null>(null);

  // Sound feedback synthesizer
  const playAudioFeedback = (type: 'SUCCESS' | 'ERROR') => {
    try {
      const AudioCtx = window.AudioContext || (window as any).webkitAudioContext;
      if (!AudioCtx) return;
      const ctx = new AudioCtx();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.connect(gain);
      gain.connect(ctx.destination);

      if (type === 'SUCCESS') {
        osc.type = 'sine';
        osc.frequency.setValueAtTime(987.77, ctx.currentTime); // B5 crisp beep
        gain.gain.setValueAtTime(0.25, ctx.currentTime);
        gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.12);
        osc.start();
        osc.stop(ctx.currentTime + 0.12);
      } else {
        osc.type = 'sawtooth';
        osc.frequency.setValueAtTime(200, ctx.currentTime); // Low warning buzz
        gain.gain.setValueAtTime(0.35, ctx.currentTime);
        gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.35);
        osc.start();
        osc.stop(ctx.currentTime + 0.35);
      }
    } catch (e) {
      // Audio might be waiting for interaction
    }

    try {
      if (navigator.vibrate) {
        if (type === 'SUCCESS') navigator.vibrate(60);
        else navigator.vibrate([180, 80, 180]);
      }
    } catch (e) {}
  };

  // Adjust defaults when inward sub-batch changes
  const handleInwardSubBatchChange = (sub: 'DCR_PALLET' | 'NON_DCR_PALLET' | 'INVERTER') => {
    setInwardSubBatch(sub);
    if (sub === 'DCR_PALLET') {
      setBrand('Sunvine Solar');
      setWattageOrCap('550W');
      setPalletCapacity(36);
    } else if (sub === 'NON_DCR_PALLET') {
      setBrand('Waaree');
      setWattageOrCap('540W');
      setPalletCapacity(36);
    } else if (sub === 'INVERTER') {
      setBrand('Sunvine Power');
      setWattageOrCap('5kW');
      setPalletCapacity(50);
    }
  };

  // Camera initialization
  useEffect(() => {
    if (!isCameraActive) {
      stopCamera();
      return;
    }

    let isMounted = true;

    Html5Qrcode.getCameras()
      .then(devices => {
        if (!isMounted) return;
        if (devices && devices.length > 0) {
          setCameras(devices);
          const backCam = devices.find(d => /back|rear|environment/i.test(d.label)) || devices[devices.length - 1];
          setCurrentCameraId(backCam.id);
          startCamera(backCam.id);
        } else {
          setCameraError('No camera found on this device');
        }
      })
      .catch(err => {
        if (!isMounted) return;
        console.error('Camera permissions error', err);
        setCameraError('Camera access denied or unavailable. Grant camera permission in Android settings.');
      });

    return () => {
      isMounted = false;
      stopCamera();
    };
  }, [isCameraActive]);

  const startCamera = async (cameraId: string) => {
    try {
      if (scannerRef.current) {
        await stopCamera();
      }

      const qrcode = new Html5Qrcode('continuous-reader');
      scannerRef.current = qrcode;

      const config = {
        fps: 15,
        qrbox: { width: 260, height: 260 },
        aspectRatio: 1.0,
        formatsToSupport: [
          Html5QrcodeSupportedFormats.QR_CODE,
          Html5QrcodeSupportedFormats.CODE_128,
          Html5QrcodeSupportedFormats.CODE_39,
          Html5QrcodeSupportedFormats.EAN_13,
          Html5QrcodeSupportedFormats.DATA_MATRIX,
        ],
      };

      await qrcode.start(
        cameraId,
        config,
        (decodedText) => {
          handleDetectedCode(decodedText);
        },
        () => {
          // Frame scanned without code
        }
      );
      setCameraError('');
    } catch (err: any) {
      console.error('Failed to start continuous camera', err);
      setCameraError('Failed to initialize camera. Try flipping camera or enter serial manually.');
    }
  };

  const stopCamera = async () => {
    if (scannerRef.current) {
      try {
        if (scannerRef.current.isScanning) {
          await scannerRef.current.stop();
        }
        await scannerRef.current.clear();
      } catch (err) {
        console.warn('Camera stop warning', err);
      }
      scannerRef.current = null;
    }
    setTorchOn(false);
  };

  const toggleTorch = async () => {
    if (scannerRef.current && scannerRef.current.isScanning) {
      try {
        const nextState = !torchOn;
        await scannerRef.current.applyVideoConstraints({
          advanced: [{ torch: nextState } as any],
        });
        setTorchOn(nextState);
      } catch (e) {
        console.warn('Torch not supported on this device/camera', e);
      }
    }
  };

  const switchCamera = async () => {
    if (cameras.length <= 1) return;
    const currentIndex = cameras.findIndex(c => c.id === currentCameraId);
    const nextCamera = cameras[(currentIndex + 1) % cameras.length];
    setCurrentCameraId(nextCamera.id);
    await startCamera(nextCamera.id);
  };

  /**
   * Process Scanned Barcode / Multi-serial QR Code
   */
  const handleDetectedCode = async (rawText: string) => {
    if (!rawText || !rawText.trim()) return;

    // Support Master Pallet QR unpacking (lines, commas, pipes)
    const rawLines = rawText.split(/[\r\n,;|]+/).map(s => s.trim()).filter(Boolean);
    const candidateSerials = rawLines.length > 0 ? rawLines : [rawText.trim()];

    for (const raw of candidateSerials) {
      await processSingleSerial(raw);
    }
  };

  const processSingleSerial = async (raw: string) => {
    const norm = normalizeSerial(raw);
    if (!norm) return;

    // Cooldown check (prevent repeated scan within 2.5 seconds)
    const now = Date.now();
    const lastSeen = lastScannedTimeRef.current[norm] || 0;
    if (now - lastSeen < 2500) {
      return;
    }
    lastScannedTimeRef.current[norm] = now;

    // Check if already in current staging batch
    const alreadyInStaging = stagingItems.some(i => i.serialNormalized === norm);
    if (alreadyInStaging) {
      playAudioFeedback('ERROR');
      setLastScanAlert({
        type: 'WARNING',
        text: `Duplicate! Serial ${norm} is already in this batch.`
      });
      return;
    }

    if (scanMode === 'INWARD') {
      // Inward Mode
      const isPanel = inwardSubBatch !== 'INVERTER';
      const dcrType: DcrType = inwardSubBatch === 'DCR_PALLET' ? 'DCR' : 'NON_DCR';
      const itemType: ItemType = isPanel ? 'PANEL' : 'INVERTER';
      const wattNum = parseInt(wattageOrCap.replace(/[^0-9]/g, '')) || 550;

      const newItem: ScannedStagingItem = {
        id: norm,
        rawSerial: raw,
        serialNormalized: norm,
        itemType,
        brandName: brand,
        wattageOrCapacity: wattageOrCap,
        wattageWp: wattNum,
        dcrType,
        scannedAt: new Date().toISOString(),
        stockStatus: 'AVAILABLE'
      };

      playAudioFeedback('SUCCESS');
      setStagingItems(prev => [newItem, ...prev]);
      setLastScanAlert({
        type: 'SUCCESS',
        text: `✓ Added ${norm} (${brand} ${wattageOrCap})`
      });
    } else {
      // Outward Mode: Live verification against Central Stock DB
      const check = await checkSerialStatus(norm);

      if (check.status === 'DISPATCHED') {
        playAudioFeedback('ERROR');
        const alertMsg = `⚠️ ALREADY SOLD! Serial ${norm} was dispatched to ${check.item?.outwardParty || 'Customer'} on ${check.item?.outwardDate || 'earlier date'}.`;
        setLastScanAlert({
          type: 'ERROR',
          text: alertMsg
        });
        return; // Reject dispatch of already sold item
      }

      const isAvail = check.status === 'AVAILABLE';
      const itemType = check.item?.itemType || 'PANEL';
      const itemBrand = check.item?.brandName || 'Sunvine Solar';
      const itemWatt = check.item?.wattageOrCapacity || '550W';
      const itemDcr = check.item?.dcrType || 'DCR';
      const wattNum = check.item?.wattageWp || 550;

      const newItem: ScannedStagingItem = {
        id: norm,
        rawSerial: raw,
        serialNormalized: norm,
        itemType,
        brandName: itemBrand,
        wattageOrCapacity: itemWatt,
        wattageWp: wattNum,
        dcrType: itemDcr,
        scannedAt: new Date().toISOString(),
        stockStatus: isAvail ? 'AVAILABLE' : 'NOT_FOUND',
        warningMessage: !isAvail ? 'Not recorded in inward stock database' : undefined
      };

      if (isAvail) {
        playAudioFeedback('SUCCESS');
        setLastScanAlert({
          type: 'SUCCESS',
          text: `✓ Verified in Stock: ${norm} (${itemBrand} ${itemWatt})`
        });
      } else {
        playAudioFeedback('SUCCESS');
        setLastScanAlert({
          type: 'WARNING',
          text: `ℹ Unrecorded Serial: ${norm} (Added to Dispatch)`
        });
      }

      setStagingItems(prev => [newItem, ...prev]);
    }
  };

  const handleManualAdd = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!manualInput.trim()) return;
    await handleDetectedCode(manualInput);
    setManualInput('');
  };

  const removeItem = (id: string) => {
    setStagingItems(prev => prev.filter(i => i.id !== id));
  };

  const clearStaging = () => {
    if (stagingItems.length === 0) return;
    if (window.confirm(`Clear all ${stagingItems.length} scanned items in this staging tray?`)) {
      setStagingItems([]);
      setLastScanAlert(null);
    }
  };

  /**
   * Save Inward Batch
   */
  const handleSaveInwardBatch = async () => {
    if (stagingItems.length === 0) {
      alert('Please scan at least 1 serial before saving.');
      return;
    }

    setIsSaving(true);
    try {
      const payload = stagingItems.map(item => ({
        rawSerial: item.rawSerial,
        itemType: item.itemType,
        brandName: item.brandName,
        wattageOrCapacity: item.wattageOrCapacity,
        wattageWp: item.wattageWp,
        dcrType: item.dcrType,
        supplierName: supplierName || 'Sunvine Factory Surat',
        challanNo: inwardChallan || undefined
      }));

      const res = await commitInwardBatch(payload);
      alert(`🎉 Inward Batch Saved! ${res.count} items added to Central Database Stock.`);
      setStagingItems([]);
      setLastScanAlert(null);
      if (onStockUpdated) onStockUpdated();
    } catch (e) {
      console.error('Error saving inward batch', e);
      alert('Failed to save inward batch: ' + String(e));
    } finally {
      setIsSaving(false);
    }
  };

  /**
   * Outward: Check for same-party dispatches today, then open Merge Modal or Save
   */
  const handleInitiateOutwardSave = async () => {
    if (!customerName.trim()) {
      alert('Please select or add a Customer / Party Name first.');
      return;
    }
    if (stagingItems.length === 0) {
      alert('Please scan at least 1 item to dispatch.');
      return;
    }

    setIsSaving(true);
    try {
      const today = new Date().toISOString().split('T')[0];
      const existing = await getExistingDispatchesForPartyToday(customerName, today);

      if (existing.length > 0) {
        // Party already had a dispatch today -> Show merge decision modal
        setExistingTodaySessions(existing);
        setShowMergeModal(true);
      } else {
        // First dispatch today for this party -> Commit directly & show Share/Download
        await executeDirectOutwardSave();
      }
    } catch (e) {
      console.error('Error checking existing dispatches', e);
      alert('Error: ' + String(e));
    } finally {
      setIsSaving(false);
    }
  };

  const executeDirectOutwardSave = async () => {
    const today = new Date().toISOString().split('T')[0];
    const { session } = await commitOutwardDispatch({
      partyName: customerName,
      challanNo: outwardChallan || undefined,
      vehicleNo: vehicleNo || undefined,
      items: stagingItems.map(i => ({
        rawSerial: i.rawSerial,
        itemType: i.itemType,
        brandName: i.brandName,
        wattageOrCapacity: i.wattageOrCapacity,
        dcrType: i.dcrType
      }))
    });

    const dispatchItems = await getDispatchItemsForSessions([session.id]);
    const blob = await generateDispatchExcel({
      partyName: customerName,
      dispatchDate: today,
      challanNo: outwardChallan || undefined,
      vehicleNo: vehicleNo || undefined,
      items: dispatchItems,
      isMerged: false
    });

    const cleanParty = customerName.replace(/[^a-zA-Z0-9_-]/g, '_');
    const fileName = `Sunvine_Dispatch_${cleanParty}_${today}.xlsx`;
    const summary = `Sunvine Dispatch for ${customerName}: ${dispatchItems.length} items (${session.totalPanels} panels, ${session.totalInverters} inverters).`;

    setDirectSuccessResult({ blob, fileName, summary });
    if (onStockUpdated) onStockUpdated();
  };

  const handleMergeOption = async (): Promise<Blob> => {
    const today = new Date().toISOString().split('T')[0];
    const { session } = await commitOutwardDispatch({
      partyName: customerName,
      challanNo: outwardChallan || undefined,
      vehicleNo: vehicleNo || undefined,
      items: stagingItems.map(i => ({
        rawSerial: i.rawSerial,
        itemType: i.itemType,
        brandName: i.brandName,
        wattageOrCapacity: i.wattageOrCapacity,
        dcrType: i.dcrType
      }))
    });

    const allSessionIds = [...existingTodaySessions.map(s => s.id), session.id];
    const allItems = await getDispatchItemsForSessions(allSessionIds);

    const blob = await generateDispatchExcel({
      partyName: customerName,
      dispatchDate: today,
      challanNo: outwardChallan || undefined,
      vehicleNo: vehicleNo || undefined,
      sessions: [...existingTodaySessions, session],
      items: allItems,
      isMerged: true
    });

    if (onStockUpdated) onStockUpdated();
    return blob;
  };

  const handleSeparateOption = async (): Promise<Blob> => {
    const today = new Date().toISOString().split('T')[0];
    const { session } = await commitOutwardDispatch({
      partyName: customerName,
      challanNo: outwardChallan || undefined,
      vehicleNo: vehicleNo || undefined,
      items: stagingItems.map(i => ({
        rawSerial: i.rawSerial,
        itemType: i.itemType,
        brandName: i.brandName,
        wattageOrCapacity: i.wattageOrCapacity,
        dcrType: i.dcrType
      }))
    });

    const currentItems = await getDispatchItemsForSessions([session.id]);
    const blob = await generateDispatchExcel({
      partyName: customerName,
      dispatchDate: today,
      challanNo: outwardChallan || undefined,
      vehicleNo: vehicleNo || undefined,
      sessions: [session],
      items: currentItems,
      isMerged: false
    });

    if (onStockUpdated) onStockUpdated();
    return blob;
  };

  const handleFinishOutward = () => {
    setShowMergeModal(false);
    setDirectSuccessResult(null);
    setStagingItems([]);
    setLastScanAlert(null);
    setOutwardChallan('');
    setVehicleNo('');
  };

  // Pallet progress calculation
  const totalPanelsInStaging = stagingItems.filter(i => i.itemType === 'PANEL').length;
  const totalInvertersInStaging = stagingItems.filter(i => i.itemType === 'INVERTER').length;
  const palletProgress = Math.min(100, Math.round((stagingItems.length / (palletCapacity || 36)) * 100));

  return (
    <div className="min-h-full pb-28 pt-2 px-4 max-w-3xl mx-auto space-y-4">
      {/* Mode Switcher: Inward vs Outward */}
      <div className="flex bg-gray-200/80 p-1 rounded-2xl shadow-inner">
        <button
          type="button"
          onClick={() => {
            setScanMode('OUTWARD');
            setLastScanAlert(null);
          }}
          className={`flex-1 flex items-center justify-center gap-2 py-2.5 rounded-xl text-xs font-bold transition-all ${
            scanMode === 'OUTWARD'
              ? 'bg-emerald-600 text-white shadow-md shadow-emerald-600/30'
              : 'text-gray-700 hover:text-gray-900'
          }`}
        >
          <ArrowUpRight className="w-4 h-4" />
          <span>Outward (Party Sale)</span>
        </button>

        <button
          type="button"
          onClick={() => {
            setScanMode('INWARD');
            setLastScanAlert(null);
          }}
          className={`flex-1 flex items-center justify-center gap-2 py-2.5 rounded-xl text-xs font-bold transition-all ${
            scanMode === 'INWARD'
              ? 'bg-blue-600 text-white shadow-md shadow-blue-600/30'
              : 'text-gray-700 hover:text-gray-900'
          }`}
        >
          <ArrowDownLeft className="w-4 h-4" />
          <span>Inward (Purchase Stock)</span>
        </button>
      </div>

      {/* Mode Settings Form */}
      {scanMode === 'INWARD' ? (
        <div className="bg-white p-4 rounded-2xl border border-blue-100 shadow-sm space-y-3 animate-fadeIn">
          <div className="flex items-center justify-between">
            <span className="text-xs font-bold text-blue-900 uppercase tracking-wider flex items-center gap-1.5">
              <Boxes className="w-3.5 h-3.5 text-blue-600" /> Inward Delivery Batch Type
            </span>
            <span className="text-[11px] font-semibold text-blue-700 bg-blue-50 px-2 py-0.5 rounded-md border border-blue-200">
              Direct DB Inward
            </span>
          </div>

          {/* Sub-batch pills */}
          <div className="grid grid-cols-3 gap-2">
            <button
              type="button"
              onClick={() => handleInwardSubBatchChange('DCR_PALLET')}
              className={`p-2 rounded-xl text-center border text-xs font-semibold transition-all ${
                inwardSubBatch === 'DCR_PALLET'
                  ? 'border-emerald-500 bg-emerald-50 text-emerald-800 ring-2 ring-emerald-200'
                  : 'border-gray-200 bg-gray-50 text-gray-700 hover:bg-gray-100'
              }`}
            >
              <div className="font-bold">✓ DCR Pallet</div>
              <div className="text-[10px] text-gray-500">Subsidy Approved</div>
            </button>

            <button
              type="button"
              onClick={() => handleInwardSubBatchChange('NON_DCR_PALLET')}
              className={`p-2 rounded-xl text-center border text-xs font-semibold transition-all ${
                inwardSubBatch === 'NON_DCR_PALLET'
                  ? 'border-emerald-500 bg-emerald-50 text-emerald-800 ring-2 ring-emerald-200'
                  : 'border-gray-200 bg-gray-50 text-gray-700 hover:bg-gray-100'
              }`}
            >
              <div className="font-bold">Non-DCR Pallet</div>
              <div className="text-[10px] text-gray-500">Commercial / Open</div>
            </button>

            <button
              type="button"
              onClick={() => handleInwardSubBatchChange('INVERTER')}
              className={`p-2 rounded-xl text-center border text-xs font-semibold transition-all ${
                inwardSubBatch === 'INVERTER'
                  ? 'border-blue-500 bg-blue-50 text-blue-800 ring-2 ring-blue-200'
                  : 'border-gray-200 bg-gray-50 text-gray-700 hover:bg-gray-100'
              }`}
            >
              <div className="font-bold">Inverter Batch</div>
              <div className="text-[10px] text-gray-500">Solar Inverters</div>
            </button>
          </div>

          {/* Brand, Specs, Supplier Form */}
          <div className="grid grid-cols-2 gap-3 text-xs">
            <div>
              <label className="text-gray-600 block mb-1 font-medium">Brand</label>
              <select
                value={brand}
                onChange={(e) => setBrand(e.target.value)}
                className="w-full p-2 bg-gray-50 border border-gray-200 rounded-xl outline-none focus:border-blue-500 text-xs font-semibold"
              >
                <option value="Sunvine Solar">Sunvine Solar</option>
                <option value="Waaree">Waaree</option>
                <option value="Adani">Adani Solar</option>
                <option value="Goldi">Goldi Solar</option>
                <option value="Vikram">Vikram Solar</option>
                <option value="Rayzon">Rayzon</option>
                <option value="Sunvine Power">Sunvine Power</option>
                <option value="Luminous">Luminous</option>
                <option value="Growatt">Growatt</option>
                <option value="Other">Other</option>
              </select>
            </div>

            <div>
              <label className="text-gray-600 block mb-1 font-medium">
                {inwardSubBatch === 'INVERTER' ? 'Capacity (kW)' : 'Wattage (Wp)'}
              </label>
              <select
                value={wattageOrCap}
                onChange={(e) => setWattageOrCap(e.target.value)}
                className="w-full p-2 bg-gray-50 border border-gray-200 rounded-xl outline-none focus:border-blue-500 text-xs font-semibold"
              >
                {inwardSubBatch === 'INVERTER' ? (
                  <>
                    <option value="3kW">3 kW</option>
                    <option value="5kW">5 kW</option>
                    <option value="8kW">8 kW</option>
                    <option value="10kW">10 kW</option>
                    <option value="15kW">15 kW</option>
                    <option value="20kW">20 kW</option>
                  </>
                ) : (
                  <>
                    <option value="540W">540W Mono PERC</option>
                    <option value="550W">550W TopCon / Bifacial</option>
                    <option value="580W">580W TopCon</option>
                    <option value="600W">600W Bifacial</option>
                    <option value="440W">440W Residential</option>
                  </>
                )}
              </select>
            </div>
          </div>

          <div className="text-xs space-y-2">
            <div>
              <label className="text-gray-600 block mb-1 font-medium">Supplier / Manufacturer</label>
              <PartySelector
                selectedParty={supplierName}
                onSelectParty={setSupplierName}
                partyType="SUPPLIER"
                placeholder="Select or add supplier..."
              />
            </div>

            <div>
              <label className="text-gray-600 block mb-1 font-medium">Inward Challan / Gate Pass No.</label>
              <input
                type="text"
                value={inwardChallan}
                onChange={(e) => setInwardChallan(e.target.value)}
                placeholder="e.g. GRN-2026-088, INV-9901"
                className="w-full p-2 bg-gray-50 border border-gray-200 rounded-xl outline-none focus:border-blue-500 text-xs font-mono"
              />
            </div>
          </div>
        </div>
      ) : (
        <div className="bg-white p-4 rounded-2xl border border-emerald-100 shadow-sm space-y-3 animate-fadeIn">
          <div className="flex items-center justify-between">
            <span className="text-xs font-bold text-emerald-900 uppercase tracking-wider flex items-center gap-1.5">
              <Zap className="w-3.5 h-3.5 text-emerald-600" /> Outward Dispatch Details
            </span>
            <span className="text-[11px] font-semibold text-emerald-700 bg-emerald-50 px-2 py-0.5 rounded-md border border-emerald-200">
              Auto-Generates Excel
            </span>
          </div>

          {/* Customer / Party Dropdown */}
          <div className="text-xs">
            <label className="text-gray-600 block mb-1 font-medium">Customer / Party Name *</label>
            <PartySelector
              selectedParty={customerName}
              onSelectParty={setCustomerName}
              partyType="CUSTOMER"
              placeholder="Search or add customer party..."
            />
          </div>

          {/* Challan & Vehicle */}
          <div className="grid grid-cols-2 gap-3 text-xs">
            <div>
              <label className="text-gray-600 block mb-1 font-medium">Challan / Invoice No</label>
              <input
                type="text"
                value={outwardChallan}
                onChange={(e) => setOutwardChallan(e.target.value)}
                placeholder="e.g. SV-DISP-401"
                className="w-full p-2 bg-gray-50 border border-gray-200 rounded-xl outline-none focus:border-emerald-500 text-xs font-mono"
              />
            </div>

            <div>
              <label className="text-gray-600 block mb-1 font-medium">Vehicle / Truck No</label>
              <input
                type="text"
                value={vehicleNo}
                onChange={(e) => setVehicleNo(e.target.value)}
                placeholder="e.g. GJ-05-BX-1234"
                className="w-full p-2 bg-gray-50 border border-gray-200 rounded-xl outline-none focus:border-emerald-500 text-xs font-mono uppercase"
              />
            </div>
          </div>
        </div>
      )}

      {/* Continuous Camera Viewport */}
      <div className="bg-black rounded-2xl overflow-hidden shadow-lg border border-gray-800 relative">
        <div id="continuous-reader" className="w-full h-56 bg-black flex items-center justify-center relative">
          {cameraError && (
            <div className="p-4 text-center text-white/90 text-xs max-w-xs">
              <AlertCircle className="w-8 h-8 text-rose-500 mx-auto mb-2" />
              <p>{cameraError}</p>
            </div>
          )}
        </div>

        {/* Floating Camera Controls */}
        <div className="absolute top-2.5 right-2.5 flex items-center gap-2 z-10">
          <button
            type="button"
            onClick={toggleTorch}
            className={`p-2 rounded-xl backdrop-blur-md transition-colors ${
              torchOn ? 'bg-amber-400 text-black shadow-lg shadow-amber-400/50' : 'bg-black/50 text-white hover:bg-black/70'
            }`}
            title="Toggle Flashlight"
          >
            <Flashlight className="w-4 h-4" />
          </button>

          {cameras.length > 1 && (
            <button
              type="button"
              onClick={switchCamera}
              className="p-2 rounded-xl bg-black/50 text-white backdrop-blur-md hover:bg-black/70 transition-colors"
              title="Switch Camera"
            >
              <RefreshCw className="w-4 h-4" />
            </button>
          )}
        </div>

        {/* Camera Overlay Status Badge */}
        <div className="absolute bottom-2.5 left-2.5 right-2.5 flex items-center justify-between pointer-events-none">
          <div className="px-2.5 py-1 bg-black/60 backdrop-blur-md text-white rounded-lg text-[11px] font-mono flex items-center gap-1.5">
            <span className="w-2 h-2 rounded-full bg-emerald-400 animate-ping" />
            <span>Continuous Scanner Active</span>
          </div>

          <div className="px-2.5 py-1 bg-black/60 backdrop-blur-md text-white rounded-lg text-[11px] font-bold">
            {stagingItems.length} Scanned
          </div>
        </div>
      </div>

      {/* Instant Feedback Toast */}
      {lastScanAlert && (
        <div
          className={`p-3 rounded-xl border text-xs font-semibold flex items-center justify-between animate-fadeIn ${
            lastScanAlert.type === 'SUCCESS'
              ? 'bg-emerald-50 border-emerald-300 text-emerald-900'
              : lastScanAlert.type === 'WARNING'
              ? 'bg-amber-50 border-amber-300 text-amber-900'
              : 'bg-rose-50 border-rose-300 text-rose-900 animate-pulse'
          }`}
        >
          <div className="flex items-center gap-2">
            {lastScanAlert.type === 'SUCCESS' && <CheckCircle2 className="w-4 h-4 text-emerald-600 shrink-0" />}
            {lastScanAlert.type === 'WARNING' && <AlertTriangle className="w-4 h-4 text-amber-600 shrink-0" />}
            {lastScanAlert.type === 'ERROR' && <AlertCircle className="w-4 h-4 text-rose-600 shrink-0" />}
            <span>{lastScanAlert.text}</span>
          </div>
          <button
            type="button"
            onClick={() => setLastScanAlert(null)}
            className="text-gray-400 hover:text-gray-600 text-xs px-1"
          >
            ✕
          </button>
        </div>
      )}

      {/* Manual / Barcode Gun Input Form */}
      <form onSubmit={handleManualAdd} className="flex gap-2">
        <input
          type="text"
          value={manualInput}
          onChange={(e) => setManualInput(e.target.value)}
          placeholder="Manual serial entry or Gun Scan input..."
          className="flex-1 px-3 py-2 bg-white border border-gray-200 rounded-xl text-xs font-mono uppercase focus:border-emerald-500 focus:ring-1 focus:ring-emerald-200 outline-none shadow-sm"
        />
        <button
          type="submit"
          className="px-4 py-2 bg-gray-900 hover:bg-black text-white rounded-xl text-xs font-semibold shadow-sm flex items-center gap-1 active:scale-95 transition-all"
        >
          <Plus className="w-3.5 h-3.5" />
          <span>Add</span>
        </button>
      </form>

      {/* Pallet / Batch Progress Bar */}
      <div className="bg-white p-3 rounded-2xl border border-gray-200/80 shadow-sm">
        <div className="flex items-center justify-between text-xs mb-1.5">
          <span className="font-semibold text-gray-700">
            {scanMode === 'INWARD' ? `Pallet Progress (${inwardSubBatch})` : `Outward Batch Items`}
          </span>
          <span className="font-bold text-gray-900">
            {stagingItems.length} / {palletCapacity} Items ({palletProgress}%)
          </span>
        </div>
        <div className="w-full h-2 bg-gray-100 rounded-full overflow-hidden">
          <div
            className={`h-full transition-all duration-300 ${
              scanMode === 'INWARD' ? 'bg-blue-600' : 'bg-emerald-600'
            }`}
            style={{ width: `${Math.min(100, palletProgress)}%` }}
          />
        </div>
      </div>

      {/* Staging List Tray */}
      <div className="bg-white rounded-2xl border border-gray-200/80 shadow-sm overflow-hidden">
        <div className="p-3 bg-gray-50/80 border-b border-gray-200/80 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <span className="text-xs font-bold text-gray-800 uppercase tracking-wider">
              Scanned Staging Tray ({stagingItems.length})
            </span>
            {totalPanelsInStaging > 0 && (
              <span className="text-[10px] bg-emerald-100 text-emerald-800 px-2 py-0.5 rounded-full font-bold">
                {totalPanelsInStaging} Panels
              </span>
            )}
            {totalInvertersInStaging > 0 && (
              <span className="text-[10px] bg-blue-100 text-blue-800 px-2 py-0.5 rounded-full font-bold">
                {totalInvertersInStaging} Inverters
              </span>
            )}
          </div>

          {stagingItems.length > 0 && (
            <button
              type="button"
              onClick={clearStaging}
              className="text-[11px] text-rose-600 hover:text-rose-700 font-semibold flex items-center gap-1"
            >
              <Trash2 className="w-3.5 h-3.5" />
              <span>Clear Tray</span>
            </button>
          )}
        </div>

        {stagingItems.length === 0 ? (
          <div className="p-8 text-center text-gray-400 text-xs">
            No items scanned yet. Point the continuous camera at barcodes or QR codes above!
          </div>
        ) : (
          <div className="divide-y divide-gray-100 max-h-64 overflow-y-auto">
            {stagingItems.map((item, idx) => (
              <div key={item.id} className="p-2.5 flex items-center justify-between hover:bg-gray-50/80 text-xs">
                <div className="flex items-center gap-2.5">
                  <span className="w-5 text-center text-[10px] font-mono text-gray-400">
                    {stagingItems.length - idx}
                  </span>
                  <div>
                    <div className="font-mono font-bold text-gray-900">{item.serialNormalized}</div>
                    <div className="text-[11px] text-gray-500">
                      {item.brandName} • {item.wattageOrCapacity} • {item.dcrType}
                      {item.warningMessage && (
                        <span className="text-amber-600 ml-1">({item.warningMessage})</span>
                      )}
                    </div>
                  </div>
                </div>

                <button
                  type="button"
                  onClick={() => removeItem(item.id)}
                  className="p-1.5 text-gray-400 hover:text-rose-600 rounded-lg hover:bg-rose-50 transition-colors"
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              </div>
            ))}
          </div>
        )}
      </div>

      {/* Prominent Save / Complete Batch Action Button */}
      {scanMode === 'INWARD' ? (
        <button
          type="button"
          disabled={isSaving || stagingItems.length === 0}
          onClick={handleSaveInwardBatch}
          className={`w-full py-3.5 px-4 rounded-2xl font-bold text-sm text-white shadow-lg flex items-center justify-center gap-2 transition-all active:scale-95 ${
            stagingItems.length > 0 && !isSaving
              ? 'bg-blue-600 hover:bg-blue-700 shadow-blue-600/30'
              : 'bg-gray-400 cursor-not-allowed'
          }`}
        >
          <Save className="w-4 h-4" />
          <span>Save Inward Batch ({stagingItems.length} Items) to Database</span>
        </button>
      ) : (
        <button
          type="button"
          disabled={isSaving || stagingItems.length === 0 || !customerName.trim()}
          onClick={handleInitiateOutwardSave}
          className={`w-full py-3.5 px-4 rounded-2xl font-bold text-sm text-white shadow-lg flex items-center justify-center gap-2 transition-all active:scale-95 ${
            stagingItems.length > 0 && customerName.trim() && !isSaving
              ? 'bg-emerald-600 hover:bg-emerald-700 shadow-emerald-600/30'
              : 'bg-gray-400 cursor-not-allowed'
          }`}
        >
          <Save className="w-4 h-4" />
          <span>Save & Complete Dispatch ({stagingItems.length} Items)</span>
        </button>
      )}

      {/* Merge Modal (When party had prior dispatches today) */}
      {showMergeModal && (
        <OutwardMergeModal
          partyName={customerName}
          dispatchDate={new Date().toISOString().split('T')[0]}
          existingSessions={existingTodaySessions}
          newItemsCount={stagingItems.length}
          onConfirmMerge={handleMergeOption}
          onConfirmSeparate={handleSeparateOption}
          onClose={() => setShowMergeModal(false)}
          onFinishSession={handleFinishOutward}
        />
      )}

      {/* Direct Success Modal (First dispatch today for party) */}
      {directSuccessResult && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-sm animate-fadeIn">
          <div className="w-full max-w-md bg-white rounded-2xl shadow-2xl p-6 text-center border border-gray-100">
            <div className="w-14 h-14 bg-emerald-100 text-emerald-600 rounded-full flex items-center justify-center mx-auto mb-3 shadow-inner">
              <CheckCircle2 className="w-8 h-8" />
            </div>

            <h3 className="text-xl font-bold text-gray-900 mb-1">
              Outward Dispatch Recorded!
            </h3>
            <p className="text-xs text-gray-500 mb-4">
              Customer: <span className="font-semibold text-gray-800">{customerName}</span>
            </p>

            <div className="bg-gray-50 border border-gray-200 rounded-xl p-3 text-xs text-gray-700 mb-5 text-left font-mono break-all flex items-center gap-2">
              <FileSpreadsheet className="w-4 h-4 text-emerald-600 shrink-0" />
              <span>{directSuccessResult.fileName}</span>
            </div>

            <div className="grid grid-cols-2 gap-3 mb-4">
              <button
                type="button"
                onClick={() => triggerFileShare(directSuccessResult.blob, directSuccessResult.fileName, directSuccessResult.summary)}
                className="py-3 px-4 bg-emerald-600 hover:bg-emerald-700 text-white rounded-xl font-semibold text-xs shadow-md shadow-emerald-600/30 flex items-center justify-center gap-1.5 active:scale-95 transition-all"
              >
                <span>WhatsApp / Share</span>
              </button>

              <button
                type="button"
                onClick={() => triggerFileDownload(directSuccessResult.blob, directSuccessResult.fileName)}
                className="py-3 px-4 bg-gray-900 hover:bg-black text-white rounded-xl font-semibold text-xs shadow-md flex items-center justify-center gap-1.5 active:scale-95 transition-all"
              >
                <span>Download Excel</span>
              </button>
            </div>

            <button
              type="button"
              onClick={handleFinishOutward}
              className="w-full py-2.5 text-xs text-gray-600 hover:text-gray-900 font-semibold border border-gray-200 rounded-xl hover:bg-gray-50 transition-colors"
            >
              Done & Start Next Batch
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
