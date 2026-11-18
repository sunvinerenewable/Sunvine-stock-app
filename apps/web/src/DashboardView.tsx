import React, { useState, useEffect } from 'react';
import { 
  Boxes, 
  Zap, 
  Search, 
  RefreshCw, 
  CheckCircle, 
  Truck, 
  ShieldCheck, 
  AlertCircle, 
  Database, 
  Download,
  Filter,
  Layers,
  ChevronRight
} from 'lucide-react';
import { getLiveStockSummary, isSupabaseConfigured } from './supabaseClient';
import { localDb, InventoryStockItem } from './db';
import ExcelJS from 'exceljs';
import { triggerFileDownload } from './excelExportHelper';

export function DashboardView() {
  const [loading, setLoading] = useState(true);
  const [stockSummary, setStockSummary] = useState<any>(null);
  const [searchSerial, setSearchSerial] = useState('');
  const [searchedItem, setSearchedItem] = useState<InventoryStockItem | null | undefined>(undefined);
  const [selectedBrandFilter, setSelectedBrandFilter] = useState('ALL');
  const [selectedDcrFilter, setSelectedDcrFilter] = useState<'ALL' | 'DCR' | 'NON_DCR'>('ALL');
  const [allItems, setAllItems] = useState<InventoryStockItem[]>([]);

  useEffect(() => {
    loadData();
  }, []);

  const loadData = async () => {
    setLoading(true);
    try {
      const summary = await getLiveStockSummary();
      setStockSummary(summary);
      const items = await localDb.inventoryStock.toArray();
      setAllItems(items);
    } catch (e) {
      console.error('Failed to load stock data', e);
    } finally {
      setLoading(false);
    }
  };

  const handleSearch = async (query: string) => {
    const q = query.trim().toUpperCase();
    setSearchSerial(query);
    if (!q) {
      setSearchedItem(undefined);
      return;
    }

    const found = allItems.find(i => 
      i.serialNormalized.includes(q) || 
      i.serialRaw.toUpperCase().includes(q)
    );
    setSearchedItem(found || null);
  };

  const handleExportMasterStock = async () => {
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Sunvine Stock Intelligence';
    workbook.created = new Date();

    const sheet = workbook.addWorksheet('Master Inventory Stock', {
      views: [{ showGridLines: true }]
    });

    sheet.addRow(['SUNVINE RENEWABLE ENERGY - MASTER INVENTORY REPORT']);
    sheet.addRow([`Export Date: ${new Date().toLocaleString()}`, `Total Records: ${allItems.length}`]);
    sheet.addRow([]);

    sheet.getCell('A1').font = { bold: true, size: 14, color: { argb: 'FF15803D' } };

    const header = sheet.addRow([
      'Sr.',
      'Serial Number',
      'Category',
      'Brand',
      'Wattage / Capacity',
      'DCR Type',
      'Stock Status',
      'Inward Date',
      'Inward Supplier',
      'Outward Date',
      'Dispatched Customer',
      'Challan No'
    ]);

    header.eachCell(cell => {
      cell.font = { bold: true, color: { argb: 'FFFFFFFF' } };
      cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF1F2937' } };
    });

    allItems.forEach((item, idx) => {
      sheet.addRow([
        idx + 1,
        item.serialNormalized,
        item.itemType,
        item.brandName,
        item.wattageOrCapacity,
        item.dcrType,
        item.status,
        item.inwardDate,
        item.inwardSupplier || '-',
        item.outwardDate || '-',
        item.outwardParty || '-',
        item.outwardChallan || '-'
      ]);
    });

    sheet.columns = [
      { width: 6 },
      { width: 28 },
      { width: 14 },
      { width: 18 },
      { width: 18 },
      { width: 14 },
      { width: 16 },
      { width: 14 },
      { width: 22 },
      { width: 14 },
      { width: 24 },
      { width: 18 }
    ];

    const buffer = await workbook.xlsx.writeBuffer();
    const blob = new Blob([buffer], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
    triggerFileDownload(blob, `Sunvine_Master_Stock_${new Date().toISOString().split('T')[0]}.xlsx`);
  };

  const filteredItems = allItems.filter(item => {
    if (selectedBrandFilter !== 'ALL' && item.brandName !== selectedBrandFilter) return false;
    if (selectedDcrFilter === 'DCR' && item.dcrType !== 'DCR') return false;
    if (selectedDcrFilter === 'NON_DCR' && item.dcrType !== 'NON_DCR') return false;
    return true;
  });

  const availableFiltered = filteredItems.filter(i => i.status === 'AVAILABLE');
  const dispatchedFiltered = filteredItems.filter(i => i.status === 'DISPATCHED');

  const brandsList = Object.keys(stockSummary?.brandStats || {});

  return (
    <div className="min-h-full pb-28 pt-2 px-4 max-w-3xl mx-auto space-y-4">
      {/* Top Banner / Cloud Status */}
      <div className="flex items-center justify-between bg-white/90 backdrop-blur-sm p-3.5 rounded-2xl border border-gray-200/80 shadow-sm">
        <div className="flex items-center gap-3">
          <div className="p-2 bg-emerald-50 rounded-xl text-emerald-600 border border-emerald-100">
            <Boxes className="w-5 h-5" />
          </div>
          <div>
            <h1 className="text-base font-bold text-gray-900 leading-tight">Live Stock Intelligence</h1>
            <div className="flex items-center gap-1.5 mt-0.5">
              <span className={`w-2 h-2 rounded-full ${isSupabaseConfigured ? 'bg-emerald-500 animate-pulse' : 'bg-blue-500'}`} />
              <span className="text-[11px] font-medium text-gray-500">
                {isSupabaseConfigured ? 'Supabase Central DB Online' : 'Local IndexedDB Cache Active'}
              </span>
            </div>
          </div>
        </div>

        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={loadData}
            disabled={loading}
            className="p-2 rounded-xl border border-gray-200 hover:bg-gray-100 text-gray-600 transition-colors"
            title="Refresh Live Data"
          >
            <RefreshCw className={`w-4 h-4 ${loading ? 'animate-spin' : ''}`} />
          </button>
          <button
            type="button"
            onClick={handleExportMasterStock}
            className="flex items-center gap-1.5 py-1.5 px-3 bg-emerald-600 hover:bg-emerald-700 text-white rounded-xl text-xs font-semibold shadow-sm transition-all active:scale-95"
            title="Download Full Master Stock Excel"
          >
            <Download className="w-3.5 h-3.5" />
            <span>Master Excel</span>
          </button>
        </div>
      </div>

      {/* KPI Cards: Solar Panels & Inverters */}
      <div className="grid grid-cols-2 gap-3">
        {/* Panel KPI */}
        <div className="bg-gradient-to-br from-white to-emerald-50/40 p-4 rounded-2xl border border-emerald-100 shadow-sm relative overflow-hidden">
          <div className="flex items-center justify-between mb-2">
            <span className="text-xs font-bold text-emerald-800 uppercase tracking-wider flex items-center gap-1">
              <Zap className="w-3.5 h-3.5 text-emerald-600" /> Solar Panels
            </span>
            <span className="text-[10px] bg-emerald-100 text-emerald-800 px-2 py-0.5 rounded-full font-bold">
              {stockSummary?.panels?.available || 0} Avail
            </span>
          </div>
          <div className="text-2xl font-black text-gray-900">
            {stockSummary?.panels?.total || 0}
            <span className="text-xs font-medium text-gray-500 ml-1">total units</span>
          </div>

          <div className="mt-3 pt-2.5 border-t border-emerald-100/80 flex items-center justify-between text-[11px]">
            <div className="text-emerald-700 font-semibold">
              <span className="font-bold">{stockSummary?.panels?.dcrCount || 0}</span> DCR
            </div>
            <div className="text-gray-500">
              <span className="font-semibold text-gray-700">{stockSummary?.panels?.nonDcrCount || 0}</span> Non-DCR
            </div>
            <div className="text-rose-600 font-medium">
              <span className="font-bold">{stockSummary?.panels?.dispatched || 0}</span> Sold
            </div>
          </div>
        </div>

        {/* Inverter KPI */}
        <div className="bg-gradient-to-br from-white to-blue-50/40 p-4 rounded-2xl border border-blue-100 shadow-sm relative overflow-hidden">
          <div className="flex items-center justify-between mb-2">
            <span className="text-xs font-bold text-blue-800 uppercase tracking-wider flex items-center gap-1">
              <Boxes className="w-3.5 h-3.5 text-blue-600" /> Inverters
            </span>
            <span className="text-[10px] bg-blue-100 text-blue-800 px-2 py-0.5 rounded-full font-bold">
              {stockSummary?.inverters?.available || 0} Avail
            </span>
          </div>
          <div className="text-2xl font-black text-gray-900">
            {stockSummary?.inverters?.total || 0}
            <span className="text-xs font-medium text-gray-500 ml-1">total units</span>
          </div>

          <div className="mt-3 pt-2.5 border-t border-blue-100/80 flex items-center justify-between text-[11px]">
            <div className="text-emerald-700 font-semibold">
              <span className="font-bold">{stockSummary?.inverters?.available || 0}</span> in Stock
            </div>
            <div className="text-rose-600 font-medium">
              <span className="font-bold">{stockSummary?.inverters?.dispatched || 0}</span> Dispatched
            </div>
          </div>
        </div>
      </div>

      {/* Serial Instant Lookup Inspector */}
      <div className="bg-white p-4 rounded-2xl border border-gray-200/80 shadow-sm">
        <label className="text-xs font-bold text-gray-800 uppercase tracking-wider flex items-center gap-1.5 mb-2">
          <Search className="w-3.5 h-3.5 text-gray-500" /> Live Serial Inspector
        </label>
        <div className="relative">
          <input
            type="text"
            value={searchSerial}
            onChange={(e) => handleSearch(e.target.value)}
            placeholder="Type or scan serial (e.g. SNV-2026-9901)..."
            className="w-full pl-9 pr-4 py-2.5 bg-gray-50 border border-gray-200 rounded-xl text-sm font-mono focus:bg-white focus:border-emerald-500 focus:ring-2 focus:ring-emerald-200 outline-none transition-all uppercase"
          />
          <Search className="w-4 h-4 text-gray-400 absolute left-3 top-3" />
        </div>

        {searchSerial && searchedItem !== undefined && (
          <div className="mt-3 animate-fadeIn">
            {searchedItem ? (
              <div className={`p-3.5 rounded-xl border text-xs ${
                searchedItem.status === 'AVAILABLE'
                  ? 'bg-emerald-50/70 border-emerald-200 text-emerald-950'
                  : 'bg-rose-50/70 border-rose-200 text-rose-950'
              }`}>
                <div className="flex items-center justify-between mb-2">
                  <span className="font-mono font-bold text-sm">{searchedItem.serialNormalized}</span>
                  <span className={`px-2 py-0.5 rounded-full font-bold text-[10px] ${
                    searchedItem.status === 'AVAILABLE'
                      ? 'bg-emerald-600 text-white'
                      : 'bg-rose-600 text-white'
                  }`}>
                    {searchedItem.status === 'AVAILABLE' ? 'IN WAREHOUSE STOCK' : 'ALREADY SOLD / DISPATCHED'}
                  </span>
                </div>

                <div className="grid grid-cols-2 gap-2 text-[11px] mb-2">
                  <div>
                    <span className="text-gray-500 block">Brand & Specs:</span>
                    <span className="font-semibold">{searchedItem.brandName} • {searchedItem.wattageOrCapacity} ({searchedItem.dcrType})</span>
                  </div>
                  <div>
                    <span className="text-gray-500 block">Inward Date & Supplier:</span>
                    <span className="font-semibold">{searchedItem.inwardDate} • {searchedItem.inwardSupplier || 'Central'}</span>
                  </div>
                </div>

                {searchedItem.status === 'DISPATCHED' && (
                  <div className="pt-2 border-t border-rose-200 flex flex-wrap gap-x-4 gap-y-1 text-[11px]">
                    <div>
                      <span className="text-rose-700 font-medium">Sold To Party: </span>
                      <span className="font-bold text-rose-950">{searchedItem.outwardParty || 'Unknown'}</span>
                    </div>
                    <div>
                      <span className="text-rose-700 font-medium">Date: </span>
                      <span className="font-semibold text-rose-950">{searchedItem.outwardDate}</span>
                    </div>
                    {searchedItem.outwardChallan && (
                      <div>
                        <span className="text-rose-700 font-medium">Challan: </span>
                        <span className="font-mono text-rose-950">{searchedItem.outwardChallan}</span>
                      </div>
                    )}
                  </div>
                )}
              </div>
            ) : (
              <div className="p-3 bg-amber-50 border border-amber-200 rounded-xl text-amber-800 text-xs flex items-center gap-2">
                <AlertCircle className="w-4 h-4 shrink-0" />
                <span>Serial <strong>"{searchSerial.toUpperCase()}"</strong> record not found in system database.</span>
              </div>
            )}
          </div>
        )}
      </div>

      {/* Brand & Wattage Stock Matrix */}
      <div className="bg-white p-4 rounded-2xl border border-gray-200/80 shadow-sm space-y-3">
        <div className="flex items-center justify-between">
          <h2 className="text-xs font-bold text-gray-800 uppercase tracking-wider flex items-center gap-1.5">
            <Layers className="w-3.5 h-3.5 text-gray-500" /> Stock by Brand & Category
          </h2>
          <span className="text-xs text-gray-500">
            Showing {filteredItems.length} items
          </span>
        </div>

        {/* Filter Pills */}
        <div className="flex flex-wrap gap-1.5 pt-1">
          <button
            type="button"
            onClick={() => setSelectedBrandFilter('ALL')}
            className={`px-3 py-1 rounded-lg text-xs font-medium transition-colors ${
              selectedBrandFilter === 'ALL'
                ? 'bg-gray-900 text-white'
                : 'bg-gray-100 text-gray-600 hover:bg-gray-200'
            }`}
          >
            All Brands
          </button>
          {brandsList.map(b => (
            <button
              key={b}
              type="button"
              onClick={() => setSelectedBrandFilter(b)}
              className={`px-3 py-1 rounded-lg text-xs font-medium transition-colors ${
                selectedBrandFilter === b
                  ? 'bg-emerald-600 text-white'
                  : 'bg-gray-100 text-gray-600 hover:bg-gray-200'
              }`}
            >
              {b}
            </button>
          ))}
        </div>

        <div className="flex gap-2 pt-1 border-t border-gray-100">
          <button
            type="button"
            onClick={() => setSelectedDcrFilter('ALL')}
            className={`px-2.5 py-1 rounded-md text-[11px] font-medium ${
              selectedDcrFilter === 'ALL' ? 'bg-gray-200 text-gray-800 font-bold' : 'text-gray-500'
            }`}
          >
            All Types
          </button>
          <button
            type="button"
            onClick={() => setSelectedDcrFilter('DCR')}
            className={`px-2.5 py-1 rounded-md text-[11px] font-medium ${
              selectedDcrFilter === 'DCR' ? 'bg-emerald-100 text-emerald-800 font-bold' : 'text-gray-500'
            }`}
          >
            ✓ DCR Subsidy
          </button>
          <button
            type="button"
            onClick={() => setSelectedDcrFilter('NON_DCR')}
            className={`px-2.5 py-1 rounded-md text-[11px] font-medium ${
              selectedDcrFilter === 'NON_DCR' ? 'bg-gray-200 text-gray-800 font-bold' : 'text-gray-500'
            }`}
          >
            Non-DCR
          </button>
        </div>

        {/* Brand Group Cards */}
        <div className="space-y-2.5 pt-2">
          {brandsList.length === 0 ? (
            <div className="text-center py-8 text-gray-400 text-xs">
              No stock data recorded yet. Start scanning inward items in the Scanner tab!
            </div>
          ) : (
            brandsList
              .filter(b => selectedBrandFilter === 'ALL' || selectedBrandFilter === b)
              .map(brandName => {
                const stat = stockSummary?.brandStats?.[brandName];
                if (!stat) return null;

                const brandItems = filteredItems.filter(i => i.brandName === brandName);
                if (brandItems.length === 0 && selectedBrandFilter !== 'ALL') return null;

                const avail = brandItems.filter(i => i.status === 'AVAILABLE').length;
                const sold = brandItems.filter(i => i.status === 'DISPATCHED').length;

                return (
                  <div key={brandName} className="p-3 bg-gray-50/70 border border-gray-200/90 rounded-xl hover:bg-gray-50 transition-colors">
                    <div className="flex items-center justify-between mb-2">
                      <div className="flex items-center gap-2">
                        <span className="font-bold text-gray-900 text-sm">{brandName}</span>
                        <span className="text-[10px] bg-emerald-100 text-emerald-800 px-2 py-0.5 rounded-full font-semibold">
                          {avail} In Stock
                        </span>
                      </div>
                      <span className="text-xs text-gray-500">
                        {brandItems.length} total units ({sold} sold)
                      </span>
                    </div>

                    {/* Breakdown by wattage */}
                    <div className="grid grid-cols-2 sm:grid-cols-3 gap-1.5 text-xs text-gray-700">
                      {Object.entries(stat.panels || {}).map(([watt, count]: [string, any]) => (
                        <div key={watt} className="bg-white p-2 rounded-lg border border-gray-200/60 flex items-center justify-between">
                          <span className="text-gray-600 font-mono text-[11px]">{watt}</span>
                          <span className="font-bold text-gray-900">{count} units</span>
                        </div>
                      ))}
                      {Object.entries(stat.inverters || {}).map(([cap, count]: [string, any]) => (
                        <div key={cap} className="bg-white p-2 rounded-lg border border-blue-200/60 flex items-center justify-between">
                          <span className="text-blue-700 font-mono text-[11px]">{cap} Inv</span>
                          <span className="font-bold text-blue-900">{count} units</span>
                        </div>
                      ))}
                    </div>
                  </div>
                );
              })
          )}
        </div>
      </div>
    </div>
  );
}
