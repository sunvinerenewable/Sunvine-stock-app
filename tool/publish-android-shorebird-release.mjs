import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const script = fileURLToPath(new URL('./publish-android-shorebird-release.ps1', import.meta.url));
const args = ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script, ...process.argv.slice(2)];
const options = { stdio: 'inherit' };

let result = spawnSync('pwsh', args, options);
if (result.error?.code === 'ENOENT' && process.platform === 'win32') {
  result = spawnSync('powershell.exe', args, options);
}
if (result.error) console.error(result.error.message);
process.exitCode = result.status ?? 1;
