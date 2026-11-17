import fs from 'node:fs/promises';
import path from 'node:path';
import pg from 'pg';
import { PGlite } from '@electric-sql/pglite';

export interface DbClient {
  query<T = any>(sql: string, params?: any[]): Promise<{ rows: T[]; rowCount: number | null }>;
  exec(sql: string): Promise<void>;
}

export interface DbPool extends DbClient {
  withTransaction<T>(fn: (client: DbClient) => Promise<T>): Promise<T>;
  close(): Promise<void>;
}

class PgPoolAdapter implements DbPool {
  private pool: pg.Pool;

  constructor(connectionString: string) {
    this.pool = new pg.Pool({ connectionString });
  }

  async query<T = any>(sql: string, params?: any[]): Promise<{ rows: T[]; rowCount: number | null }> {
    const res = await this.pool.query(sql, params);
    return { rows: res.rows as T[], rowCount: res.rowCount };
  }

  async exec(sql: string): Promise<void> {
    await this.pool.query(sql);
  }

  async withTransaction<T>(fn: (client: DbClient) => Promise<T>): Promise<T> {
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      const adapter: DbClient = {
        query: async <Res = any>(sql: string, params?: any[]) => {
          const r = await client.query(sql, params);
          return { rows: r.rows as Res[], rowCount: r.rowCount };
        },
        exec: async (sql: string) => {
          await client.query(sql);
        }
      };
      const result = await fn(adapter);
      await client.query('COMMIT');
      return result;
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }

  async close(): Promise<void> {
    await this.pool.end();
  }
}

class PGliteAdapter implements DbPool {
  private pglite: PGlite;

  constructor(pglite: PGlite) {
    this.pglite = pglite;
  }

  async query<T = any>(sql: string, params?: any[]): Promise<{ rows: T[]; rowCount: number | null }> {
    const res = await this.pglite.query(sql, params);
    return { rows: res.rows as T[], rowCount: res.rows.length };
  }

  async exec(sql: string): Promise<void> {
    await this.pglite.exec(sql);
  }

  async withTransaction<T>(fn: (client: DbClient) => Promise<T>): Promise<T> {
    return await this.pglite.transaction(async (tx) => {
      const adapter: DbClient = {
        query: async <Res = any>(sql: string, params?: any[]) => {
          const r = await tx.query(sql, params);
          return { rows: r.rows as Res[], rowCount: r.rows.length };
        },
        exec: async (sql: string) => {
          await tx.exec(sql);
        }
      };
      return await fn(adapter);
    });
  }

  async close(): Promise<void> {
    await this.pglite.close();
  }
}

let dbInstance: DbPool | null = null;

export async function getDb(): Promise<DbPool> {
  if (dbInstance) return dbInstance;

  const databaseUrl = process.env.DATABASE_URL;
  if (databaseUrl && !databaseUrl.includes('localhost:5432/sunvine_scanner')) {
    try {
      console.log('[DB] Connecting to remote PostgreSQL via pg.Pool...');
      const pool = new PgPoolAdapter(databaseUrl);
      // test query
      await pool.query('SELECT 1');
      dbInstance = pool;
      return dbInstance;
    } catch (e) {
      console.warn('[DB] Could not connect to remote PostgreSQL. Falling back to local embedded Postgres engine (PGlite).', e);
    }
  }

  // Use embedded PGlite for local development and test stability
  const dataDir = path.resolve(process.cwd(), 'local_data/postgres');
  await fs.mkdir(dataDir, { recursive: true });

  // Clear stale postmaster.pid if leftover from an unclean server shutdown
  const pidFile = path.join(dataDir, 'postmaster.pid');
  try {
    await fs.unlink(pidFile);
    console.log('[DB] Removed stale postmaster.pid');
  } catch (e: any) {
    // Ignore ENOENT (file not found)
  }

  console.log(`[DB] Initializing embedded PostgreSQL (PGlite) at ${dataDir}...`);
  const pglite = new PGlite(dataDir);
  await pglite.waitReady;
  dbInstance = new PGliteAdapter(pglite);
  return dbInstance;
}

export async function runMigrationsAndSeeds(db: DbPool): Promise<void> {
  console.log('[DB] Running database schema migrations...');
  const migrationsDir = path.resolve(process.cwd(), 'database/migrations');
  const migrationFiles = (await fs.readdir(migrationsDir))
    .filter(f => f.endsWith('.sql'))
    .sort();

  for (const file of migrationFiles) {
    const filePath = path.join(migrationsDir, file);
    const sql = await fs.readFile(filePath, 'utf-8');
    await db.exec(sql);
    console.log(`[DB] Applied migration: ${file}`);
  }

  console.log('[DB] Checking seed data...');
  const seedsDir = path.resolve(process.cwd(), 'database/seeds');
  const seedFiles = (await fs.readdir(seedsDir))
    .filter(f => f.endsWith('.sql'))
    .sort();

  for (const file of seedFiles) {
    const filePath = path.join(seedsDir, file);
    const sql = await fs.readFile(filePath, 'utf-8');
    await db.exec(sql);
    console.log(`[DB] Applied seed: ${file}`);
  }
  console.log('[DB] Migrations and seeds applied successfully.');
}
