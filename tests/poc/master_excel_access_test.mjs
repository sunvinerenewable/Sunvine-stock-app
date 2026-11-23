import assert from 'node:assert/strict';
import { PGlite } from '@electric-sql/pglite';

// Fixture schema only. The deployed receipt and membership schema is unverified.
const db = new PGlite();
try {
  await db.exec(`
    CREATE TABLE access_scope (actor text, organization text, warehouse text);
    CREATE TABLE movement (id int PRIMARY KEY, organization text, warehouse text,
      direction text, movement_date date, recorded_total int, confirmed boolean);
    CREATE TABLE movement_line (movement_id int REFERENCES movement, serial text, brand text);
    INSERT INTO access_scope VALUES ('user','org','A'), ('admin','org','A'), ('admin','org','B');
    INSERT INTO movement VALUES
      (1,'org','A','INWARD','2026-01-01',2501,true),
      (2,'org','A','OUTWARD','2026-01-02',1501,true),
      (3,'org','A','INWARD','2026-01-01',3,true),
      (4,'org','A','OUTWARD','2026-01-02',2,true),
      (5,'org','B','INWARD','2026-01-01',1,true),
      (6,'other','A','INWARD','2026-01-01',1,true),
      (7,'org','A','OUTWARD','2026-01-02',1,false);
    INSERT INTO movement_line
      SELECT 1, lpad(n::text,5,'0'), 'Fixture' FROM generate_series(1,2501) n
      UNION ALL SELECT 2, lpad(n::text,5,'0'), 'Fixture' FROM generate_series(1,1501) n
      UNION ALL SELECT id, '00001', 'Fixture' FROM movement WHERE id IN (4,5,6,7);
    CREATE ROLE fixture_caller;
    CREATE FUNCTION fixture_export(serial_filter text DEFAULT NULL)
    RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
      WITH scoped AS (
        SELECT m.*, (SELECT count(*) FROM public.movement_line l WHERE l.movement_id=m.id) AS lines
        FROM public.movement m
        WHERE confirmed AND EXISTS (
          SELECT 1 FROM public.access_scope a
          WHERE a.actor = nullif(current_setting('request.jwt.claim.sub',true),'')
            AND a.organization=m.organization AND a.warehouse=m.warehouse
        )
      ), eligible_lines AS (
        SELECT s.direction, s.id, s.movement_date, l.serial, l.brand
        FROM scoped s JOIN public.movement_line l ON l.movement_id=s.id
        WHERE (s.direction='INWARD' OR s.recorded_total=s.lines)
          AND (serial_filter IS NULL OR l.serial=serial_filter)
      )
      SELECT jsonb_build_object(
        'lines', coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY movement_date,id,serial,brand)
                          FROM eligible_lines e), '[]'::jsonb),
        'verified_from', (SELECT min(movement_date) FROM scoped WHERE direction='INWARD' AND lines>0),
        'verified_to', (SELECT max(movement_date) FROM scoped WHERE direction='INWARD' AND lines>0),
        'excluded_receipts', (SELECT count(*) FROM scoped WHERE direction='INWARD' AND lines=0),
        'excluded_serials', (SELECT coalesce(sum(recorded_total),0) FROM scoped WHERE direction='INWARD' AND lines=0),
        'mismatches', coalesce((SELECT jsonb_agg(id ORDER BY id) FROM scoped
                                WHERE direction='OUTWARD' AND recorded_total<>lines), '[]'::jsonb)
      );
    $$;
    REVOKE ALL ON FUNCTION fixture_export(text) FROM PUBLIC;
    GRANT EXECUTE ON FUNCTION fixture_export(text) TO fixture_caller;
    SET ROLE fixture_caller;
  `);
  const snapshot = async (actor, serial = null) => {
    await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [actor]);
    return (await db.query('SELECT fixture_export($1) AS report', [serial])).rows[0].report;
  };
  const user = await snapshot('user');
  assert.equal(user.lines.filter(row => row.direction === 'INWARD').length, 2501);
  assert.equal(user.lines.filter(row => row.direction === 'OUTWARD').length, 1501);
  assert.equal(user.verified_from, '2026-01-01');
  assert.equal(user.verified_to, '2026-01-01');
  assert.equal(user.excluded_receipts, 1);
  assert.equal(user.excluded_serials, 3);
  assert.deepEqual(user.mismatches, [4]);
  assert.deepEqual((await snapshot('user', '00001')).lines.map(row => row.id), [1, 2]);
  assert.deepEqual((await snapshot('user', '1')).lines, []);
  assert.equal((await snapshot('admin')).lines.length, 4003);
  assert.deepEqual((await snapshot('')).lines, []);
  assert.deepEqual((await snapshot('unknown')).lines, []);
  await assert.rejects(db.exec('SELECT * FROM movement_line'), /permission denied/);
  await assert.rejects(db.exec('DELETE FROM movement'), /permission denied/);
  console.log('Fixture passed: 2501 inward, 1501 outward, one mismatched session excluded (ID 4), scoped access and default deny.');
} finally {
  await db.close();
}
