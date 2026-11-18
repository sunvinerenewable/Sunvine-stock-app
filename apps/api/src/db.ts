import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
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
    this.pool = new pg.Pool({ connectionString, connectionTimeoutMillis: 5000 });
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

let dbConnection: Promise<DbPool> | undefined;

async function connectDb(): Promise<DbPool> {
  const databaseUrl = process.env.DATABASE_URL;
  if (databaseUrl) {
    const pool = new PgPoolAdapter(databaseUrl);
    try {
      await pool.query('SELECT 1');
    } catch (error) {
      await pool.close();
      throw new Error('Unable to connect to configured PostgreSQL', { cause: error });
    }
    return pool;
  }

  if (process.env.NODE_ENV === 'production' || process.env.SUNVINE_LOCAL_DB !== '1') {
    throw new Error('DATABASE_URL is required. Set SUNVINE_LOCAL_DB=1 to use embedded PGlite in development.');
  }
  const dataDir = path.resolve(process.cwd(), 'local_data/postgres');
  await fs.mkdir(dataDir, { recursive: true });
  const pglite = new PGlite(dataDir);
  await pglite.waitReady;
  return new PGliteAdapter(pglite);
}

export function getDb(): Promise<DbPool> {
  dbConnection ??= connectDb().catch(error => {
    dbConnection = undefined;
    throw error;
  });
  return dbConnection;
}

export async function bootstrapLocalDb(db: DbPool): Promise<void> {
  const migrate = process.env.SUNVINE_LOCAL_MIGRATE === '1';
  const seed = process.env.SUNVINE_LOCAL_SEED === '1';
  if (!migrate && !seed) return;
  if (!(db instanceof PGliteAdapter) || process.env.NODE_ENV === 'production') {
    throw new Error('Local migration and demo seed flags require embedded development PGlite.');
  }

  const root = new URL('../../../database/', import.meta.url);
  await db.withTransaction(async tx => {
    if (migrate) {
      // The Supabase schema uses a different set of inventory tables.
      await tx.exec(await fs.readFile(fileURLToPath(new URL('migrations/001_initial_schema.sql', root)), 'utf8'));
    }
    if (seed) {
      await tx.exec(await fs.readFile(fileURLToPath(new URL('seeds/001_demo_seed.sql', root)), 'utf8'));
    }
  });
}
