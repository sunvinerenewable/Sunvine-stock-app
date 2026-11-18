import React, { useEffect, useRef, useState } from 'react';
import { Html5Qrcode, Html5QrcodeSupportedFormats } from 'html5-qrcode';
import { X, Flashlight, RefreshCw, Camera } from 'lucide-react';

interface CameraScannerModalProps {
  isOpen: boolean;
  onClose: () => void;
  onScan: (scannedText: string) => void;
  title?: string;
  instructionText?: string;
}

export function CameraScannerModal({ isOpen, onClose, onScan, title, instructionText }: CameraScannerModalProps) {
  const [cameras, setCameras] = useState<any[]>([]);
  const [selectedCameraId, setSelectedCameraId] = useState<string>('');
  const [torchOn, setTorchOn] = useState<boolean>(false);
  const [isScanning, setIsScanning] = useState<boolean>(false);
  const [errorMsg, setErrorMsg] = useState<string>('');
  const scannerRef = useRef<Html5Qrcode | null>(null);

  useEffect(() => {
    if (!isOpen) {
      stopScanner();
      return;
    }

    // Get available cameras
    Html5Qrcode.getCameras()
      .then(devices => {
        if (devices && devices.length > 0) {
          setCameras(devices);
          // Prefer back / environment camera
          const backCam = devices.find(d => /back|rear|environment/i.test(d.label)) || devices[devices.length - 1];
          setSelectedCameraId(backCam.id);
          startScanner(backCam.id);
        } else {
          setErrorMsg('No camera detected on this device.');
        }
      })
      .catch(err => {
        console.error('Camera permission or device error', err);
        setErrorMsg('Camera access denied or unavailable. Please grant permission in browser settings.');
      });

    return () => {
      stopScanner();
    };
  }, [isOpen]);

  const startScanner = async (cameraId: string) => {
    try {
      if (scannerRef.current) {
        await stopScanner();
      }

      const html5QrCode = new Html5Qrcode('qr-reader');
      scannerRef.current = html5QrCode;

      const config = {
        fps: 15,
        qrbox: { width: 280, height: 280 },
        aspectRatio: 1.0,
        formatsToSupport: [
          Html5QrcodeSupportedFormats.QR_CODE,
          Html5QrcodeSupportedFormats.CODE_128,
          Html5QrcodeSupportedFormats.CODE_39,
          Html5QrcodeSupportedFormats.EAN_13,
          Html5QrcodeSupportedFormats.DATA_MATRIX,
        ],
      };

      await html5QrCode.start(
        cameraId,
        config,
        (decodedText) => {
          // Play instant feedback and deliver text
          onScan(decodedText);
        },
        () => {
          // Frame scan error (ignore normal no-barcode frames)
        }
      );

      setIsScanning(true);
      setErrorMsg('');
    } catch (e: any) {
      console.error('Failed to start camera', e);
      setErrorMsg(e.message || 'Unable to open camera stream.');
    }
  };

  const stopScanner = async () => {
    if (scannerRef.current) {
      try {
        if (scannerRef.current.isScanning) {
          await scannerRef.current.stop();
        }
        scannerRef.current.clear();
      } catch (e) {
        console.warn('Error stopping scanner', e);
      }
      scannerRef.current = null;
      setIsScanning(false);
    }
  };

  const toggleTorch = async () => {
    if (scannerRef.current && isScanning) {
      try {
        await (scannerRef.current as any).applyVideoConstraints({
          advanced: [{ torch: !torchOn }]
        });
        setTorchOn(!torchOn);
      } catch (e) {
        console.warn('Torch not supported on this camera/browser', e);
      }
    }
  };

  const switchCamera = () => {
    if (cameras.length <= 1) return;
    const currentIdx = cameras.findIndex(c => c.id === selectedCameraId);
    const nextIdx = (currentIdx + 1) % cameras.length;
    const nextCam = cameras[nextIdx];
    setSelectedCameraId(nextCam.id);
    startScanner(nextCam.id);
  };

  if (!isOpen) return null;

  return (
    <div
      className="fixed inset-0 z-50 bg-black/80 flex flex-col justify-between p-4"
      style={{
        paddingTop: 'max(env(safe-area-inset-top, 0px), 38px)'
      }}
    >
      {/* Header Controls */}
      <div className="flex items-center justify-between text-white pb-2 z-10">
        <div className="flex items-center gap-2">
          <Camera className="w-5 h-5 text-green-400" />
          <span className="font-semibold text-sm">{title || 'Sunvine Live Camera Scanner'}</span>
        </div>
        <button
          onClick={() => {
            stopScanner();
            onClose();
          }}
          className="p-1.5 bg-gray-800/80 hover:bg-gray-700 rounded-full text-white"
        >
          <X className="w-5 h-5" />
        </button>
      </div>

      {/* Camera Video Viewport */}
      <div className="relative flex-1 flex flex-col justify-center items-center overflow-hidden rounded-xl bg-black border border-gray-800">
        <div id="qr-reader" className="w-full max-w-sm rounded-lg overflow-hidden" />

        {errorMsg && (
          <div className="absolute inset-x-4 top-1/2 -translate-y-1/2 p-4 bg-red-900/90 text-white text-xs rounded-lg text-center border border-red-500">
            {errorMsg}
          </div>
        )}

        <div className="absolute bottom-4 text-center text-xs text-gray-200 bg-black/75 px-3 py-1.5 rounded-full pointer-events-none font-medium">
          {instructionText || 'Align Barcode or Pallet QR inside square box'}
        </div>
      </div>

      {/* Action Controls */}
      <div className="flex items-center justify-around pt-3 text-white">
        <button
          onClick={toggleTorch}
          className={`flex flex-col items-center gap-1 text-xs px-4 py-2 rounded-lg ${
            torchOn ? 'bg-amber-500 text-black font-bold' : 'bg-gray-800 text-gray-300'
          }`}
        >
          <Flashlight className="w-5 h-5" />
          {torchOn ? 'Torch ON' : 'Torch'}
        </button>

        {cameras.length > 1 && (
          <button
            onClick={switchCamera}
            className="flex flex-col items-center gap-1 text-xs px-4 py-2 bg-gray-800 text-gray-300 rounded-lg hover:bg-gray-700"
          >
            <RefreshCw className="w-5 h-5" />
            Switch Cam
          </button>
        )}

        <button
          onClick={() => {
            stopScanner();
            onClose();
          }}
          className="flex flex-col items-center gap-1 text-xs px-6 py-2 bg-green-700 text-white font-bold rounded-lg hover:bg-green-800"
        >
          Done
        </button>
      </div>
    </div>
  );
}
