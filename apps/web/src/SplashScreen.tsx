import React, { useEffect, useState } from 'react';

interface SplashScreenProps {
  onFinish: () => void;
}

export function SplashScreen({ onFinish }: SplashScreenProps) {
  // Steps:
  // 0: Symbol in center (0 - 400ms)
  // 1: Scanner laser beam sweeps down across 'S' symbol (400ms - 1500ms)
  // 2: Scan success BEEP + laser lock (1500ms - 1800ms)
  // 3: 'SUNVINE RENEWABLE' text smoothly reveals beside symbol with fluid ease (1800ms - 2900ms)
  // 4: 'Scan with Sunvine' title fades in gently (2900ms - 4200ms)
  // 5: Finish & enter app (4200ms)
  const [step, setStep] = useState<number>(0);

  useEffect(() => {
    const t1 = setTimeout(() => setStep(1), 400);   // Laser starts sweeping
    const t2 = setTimeout(() => {
      setStep(2);                                    // Beep & scan locked
      playScannerBeep();
    }, 1500);
    const t3 = setTimeout(() => setStep(3), 1800);  // Smooth fluid reveal
    const t4 = setTimeout(() => setStep(4), 2800);  // "Scan with Sunvine" fades in
    const t5 = setTimeout(() => onFinish(), 4300);  // Enter main app

    return () => {
      clearTimeout(t1);
      clearTimeout(t2);
      clearTimeout(t3);
      clearTimeout(t4);
      clearTimeout(t5);
    };
  }, [onFinish]);

  // Clean realistic barcode scanner beep
  const playScannerBeep = () => {
    try {
      const AudioCtx = window.AudioContext || (window as any).webkitAudioContext;
      if (!AudioCtx) return;
      const ctx = new AudioCtx();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();

      osc.type = 'sine';
      osc.frequency.setValueAtTime(1760, ctx.currentTime); // High-pitched crisp POS beep
      gain.gain.setValueAtTime(0.25, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.1);

      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      osc.stop(ctx.currentTime + 0.1);
    } catch (e) {
      // Audio autoplay policy
    }
  };

  return (
    <div
      onClick={onFinish}
      className="fixed inset-0 z-50 flex flex-col justify-between items-center bg-white text-gray-900 p-6 select-none cursor-pointer overflow-hidden"
    >
      {/* Top Header */}
      <div className="w-full max-w-lg flex items-center justify-between text-xs text-gray-400 pt-2">
        <span className="font-mono text-[11px] tracking-wider text-gray-400">
          SUNVINE SCANNER
        </span>
        <button
          onClick={(e) => {
            e.stopPropagation();
            onFinish();
          }}
          className="text-[12px] font-medium text-gray-500 hover:text-gray-800 transition px-2 py-1 rounded"
        >
          Skip →
        </button>
      </div>

      {/* Center Stage: Scanner & Brand Reveal */}
      <div className="flex-1 flex flex-col items-center justify-center w-full max-w-xl px-4">
        {/* Horizontal Brand Container (Always in one row on mobile and desktop) */}
        <div className="flex flex-row items-center justify-center gap-2.5 sm:gap-4">
          {/* Symbol Container (Target of the laser scanner) */}
          <div className="relative shrink-0 flex items-center justify-center p-1">
            {/* The 'S' Symbol Image */}
            <img
              src="/sunvine-symbol.png"
              alt="Sunvine Symbol"
              className={`h-16 sm:h-20 w-auto object-contain transition-transform duration-700 ease-out ${
                step >= 2 ? 'scale-105' : 'scale-100'
              }`}
            />

            {/* Realistic Barcode Scanner Red Laser Beam */}
            {step === 1 && (
              <div className="absolute inset-x-0 pointer-events-none animate-laser-sweep">
                <div className="w-full h-[2.5px] bg-red-600 shadow-[0_0_8px_#EF4444,0_0_16px_#DC2626]" />
                <div className="w-full h-4 bg-gradient-to-b from-red-500/20 to-transparent" />
              </div>
            )}

            {/* Green Flash on Successful Scan */}
            {step === 2 && (
              <div className="absolute inset-0 bg-green-500/20 rounded-lg animate-ping pointer-events-none" />
            )}
          </div>

          {/* 'SUNVINE RENEWABLE' Text: Fluid Decoded Reveal beside S Symbol */}
          <div
            className={`flex items-center overflow-hidden transition-all duration-1000 ease-[cubic-bezier(0.16,1,0.3,1)] ${
              step >= 3
                ? 'max-w-[340px] sm:max-w-[440px] opacity-100 translate-x-0 scale-100'
                : 'max-w-0 opacity-0 -translate-x-6 scale-95'
            }`}
          >
            <img
              src="/sunvine-text.png"
              alt="Sunvine Renewable"
              className="h-14 sm:h-18 w-auto max-w-none object-contain"
            />
          </div>
        </div>

        {/* Clean, Simple Typography Tagline: Only "Scan with Sunvine" */}
        <div
          className={`mt-8 text-center transition-all duration-1000 ease-[cubic-bezier(0.16,1,0.3,1)] ${
            step >= 4 ? 'opacity-100 translate-y-0' : 'opacity-0 translate-y-3'
          }`}
        >
          <h2 className="text-base sm:text-lg font-semibold tracking-wide text-gray-800">
            Scan with Sunvine
          </h2>
        </div>
      </div>

      {/* Footer Hint */}
      <div className="w-full max-w-lg flex items-center justify-between text-[11px] text-gray-400 border-t border-gray-100 pt-3">
        <span className="font-mono text-[10px] text-green-700 font-medium">
          {step >= 2 ? '● System Ready' : 'Scanning Symbol...'}
        </span>
        <span className="text-gray-400 text-[10px]">Tap anywhere to continue</span>
      </div>

      {/* Laser Sweep Animation */}
      <style>{`
        @keyframes laserSweep {
          0% {
            top: 2%;
            opacity: 0.9;
          }
          50% {
            top: 88%;
            opacity: 1;
          }
          100% {
            top: 2%;
            opacity: 0.9;
          }
        }
        .animate-laser-sweep {
          animation: laserSweep 1.0s ease-in-out infinite;
        }
      `}</style>
    </div>
  );
}
