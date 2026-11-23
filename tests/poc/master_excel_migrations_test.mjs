import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const actor = '00000000-0000-4000-8000-000000000001';
const warehouse = '00000000-0000-4000-8000-000000000002';
const other = '00000000-0000-4000-8000-000000000003';
const organization = '00000000-0000-4000-8000-000000000004';
const supplier = '00000000-0000-4000-8000-000000000005';
const event = '00000000-0000-4000-8000-000000000006';
const db = new PGlite();
try {
  await db.exec(`
    CREATE ROLE anon;
    CREATE ROLE authenticated;
    CREATE SCHEMA auth;
    CREATE TABLE auth.users(id uuid PRIMARY KEY);
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
      AS 'SELECT nullif(current_setting(''request.jwt.claim.sub'',true),'''')::uuid';
    GRANT USAGE ON SCHEMA auth TO authenticated, anon;
  `);
  const apply = async (names) => {
    for (const name of names) {
      await db.exec(await readFile(new URL(`../../database/migrations/${name}.sql`, import.meta.url), 'utf8'));
    }
  };
  await apply(['002_supabase_schema', '003_inward_enhancements', '004_atomic_outward_dispatch']);
  const legacyTables = ['inventory_stock', 'inward_batches', 'dispatch_sessions', 'dispatch_items'];
  await db.exec(`GRANT SELECT, INSERT, UPDATE, DELETE ON ${legacyTables.join(', ')} TO anon, authenticated;`);
  const schema = async () => (await db.exec(`
    SELECT table_name,column_name,data_type,is_nullable,column_default
    FROM information_schema.columns WHERE table_schema='public' ORDER BY table_name,ordinal_position;
    SELECT tablename,indexname,indexdef FROM pg_indexes WHERE schemaname='public' ORDER BY 1,2;
    SELECT tablename,policyname,cmd,roles,qual,with_check FROM pg_policies WHERE schemaname='public' ORDER BY 1,2;
    SELECT c.conrelid::regclass::text AS table_name,c.conname,pg_get_constraintdef(c.oid)
    FROM pg_constraint c JOIN pg_class t ON t.oid=c.conrelid
    WHERE t.relnamespace='public'::regnamespace ORDER BY 1,2;
    SELECT p.proname,pg_get_functiondef(p.oid),
      has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute,
      has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute
    FROM pg_proc p WHERE p.pronamespace='public'::regnamespace ORDER BY 1;
    SELECT table_name,grantee,privilege_type FROM information_schema.role_table_grants
    WHERE table_schema='public' ORDER BY 1,2,3;
  `)).map(result => result.rows);
  const before = await schema();
  const migrations = ['005_scoped_inward_receipts', '006_master_excel_snapshot', '007_scoped_outward_dispatch'];
  const rollback = await readFile(new URL('../../docs/rollback-005-007.sql', import.meta.url), 'utf8');
  await apply(migrations.slice(0, 2));
  const partial = await schema();
  await assert.rejects(db.exec(rollback), /requires the complete rehearsed 005–007 schema/);
  await db.exec('ROLLBACK');
  assert.deepEqual(await schema(), partial);
  await apply(migrations.slice(2));
  await db.exec(rollback);
  assert.deepEqual(await schema(), before);
  await apply(migrations);
  await db.query('INSERT INTO auth.users VALUES ($1)', [actor]);
  await db.query("INSERT INTO scanner_warehouses VALUES ($1,$3,'A'),($2,$2,'B')", [warehouse, other, organization]);
  await db.query('INSERT INTO scanner_memberships VALUES ($1,$2,true,true)', [actor, warehouse]);
  await db.query("INSERT INTO parties(id,organization_id,name,type) VALUES ($1,$2,'Supplier','SUPPLIER')", [supplier, organization]);
  await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [actor]);
  await db.exec('SET ROLE authenticated');
  assert.equal((await db.query('SELECT id FROM scanner_warehouses')).rows[0].id, warehouse);
  const items = Array.from({ length: 2501 }, (_, i) => ({
    serial_raw: `00Ab${i}`, brand: 'Brand', item_type: 'PANEL',
    wattage_or_capacity: '550W', dcr_type: 'DCR',
  }));
  const commit = async (scope, payload, key = event) => (await db.query(
    'SELECT commit_inward_batch($1,$2,$3,$4,$5) AS receipt',
    [key, scope, supplier, null, JSON.stringify(payload)],
  )).rows[0].receipt;
  const receipt = await commit(warehouse, items);
  assert.deepEqual(await commit(warehouse, items), receipt);
  await assert.rejects(commit(warehouse, items.slice(1)), /Retry ID/);
  await assert.rejects(commit(other, items), /access denied/);
  await assert.rejects(commit(warehouse, [{ ...items[0], serial_raw: 'New' }, items[0]],
    '00000000-0000-4000-8000-000000000007'), /duplicate key/);
  await db.exec('RESET ROLE');
  assert.equal((await db.query("SELECT count(*)::int AS count FROM inventory_stock WHERE serial_raw='New'")).rows[0].count, 0);
  assert.equal((await db.query('SELECT count(*)::int AS count FROM inward_batches')).rows[0].count, 1);
  await db.query("INSERT INTO inward_batches(supplier_name,total_items,warehouse_id) VALUES ('Fixture',3,$1)", [warehouse]);
  await db.query("INSERT INTO dispatch_sessions(id,party_name,total_panels,warehouse_id) VALUES ('mismatch','Customer',2,$1),('other','Customer',1,$2),('unassigned','Customer',1,NULL)", [warehouse, other]);
  await db.exec(`INSERT INTO dispatch_items(session_id,serial_normalized,serial_raw,brand,wattage_or_capacity,dcr_type)
    SELECT id,'00AB0','00Ab0','Brand','550W','DCR' FROM dispatch_sessions;
    SET ROLE authenticated;`);
  const dispatch = () => db.query(
    'SELECT commit_scoped_outward_dispatch($1,$2,NULL,NULL,$3) AS result',
    ['00000000-0000-4000-8000-000000000008', 'Customer', JSON.stringify(items.slice(0,1501))],
  );
  const dispatched = await dispatch();
  assert.deepEqual((await dispatch()).rows, dispatched.rows);
  assert.equal(dispatched.rows[0].result.total_panels, 1501);
  await assert.rejects(db.query(
    "SELECT commit_outward_dispatch_atomic('Customer',NULL,NULL,'legacy-scoped',$1)",
    [JSON.stringify(items.slice(1501,1502))]), /Cannot dispatch scoped stock/);
  const report = async (preview, serial = null, scope = warehouse) => (await db.query(
    'SELECT master_excel_snapshot($1,$2,NULL,NULL,NULL,$3) AS report', [scope, preview, serial],
  )).rows[0].report;
  assert.equal((await report(true)).inward, null);
  const workbook = await report(false);
  assert.equal(workbook.inward[0].serials.length, 2501);
  assert.equal(workbook.outward[0].serials.length, 1501);
  assert.equal(workbook.outward.length, 1);
  assert.equal(workbook.excluded_receipts, 1);
  assert.equal(workbook.excluded_dispatches, 1);
  const filtered = await report(false, '00Ab0');
  assert.deepEqual(filtered.inward[0].serials, ['00Ab0']);
  assert.deepEqual(filtered.outward[0].serials, ['00Ab0']);
  assert.deepEqual(await report(false), workbook);
  await db.exec('RESET ROLE');
  await db.query("UPDATE inward_batches SET remarks='Stored remark' WHERE id=$1", [receipt.batch_id]);
  await apply(['009_master_excel_template_metadata']);
  await db.exec('SET ROLE authenticated');
  const template = await report(false, '00Ab0');
  assert.equal(template.inward[0].remarks, 'Stored remark');
  assert.equal(template.outward[0].brand, 'Brand');
  assert.equal(template.outward[0].capacity, '550W');
  await db.exec('RESET ROLE');
  await apply(['010_scanner_shared_stock']);
  const staff = '00000000-0000-4000-8000-000000000099';
  await db.query('INSERT INTO auth.users VALUES ($1)', [staff]);
  await db.query('INSERT INTO scanner_shared_stock_config(warehouse_id) VALUES ($1)', [warehouse]);
  await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [staff]);
  await db.exec('SET ROLE authenticated');
  assert.deepEqual((await db.query('SELECT * FROM scanner_shared_stock()')).rows, []);
  await assert.rejects(db.query('SELECT scanner_set_shared_staff_access($1,true)', [staff]), /permission denied/);
  await db.exec('RESET ROLE');
  await db.query('SELECT scanner_set_shared_staff_access($1,true)', [staff]);
  await db.exec('SET ROLE authenticated');
  assert.equal((await db.query('SELECT * FROM scanner_shared_stock()')).rows[0].id, warehouse);
  assert.equal((await report(false, '00Ab0')).inward[0].serials[0], '00Ab0');
  await db.exec('RESET ROLE');
  await db.query('SELECT scanner_set_shared_staff_access($1,false)', [staff]);
  await db.exec('SET ROLE authenticated');
  assert.deepEqual((await db.query('SELECT * FROM scanner_shared_stock()')).rows, []);
  await assert.rejects(report(false), /access denied/);
  await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [actor]);
  await assert.rejects(report(false, null, other), /access denied/);
  await db.exec('RESET ROLE; SET ROLE anon;');
  await assert.rejects(report(false), /permission denied/);
  await assert.rejects(dispatch(), /permission denied/);
  await db.exec('RESET ROLE');
  assert.deepEqual((await db.query(`SELECT (SELECT count(*)::int FROM inward_batches) AS receipts,
    (SELECT count(*)::int FROM inward_receipt_lines) AS lines,
    (SELECT count(*)::int FROM inventory_stock) AS stock,
    (SELECT count(*)::int FROM dispatch_items) AS dispatch_lines`)).rows[0],
  { receipts: 2, lines: 2501, stock: 2501, dispatch_lines: 1504 });
  await db.exec(`
    GRANT SELECT, INSERT, UPDATE ON inventory_stock TO anon;
    SET ROLE anon;
    INSERT INTO inventory_stock(serial_raw,serial_normalized,inward_supplier)
      VALUES ('Legacy-1','LEGACY1','Legacy supplier');
    INSERT INTO inward_batches(supplier_name,total_items) VALUES ('Legacy supplier',1);
  `);
  const legacy = await db.query(`
    SELECT commit_outward_dispatch_atomic('Legacy customer',NULL,NULL,'legacy-valid',
      '[{"serial_raw":"Legacy-1","brand":"Sunvine Solar"}]') AS result
  `);
  assert.equal(legacy.rows[0].result.total_panels, 1);
  await db.exec(`
    INSERT INTO dispatch_sessions(id,party_name,total_panels) VALUES ('legacy-direct','Customer',1);
    INSERT INTO dispatch_items(session_id,serial_normalized,serial_raw,brand,wattage_or_capacity,dcr_type)
      VALUES ('legacy-direct','LEGACY1','Legacy-1','Sunvine Solar','550W','DCR');
    DELETE FROM dispatch_items WHERE session_id='legacy-direct';
    DELETE FROM dispatch_sessions WHERE id='legacy-direct';
    INSERT INTO inward_batches(supplier_name,total_items) VALUES ('Legacy disposable',1);
    DELETE FROM inward_batches WHERE supplier_name='Legacy disposable';
    INSERT INTO inventory_stock(serial_raw,serial_normalized) VALUES ('Disposable','DISPOSABLE');
    DELETE FROM inventory_stock WHERE serial_normalized='DISPOSABLE';
  `);
  for (const [table, condition, update] of [
    ['inventory_stock', "serial_raw='Legacy-1'", 'updated_at=updated_at'],
    ['inward_batches', "supplier_name='Legacy supplier'", 'total_items=total_items'],
    ['dispatch_items', "session_id='legacy-valid'", 'brand=brand'],
    ['dispatch_sessions', "id='legacy-valid'", 'total_panels=total_panels'],
  ]) {
    assert.equal((await db.query(`SELECT 1 FROM ${table} WHERE ${condition}`)).rows.length, 1);
    assert.equal((await db.query(`UPDATE ${table} SET ${update} WHERE ${condition} RETURNING 1`)).rows.length, 1);
    assert.equal((await db.query(`SELECT 1 FROM ${table} WHERE ${condition}`)).rows.length, 1);
  }
  await db.exec('RESET ROLE');
  assert.equal((await db.query("SELECT warehouse_id FROM dispatch_sessions WHERE id='legacy-valid'")).rows[0].warehouse_id, null);
  const extraItem = {...items[0], serial_raw: 'Warehouse-B'};
  await db.query("INSERT INTO scanner_memberships VALUES ($1,$2,true,true)", [actor, other]);
  await db.query("INSERT INTO inventory_stock(serial_raw,serial_normalized,brand,warehouse_id) VALUES ('Warehouse-B','WAREHOUSEB','Brand',$1)", [other]);
  await db.exec('SET ROLE authenticated');
  await assert.rejects(db.query(
    'SELECT commit_scoped_outward_dispatch($1,$2,NULL,NULL,$3)',
    ['00000000-0000-4000-8000-000000000009', 'Customer', JSON.stringify([items[1501], extraItem])],
  ), error => error.message.includes('multiple warehouses') &&
    error.detail.includes('A: 00Ab1501') && error.detail.includes('B: Warehouse-B'));
  await db.exec('RESET ROLE');
  await assert.rejects(db.exec(rollback), /Scoped data exists/);
  await db.exec('ROLLBACK');
  await apply(['011_project_stock_viewer']);
  await db.query('INSERT INTO scanner_project_stock_viewers(user_id) VALUES ($1)', [staff]);
  await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [staff]);
  await db.exec('SET ROLE authenticated');
  assert.equal((await db.query('SELECT scanner_can_view_project_stock() AS allowed')).rows[0].allowed, true);
  const firstPage = (await db.query('SELECT id FROM scanner_project_stock_page()')).rows;
  assert.equal(firstPage.length, 500);
  const nextPage = (await db.query('SELECT id FROM scanner_project_stock_page($1)', [firstPage.at(-1).id])).rows;
  assert.ok(nextPage[0].id > firstPage.at(-1).id);
  const project = await report(false, 'Legacy-1', null);
  assert.equal(project.outward[0].serials[0], 'Legacy-1');
  await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [actor]);
  await assert.rejects(db.query('SELECT * FROM scanner_project_stock_page()'), /access denied/);
  await assert.rejects(report(false, null, null), /access denied/);
  await db.exec('RESET ROLE; SET ROLE anon;');
  await assert.rejects(db.query('SELECT * FROM scanner_project_stock_page()'), /permission denied/);
  await db.exec('RESET ROLE');
  await apply(['012_signed_in_project_stock']);
  const newUser = '00000000-0000-4000-8000-000000000098';
  await db.query('INSERT INTO auth.users VALUES ($1)', [newUser]);
  await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [newUser]);
  await db.exec('SET ROLE authenticated');
  assert.equal((await db.query('SELECT id FROM scanner_project_stock_page()')).rows.length, 500);
  assert.equal((await report(false, 'Legacy-1', null)).outward[0].serials[0], 'Legacy-1');
  await assert.rejects(report(false, null, warehouse), /access denied/);
  await db.exec('RESET ROLE; SET ROLE anon;');
  await assert.rejects(db.query('SELECT * FROM scanner_project_stock_page()'), /permission denied/);
  await db.exec('RESET ROLE');
  assert.equal((await db.query("SELECT to_regclass('public.scanner_project_stock_viewers') AS approval_table")).rows[0].approval_table, null);
  await apply(['013_master_excel_unlinked_inward']);
  await db.exec('SET ROLE authenticated');
  const legacyInward = await report(false, 'Legacy-1', null);
  assert.equal(legacyInward.unlinked_inward_serials, 1);
  assert.deepEqual(legacyInward.inward[0].serials, ['Legacy-1']);
  assert.match(legacyInward.inward[0].remarks, /receipt link unavailable/);
  assert.equal(legacyInward.inward[0].metadata[1], null);
  assert.equal(legacyInward.inward[0].warehouse_name, null);
  const linkedInward = await report(false, '00Ab0', null);
  assert.equal(linkedInward.unlinked_inward_serials, 0);
  assert.equal(linkedInward.inward.length, 1);
  await db.exec('RESET ROLE');
  if (process.argv.includes('--missing-007')) {
    await db.exec(`
      DROP POLICY member_dispatch_header ON dispatch_sessions;
      DROP POLICY member_dispatch_lines ON dispatch_items;
      DROP FUNCTION commit_scoped_outward_dispatch(uuid,text,text,text,jsonb,text);
      DROP TABLE scoped_dispatch_requests;
      DROP FUNCTION commit_outward_dispatch_core(text,text,text,text,jsonb);
    `);
  }
  await apply(['014_signed_in_stock_operations']);
  await db.exec('SET ROLE authenticated');
  const fresh = await db.query('SELECT master_excel_snapshot(true)');
  assert.ok(fresh.rows[0].master_excel_snapshot.inward_columns > 0);
  const testItems = JSON.stringify([{serial_raw:'001Case',brand:'Brand',item_type:'PANEL',wattage_or_capacity:'550W',dcr_type:'DCR'}]);
  const receive = () => db.query('SELECT commit_inward_batch($1,$2,NULL,$3)', [other,supplier,testItems]);
  assert.deepEqual((await receive()).rows,(await receive()).rows);
  const staffDispatch = () => db.query("SELECT commit_scoped_outward_dispatch($1,'Customer',NULL,NULL,$2)", [other,testItems]);
  assert.deepEqual((await staffDispatch()).rows,(await staffDispatch()).rows);
  await db.query("SELECT record_stock_return($1,'001Case','Brand')",[event]);
  await db.query("SELECT record_stock_return($1,'001Case','Brand','AVAILABLE')",[other]);
  await db.exec('RESET ROLE; SET ROLE anon');
  await assert.rejects(db.query('SELECT * FROM inventory_stock'), /permission denied/);
  await assert.rejects(receive(), /permission denied/);
  await assert.rejects(staffDispatch(), /permission denied/);
  await assert.rejects(db.query("SELECT commit_outward_dispatch_core('X',NULL,NULL,NULL,'[]')"), /permission denied/);
  await assert.rejects(db.query('SELECT master_excel_snapshot(true)'), /permission denied/);
  await db.exec('RESET ROLE');
  await apply(['015_inward_export_receipt_order']);
  // Exercise three same-day receipts with distinct recorded creation times.
  for (const [index, quantity] of [9,10,4].entries()) {
    const serials = Array.from({length:quantity}, (_,j)=>({
      serial_raw:`order-${index}-${j}`,brand:'OrderTest',item_type:'PANEL',
      wattage_or_capacity:'550W',dcr_type:index===2?'NON_DCR':'DCR'
    }));
    const batch = await db.query("SELECT commit_inward_batch(gen_random_uuid(),NULL,NULL,$1)->>'batch_id' AS id",[JSON.stringify(serials)]);
    await db.query("UPDATE inward_batches SET created_at=timestamptz '2026-11-23 09:00Z'+$1::int*interval '1 hour' WHERE id=$2",[index,batch.rows[0].id]);
  }
  await db.exec('SET ROLE authenticated');
  const ordered = await db.query("SELECT master_excel_snapshot(false,NULL,NULL,'OrderTest') AS book");
  assert.deepEqual(ordered.rows[0].book.inward.map(batch=>batch.serials.length),[9,10,4]);
  console.log('Login-only operations and anonymous denial passed.');
  console.log('Rollback catalog matched baseline; guarded populated rollback, legacy DML and mixed-warehouse detail passed.');
  console.log('Migration rehearsal passed: atomic receipt, exact replay, denied access, filtered and full snapshots, read-only retries.');
} finally {
  await db.close();
}

