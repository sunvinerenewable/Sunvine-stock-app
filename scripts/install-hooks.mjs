import { chmodSync } from 'node:fs';
import { execFileSync, spawnSync } from 'node:child_process';

const target = '.githooks';
const current = spawnSync('git', ['config', '--get', 'core.hooksPath'], { encoding: 'utf8' });
if (current.error) throw current.error;
if (current.status !== 1 && (current.status !== 0 || current.stdout.trim() !== target)) {
  throw new Error('Inspect existing Git hook configuration before installing Scanner Bridge hooks.');
}
for (const hook of ['pre-commit', 'pre-push']) chmodSync(target + '/' + hook, 0o755);
execFileSync('git', ['config', '--local', 'core.hooksPath', target], { stdio: 'inherit' });
console.log('Scanner Bridge hooks enabled for this clone.');
