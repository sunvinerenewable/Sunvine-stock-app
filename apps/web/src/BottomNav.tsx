import React from 'react';
import { LayoutDashboard, ScanLine } from 'lucide-react';

export type ActiveTab = 'dashboard' | 'scanner';

interface BottomNavProps {
  activeTab: ActiveTab;
  onChangeTab: (tab: ActiveTab) => void;
  stagingCount?: number;
}

export function BottomNav({ activeTab, onChangeTab, stagingCount = 0 }: BottomNavProps) {
  return (
    <div className="fixed bottom-0 left-0 right-0 z-40 flex justify-center pb-safe pointer-events-none">
      <div className="pointer-events-auto mb-3 mx-4 w-full max-w-md bg-white/95 backdrop-blur-md rounded-2xl shadow-2xl border border-gray-200/90 px-3 py-2 flex items-center justify-around transition-all duration-200">
        {/* Dashboard Tab */}
        <button
          type="button"
          onClick={() => onChangeTab('dashboard')}
          className={`flex-1 flex flex-col items-center justify-center py-2 px-3 rounded-xl transition-all duration-150 ${
            activeTab === 'dashboard'
              ? 'bg-emerald-600 text-white font-semibold shadow-md shadow-emerald-600/30'
              : 'text-gray-500 hover:text-gray-900 hover:bg-gray-100/80'
          }`}
        >
          <LayoutDashboard className={`w-5 h-5 mb-1 ${activeTab === 'dashboard' ? 'stroke-[2.5]' : 'stroke-[1.8]'}`} />
          <span className="text-xs tracking-tight">Stock Dashboard</span>
        </button>

        <div className="w-[1px] h-7 bg-gray-200 mx-1"></div>

        {/* Scanner Tab */}
        <button
          type="button"
          onClick={() => onChangeTab('scanner')}
          className={`flex-1 flex flex-col items-center justify-center py-2 px-3 rounded-xl relative transition-all duration-150 ${
            activeTab === 'scanner'
              ? 'bg-emerald-600 text-white font-semibold shadow-md shadow-emerald-600/30'
              : 'text-gray-500 hover:text-gray-900 hover:bg-gray-100/80'
          }`}
        >
          <div className="relative">
            <ScanLine className={`w-5 h-5 mb-1 ${activeTab === 'scanner' ? 'stroke-[2.5]' : 'stroke-[1.8]'}`} />
            {stagingCount > 0 && (
              <span className="absolute -top-1 -right-3 px-1.5 py-0.2 bg-amber-500 text-white text-[10px] font-bold rounded-full animate-pulse border-2 border-white">
                {stagingCount}
              </span>
            )}
          </div>
          <span className="text-xs tracking-tight">Continuous Scanner</span>
        </button>
      </div>
    </div>
  );
}
