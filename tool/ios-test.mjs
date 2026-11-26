import { spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { parseEnv } from 'node:util';
import { setTimeout as delay } from 'node:timers/promises';

const repo = 'sunvinerenewable/Sunvine-stock-app';
const workflow = 'ios-test.yml';

function gh(args, capture = false, input = undefined) {
  const result = spawnSync('gh', args[0] === 'repo' ? [...args, repo] : [...args, '--repo', repo], {
    encoding: 'utf8',
    input,
    stdio: input !== undefined ? ['pipe', 'pipe', 'inherit'] : capture ? ['ignore', 'pipe', 'inherit'] : 'inherit',
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error('GitHub CLI command failed.');
  return result.stdout?.trim();
}

try {
  const visibility = JSON.parse(gh(['repo', 'view', '--json', 'visibility'], true)).visibility;
  if (visibility !== 'PUBLIC' && !process.argv.includes('--confirmed-free-allowance')) {
    throw new Error('Check the organization Actions usage and zero-spend budget first. After confirming the build fits the remaining allowance, rerun with -- --confirmed-free-allowance.');
  }
  const config = parseEnv(readFileSync(new URL('../.env', import.meta.url), 'utf8'));
  const url = config.SUPABASE_URL?.trim();
  const key = config.SUPABASE_ANON_KEY?.trim();
  if (!url || !key || new URL(url).protocol !== 'https:') {
    throw new Error('Set SUPABASE_URL and SUPABASE_ANON_KEY in the existing .env file.');
  }
  const isPublicKey = key.startsWith('sb_publishable_') ||
    (() => {
      try {
        return JSON.parse(Buffer.from(key.split('.')[1], 'base64url').toString()).role === 'anon';
      } catch {
        return false;
      }
    })();
  if (!isPublicKey) {
    throw new Error('SUPABASE_ANON_KEY must contain an anon or publishable client key.');
  }
  const ref = process.env.IOS_TEST_REF || 'main';
  gh(['workflow', 'view', workflow, '--ref', ref, '--yaml'], true);
  gh(['variable', 'set', 'IOS_TEST_SUPABASE_URL'], true, url);
  gh(['variable', 'set', 'IOS_TEST_SUPABASE_ANON_KEY'], true, key);
  console.log('Configured iOS build with the existing Supabase client settings.');
  const requestId = randomUUID();
  gh(['workflow', 'run', workflow, '--ref', ref, '-f', `request_id=${requestId}`]);
  let run;
  for (let attempt = 0; attempt < 30; attempt++) {
    const runs = JSON.parse(gh(['run', 'list', '--workflow', workflow,
      '--limit', '30', '--json', 'databaseId,displayTitle,url'], true));
    run = runs.find(item => item.displayTitle === `iOS test - ${requestId}`);
    if (run) break;
    await delay(3000);
  }
  if (!run) throw new Error('Workflow dispatched but run has not appeared. Check GitHub Actions.');
  console.log(`Build: ${run.url}`);
  gh(['run', 'watch', String(run.databaseId), '--exit-status']);
  gh(['run', 'download', String(run.databaseId), '--name', 'Sunvine-Scanner-iOS-Test',
    '--dir', 'build/ipa-download']);
  console.log('IPA: build/ipa-download/Sunvine-Scanner-iOS-Test.ipa');
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
