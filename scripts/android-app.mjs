import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const mobile = fileURLToPath(new URL('../mobile/', import.meta.url));
const [action, ...args] = process.argv.slice(2);
const windows = process.platform === 'win32';

function run(program, args) {
  const batch = windows && program.endsWith('.bat');
  const command = batch
    ? `/d /v:off /s /c "${[program, ...args].map(quoteForCmd).join(' ')}"`
    : null;
  const result = batch
    ? spawnSync(process.env.ComSpec || 'cmd.exe', [command], {
        cwd: mobile,
        stdio: 'inherit',
        windowsVerbatimArguments: true,
      })
    : spawnSync(program, args, { cwd: mobile, stdio: 'inherit' });

  if (result.error) throw result.error;
  if (result.status !== 0) {
    console.error(`${program} failed (${result.signal ?? result.status}).`);
    process.exit(result.status ?? 1);
  }
}

function quoteForCmd(value) {
  if (/["%\r\n]/.test(value)) {
    throw new Error('Windows command paths and arguments cannot contain quotes, percent signs, or line breaks.');
  }
  return /^[\w.:=\\/-]+$/.test(value) ? value : `"${value}"`;
}

function requireFile(path, hint) {
  if (!existsSync(path)) throw new Error(`Missing ${path}. ${hint}`);
}

function flutterArguments() {
  if (action === 'prod' && args.length === 0) return ['build', 'apk', '--release'];
  if (action === 'dev') return ['run', '-d', selectedDevice()];
  throw new Error('Use npm run app:prod without arguments.');
}

function androidSdk() {
  return process.env.ANDROID_HOME || process.env.ANDROID_SDK_ROOT ||
    (windows && process.env.LOCALAPPDATA
      ? join(process.env.LOCALAPPDATA, 'Android', 'Sdk')
      : null);
}

function adbExecutable() {
  const sdk = androidSdk();
  const sdkAdb = sdk && join(sdk, 'platform-tools', windows ? 'adb.exe' : 'adb');
  return sdkAdb && existsSync(sdkAdb) ? sdkAdb : 'adb';
}

function selectedDevice() {
  if (args.length === 2 && args[0] === '-d' && /^[\w.:-]+$/.test(args[1])) {
    return args[1];
  }
  if (args.length !== 0) {
    throw new Error(`Use npm run app:${action} -- -d <device-id>.`);
  }

  const result = spawnSync(adbExecutable(), ['devices'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });
  if (result.error || result.status !== 0) {
    throw new Error('Could not run adb. Add Android platform-tools to PATH or pass -d <device-id>.');
  }
  const devices = [...result.stdout.matchAll(/^([\w.:-]+)\s+device\s*$/gm)];
  if (devices.length !== 1) {
    throw new Error(`Connect and authorize one Android device, or run npm run app:${action} -- -d <device-id>.`);
  }
  console.log(`Using Android device ${devices[0][1]}.`);
  return devices[0][1];
}

function flutterExecutable() {
  if (!windows) return 'flutter';
  const result = spawnSync('where.exe', ['flutter.bat'], { encoding: 'utf8' });
  const path = result.stdout?.split(/\r?\n/).find((entry) => entry.trim())?.trim();
  if (!path) throw new Error('Could not find flutter.bat on PATH.');
  return path;
}

const apkDir = join(mobile, 'build', 'app', 'outputs', 'flutter-apk');

function signedApk() {
  const spec = readFileSync(join(mobile, 'pubspec.yaml'), 'utf8');
  const version = spec.match(/^version:\s*([\w.-]+)\+\d+\s*$/m)?.[1];
  if (!version) throw new Error('Set a version and build number in mobile/pubspec.yaml.');
  return join(apkDir, `Sunvine-Scanner-v${version}.apk`);
}

function sign() {
  const input = join(apkDir, 'app-release.apk');
  requireFile(input, 'Run npm run app:prod first.');
  const output = signedApk();

  const home = process.env.USERPROFILE || process.env.HOME;
  const sdk = androidSdk();
  if (!sdk || !home) throw new Error('Set ANDROID_HOME and your home directory.');

  const keystore = join(home, 'sunvine-release.jks');
  const tools = join(resolve(sdk), 'build-tools', '36.0.0');
  const signer = join(tools, windows ? 'apksigner.bat' : 'apksigner');
  const zipalign = join(tools, windows ? 'zipalign.exe' : 'zipalign');
  requireFile(keystore, 'Restore the original Sunvine release signing key.');
  requireFile(signer, 'Install Android SDK Build Tools 36.0.0.');
  requireFile(zipalign, 'Install Android SDK Build Tools 36.0.0.');

  console.log('Signing with the sunvine key. Enter your keystore password when prompted.');
  run(signer, ['sign', '--ks', keystore, '--ks-key-alias', 'sunvine', '--out', output, input]);
  run(signer, ['verify', '--verbose', '--print-certs', output]);
  run(zipalign, ['-c', '-P', '16', '4', output]);
  console.log(`Signed APK: ${output}`);
}

try {
  if (action === 'sign' && args.length === 0) {
    sign();
  } else if (action === 'install') {
    const apk = signedApk();
    requireFile(apk, 'Run npm run app:sign first.');
    run(adbExecutable(), ['-s', selectedDevice(), 'install', '-r', apk]);
  } else if (action === 'logs') {
    const adb = adbExecutable();
    const target = ['-s', selectedDevice()];
    const result = spawnSync(adb, [...target, 'shell', 'pidof', '-s', 'com.sunvine.scanner'], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'inherit'],
    });
    if (result.error) throw result.error;
    const pid = result.stdout?.trim();
    if (result.status !== 0 || !/^\d+$/.test(pid ?? '')) {
      throw new Error('Open the production Sunvine Scanner app on your phone, then rerun npm run app:logs.');
    }
    run(adb, [...target, 'logcat', `--pid=${pid}`]);
  } else if (action === 'dev' || action === 'prod') {
    const command = flutterArguments();
    requireFile(join(mobile, '.env'), 'Set up mobile/.env from mobile/.env.example.');
    run(flutterExecutable(), [
      ...command,
      '--dart-define-from-file=.env',
    ]);
  } else {
    throw new Error('Use npm run with app:dev, app:prod, app:sign, app:install, or app:logs.');
  }
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
