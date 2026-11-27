import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

// Exercise the actual Edge Function with in-memory HTTP fixtures only.
const source = stripTypeScriptTypes(await readFile(
  new URL('../supabase/functions/scanner-update/index.ts', import.meta.url), 'utf8'));
const digest = 'a'.repeat(64);
const asset = { name: 'Sunvine-Scanner-16.apk', id: 42, size: 35000000, digest: `sha256:${digest}` };

async function invoke(body, { assets = [asset], active = true, authorization = 'Bearer fixture', location = 'https://release-assets.githubusercontent.com/fixture.apk' } = {}) {
  let handler;
  const requests = [];
  runInNewContext(source, {
    Deno: {
      env: { get: (name) => ({ SUPABASE_URL: 'https://fixture.invalid', SUPABASE_SERVICE_ROLE_KEY: 'fixture', SCANNER_RELEASE_GITHUB_TOKEN: 'fixture' })[name] },
      serve: (callback) => { handler = callback; },
    },
    URL, URLSearchParams, Response,
    fetch: async (url, options) => {
      requests.push({ url: String(url), options });
      if (String(url).endsWith('/auth/v1/user')) return Response.json({ id: 'fixture-user' });
      if (String(url).includes('/rest/v1/scanner_users?')) return Response.json([{ active }]);
      if (String(url).endsWith('/releases/latest')) return Response.json({ assets, tag_name: 'v1.0.1-build.16', body: 'fixture notes' });
      if (String(url).endsWith('/releases/assets/42')) return new Response(null, { status: 302, headers: { Location: location } });
      throw new Error('Unexpected fixture request');
    },
  });
  const response = await handler(new Request('https://fixture.invalid/scanner-update', {
    method: 'POST', headers: authorization ? { Authorization: authorization } : {}, body: JSON.stringify(body),
  }));
  return { status: response.status, data: await response.json(), requests };
}

test('check preserves the universal filename, version, exact file size and SHA-256 contract', async () => {
  const result = await invoke({ action: 'check' });
  assert.equal(result.status, 200);
  assert.equal(result.data.versionCode, 16);
  assert.equal(result.data.size, asset.size);
  assert.equal(result.data.sha256, digest);
});

test('download resolves the same asset using a temporary approved HTTPS URL', async () => {
  const result = await invoke({ action: 'download', versionCode: 16 });
  assert.equal(result.status, 200);
  assert.equal(result.data.url, 'https://release-assets.githubusercontent.com/fixture.apk');
  assert.equal(result.requests.at(-1).options.redirect, 'manual');
  assert.equal(result.requests.at(-1).options.headers.Accept, 'application/octet-stream');
});

test('release change between check and download requires a new check', async () => {
  assert.equal((await invoke({ action: 'download', versionCode: 15 })).status, 409);
});

test('ambiguous versioned APK releases and missing checksums fail closed', async () => {
  assert.equal((await invoke({ action: 'check' }, { assets: [asset, { ...asset, name: 'Sunvine-Scanner-17.apk' }] })).status, 502);
  assert.equal((await invoke({ action: 'check' }, { assets: [{ ...asset, digest: null }] })).status, 502);
});

test('ABI-suffixed APKs do not replace the required universal update asset', async () => {
  const result = await invoke({ action: 'check' }, { assets: [{ ...asset, name: 'Sunvine-Scanner-16-arm64-v8a.apk' }] });
  assert.equal(result.status, 502);
});

test('authentication, active account and download origin remain required', async () => {
  assert.equal((await invoke({ action: 'check' }, { authorization: null })).status, 401);
  assert.equal((await invoke({ action: 'check' }, { active: false })).status, 403);
  assert.equal((await invoke({ action: 'download', versionCode: 16 }, { location: 'https://fixture.invalid/untrusted.apk' })).status, 502);
});
