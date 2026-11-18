import React, { useState } from 'react';
import { Layers, FileSpreadsheet, Share2, Download, CheckCircle2, AlertTriangle, X } from 'lucide-react';
import { DispatchSessionRecord } from './db';
import { triggerFileDownload, triggerFileShare } from './excelExportHelper';

interface OutwardMergeModalProps {
  partyName: string;
  dispatchDate: string;
  existingSessions: DispatchSessionRecord[];
  newItemsCount: number;
  onConfirmMerge: () => Promise<Blob>;
  onConfirmSeparate: () => Promise<Blob>;
  onClose: () => void;
  onFinishSession: () => void;
}

export function OutwardMergeModal({
  partyName,
  dispatchDate,
  existingSessions,
  newItemsCount,
  onConfirmMerge,
  onConfirmSeparate,
  onClose,
  onFinishSession
}: OutwardMergeModalProps) {
  const [step, setStep] = useState<'DECISION' | 'SUCCESS'>('DECISION');
  const [isProcessing, setIsProcessing] = useState(false);
  const [generatedBlob, setGeneratedBlob] = useState<Blob | null>(null);
  const [generatedFileName, setGeneratedFileName] = useState('');
  const [dispatchTypeLabel, setDispatchTypeLabel] = useState('');

  const totalPreviousPanels = existingSessions.reduce((acc, s) => acc + s.totalPanels, 0);
  const totalPreviousInverters = existingSessions.reduce((acc, s) => acc + s.totalInverters, 0);

  const handleDecision = async (merge: boolean) => {
    setIsProcessing(true);
    try {
      let blob: Blob;
      let fName = '';
      const cleanParty = partyName.replace(/[^a-zA-Z0-9_-]/g, '_');

      if (merge) {
        blob = await onConfirmMerge();
        fName = `Sunvine_Dispatch_${cleanParty}_${dispatchDate}_MERGED.xlsx`;
        setDispatchTypeLabel('Merged Cumulative Sheet');
      } else {
        blob = await onConfirmSeparate();
        const batchNum = existingSessions.length + 1;
        fName = `Sunvine_Dispatch_${cleanParty}_${dispatchDate}_Batch${batchNum}.xlsx`;
        setDispatchTypeLabel(`Separate Batch #${batchNum}`);
      }

      setGeneratedBlob(blob);
      setGeneratedFileName(fName);
      setStep('SUCCESS');
    } catch (e) {
      console.error('Failed to generate outward excel', e);
      alert('Error generating Excel file: ' + String(e));
    } finally {
      setIsProcessing(false);
    }
  };

  const handleShare = async () => {
    if (!generatedBlob) return;
    const summary = `Sunvine Solar Dispatch for ${partyName} (${dispatchDate}). File: ${generatedFileName}`;
    await triggerFileShare(generatedBlob, generatedFileName, summary);
  };

  const handleDownload = () => {
    if (!generatedBlob) return;
    triggerFileDownload(generatedBlob, generatedFileName);
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-sm animate-fadeIn">
      <div className="w-full max-w-lg bg-white rounded-2xl shadow-2xl overflow-hidden border border-gray-100">
        
        {step === 'DECISION' && (
          <div className="p-6">
            <div className="flex items-start gap-3.5 mb-4">
              <div className="p-2.5 bg-amber-50 rounded-xl text-amber-600 border border-amber-200">
                <AlertTriangle className="w-6 h-6" />
              </div>
              <div className="flex-1">
                <h3 className="text-lg font-bold text-gray-900">
                  Multiple Dispatches for Party Today!
                </h3>
                <p className="text-xs text-gray-500 mt-0.5">
                  Party: <span className="font-semibold text-gray-800">{partyName}</span> | Date: {dispatchDate}
                </p>
              </div>
              <button
                type="button"
                onClick={onClose}
                className="p-1.5 text-gray-400 hover:text-gray-600 rounded-lg hover:bg-gray-100"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="p-3.5 bg-gray-50 rounded-xl border border-gray-200/80 mb-5 text-sm text-gray-700">
              <div className="flex justify-between items-center mb-1">
                <span className="text-gray-500">Today's Previous Dispatches:</span>
                <span className="font-semibold text-gray-800">{existingSessions.length} session(s)</span>
              </div>
              <div className="flex justify-between items-center mb-1">
                <span className="text-gray-500">Previously Dispatched:</span>
                <span className="font-medium text-gray-800">{totalPreviousPanels} Panels, {totalPreviousInverters} Inverters</span>
              </div>
              <div className="flex justify-between items-center pt-1 border-t border-gray-200">
                <span className="text-emerald-700 font-medium">New Scanned Batch:</span>
                <span className="font-bold text-emerald-700">+{newItemsCount} Items</span>
              </div>
            </div>

            <p className="text-xs text-gray-600 mb-4 font-medium">
              Aap is customer ka data kaise record & export karna chahte hain?
            </p>

            <div className="space-y-3">
              {/* Option 1: Merge into Today's Master Customer Sheet */}
              <button
                type="button"
                disabled={isProcessing}
                onClick={() => handleDecision(true)}
                className="w-full flex items-start gap-3.5 p-4 rounded-xl border-2 border-emerald-500 bg-emerald-50/50 hover:bg-emerald-50 text-left transition-colors group"
              >
                <div className="p-2 bg-emerald-600 text-white rounded-lg mt-0.5 shadow-sm group-hover:scale-105 transition-transform">
                  <Layers className="w-5 h-5" />
                </div>
                <div className="flex-1">
                  <div className="flex items-center justify-between">
                    <span className="font-bold text-gray-900 text-sm">
                      Single Consolidated Sheet (Merge All Today)
                    </span>
                    <span className="text-[11px] font-semibold text-emerald-700 bg-emerald-100 px-2 py-0.5 rounded-full">
                      Recommended
                    </span>
                  </div>
                  <p className="text-xs text-gray-600 mt-1 leading-relaxed">
                    Aaj ke pehle wale dispatch aur is naye scan ko ek hi final Excel sheet mein jod dega.
                  </p>
                </div>
              </button>

              {/* Option 2: Create Separate Excel Sheet */}
              <button
                type="button"
                disabled={isProcessing}
                onClick={() => handleDecision(false)}
                className="w-full flex items-start gap-3.5 p-4 rounded-xl border border-gray-300 hover:border-gray-400 bg-white hover:bg-gray-50 text-left transition-colors group"
              >
                <div className="p-2 bg-gray-600 text-white rounded-lg mt-0.5 shadow-sm group-hover:scale-105 transition-transform">
                  <FileSpreadsheet className="w-5 h-5" />
                </div>
                <div className="flex-1">
                  <span className="font-bold text-gray-900 text-sm">
                    Create Separate Excel Sheet (Batch #{existingSessions.length + 1})
                  </span>
                  <p className="text-xs text-gray-600 mt-1 leading-relaxed">
                    Is scan ki bilkul alag Excel banegi (e.g. agar alag challan ya gaadi me maal ja raha ho).
                  </p>
                </div>
              </button>
            </div>
          </div>
        )}

        {step === 'SUCCESS' && (
          <div className="p-6 text-center">
            <div className="w-14 h-14 bg-emerald-100 text-emerald-600 rounded-full flex items-center justify-center mx-auto mb-3 shadow-inner">
              <CheckCircle2 className="w-8 h-8" />
            </div>

            <h3 className="text-xl font-bold text-gray-900 mb-1">
              Dispatch Saved Successfully!
            </h3>
            <p className="text-xs text-gray-500 mb-4">
              Customer: <span className="font-semibold text-gray-800">{partyName}</span> ({dispatchTypeLabel})
            </p>

            <div className="bg-gray-50 border border-gray-200 rounded-xl p-3 text-xs text-gray-700 mb-5 text-left font-mono break-all flex items-center gap-2">
              <FileSpreadsheet className="w-4 h-4 text-emerald-600 shrink-0" />
              <span>{generatedFileName}</span>
            </div>

            {/* Action Buttons: WhatsApp Share & Download */}
            <div className="grid grid-cols-2 gap-3 mb-4">
              <button
                type="button"
                onClick={handleShare}
                className="flex items-center justify-center gap-2 py-3 px-4 bg-emerald-600 hover:bg-emerald-700 text-white rounded-xl font-semibold text-sm shadow-md shadow-emerald-600/30 transition-all active:scale-95"
              >
                <Share2 className="w-4 h-4" />
                <span>WhatsApp / Share</span>
              </button>

              <button
                type="button"
                onClick={handleDownload}
                className="flex items-center justify-center gap-2 py-3 px-4 bg-gray-900 hover:bg-black text-white rounded-xl font-semibold text-sm shadow-md transition-all active:scale-95"
              >
                <Download className="w-4 h-4" />
                <span>Download Excel</span>
              </button>
            </div>

            <button
              type="button"
              onClick={onFinishSession}
              className="w-full py-2.5 text-xs text-gray-600 hover:text-gray-900 font-semibold border border-gray-200 rounded-xl hover:bg-gray-50 transition-colors"
            >
              Done & Start Next Batch
            </button>
          </div>
        )}

      </div>
    </div>
  );
}
