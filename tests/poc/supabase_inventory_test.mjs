import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const [organization, otherOrg, warehouse, otherWarehouse, actor, supplier, customer] =
  Array.from({ length: 7 }, randomUUID);
const row = { serial_raw: '001Ab', brand: 'Example', item_type: 'PANEL',
  wattage_or_capacity: '550W', wattage_wp: 550, dcr_type: 'DCR' };
const inward = (event, items) => db.query(
  'SELECT public.commit_inward_batch($1,$2,$3,$4) AS result',
  [event, warehouse, supplier, JSON.stringify(items)],
);
const dispatch = (event, source, items) => db.query(
  'SELECT public.commit_outward_dispatch($1,$2,$3,$4) AS result',
  [event, source, customer, JSON.stringify(items)],
);
try {
  await db.exec(`
    CREATE ROLE anon;
    CREATE ROLE authenticated;
    CREATE SCHEMA auth;
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
    AS 'SELECT nullif(current_setting(''request.jwt.claim.sub'', true), '''')::uuid';
    GRANT USAGE ON SCHEMA auth TO authenticated;
  `);
  for (const file of ['002_supabase_schema.sql', '003_supabase_inventory_operations.sql']) {
    await db.exec(await readFile(new URL('../../database/migrations/' + file, import.meta.url), 'utf8'));
  }
  await db.query("INSERT INTO public.scanner_organizations VALUES ($1,'Example'),($2,'Other')", [organization, otherOrg]);
  await db.query("INSERT INTO public.scanner_warehouses VALUES ($1,$3,'A'),($2,$3,'B')", [warehouse, otherWarehouse, organization]);
  await db.query("INSERT INTO public.scanner_memberships VALUES ($1,$2,$3,'ADMIN'),($1,$2,$4,'ADMIN')", [actor, organization, warehouse, otherWarehouse]);
  await db.query("INSERT INTO public.parties(id, organization_id, name, type) VALUES ($1,$3,'Supplier','SUPPLIER'),($2,$3,'Customer','CUSTOMER')", [supplier, customer, organization]);
  await db.query("SELECT set_config('request.jwt.claim.sub', $1, false)", [actor]);
  await db.exec('SET ROLE authenticated');
  const receipt = randomUUID();
  const lines = [row, { ...row, serial_raw: '001ab' }];
  assert.deepEqual((await inward(receipt, lines)).rows, (await inward(receipt, lines)).rows);
  await assert.rejects(inward(receipt, [row]), /Event ID/);
  await assert.rejects(db.exec("UPDATE public.inventory_stock SET status = 'DISPATCHED'"), /permission denied/);
  await assert.rejects(dispatch(randomUUID(), otherWarehouse, [row]), /warehouse/);
  await assert.rejects(dispatch(randomUUID(), warehouse, [row, { ...row, serial_raw: 'ZZ-missing' }]), /warehouse/);
  assert.equal((await db.query('SELECT * FROM public.dispatch_sessions')).rows.length, 0);
  const event = randomUUID();
  const committed = await dispatch(event, warehouse, [row]);
  assert.deepEqual(committed.rows, (await dispatch(event, warehouse, [row])).rows);
  await assert.rejects(dispatch(randomUUID(), warehouse, [row]), /status/);
  const returned = await db.query('SELECT public.commit_inventory_return($1,$2,$3,$4) AS result', [randomUUID(),warehouse,row.brand,row.serial_raw]);
  assert.equal(returned.rows[0].result.status, 'QUARANTINED');
  await assert.rejects(dispatch(randomUUID(), warehouse, [row]), /status/);
  const inspected = await db.query('SELECT public.inspect_inventory_return($1,$2,$3,$4,$5) AS result', [randomUUID(),warehouse,row.brand,row.serial_raw,'AVAILABLE']);
  assert.equal(inspected.rows[0].result.status, 'AVAILABLE');
  const attempts = await Promise.allSettled([
    dispatch(randomUUID(), warehouse, [row]),
    dispatch(randomUUID(), warehouse, [row]),
  ]);
  assert.deepEqual(attempts.map(({ status }) => status).sort(), ['fulfilled', 'rejected']);
  assert.equal((await db.query("SELECT serial_raw FROM public.inventory_stock WHERE status = 'AVAILABLE'")).rows[0].serial_raw, '001ab');
  await db.exec('RESET ROLE');
  await db.query("UPDATE public.scanner_memberships SET role = 'VIEWER' WHERE user_id = $1", [actor]);
  await db.exec('SET ROLE authenticated');
  await assert.rejects(inward(randomUUID(), [row]), /access denied/);
  await db.query("SELECT set_config('request.jwt.claim.sub', $1, false)", [randomUUID()]);
  assert.equal((await db.query('SELECT * FROM public.inventory_stock')).rows.length, 0);
  await assert.rejects(dispatch(randomUUID(), warehouse, [row]), /access denied/);
  await db.exec('RESET ROLE; SET ROLE anon');
  await assert.rejects(db.exec('SELECT * FROM public.inventory_stock'), /permission denied/);
  console.log('Supabase inventory fixture assertions passed');
} finally {
  await db.close();
}
