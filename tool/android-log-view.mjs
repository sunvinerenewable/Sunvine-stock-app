import { once } from 'node:events';

const marker = 'SUNVINE_EVENT ';
const levels = new Set(['DEBUG', 'INFO', 'WARNING', 'ERROR']);
const categories = new Set(['CAMERA', 'SCANNER', 'NETWORK', 'DATABASE', 'PERFORMANCE', 'UI', 'LIFECYCLE']);
const outcomes = new Set([
  'started', 'success', 'slow', 'failed', 'timeout', 'unavailable', 'ignored',
  'duplicate', 'queued', 'verifying', 'verified', 'rejected', 'provisional',
  'stale', 'fallback', 'notFound',
]);

export function parseEvent(line) {
  const offset = line.indexOf(marker);
  if (offset === -1) return null;
  try {
    const event = JSON.parse(line.slice(offset + marker.length));
    if (event.v !== 1 || !levels.has(event.level) || !categories.has(event.category) ||
        !outcomes.has(event.outcome) || !/^[a-z][a-zA-Z]{0,48}$/.test(event.event) ||
        typeof event.ts !== 'string' || !Number.isFinite(Date.parse(event.ts))) return null;
    const { v, ts, level, category, outcome } = event;
    const safe = { v, ts: new Date(ts).toISOString(), level, category, event: event.event, outcome };
    for (const key of ['op_id', 'parent_id', 'root_id']) {
      if (typeof event[key] === 'string' && /^o-[1-9]\d{0,15}$/.test(event[key])) safe[key] = event[key];
    }
    for (const key of ['elapsed_ms', 'cooldown', 'held_label', 'busy', 'frames', 'max_frame_ms']) {
      if (Number.isSafeInteger(event[key]) && event[key] >= 0) safe[key] = event[key];
    }
    if (event.slow === true) safe.slow = true;
    if (typeof event.database_code === 'string' &&
        /^(?:[0-9][0-9A-Z]{4}|PGRST[0-9]{3})$/.test(event.database_code)) {
      safe.database_code = event.database_code;
    }
    if (Object.hasOwn(hints, event.error_code) ||
        ['unexpected_error', 'flutter_framework_error'].includes(event.error_code)) {
      safe.error_code = event.error_code;
    }
    return safe;
  } catch {
    return null;
  }
}

const titles = {
  frameworkError: ['FLUTTER FRAMEWORK ERROR', 'Inspect the widget or callback that failed'],
  uncaughtError: ['UNCAUGHT APPLICATION ERROR', 'Inspect the failing asynchronous operation'],
  cameraStart: ['CAMERA START', 'Camera controller initialization'],
  cameraFirstCandidate: ['FIRST BARCODE DETECTED', 'Time from camera readiness to the first eligible barcode'],
  scanCandidate: ['BARCODE DETECTED', 'Sending barcode to the scanner'],
  scanIntake: ['SCAN INTAKE', 'Barcode intake outcome'],
  scanVerification: ['SCAN VERIFICATION', 'Stock verification outcome'],
  scanSuppression: ['REPEATED DETECTIONS IGNORED', 'Held labels and cooldown detections were filtered'],
  stockLookup: ['STOCK LOOKUP', 'Supabase request'],
  feedbackSound: ['SCAN SOUND', 'Audio player request'],
  feedbackVibration: ['SCAN VIBRATION', 'Haptic request'],
};

const hints = {
  transport_timeout: 'Check connectivity and Supabase response times',
  connection_failed: 'Check the device network and Supabase reachability',
  camera_permission_denied: 'Check Android camera permission',
  camera_already_started: 'Check whether an earlier scanner session released the camera',
  camera_setup_failed: 'Check CameraX initialization in Android logcat',
  camera_open_failed: 'Check CameraX binding and camera availability in Android logcat',
  camera_plugin_error: 'Check the camera state and raw Android logs',
  unique_conflict: 'Check inventory uniqueness rules',
  missing_required_value: 'Check required database fields',
  permission_denied: 'Check the request scope and database policy',
  active_scanner_required: 'The database requires a signed-in user with an active scanner profile',
  sign_in_required: 'The database rejected the request because scanner sign-in is required',
  project_stock_access_denied: 'The database denied access to project stock',
  export_warehouse_access_denied: 'The database denied access to the export warehouse',
  rpc_not_available: 'Check which database migration is deployed',
  database_request_failed: 'Check the Supabase request and server activity',
  unexpected_error: 'Inspect the failing operation in the debugger',
  flutter_framework_error: 'Inspect the failing widget or callback in the debugger',
};

const palette = {
  success: [32, '\u2713', '[OK]'],
  active: [36, '\u2192', '[>]'],
  warning: [33, '\u26A0', '[!]'],
  failure: [31, '\u2715', '[X]'],
  quiet: [90, '\u00B7', '[-]'],
  general: [37, '\u2022', '[i]'],
};

const prettyDetails = new Set([
  'cameraFirstCandidate', 'scanCandidate', 'scanIntake', 'stockLookup',
]);

