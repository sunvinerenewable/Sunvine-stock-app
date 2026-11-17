import express, { Request, Response } from 'express';
import cors from 'cors';
import bcrypt from 'bcryptjs';
import { v4 as uuidv4 } from 'uuid';
import { getDb, runMigrationsAndSeeds } from './db.js';
import { authenticate, generateToken, requireRole } from './auth.js';
import {
  normalizeSerial,
  sanitizeForExcel,
  ERROR_CODES,
  ScanEventBatchRequestSchema,
} from '@sunvine/shared';

const app = express();
const PORT = process.env.PORT || 4000;

app.use(cors());
app.use(express.json({ limit: '10mb' }));

// Healthcheck
app.get('/health', (req: Request, res: Response) => {
  res.json({ status: 'ok', service: 'sunvine-scanner-bridge-api', timestamp: new Date().toISOString() });
});

// 1. Auth: Login
app.post('/api/v1/auth/login', async (req: Request, res: Response) => {
  const { identifier, password } = req.body;
  if (!identifier || !password) {
    res.status(400).json({ error: ERROR_CODES.VALIDATION_ERROR, message: 'Identifier and password required' });
    return;
  }

  try {
    const db = await getDb();
    const result = await db.query(
      'SELECT id, organization_id, username, email, password_hash, role, active FROM users WHERE (email = $1 OR username = $1) AND active = TRUE',
      [identifier]
    );

    if (result.rows.length === 0) {
      res.status(401).json({ error: ERROR_CODES.UNAUTHORIZED, message: 'Invalid credentials' });
      return;
    }

    const user = result.rows[0];
    const passwordMatch = await bcrypt.compare(password, user.password_hash);
    if (!passwordMatch) {
      res.status(401).json({ error: ERROR_CODES.UNAUTHORIZED, message: 'Invalid credentials' });
      return;
    }

    const token = generateToken({
      id: user.id,
      organizationId: user.organization_id,
      username: user.username,
      role: user.role,
    });

    res.json({
      token,
      user: {
        id: user.id,
        organizationId: user.organization_id,
        username: user.username,
        email: user.email,
        role: user.role,
      },
    });
  } catch (err: any) {
    console.error('Login error', err);
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

// 2. Current User Profile
app.get('/api/v1/me', authenticate, (req: Request, res: Response) => {
  res.json({ user: req.user });
});

// 3. Masters: Brands
app.get('/api/v1/masters/brands', authenticate, async (req: Request, res: Response) => {
  try {
    const db = await getDb();
    const result = await db.query(
      'SELECT id, name, active FROM brands WHERE organization_id = $1 AND active = TRUE ORDER BY name ASC',
      [req.user!.organizationId]
    );
    res.json({ brands: result.rows });
  } catch (err: any) {
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

// 4. Masters: Panel Models
app.get('/api/v1/masters/panel-models', authenticate, async (req: Request, res: Response) => {
  try {
    const db = await getDb();
    const brandId = req.query.brandId as string | undefined;
    let query = 'SELECT id, brand_id, model_code, wattage_wp, active FROM panel_models WHERE organization_id = $1 AND active = TRUE';
    const params: any[] = [req.user!.organizationId];

    if (brandId) {
      params.push(brandId);
      query += ' AND brand_id = $2';
    }
    query += ' ORDER BY model_code ASC';

    const result = await db.query(query, params);
    res.json({ panelModels: result.rows });
  } catch (err: any) {
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

// 5. Masters: Warehouses
app.get('/api/v1/masters/warehouses', authenticate, async (req: Request, res: Response) => {
  try {
    const db = await getDb();
    const result = await db.query(
      'SELECT id, code, name, active FROM warehouses WHERE organization_id = $1 AND active = TRUE ORDER BY name ASC',
      [req.user!.organizationId]
    );
    res.json({ warehouses: result.rows });
  } catch (err: any) {
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

// 6. Masters: Parties
app.get('/api/v1/masters/parties', authenticate, async (req: Request, res: Response) => {
  try {
    const db = await getDb();
    const partyType = req.query.type as string | undefined;
    let query = 'SELECT id, name, party_type, active FROM parties WHERE organization_id = $1 AND active = TRUE';
    const params: any[] = [req.user!.organizationId];

    if (partyType) {
      params.push(partyType);
      query += ' AND party_type = $2';
    }
    query += ' ORDER BY name ASC';

    const result = await db.query(query, params);
    res.json({ parties: result.rows });
  } catch (err: any) {
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

// 7. Inventory: Summary Counts
app.get('/api/v1/inventory/summary', authenticate, async (req: Request, res: Response) => {
  try {
    const db = await getDb();
    const result = await db.query(
      `SELECT status, COUNT(*)::int as count 
       FROM inventory_serials 
       WHERE organization_id = $1 
       GROUP BY status`,
      [req.user!.organizationId]
    );

    const counts: Record<string, number> = {
      AVAILABLE: 0,
      DISPATCHED: 0,
      QUARANTINED: 0,
      DAMAGED: 0,
    };

    for (const row of result.rows) {
      counts[row.status] = row.count;
    }

    res.json({ summary: counts });
  } catch (err: any) {
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

// 8. Inventory: Serial Lookup
app.get('/api/v1/inventory/serials', authenticate, async (req: Request, res: Response) => {
  try {
    const db = await getDb();
    const { serial, brandId, warehouseId, status } = req.query;

    let query = `
      SELECT s.id, s.serial_raw, s.serial_normalized, s.status, s.initial_inward_date, s.last_outward_date,
             b.name as brand_name, m.model_code, m.wattage_wp, w.name as warehouse_name
      FROM inventory_serials s
      JOIN brands b ON s.brand_id = b.id
      JOIN panel_models m ON s.panel_model_id = m.id
      JOIN warehouses w ON s.current_warehouse_id = w.id
      WHERE s.organization_id = $1
    `;
    const params: any[] = [req.user!.organizationId];

    if (serial) {
      params.push(normalizeSerial(String(serial)));
      query += ` AND s.serial_normalized = $${params.length}`;
    }
    if (brandId) {
      params.push(brandId);
      query += ` AND s.brand_id = $${params.length}`;
    }
    if (warehouseId) {
      params.push(warehouseId);
      query += ` AND s.current_warehouse_id = $${params.length}`;
    }
    if (status) {
      params.push(status);
      query += ` AND s.status = $${params.length}`;
    }

    query += ' ORDER BY s.created_at DESC LIMIT 100';

    const result = await db.query(query, params);
    res.json({ serials: result.rows });
  } catch (err: any) {
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

// 9. Batch Scan Events Sync (Offline / Online ingestion)
app.post('/api/v1/scan-events/batch', authenticate, async (req: Request, res: Response) => {
  const parseResult = ScanEventBatchRequestSchema.safeParse(req.body);
  if (!parseResult.success) {
    res.status(400).json({ error: ERROR_CODES.VALIDATION_ERROR, details: parseResult.error.format() });
    return;
  }

  const { deviceId, transactionType, partyId, referenceNo, items } = parseResult.data;
  const orgId = req.user!.organizationId;
  const operatorId = req.user!.id;

  try {
    const db = await getDb();
    const batchId = uuidv4();
    const results: any[] = [];
    let acceptedCount = 0;
    let provisionalCount = 0;
    let duplicateCount = 0;
    let conflictCount = 0;
    let rejectedCount = 0;

    await db.withTransaction(async (tx) => {
      // Register or update device
      await tx.query(
        `INSERT INTO devices (id, organization_id, user_id, label, last_seen_at)
         VALUES ($1, $2, $3, $4, NOW())
         ON CONFLICT (id) DO UPDATE SET last_seen_at = NOW(), user_id = $3`,
        [deviceId, orgId, operatorId, `Device ${deviceId.slice(0, 8)}`]
      );

      // Create stock transaction record for the batch
      const txNo = `TX-${transactionType.slice(0, 3)}-${Date.now().toString().slice(-6)}`;
      const txRes = await tx.query(
        `INSERT INTO stock_transactions (
           id, organization_id, type, status, transaction_no, reference_no, party_id, 
           source_channel, created_by
         ) VALUES ($1, $2, $3, 'POSTED', $4, $5, $6, 'SCANNER', $7)
         RETURNING id`,
        [uuidv4(), orgId, transactionType, txNo, referenceNo || null, partyId || null, operatorId]
      );
      const transactionId = txRes.rows[0].id;

      for (const item of items) {
        const normalized = normalizeSerial(item.rawSerial);

        // Check if clientEventId was already ingested (idempotency)
        const existingEvent = await tx.query(
          'SELECT id, sync_status, error_code FROM scan_events WHERE organization_id = $1 AND client_event_id = $2',
          [orgId, item.clientEventId]
        );

        if (existingEvent.rows.length > 0) {
          const row = existingEvent.rows[0];
          results.push({
            clientEventId: item.clientEventId,
            rawSerial: item.rawSerial,
            normalizedSerial: normalized,
            status: row.sync_status,
            errorCode: row.error_code,
          });
          if (row.sync_status === 'ACCEPTED') acceptedCount++;
          else if (row.sync_status === 'DUPLICATE') duplicateCount++;
          else rejectedCount++;
          continue;
        }

        if (transactionType === 'INWARD') {
          // Check serial uniqueness per brand
          const existingSerial = await tx.query(
            'SELECT id, status FROM inventory_serials WHERE organization_id = $1 AND brand_id = $2 AND serial_normalized = $3',
            [orgId, item.brandId, normalized]
          );

          if (existingSerial.rows.length > 0) {
            duplicateCount++;
            results.push({
              clientEventId: item.clientEventId,
              rawSerial: item.rawSerial,
              normalizedSerial: normalized,
              status: 'DUPLICATE',
              errorCode: ERROR_CODES.DUPLICATE_SERIAL,
              errorMessage: `Serial ${normalized} already exists for selected brand`,
            });

            await tx.query(
              `INSERT INTO scan_events (
                 organization_id, device_id, operator_id, client_event_id, raw_serial, normalized_serial,
                 brand_id, panel_model_id, warehouse_id, transaction_type, local_timestamp, sync_status, error_code
               ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, 'DUPLICATE', $12)`,
              [orgId, deviceId, operatorId, item.clientEventId, item.rawSerial, normalized, item.brandId, item.panelModelId, item.warehouseId, transactionType, item.timestamp, ERROR_CODES.DUPLICATE_SERIAL]
            );
            continue;
          }

          // Insert new available serial
          const serialId = uuidv4();
          await tx.query(
            `INSERT INTO inventory_serials (
               id, organization_id, brand_id, panel_model_id, serial_raw, serial_normalized,
               status, current_warehouse_id, initial_inward_date, initial_inward_ref
             ) VALUES ($1, $2, $3, $4, $5, $6, 'AVAILABLE', $7, CURRENT_DATE, $8)`,
            [serialId, orgId, item.brandId, item.panelModelId, item.rawSerial, normalized, item.warehouseId, referenceNo || null]
          );

          // Add to stock transaction items
          await tx.query(
            `INSERT INTO stock_transaction_items (
               id, organization_id, transaction_id, serial_id, brand_id, serial_raw, serial_normalized,
               from_state, to_state
             ) VALUES ($1, $2, $3, $4, $5, $6, $7, NULL, 'AVAILABLE')`,
            [uuidv4(), orgId, transactionId, serialId, item.brandId, item.rawSerial, normalized]
          );

          await tx.query(
            `INSERT INTO scan_events (
               organization_id, device_id, operator_id, client_event_id, raw_serial, normalized_serial,
               brand_id, panel_model_id, warehouse_id, transaction_type, local_timestamp, sync_status,
               applied_transaction_id
             ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, 'ACCEPTED', $12)`,
            [orgId, deviceId, operatorId, item.clientEventId, item.rawSerial, normalized, item.brandId, item.panelModelId, item.warehouseId, transactionType, item.timestamp, transactionId]
          );

          acceptedCount++;
          results.push({
            clientEventId: item.clientEventId,
            rawSerial: item.rawSerial,
            normalizedSerial: normalized,
            status: 'ACCEPTED',
            serialId,
          });
        } else if (transactionType === 'OUTWARD') {
          // Row-level lock on serial to prevent double dispatch
          const serialRes = await tx.query(
            `SELECT id, status, current_warehouse_id 
             FROM inventory_serials 
             WHERE organization_id = $1 AND brand_id = $2 AND serial_normalized = $3 
             FOR UPDATE`,
            [orgId, item.brandId, normalized]
          );

          if (serialRes.rows.length === 0) {
            rejectedCount++;
            results.push({
              clientEventId: item.clientEventId,
              rawSerial: item.rawSerial,
              normalizedSerial: normalized,
              status: 'REJECTED',
              errorCode: ERROR_CODES.SERIAL_NOT_FOUND,
              errorMessage: 'Serial not found in inventory',
            });
            continue;
          }

          const targetSerial = serialRes.rows[0];
          if (targetSerial.status !== 'AVAILABLE') {
            conflictCount++;
            results.push({
              clientEventId: item.clientEventId,
              rawSerial: item.rawSerial,
              normalizedSerial: normalized,
              status: 'CONFLICT',
              errorCode: ERROR_CODES.STOCK_UNAVAILABLE,
              errorMessage: `Panel is already in ${targetSerial.status} state`,
            });
            continue;
          }

          // Mark dispatched
          await tx.query(
            `UPDATE inventory_serials 
             SET status = 'DISPATCHED', last_outward_date = CURRENT_DATE, last_outward_ref = $1, last_outward_party_id = $2, version = version + 1
             WHERE id = $3`,
            [referenceNo || null, partyId || null, targetSerial.id]
          );

          await tx.query(
            `INSERT INTO stock_transaction_items (
               id, organization_id, transaction_id, serial_id, brand_id, serial_raw, serial_normalized,
               from_state, to_state
             ) VALUES ($1, $2, $3, $4, $5, $6, $7, 'AVAILABLE', 'DISPATCHED')`,
            [uuidv4(), orgId, transactionId, targetSerial.id, item.brandId, item.rawSerial, normalized]
          );

          acceptedCount++;
          results.push({
            clientEventId: item.clientEventId,
            rawSerial: item.rawSerial,
            normalizedSerial: normalized,
            status: 'ACCEPTED',
            serialId: targetSerial.id,
          });
        }
      }

      // Enqueue durable Excel sync job for the organization
      await tx.query(
        `INSERT INTO excel_sync_jobs (id, organization_id, status, target_db_revision)
         VALUES ($1, $2, 'PENDING', $3)`,
        [uuidv4(), orgId, `REV-${Date.now()}`]
      );
    });

    res.json({
      batchId,
      total: items.length,
      acceptedCount,
      provisionalCount,
      duplicateCount,
      conflictCount,
      rejectedCount,
      results,
    });
  } catch (err: any) {
    console.error('Batch scan error', err);
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

// 10. Sync Status View
app.get('/api/v1/sync/status', authenticate, async (req: Request, res: Response) => {
  try {
    const db = await getDb();
    const jobs = await db.query(
      `SELECT id, status, attempts, next_attempt_at, error, created_at 
       FROM excel_sync_jobs 
       WHERE organization_id = $1 
       ORDER BY created_at DESC LIMIT 5`,
      [req.user!.organizationId]
    );

    const connection = await db.query(
      `SELECT provider, file_id, last_successful_sync_at, sync_status, error_message 
       FROM workbook_connections 
       WHERE organization_id = $1`,
      [req.user!.organizationId]
    );

    res.json({
      recentJobs: jobs.rows,
      connection: connection.rows[0] || null,
    });
  } catch (err: any) {
    res.status(500).json({ error: 'INTERNAL_ERROR', message: err.message });
  }
});

export async function startServer() {
  const db = await getDb();
  await runMigrationsAndSeeds(db);

  return app.listen(Number(PORT), '0.0.0.0', () => {
    console.log(`[API] Sunvine Scanner Bridge API listening on 0.0.0.0:${PORT}`);
  });
}

// Auto start if executed directly
if (process.env.NODE_ENV !== 'test') {
  startServer().catch(err => {
    console.error('Failed to start API server:', err);
  });
}

export default app;
