import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { existsSync, readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { emitKeypressEvents } from 'node:readline';
import { fileURLToPath } from 'node:url';
import { streamLogs, terminalLogView } from './android-log-view.mjs';

const projectRoot = fileURLToPath(new URL('../', import.meta.url));
const [action, ...args] = process.argv.slice(2);
const windows = process.platform === 'win32';
let logMode;
let logBuild = 'release';
if (action === 'dev' || action === 'logs') {
  for (let index = args.length - 1; index >= 0; index--) {
    const option = args[index];
    if (/^--log=(pretty|compact|json|raw)$/.test(option)) {
      logMode = option.slice(6);
      args.splice(index, 1);
    } else if (action === 'logs' && option === '--debug') {
      logBuild = 'debug';
      args.splice(index, 1);
    }
  }
}

async function runLogStream(program, args, passThrough = false) {
  const batch = windows && program.endsWith('.bat');
  const command = batch
    ? [`/d /v:off /s /c "${[program, ...args].map(quoteForCmd).join(' ')}"`]
    : args;
  const child = spawn(batch ? process.env.ComSpec || 'cmd.exe' : program, command, {
    cwd: projectRoot,
    windowsVerbatimArguments: batch,
    stdio: [passThrough ? 'inherit' : 'ignore', 'pipe', 'inherit'],
  });
  const stop = () => child.kill();
  process.once('SIGINT', stop);
  try {
    const [exit] = await Promise.all([
      once(child, 'close'),
      streamLogs(child.stdout, process.stdout, terminalLogView(logMode), {
        passThrough: passThrough && logMode !== 'json',
      }),
    ]);
    process.exitCode = exit[0] ?? (exit[1] === 'SIGINT' ? 130 : 1);
  } finally {
    process.off('SIGINT', stop);
    if (child.exitCode === null && child.signalCode === null) stop();
  }
}

function run(program, args) {
  const batch = windows && program.endsWith('.bat');
  const command = batch
    ? `/d /v:off /s /c "${[program, ...args].map(quoteForCmd).join(' ')}"`
    : null;
  const result = batch
    ? spawnSync(process.env.ComSpec || 'cmd.exe', [command], {
        cwd: projectRoot,
        stdio: 'inherit',
        windowsVerbatimArguments: true,
      })
    : spawnSync(program, args, { cwd: projectRoot, stdio: 'inherit' });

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

async function flutterArguments() {
  if (action === 'prod' && args.length === 0) return ['build', 'apk', '--release'];
  if (action === 'dev') return ['run', '-d', await devDevice()];
  throw new Error('Use node tool/android-app.mjs prod without arguments.');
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

function requestedDevice() {
  if (args.length === 2 && args[0] === '-d' && /^[\w.:-]+$/.test(args[1])) {
    return args[1];
  }
  if (args.length !== 0) {
    throw new Error(`Use node tool/android-app.mjs ${action} -d <device-id>.`);
  }
}

function connectedDevices() {
  const result = spawnSync(adbExecutable(), ['devices'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });
  if (result.error || result.status !== 0) {
    throw new Error('Could not run adb. Add Android platform-tools to PATH or pass -d <device-id>.');
  }
  return [...result.stdout.matchAll(/^([\w.:-]+)[ \t]+device[ \t\r]*$/gm)]
    .map((match) => match[1]);
}

function selectedDevice() {
  const requested = requestedDevice();
  if (requested) return requested;
  const devices = connectedDevices();
  if (devices.length !== 1) {
    throw new Error(`Connect and authorize one Android device, or run node tool/android-app.mjs ${action} -d <device-id>.`);
  }
  console.error(`Using Android device ${devices[0]}.`);
  return devices[0];
}

async function devDevice() {
  const requested = requestedDevice();
  if (requested) return requested;
  const preferred = 'RZGYA0LA25E';
  const { stdin, stdout } = process;
  if (!stdin.isTTY || !stdout.isTTY) return preferred;

  const devices = connectedDevices();
  if (devices.length === 0) {
    throw new Error('No authorized Android devices found. Connect a phone or start an emulator.');
  }
  if (devices.length === 1) return devices[0];

  let index = Math.max(0, devices.indexOf(preferred));
  function render() {
    for (const [position, id] of devices.entries()) {
      stdout.write(`${position === index ? '>' : ' '} ${id}${id === preferred ? ' (Samsung S24)' : ''}\n`);
    }
  }

  console.log('Select an Android device with Up/Down and Enter. Esc cancels.');
  render();
  emitKeypressEvents(stdin);
  const wasRaw = stdin.isRaw;
  stdin.setRawMode(true);
  stdin.resume();
  return new Promise((resolve, reject) => {
    function onKey(_text, key) {
      if (key?.name === 'return' || key?.name === 'escape' || (key?.ctrl && key.name === 'c')) {
        stdin.off('keypress', onKey);
        stdin.setRawMode(wasRaw);
        stdin.pause();
        if (key.name === 'return') resolve(devices[index]);
        else reject(new Error('Device selection cancelled.'));
        return;
      }
      const step = key?.name === 'up' ? -1 : key?.name === 'down' ? 1 : 0;
      if (step === 0) return;
      index = (index + step + devices.length) % devices.length;
      stdout.moveCursor(0, -devices.length);
      render();
    }
    stdin.on('keypress', onKey);
  });
}

function flutterExecutable() {
  if (!windows) return 'flutter';
  const result = spawnSync('where.exe', ['flutter.bat'], { encoding: 'utf8' });
  const path = result.stdout?.split(/\r?\n/).find((entry) => entry.trim())?.trim();
  if (!path) throw new Error('Could not find flutter.bat on PATH.');
  return path;
}

const apkDir = join(projectRoot, 'build', 'app', 'outputs', 'flutter-apk');

function signedApk() {
  const spec = readFileSync(join(projectRoot, 'pubspec.yaml'), 'utf8');
  const version = spec.match(/^version:\s*([\w.-]+)\+\d+\s*$/m)?.[1];
  if (!version) throw new Error('Set a version and build number in pubspec.yaml.');
  return join(apkDir, `Sunvine-Scanner-v${version}.apk`);
}

function sign() {
  const input = join(apkDir, 'app-release.apk');
  requireFile(input, 'Run node tool/android-app.mjs prod first.');
  const output = signedApk();

  const home = process.env.USERPROFILE || process.env.HOME;
  const sdk = androidSdk();
  if (!sdk) throw new Error('Set ANDROID_HOME or install Android SDK.');

  const repoKeystore = join(projectRoot, 'sunvine-release.jks');
  const userKeystore = home ? join(home, 'sunvine-release.jks') : null;
  const keystore = existsSync(repoKeystore)
    ? repoKeystore
    : (userKeystore && existsSync(userKeystore) ? userKeystore : repoKeystore);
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
    requireFile(apk, 'Run node tool/android-app.mjs sign first.');
    run(adbExecutable(), ['-s', selectedDevice(), 'install', '-r', apk]);
  } else if (action === 'logs') {
    const adb = adbExecutable();
    const target = ['-s', selectedDevice()];
    const packageId = logBuild === 'debug' ? 'com.sunvine.scanner.dev' : 'com.sunvine.scanner';
    const result = spawnSync(adb, [...target, 'shell', 'pidof', '-s', packageId], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'inherit'],
    });
    if (result.error) throw result.error;
    const pid = result.stdout?.trim();
    if (result.status !== 0 || !/^\d+$/.test(pid ?? '')) {
      throw new Error(`Open ${packageId} on your device before attaching logs.`);
    }
    const logcat = [...target, 'logcat', `--pid=${pid}`];
    if (logMode === 'raw') run(adb, logcat);
    else await runLogStream(adb, [...logcat, '-v', 'raw']);
  } else if (action === 'dev' || action === 'prod') {
    const command = await flutterArguments();
    requireFile(join(projectRoot, '.env'), 'Set up .env from .env.example.');
    const flutter = flutterExecutable();
    const launch = [
      ...command,
      '--dart-define-from-file=.env',
    ];
    if (action === 'dev' && logMode !== 'raw') await runLogStream(flutter, launch, true);
    else run(flutter, launch);
  } else {
    throw new Error('Use node tool/android-app.mjs with dev, prod, sign, install, or logs.');
  }
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
