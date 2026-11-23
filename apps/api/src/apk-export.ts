import { randomBytes, verify, X509Certificate, type KeyObject } from 'node:crypto';
import { readFileSync } from 'node:fs';
import express from 'express';
import { z } from 'zod';
import { verifyInstallation } from './android-attestation.js';

const lifetime = 10 * 60_000;
const challengeLifetime = 60_000;
const maxEntries = 1024;
const id = z.string().regex(/^[0-9a-f]{64}$/);
const uuid = z.string().uuid();
const date = z.string().date();
const requestSchema = z.object({
  session: id,
  preview: z.boolean(),
  filters: z.object({
    p_from: date.optional(),
    p_to: date.optional(),
    p_brand: z.string().trim().min(1).max(120).optional(),
    p_serial: z.string().trim().min(1).max(180).optional(),
  }).strict(),
}).strict();

function config(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Missing ${name}`);
  return value;
}

export function createApkExportRouter() {
  const router = express.Router();
  const packageName = config('APK_EXPORT_PACKAGE');
  const digest = config('APK_EXPORT_SIGNER_SHA256').replaceAll(':', '');
  if (!/^[a-f0-9]{64}$/i.test(digest)) throw new Error('Invalid APK signer digest');
  const signingDigest = Buffer.from(digest, 'hex');
  const pem = readFileSync(config('APK_EXPORT_ATTESTATION_ROOTS_FILE'), 'utf8');
  const roots = (pem.match(/-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----/g) ?? [])
    .map(cert => new X509Certificate(cert));
  if (!roots.length) throw new Error('Missing Android attestation roots');
  const warehouse = uuid.parse(config('APK_EXPORT_WAREHOUSE_ID'));
  const base = new URL(config('APK_EXPORT_SUPABASE_URL'));
  if (base.protocol !== 'https:' || base.username || base.password) throw new Error('HTTPS Supabase URL required');
  const apikey = config('APK_EXPORT_SUPABASE_PUBLISHABLE_KEY');
  const credentials = { email: config('APK_EXPORT_OPERATOR_EMAIL'), password: config('APK_EXPORT_OPERATOR_PASSWORD') };
  const enrollment = new Map<string, number>();
  const sessions = new Map<string, { key: KeyObject; expires: number }>();
  const requests = new Map<string, { input: z.infer<typeof requestSchema>; expires: number }>();
  let revocation: { until: number; serials: Set<string> } | undefined;
  let revocationRefresh: Promise<Set<string>> | undefined;

  function prune() {
    const now = Date.now();
    for (const [key, expiry] of enrollment) if (expiry <= now) enrollment.delete(key);
    for (const [key, session] of sessions) if (session.expires <= now) sessions.delete(key);
    for (const [key, request] of requests) if (request.expires <= now) requests.delete(key);
  }

  async function revokedSerials() {
    if (revocation && revocation.until > Date.now()) return revocation.serials;
    revocationRefresh ??= (async () => {
      const result = await fetch('https://android.googleapis.com/attestation/status', {
        signal: AbortSignal.timeout(5000), redirect: 'error',
      });
      if (!result.ok) throw new Error('Attestation status unavailable');
      const status = z.object({ entries: z.record(z.unknown()) }).parse(await result.json());
      const serials = new Set(Object.keys(status.entries).map(key => key.toLowerCase().replace(/^0+/, '')));
      revocation = { serials, until: Date.now() + 5 * 60_000 };
      return serials;
    })().finally(() => { revocationRefresh = undefined; });
    return revocationRefresh;
  }

  let operatorToken: { token: string; until: number } | undefined;
  async function snapshot(input: z.infer<typeof requestSchema>) {
    const headers = { apikey, 'Content-Type': 'application/json' };
    if (!operatorToken || operatorToken.until <= Date.now()) {
      const auth = await fetch(new URL('/auth/v1/token?grant_type=password', base), {
        method: 'POST', headers, body: JSON.stringify(credentials), signal: AbortSignal.timeout(8000), redirect: 'error',
      });
      if (!auth.ok) throw new Error('Export operator session unavailable');
      const data = z.object({ access_token: z.string(), expires_in: z.number() }).parse(await auth.json());
      operatorToken = { token: data.access_token, until: Date.now() + Math.max(0, data.expires_in - 60) * 1000 };
    }
    const response = await fetch(new URL('/rest/v1/rpc/master_excel_snapshot', base), {
      method: 'POST', headers: { ...headers, Authorization: `Bearer ${operatorToken.token}` },
      body: JSON.stringify({ p_warehouse_id: warehouse, p_preview: input.preview, ...input.filters }),
      signal: AbortSignal.timeout(25000), redirect: 'error',
    });
    if (response.status === 401) operatorToken = undefined;
    if (!response.ok) throw new Error('Warehouse export RPC unavailable');
    return response.json();
  }

  router.use((_req, res, next) => {
    res.set('Cache-Control', 'no-store');
    prune();
    next();
  });
  router.post('/enrollment-challenge', (_req, res) => {
    if (enrollment.size >= maxEntries) { res.sendStatus(429); return; }
    const challenge = randomBytes(32).toString('hex');
    enrollment.set(challenge, Date.now() + challengeLifetime);
    res.json({ challenge });
  });
  router.post('/enroll', async (req, res) => {
    const input = z.object({
      challenge: id,
      chain: z.array(z.string().min(1).max(12000)).min(2).max(8),
    }).strict().safeParse(req.body);
    if (!input.success) { res.sendStatus(400); return; }
    const { challenge, chain } = input.data;
    if (!enrollment.delete(challenge)) { res.sendStatus(401); return; }
    if (sessions.size >= maxEntries) { res.sendStatus(429); return; }
    try {
      const key = verifyInstallation(chain.map(cert => Buffer.from(cert, 'base64')), Buffer.from(challenge, 'hex'), {
        roots, packageName, signingDigest, revokedSerials: await revokedSerials(),
      });
      const session = randomBytes(32).toString('hex');
      sessions.set(session, { key, expires: Date.now() + lifetime });
      res.json({ session });
    } catch {
      res.status(403).json({ error: 'Could not verify this Sunvine installation.' });
    }
  });
  router.post('/snapshot-challenge', (req, res) => {
    const input = requestSchema.safeParse(req.body);
    if (!input.success) { res.sendStatus(400); return; }
    if (!sessions.has(input.data.session)) { res.sendStatus(401); return; }
    if (requests.size >= maxEntries) { res.sendStatus(429); return; }
    const challenge = randomBytes(32).toString('hex');
    requests.set(challenge, { input: input.data, expires: Date.now() + challengeLifetime });
    res.json({ challenge });
  });
  router.post('/snapshot', async (req, res) => {
    const input = z.object({ session: id, challenge: id, proof: z.string().min(1).max(128) })
      .strict().safeParse(req.body);
    if (!input.success) { res.sendStatus(400); return; }
    const { session, challenge, proof } = input.data;
    const key = sessions.get(session)?.key;
    const request = requests.get(challenge);
    if (!key || !request || request.input.session !== session) { res.sendStatus(401); return; }
    requests.delete(challenge);
    if (!verify('sha256', Buffer.from(challenge, 'hex'), key, Buffer.from(proof, 'base64'))) {
      res.sendStatus(403);
      return;
    }
    try {
      res.json(await snapshot(request.input));
    } catch {
      res.status(503).json({ error: 'Warehouse export is unavailable.' });
    }
  });
  return router;
}
