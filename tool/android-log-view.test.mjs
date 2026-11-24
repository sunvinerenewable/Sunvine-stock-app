import assert from 'node:assert/strict';
import { Readable, Writable } from 'node:stream';
import { test } from 'node:test';
import { logView, parseEvent, streamLogs, terminalLogView } from './android-log-view.mjs';

const success = {
  v: 1, ts: '2026-11-20T08:50:04.000Z', level: 'INFO', category: 'NETWORK',
  event: 'stockLookup', outcome: 'success', op_id: 'o-18', parent_id: 'o-17', elapsed_ms: 280,
};
const slow = { ...success, level: 'WARNING', slow: true, elapsed_ms: 2500 };
const failure = {
  ...success, level: 'ERROR', outcome: 'timeout', error_code: 'transport_timeout', elapsed_ms: 3000,
};
const tagged = (event) => 'SUNVINE_EVENT ' + JSON.stringify(event);

test('identical events render in all three views', () => {
  const pretty = logView('pretty', { color: true, unicode: true });
  const compact = logView('compact');
  const json = logView('json', { color: true, unicode: true });
  assert.match(pretty(success), /Sunvine .* Development Logs[\s\S]*\x1b\[32m.*STOCK LOOKUP SUCCESS/);
  assert.match(pretty(slow), /\x1b\[33m.*STOCK LOOKUP SLOW/);
  assert.match(pretty(failure), /\x1b\[31m.*REQUEST FAILED/);
  for (const event of [success, slow, failure]) {
    assert.equal(compact(event).trimEnd().split('\n').length, 1);
    assert.deepEqual(JSON.parse(json(event)), event);
    assert.doesNotMatch(json(event), /\x1b/);
  }
});

test('ANSI-free redirect and ASCII fallback', () => {
  assert.doesNotMatch(terminalLogView('pretty', { isTTY: false })(success), /\x1b/);
  assert.match(terminalLogView('pretty', { isTTY: true }, { TERM: 'dumb' })(success), /\[OK\]/);
});

test('safe event parsing and bounded application-only streaming', async () => {
  const line = tagged({ ...success, password: 'secret' });
  assert.deepEqual(parseEvent(line), success);
  assert.equal(parseEvent('I/VRI: vendor log'), null);
  let result = '';
  const output = new Writable({ write(chunk, _, done) { result += chunk; done(); } });
  await streamLogs(Readable.from(['I/VRI: noise\n', 'x'.repeat(9000), '\n', line.slice(0, 10),
    line.slice(10) + '\n']), output, logView('json'));
  assert.deepEqual(JSON.parse(result), success);
});
