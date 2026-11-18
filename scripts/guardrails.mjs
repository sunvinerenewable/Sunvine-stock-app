import { execFileSync } from 'node:child_process';
import path from 'node:path';

const git = (...args) => execFileSync('git', args, { encoding: 'utf8' });
const paths = (...args) => git(...args).split('\0').filter(Boolean);
const [mode, base] = process.argv.slice(2);
if (!['staged', 'ci'].includes(mode)) throw new Error('Expected staged or ci.');
if (base && !/^[0-9a-f]{40}$/i.test(base)) throw new Error('Expected full base commit SHA.');

const staged = mode === 'staged';
const diff = ['diff', '--no-renames', '--name-only', '-z'];
const range = staged ? ['--cached'] : base ? [base, 'HEAD'] : [];
const failures = [];
if (staged && git('rev-parse', '--abbrev-ref', 'HEAD').trim() === 'main') {
  failures.push('Create a development branch before committing.');
}
const candidates = staged ? paths(...diff, '--diff-filter=ACMT', ...range, '--') : paths('ls-files', '-z');
for (const file of candidates) {
  const name = path.posix.basename(file);
  if ((/^\.env(?:\.|$)/i.test(name) && name !== '.env.example') ||
      /^(?:credentials|token|service-account)\.json$|\.(?:pem|key|db|sqlite|jks|keystore)$/i.test(name) ||
      file.split('/').includes('local_data')) failures.push('Restricted file: ' + file);
}
if (range.length) {
  for (const file of paths(...diff, '--diff-filter=MDT', ...range, '--', 'database/migrations/*.sql')) {
    failures.push('Keep existing migrations intact and add a new numbered migration: ' + file);
  }
}
if (failures.length) {
  console.error(failures.join('\n'));
  process.exitCode = 1;
}
