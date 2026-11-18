import React, { useState } from 'react';
import { SplashScreen } from './SplashScreen';
import { BottomNav, ActiveTab } from './BottomNav';
import { DashboardView } from './DashboardView';
import { ContinuousScanner } from './ContinuousScanner';
import { ShieldCheck, Sparkles } from 'lucide-react';

export function App() {
  const [showSplash, setShowSplash] = useState(true);
  const [activeTab, setActiveTab] = useState<ActiveTab>('dashboard');
  const [stockRefreshTrigger, setStockRefreshTrigger] = useState(0);

  if (showSplash) {
    return <SplashScreen onFinish={() => setShowSplash(false)} />;
  }

  const handleStockUpdated = () => {
    setStockRefreshTrigger(prev => prev + 1);
  };

  return (
    <div className="flex flex-col min-h-screen bg-slate-50 text-gray-900 font-sans selection:bg-emerald-100 selection:text-emerald-900">
      {/* Safe-area notch header */}
      <header
        className="sticky top-0 z-30 bg-white/95 backdrop-blur-md border-b border-gray-200/90 shadow-xs"
        style={{ paddingTop: 'max(env(safe-area-inset-top, 0px), 38px)' }}
      >
        <div className="max-w-3xl mx-auto px-4 py-3 flex items-center justify-between">
          {/* Logo & Company Title */}
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 bg-black rounded-xl p-1.5 flex items-center justify-center shadow-sm">
              <svg viewBox="0 0 100 100" className="w-full h-full fill-none">
                <path
                  d="M 65 15 L 35 15 C 24 15 15 24 15 35 C 15 46 24 55 35 55 L 65 55"
                  stroke="#84cc16"
                  strokeWidth="11"
                  strokeLinecap="round"
                />
                <path
                  d="M 35 85 L 65 85 C 76 85 85 76 85 65 C 85 54 76 45 65 45 L 35 45"
                  stroke="#ffffff"
                  strokeWidth="11"
                  strokeLinecap="round"
                />
              </svg>
            </div>
            <div>
              <div className="flex items-center gap-2">
                <h1 className="text-base font-black tracking-tight text-gray-900 leading-tight">
                  Sunvine Renewable Energy
                </h1>
              </div>
              <p className="text-[11px] font-semibold text-emerald-700 tracking-wide flex items-center gap-1">
                <ShieldCheck className="w-3.5 h-3.5 text-emerald-600 inline" />
                Scanner Bridge • Live Stock Manager
              </p>
            </div>
          </div>

          {/* Quick Tab Indicator / Mode Pill */}
          <div className="hidden sm:flex items-center gap-1.5 px-2.5 py-1 rounded-full bg-emerald-50 text-emerald-800 border border-emerald-200/80 text-xs font-semibold">
            <span className="w-2 h-2 rounded-full bg-emerald-500 animate-pulse" />
            <span>{activeTab === 'dashboard' ? 'Live Dashboard' : 'Continuous Scanner'}</span>
          </div>
        </div>
      </header>

      {/* Main Content Area */}
      <main className="flex-1 w-full max-w-3xl mx-auto">
        {activeTab === 'dashboard' ? (
          <DashboardView key={stockRefreshTrigger} />
        ) : (
          <ContinuousScanner onStockUpdated={handleStockUpdated} />
        )}
      </main>

      {/* Floating Bottom Navigation Dock */}
      <BottomNav
        activeTab={activeTab}
        onChangeTab={(tab) => setActiveTab(tab)}
      />
    </div>
  );
}

export default App;