function tone(event) {
  if (event.level === 'ERROR' || ['failed', 'timeout'].includes(event.outcome)) return 'failure';
  if (event.level === 'WARNING' || event.slow || event.outcome === 'slow') return 'warning';
  if (['ignored', 'duplicate', 'stale'].includes(event.outcome) || event.category === 'LIFECYCLE') return 'quiet';
  if (['success', 'verified'].includes(event.outcome)) return 'success';
  if (['started', 'queued', 'verifying'].includes(event.outcome)) return 'active';
  return event.level === 'DEBUG' ? 'quiet' : 'general';
}

export function logView(mode, { color = false, unicode = false } = {}) {
  let started = false;
  const paint = (value, code) => color ? `\x1b[${code}m${value}\x1b[0m` : value;
  const separator = unicode ? ' \u00B7 ' : ' | ';
  const divider = paint((unicode ? '\u2500' : '-').repeat(46), 90);
  const clock = new Intl.DateTimeFormat('en-GB', {
    hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false,
  });
  return (event) => {
    if (mode === 'json') return JSON.stringify(event) + '\n';
    if (mode === 'pretty' && event.level === 'DEBUG' &&
        (!prettyDetails.has(event.event) || ['ignored', 'duplicate'].includes(event.outcome))) return '';
    const formatTime = clock.format(new Date(event.ts));
    const elapsed = Number.isFinite(event.elapsed_ms) ? `${event.elapsed_ms} ms` : '';
    const label = event.outcome.replace(/([A-Z])/g, ' $1').toLowerCase();
    const [code, icon, asciiIcon] = palette[tone(event)];
    if (mode === 'compact') {
      return paint([`${formatTime} ${event.level.padEnd(7)} ${event.category.padEnd(11)}`,
        event.event, event.slow ? 'slow success' : label, elapsed, event.op_id, event.parent_id && `parent=${event.parent_id}`,
        event.error_code, event.database_code].filter(Boolean).join('  '), code) + '\n';
    }

    let [title, description] = titles[event.event] ?? [
      event.event.replace(/([A-Z])/g, ' $1').toUpperCase(), '',
    ];
    if (event.event === 'stockLookup') {
      if (event.slow) title = 'STOCK LOOKUP SLOW';
      else if (event.outcome === 'success') title = 'STOCK LOOKUP SUCCESS';
      else if (event.outcome === 'timeout' || event.outcome === 'failed') title = 'REQUEST FAILED';
      description = event.outcome === 'success' ? 'Stock lookup completed' :
        event.outcome === 'timeout' ? 'Request timed out' : 'Supabase request';
    }
    const hint = hints[event.error_code] ||
      (event.slow ? 'Check connectivity and Supabase latency' : undefined);
    const counts = ['held_label', 'cooldown', 'busy', 'frames', 'max_frame_ms']
      .filter((field) => Number.isFinite(event[field]))
      .map((field) => `${field.replaceAll('_', ' ')} ${event[field]}`);
    const summary = event.event === 'stockLookup' && elapsed
      ? `${description} in ${elapsed}` : [description, label, elapsed].filter(Boolean).join(' ');
    const details = [summary,
      event.op_id && `Operation ${event.op_id}`,
      event.parent_id && `Parent ${event.parent_id}`, ...counts,
      event.error_code && `Cause: ${event.error_code.replaceAll('_', ' ')}`,
      event.database_code && `Database: ${event.database_code}`, hint]
      .filter(Boolean).join(separator);
    const heading = started ? '' : paint(
      unicode ? 'Sunvine \u2022 Development Logs' : 'Sunvine - Development Logs', 37) + '\n';
    started = true;
    return heading + divider + '\n' + paint(
      `${unicode ? icon : asciiIcon} ${formatTime}${separator}${title}`, code) +
      `\n  ${details}\n`;
  };
}

export function terminalLogView(mode, output = process.stdout, env = process.env) {
  const capable = Boolean(output.isTTY && env.TERM !== 'dumb' &&
    (process.platform !== 'win32' || env.WT_SESSION || env.ANSICON || env.ConEmuANSI === 'ON' || env.TERM));
  return logView(mode ?? (output.isTTY ? 'pretty' : 'compact'), {
    color: capable && !Object.hasOwn(env, 'NO_COLOR'),
    unicode: capable && env.SUNVINE_ASCII !== '1',
  });
}

export async function streamLogs(input, output, render, { passThrough = false } = {}) {
  let pending = '';
  let oversized = false;
  input.setEncoding('utf8');
  async function writeLine(line) {
    const event = parseEvent(line);
    const native = /^\s*[VDIWEAF]\/[^\s(]+(?:\([^)]*\))?:/.test(line);
    const value = event ? render(event) :
      passThrough && !native && !line.includes(marker) ? line.replaceAll(/\x1b\[[0-?]*[ -/]*[@-~]/g, '') + '\n' : '';
    if (value && !output.write(value)) await once(output, 'drain');
  }
  for await (const chunk of input) {
    const lines = chunk.split('\n');
    for (let i = 0; i < lines.length; i++) {
      if (pending.length + lines[i].length <= 8192 && !oversized) {
        pending += lines[i];
      } else {
        oversized = true;
        pending = '';
      }
      if (i === lines.length - 1) break;
      if (!oversized) await writeLine(pending.replace(/\r$/, ''));
      pending = '';
      oversized = false;
    }
  }
  if (pending && !oversized) await writeLine(pending);
}
