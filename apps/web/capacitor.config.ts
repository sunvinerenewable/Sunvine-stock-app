import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.sunvine.scanner',
  appName: 'Sunvine Scanner',
  webDir: 'dist',
  server: {
    androidScheme: 'https'
  }
};

export default config;
