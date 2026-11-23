import assert from 'node:assert/strict';
import { generateKeyPairSync, sign } from 'node:crypto';
import { mkdtempSync, rmdirSync, unlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createApkExportRouter } from '../../apps/api/dist/apk-export.js';

const dir = mkdtempSync(join(tmpdir(), 'sunvine-attestation-'));
const rootKey = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const leafKey = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const digest = Buffer.alloc(32, 0xa1);
const packageName = 'com.sunvine.scanner.dev';
const tlv = (tag, ...values) => {
  const value = Buffer.concat(values);
  const length = value.length < 128 ? [value.length]
    : value.length < 256 ? [129, value.length] : [130, value.length >> 8, value.length & 255];
  return Buffer.concat([Buffer.from([...tag, ...length]), value]);
};
const integer = value => tlv([2], Buffer.from([value]));
const enumeration = value => tlv([10], Buffer.from([value]));
const sequence = (...values) => tlv([48], ...values);
const octets = value => tlv([4], value);
function attestation(challenge, signer, packageId = packageName) {
  const app = sequence(tlv([49], sequence(octets(Buffer.from(packageId)), integer(1))),
    tlv([49], octets(signer)));
  const trust = sequence(octets(Buffer.alloc(32)), tlv([1], Buffer.from([255])), enumeration(0));
  return sequence(integer(4), enumeration(1), integer(4), enumeration(1),
    octets(Buffer.from(challenge, 'hex')), octets(Buffer.alloc(0)),
    sequence(tlv([191, 133, 69], octets(app))), sequence(tlv([191, 133, 64], trust)));
}
const oid = hex => tlv([6], Buffer.from(hex, 'hex'));
const algorithm = sequence(oid('2a8648ce3d040302'));
const name = label => sequence(tlv([49], sequence(oid('550403'), tlv([12], Buffer.from(label)))));
const boolTrue = tlv([1], Buffer.from([255]));
function certificate({ root, ext }) {
  const subject = name(root ? 'Fixture root' : 'Fixture device');
  const extensions = [
    sequence(oid('551d13'), boolTrue, octets(root ? sequence(boolTrue) : sequence())),
  ];
  if (ext) extensions.push(sequence(oid('2b06010401d679020111'), octets(ext)));
  const stamp = time => tlv([24], Buffer.from(new Date(time).toISOString().slice(0,19)
    .replace(/[-:T]/g, '') + 'Z'));
  const now = Date.now();
  const body = sequence(tlv([160], integer(2)), integer(root ? 1 : 2), algorithm,
    name('Fixture root'), sequence(stamp(now - 60_000), stamp(now + 60_000)),
    subject, (root ? rootKey : leafKey).publicKey.export({ type: 'spki', format: 'der' }),
    tlv([163], sequence(...extensions)));
  return sequence(body, algorithm, tlv([3], Buffer.from([0]), sign('sha256', body, rootKey.privateKey)));
}
const root = certificate({ root: true });
function leaf(challenge, signer) {
  return [certificate({ root: false, ext: attestation(challenge, signer) }), root]
    .map(cert => cert.toString('base64'));
}

const realFetch = globalThis.fetch;
try {
  writeFileSync(join(dir, 'root.pem'), `-----BEGIN CERTIFICATE-----\n${root.toString('base64')}\n-----END CERTIFICATE-----\n`);
  const warehouse = '00000000-0000-4000-8000-000000000001';
  Object.assign(process.env, {
    APK_EXPORT_PACKAGE: packageName,
    APK_EXPORT_SIGNER_SHA256: digest.toString('hex'),
    APK_EXPORT_ATTESTATION_ROOTS_FILE: join(dir, 'root.pem'),
    APK_EXPORT_WAREHOUSE_ID: warehouse,
    APK_EXPORT_SUPABASE_URL: 'https://fixture.invalid',
    APK_EXPORT_SUPABASE_PUBLISHABLE_KEY: 'fixture-key',
    APK_EXPORT_OPERATOR_EMAIL: 'fixture@example.invalid',
    APK_EXPORT_OPERATOR_PASSWORD: 'fixture-password',
  });
  let snapshots = 0;
  globalThis.fetch = async (url, options) => {
    const target = new URL(url);
    if (target.hostname === 'android.googleapis.com') return Response.json({ entries: {} });
    assert.equal(target.hostname, 'fixture.invalid');
    if (target.pathname === '/auth/v1/token') return Response.json({ access_token: 'fixture-token', expires_in: 3600 });
    assert.equal(target.pathname, '/rest/v1/rpc/master_excel_snapshot');
    assert.equal(options.headers.Authorization, 'Bearer fixture-token');
    assert.deepEqual(JSON.parse(options.body), { p_warehouse_id: warehouse, p_preview: false, p_serial: '001Ab' });
    snapshots++;
    return Response.json({ inward: [], outward: [] });
  };
  const router = createApkExportRouter();
  const post = async (name, body) => {
    const route = router.stack.find(layer => layer.route?.path === `/${name}`).route;
    let status = 200;
    let result;
    const response = {
      set() {},
      status(code) { status = code; return this; },
      sendStatus(code) { status = code; },
      json(payload) { result = payload; },
    };
    const request = { body };
    router.stack[0].handle(request, response, () => {});
    await route.stack[0].handle(request, response);
    return { status, json: async () => result };
  };
  const challenge = async () => (await (await post('enrollment-challenge', {})).json()).challenge;
  const rejected = await challenge();
  assert.equal((await post('enroll', { challenge: rejected, chain: leaf(rejected, Buffer.alloc(32)) })).status, 403);
  const approved = await challenge();
  const unused = await challenge();
  assert.equal((await post('enroll', { challenge: unused, chain: leaf(approved, digest) })).status, 403);
  const enrolled = await post('enroll', { challenge: approved, chain: leaf(approved, digest) });
  assert.equal(enrolled.status, 200);
  const { session } = await enrolled.json();
  assert.equal((await post('snapshot', { session, challenge: approved, proof: 'invalid' })).status, 401);
  const response = await post('snapshot-challenge', { session, preview: false, filters: { p_serial: '001Ab' } });
  const proofChallenge = (await response.json()).challenge;
  const proof = sign('sha256', Buffer.from(proofChallenge, 'hex'), leafKey.privateKey).toString('base64');
  const request = { session, challenge: proofChallenge, proof };
  const exportResponse = await post('snapshot', request);
  assert.equal(exportResponse.status, 200);
  assert.deepEqual(await exportResponse.json(), { inward: [], outward: [] });
  assert.equal((await post('snapshot', request)).status, 401);
  assert.equal(snapshots, 1);
  console.log('APK export gateway passed: signer, challenge binding, signed scope and replay denial.');
} finally {
  globalThis.fetch = realFetch;
  unlinkSync(join(dir, 'root.pem'));
  rmdirSync(dir);
}
