import React, { useState, useEffect, useRef } from 'react';
import {
  Sun,
  Barcode,
  ArrowDownLeft,
  ArrowUpRight,
  RotateCcw,
  Wifi,
  WifiOff,
  CheckCircle,
  AlertTriangle,
  XCircle,
  Settings,
  Keyboard,
  LogOut,
  PackageCheck
} from 'lucide-react';
import { api } from './api';
import { localDb, LocalScanRecord } from './db';
import {
  normalizeSerial,
  Brand,
  PanelModel,
  Warehouse,
  Party,
  TransactionType,
  SyncStatus
} from '@sunvine/shared';

// Web Audio API beep synthesizer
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
  // Auth state
  const [token, setToken] = useState<string | null>(api.getToken());
  const [user, setUser] = useState<any>(null);
  const [loginEmail, setLoginEmail] = useState('operator@sunvine.in');
  const [loginPassword, setLoginPassword] = useState('Sunvine@2026');
  const [authError, setAuthError] = useState('');

  // Mode and Master state
  const [mode, setMode] = useState<'INWARD' | 'OUTWARD' | 'RETURN'>('INWARD');
  const [brands, setBrands] = useState<Brand[]>([]);
  const [models, setModels] = useState<PanelModel[]>([]);
  const [warehouses, setWarehouses] = useState<Warehouse[]>([]);
  const [parties, setParties] = useState<Party[]>([]);

  // Batch Context
  const [selectedBrandId, setSelectedBrandId] = useState('');
  const [selectedModelId, setSelectedModelId] = useState('');
  const [selectedWarehouseId, setSelectedWarehouseId] = useState('');
  const [selectedPartyId, setSelectedPartyId] = useState('');
  const [referenceNo, setReferenceNo] = useState('');

  // Scanner Input State
  const [inputValue, setInputValue] = useState('');
  const [softKeyboard, setSoftKeyboard] = useState(false);
  const [isOnline, setIsOnline] = useState(navigator.onLine);
  const [scans, setScans] = useState<LocalScanRecord[]>([]);
  const [lastMessage, setLastMessage] = useState<{ text: string; isError: boolean } | null>(null);

  // Sync / Summary counts
  const [summary, setSummary] = useState<Record<string, number>>({ AVAILABLE: 0, DISPATCHED: 0 });
  const [syncing, setSyncing] = useState(false);

  const inputRef = useRef<HTMLInputElement>(null);

  // Focus lock
  useEffect(() => {
    const keepFocus = () => {
      if (token && document.activeElement !== inputRef.current) {
        inputRef.current?.focus();
      }
    };
    const timer = setInterval(keepFocus, 1000);
    window.addEventListener('click', keepFocus);
    return () => {
      clearInterval(timer);
      window.removeEventListener('click', keepFocus);
    };
  }, [token]);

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
  }, [selectedBrandId, selectedModelId, selectedWarehouseId]);

  // Load masters upon login
  useEffect(() => {
    if (token) {
      loadInitialData();
    }
  }, [token]);

  // Load models whenever brand changes
  useEffect(() => {
    if (selectedBrandId) {
      api.getPanelModels(selectedBrandId).then(res => {
        setModels(res.panelModels);
        if (res.panelModels.length > 0) {
          setSelectedModelId(res.panelModels[0].id);
        }
      }).catch(console.error);
    }
  }, [selectedBrandId]);

  async function loadInitialData() {
    try {
      const [meRes, bRes, wRes, pRes, sRes] = await Promise.all([
        api.getMe(),
        api.getBrands(),
        api.getWarehouses(),
        api.getParties(),
        api.getInventorySummary(),
      ]);
      setUser(meRes.user);
      setBrands(bRes.brands);
      setWarehouses(wRes.warehouses);
      setParties(pRes.parties);
      setSummary(sRes.summary);

      if (bRes.brands.length > 0) setSelectedBrandId(bRes.brands[0].id);
      if (wRes.warehouses.length > 0) setSelectedWarehouseId(wRes.warehouses[0].id);
      if (pRes.parties.length > 0) setSelectedPartyId(pRes.parties[0].id);

      // Load session history from IndexedDB
      const history = await localDb.scans.orderBy('timestamp').reverse().limit(50).toArray();
      setScans(history);
    } catch (e: any) {
      console.error('Failed to load initial data', e);
      if (e.message?.includes('401') || e.message?.includes('UNAUTHORIZED')) {
        handleLogout();
      }
    }
  }

  async function handleLogin(e: React.FormEvent) {
    e.preventDefault();
    setAuthError('');
    try {
      const res = await api.login(loginEmail, loginPassword);
      setToken(res.token);
    } catch (err: any) {
      setAuthError(err.message || 'Login failed');
    }
  }

  function handleLogout() {
    api.setToken(null);
    setToken(null);
    setUser(null);
  }

  async function handleScanSubmit(raw: string) {
    if (!raw || !raw.trim()) return;
    const normalized = normalizeSerial(raw);
    if (!normalized) return;

    const selectedModel = models.find(m => m.id === selectedModelId);
    const wattage = selectedModel ? selectedModel.wattageWp : 550;

    // Check duplicate in current memory / recent scans
    const existing = scans.find(s => s.normalizedSerial === normalized && s.brandId === selectedBrandId);
    if (existing) {
      playFeedback(false);
      setLastMessage({ text: `DUPLICATE SCANNED: ${normalized}`, isError: true });
      return;
    }

    const clientEventId = crypto.randomUUID();
    const newRecord: LocalScanRecord = {
      clientEventId,
      rawSerial: raw,
      normalizedSerial: normalized,
      brandId: selectedBrandId,
      panelModelId: selectedModelId,
      wattageWp: wattage,
      warehouseId: selectedWarehouseId,
      transactionType: mode,
      partyId: selectedPartyId || undefined,
      referenceNo: referenceNo || undefined,
      timestamp: new Date().toISOString(),
      syncStatus: isOnline ? 'PENDING' : (mode === 'OUTWARD' ? 'CONFLICT' : 'LOCAL_SAVED'),
      retryCount: 0,
    };

    // 1. Commit to IndexedDB first (LOCAL SAVED guarantee)
    await localDb.scans.add(newRecord);
    setScans(prev => [newRecord, ...prev]);
    playFeedback(true);
    setLastMessage({ text: `LOCAL SAVED: ${normalized}`, isError: false });

    // 2. If online, trigger cloud sync
    if (isOnline) {
      syncSingleScan(newRecord);
    }
  }

  async function syncSingleScan(scan: LocalScanRecord) {
    if (!user) return;
    try {
      const res = await api.syncBatch({
        organizationId: user.organizationId,
        deviceId: 'BROWSER-GUN-SESSION',
        operatorId: user.id,
        transactionType: scan.transactionType,
        partyId: scan.partyId,
        referenceNo: scan.referenceNo,
        items: [{
          clientEventId: scan.clientEventId,
          rawSerial: scan.rawSerial,
          normalizedSerial: scan.normalizedSerial,
          brandId: scan.brandId,
          panelModelId: scan.panelModelId,
          wattageWp: scan.wattageWp,
          warehouseId: scan.warehouseId,
          timestamp: scan.timestamp,
        }],
      });

      const outcome = res.results[0];
      let newStatus: SyncStatus = 'CLOUD_CONFIRMED';
      let isErr = false;

      if (outcome.status === 'ACCEPTED') {
        newStatus = 'CLOUD_CONFIRMED';
        setLastMessage({ text: `CLOUD CONFIRMED: ${scan.normalizedSerial}`, isError: false });
      } else if (outcome.status === 'DUPLICATE') {
        newStatus = 'REJECTED';
        isErr = true;
        playFeedback(false);
        setLastMessage({ text: `DUPLICATE (Server): ${scan.normalizedSerial}`, isError: true });
      } else if (outcome.status === 'CONFLICT') {
        newStatus = 'CONFLICT';
        isErr = true;
        playFeedback(false);
        setLastMessage({ text: `CONFLICT: ${outcome.errorMessage}`, isError: true });
      } else {
        newStatus = 'REJECTED';
        isErr = true;
        playFeedback(false);
        setLastMessage({ text: `REJECTED: ${outcome.errorMessage || 'Unknown error'}`, isError: true });
      }

      await localDb.scans.update(scan.clientEventId, {
        syncStatus: newStatus,
        errorCode: outcome.errorCode,
        errorMessage: outcome.errorMessage,
      });

      setScans(prev =>
        prev.map(s => s.clientEventId === scan.clientEventId ? { ...s, syncStatus: newStatus, errorMessage: outcome.errorMessage } : s)
      );

      // Refresh inventory summary
      api.getInventorySummary().then(s => setSummary(s.summary)).catch(() => {});
    } catch (err: any) {
      console.warn('Sync failed, kept in local queue', err);
      setLastMessage({ text: `OFFLINE QUEUED: ${scan.normalizedSerial}`, isError: false });
    }
  }

  async function triggerSync() {
    if (syncing || !user) return;
    setSyncing(true);
    try {
      const pendingScans = await localDb.scans.where('syncStatus').equals('LOCAL_SAVED').toArray();
      for (const s of pendingScans) {
        await syncSingleScan(s);
      }
    } finally {
      setSyncing(false);
    }
  }

  // Login Screen
  if (!token) {
    return (
      <div className="min-h-screen bg-[#F8FAF9] flex flex-col justify-center px-4 py-8">
        <div className="max-w-sm w-full mx-auto bg-white rounded-xl shadow-sm border border-gray-200 p-6">
          <div className="flex items-center gap-2 mb-6 text-sunvine-700">
            <Sun className="w-8 h-8 text-sunvine-700" />
            <div>
              <h1 className="font-bold text-lg leading-tight">Sunvine Renewable Energy</h1>
              <p className="text-xs text-gray-500">Scanner Bridge v1.0</p>
            </div>
          </div>

          <form onSubmit={handleLogin} className="space-y-4">
            <div>
              <label className="block text-xs font-semibold text-gray-600 uppercase mb-1">Email or Username</label>
              <input
                type="text"
                value={loginEmail}
                onChange={e => setLoginEmail(e.target.value)}
                className="w-full px-3 py-2 border rounded-lg text-sm outline-none focus:ring-2 focus:ring-sunvine-600 focus:border-transparent"
                required
              />
            </div>
            <div>
              <label className="block text-xs font-semibold text-gray-600 uppercase mb-1">Password</label>
              <input
                type="password"
                value={loginPassword}
                onChange={e => setLoginPassword(e.target.value)}
                className="w-full px-3 py-2 border rounded-lg text-sm outline-none focus:ring-2 focus:ring-sunvine-600 focus:border-transparent"
                required
              />
            </div>

            {authError && (
              <div className="text-xs text-red-600 bg-red-50 p-2 rounded border border-red-200">
                {authError}
              </div>
            )}

            <button
              type="submit"
              className="w-full py-2.5 bg-sunvine-700 hover:bg-sunvine-800 text-white font-semibold rounded-lg text-sm shadow-sm transition"
            >
              Sign In to Scanner Bridge
            </button>
          </form>

          <div className="mt-6 pt-4 border-t text-center text-xs text-gray-400">
            Standard operator accounts: operator@sunvine.in
          </div>
        </div>
      </div>
    );
  }

  // Main Mobile Scanner Interface
  return (
    <div className="min-h-screen bg-[#F8FAF9] flex flex-col max-w-lg mx-auto border-x border-gray-200">
      {/* Top Header Bar */}
      <header className="bg-white border-b border-gray-200 px-4 py-3 flex items-center justify-between sticky top-0 z-20">
        <div className="flex items-center gap-2">
          <Sun className="w-6 h-6 text-sunvine-700" />
          <div>
            <h1 className="font-bold text-sm text-gray-900 leading-tight">Sunvine Renewable Energy</h1>
            <p className="text-[11px] text-gray-500">Scanner Bridge • {user?.username || 'Operator'}</p>
          </div>
        </div>

        <div className="flex items-center gap-2">
          {isOnline ? (
            <span className="flex items-center gap-1 text-[11px] text-sunvine-700 bg-green-50 px-2 py-0.5 rounded-full font-medium">
              <Wifi className="w-3.5 h-3.5" /> Online
            </span>
          ) : (
            <span className="flex items-center gap-1 text-[11px] text-amber-700 bg-amber-50 px-2 py-0.5 rounded-full font-medium">
              <WifiOff className="w-3.5 h-3.5" /> Offline
            </span>
          )}
          <button onClick={handleLogout} className="text-gray-400 hover:text-gray-600 p-1">
            <LogOut className="w-4 h-4" />
          </button>
        </div>
      </header>

      {/* Mode Selector Tabs */}
      <div className="bg-white px-3 py-2 border-b border-gray-200 grid grid-cols-3 gap-2">
        <button
          onClick={() => setMode('INWARD')}
          className={`flex items-center justify-center gap-1.5 py-2 rounded-lg text-xs font-semibold transition ${
            mode === 'INWARD'
              ? 'bg-sunvine-700 text-white shadow-sm'
              : 'bg-gray-100 text-gray-600 hover:bg-gray-200'
          }`}
        >
          <ArrowDownLeft className="w-4 h-4" /> Inward
        </button>

        <button
          onClick={() => setMode('OUTWARD')}
          className={`flex items-center justify-center gap-1.5 py-2 rounded-lg text-xs font-semibold transition ${
            mode === 'OUTWARD'
              ? 'bg-sunvine-700 text-white shadow-sm'
              : 'bg-gray-100 text-gray-600 hover:bg-gray-200'
          }`}
        >
          <ArrowUpRight className="w-4 h-4" /> Outward
        </button>

        <button
          onClick={() => setMode('RETURN')}
          className={`flex items-center justify-center gap-1.5 py-2 rounded-lg text-xs font-semibold transition ${
            mode === 'RETURN'
              ? 'bg-sunvine-700 text-white shadow-sm'
              : 'bg-gray-100 text-gray-600 hover:bg-gray-200'
          }`}
        >
          <RotateCcw className="w-4 h-4" /> Return
        </button>
      </div>

      {/* Stock Summary Strip */}
      <div className="bg-[#FAFDFB] border-b border-gray-200 px-4 py-2 flex items-center justify-between text-xs">
        <div className="flex items-center gap-4">
          <span>Available: <strong className="text-sunvine-700 font-bold">{summary.AVAILABLE || 0}</strong></span>
          <span>Dispatched: <strong className="text-gray-700 font-bold">{summary.DISPATCHED || 0}</strong></span>
        </div>
        <div className="text-[11px] text-gray-500">
          Session Scans: <strong className="text-gray-800">{scans.length}</strong>
        </div>
      </div>

      {/* Active Batch Context Controls */}
      <div className="bg-white p-3 border-b border-gray-200 space-y-2">
        <div className="grid grid-cols-2 gap-2">
          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase">Brand</label>
            <select
              value={selectedBrandId}
              onChange={e => setSelectedBrandId(e.target.value)}
              className="w-full text-xs p-1.5 border rounded bg-white font-medium"
            >
              {brands.map(b => (
                <option key={b.id} value={b.id}>{b.name}</option>
              ))}
            </select>
          </div>

          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase">Warehouse</label>
            <select
              value={selectedWarehouseId}
              onChange={e => setSelectedWarehouseId(e.target.value)}
              className="w-full text-xs p-1.5 border rounded bg-white font-medium"
            >
              {warehouses.map(w => (
                <option key={w.id} value={w.id}>{w.name}</option>
              ))}
            </select>
          </div>
        </div>

        <div className="grid grid-cols-2 gap-2">
          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase">Model / Wattage</label>
            <select
              value={selectedModelId}
              onChange={e => setSelectedModelId(e.target.value)}
              className="w-full text-xs p-1.5 border rounded bg-white font-medium"
            >
              {models.map(m => (
                <option key={m.id} value={m.id}>{m.modelCode} ({m.wattageWp}W)</option>
              ))}
            </select>
          </div>

          <div>
            <label className="text-[11px] font-semibold text-gray-500 uppercase">
              {mode === 'OUTWARD' ? 'Party / Dealer' : 'Supplier / Source'}
            </label>
            <select
              value={selectedPartyId}
              onChange={e => setSelectedPartyId(e.target.value)}
              className="w-full text-xs p-1.5 border rounded bg-white font-medium"
            >
              {parties.map(p => (
                <option key={p.id} value={p.id}>{p.name}</option>
              ))}
            </select>
          </div>
        </div>

        <div>
          <label className="text-[11px] font-semibold text-gray-500 uppercase">Reference / Batch / PO No.</label>
          <input
            type="text"
            placeholder="e.g. GRN-2026-001 or DISP-8801"
            value={referenceNo}
            onChange={e => setReferenceNo(e.target.value)}
            className="w-full text-xs p-1.5 border rounded font-mono"
          />
        </div>
      </div>

      {/* Dedicated Scanner Input Section */}
      <div className="p-3 bg-white border-b border-gray-200">
        <div className="flex items-center justify-between mb-1.5">
          <label className="text-xs font-bold text-sunvine-900 flex items-center gap-1.5">
            <Barcode className="w-4 h-4 text-sunvine-700" />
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
            {softKeyboard ? 'Hide Soft Keyboard' : 'Enable Soft Keyboard'}
          </button>
        </div>

        <input
          ref={inputRef}
          type="text"
          value={inputValue}
          onChange={e => setInputValue(e.target.value)}
          onKeyDown={e => {
            if (e.key === 'Enter') {
              e.preventDefault();
              handleScanSubmit(inputValue);
              setInputValue('');
            }
          }}
          placeholder="Point Bluetooth gun & pull trigger..."
          className="w-full p-3 border-2 border-sunvine-700 rounded-lg text-base font-mono bg-[#FAFDFB] focus:outline-none focus:ring-2 focus:ring-sunvine-600"
          autoComplete="off"
          autoCorrect="off"
          autoCapitalize="off"
          spellCheck="false"
          inputMode={softKeyboard ? 'text' : 'none'}
        />

        {lastMessage && (
          <div
            className={`mt-2 p-2 rounded text-xs font-semibold flex items-center gap-1.5 ${
              lastMessage.isError
                ? 'bg-red-50 text-red-700 border border-red-200'
                : 'bg-green-50 text-green-800 border border-green-200'
            }`}
          >
            {lastMessage.isError ? <AlertTriangle className="w-4 h-4" /> : <CheckCircle className="w-4 h-4" />}
            {lastMessage.text}
          </div>
        )}
      </div>

      {/* Recent Scans Session List */}
      <div className="flex-1 overflow-y-auto p-3 space-y-2">
        <div className="flex items-center justify-between text-xs text-gray-500 font-semibold mb-1">
          <span>Scanned Serials ({scans.length})</span>
          {scans.length > 0 && (
            <button
              onClick={() => {
                if (confirm('Clear local session list?')) {
                  setScans([]);
                }
              }}
              className="text-[11px] text-gray-400 hover:text-gray-600"
            >
              Clear View
            </button>
          )}
        </div>

        {scans.length === 0 ? (
          <div className="text-center py-12 text-gray-400 text-xs">
            <PackageCheck className="w-8 h-8 mx-auto mb-2 text-gray-300" />
            No scans in this session yet. Pull the scanner trigger to record solar panels.
          </div>
        ) : (
          scans.map(s => (
            <div
              key={s.clientEventId}
              className={`p-2.5 bg-white rounded-lg border text-xs flex items-center justify-between shadow-2xs ${
                s.syncStatus === 'REJECTED'
                  ? 'border-red-200 bg-red-50/30'
                  : s.syncStatus === 'CONFLICT'
                  ? 'border-amber-200 bg-amber-50/30'
                  : 'border-gray-200'
              }`}
            >
              <div>
                <div className="font-mono font-bold text-gray-900 text-sm">{s.normalizedSerial}</div>
                <div className="text-[11px] text-gray-500">
                  {s.transactionType} • {new Date(s.timestamp).toLocaleTimeString()}
                </div>
              </div>

              <div>
                {s.syncStatus === 'CLOUD_CONFIRMED' && (
                  <span className="px-2 py-0.5 text-[10px] font-bold rounded-full bg-green-100 text-green-800">
                    CONFIRMED
                  </span>
                )}
                {s.syncStatus === 'LOCAL_SAVED' && (
                  <span className="px-2 py-0.5 text-[10px] font-bold rounded-full bg-blue-100 text-blue-800">
                    LOCAL SAVED
                  </span>
                )}
                {s.syncStatus === 'PENDING' && (
                  <span className="px-2 py-0.5 text-[10px] font-bold rounded-full bg-yellow-100 text-yellow-800">
                    SYNCING...
                  </span>
                )}
                {s.syncStatus === 'CONFLICT' && (
                  <span className="px-2 py-0.5 text-[10px] font-bold rounded-full bg-amber-100 text-amber-800">
                    PROVISIONAL / CONFLICT
                  </span>
                )}
                {s.syncStatus === 'REJECTED' && (
                  <span className="px-2 py-0.5 text-[10px] font-bold rounded-full bg-red-100 text-red-800">
                    {s.errorCode === 'DUPLICATE_SERIAL' ? 'DUPLICATE' : 'REJECTED'}
                  </span>
                )}
              </div>
            </div>
          ))
        )}
      </div>
    </div>
  );
}
