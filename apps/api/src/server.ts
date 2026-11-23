import express, { Request, Response } from 'express';
import cors from 'cors';
import bcrypt from 'bcryptjs';
import { v4 as uuidv4 } from 'uuid';
import { getDb, bootstrapLocalDb } from './db.js';
import { authenticate, generateToken, requireRole } from './auth.js';
import { createApkExportRouter } from './apk-export.js';
import {
  normalizeSerial,
  type ScanEventResult,
  ERROR_CODES,
  ScanEventBatchRequestSchema,
} from '@sunvine/shared';

const app = express();
const PORT = process.env.PORT || 4000;

app.use(cors());
if (process.env.APK_EXPORT_ENABLED === 'true') {
  app.use('/api/v1/apk-export', express.json({ limit: '100kb' }), createApkExportRouter());
}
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
app.post('/api/v1/scan-events/batch', authenticate, requireRole(['ADMIN', 'OPERATOR']), async (req: Request, res: Response) => {
  const parsed = ScanEventBatchRequestSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ error: ERROR_CODES.VALIDATION_ERROR, details: parsed.error.format() });
    return;
  }

  const { deviceId, transactionType, partyId, referenceNo, items } = parsed.data;
  const { organizationId: orgId, id: operatorId } = req.user!;
  if (parsed.data.organizationId.toLowerCase() !== orgId || parsed.data.operatorId.toLowerCase() !== operatorId) {
    res.status(403).json({ error: ERROR_CODES.UNAUTHORIZED, message: 'Batch identity does not match the authenticated user' });
    return;
  }
  if (!deviceId.trim() || deviceId.length > 128 || (referenceNo?.length ?? 0) > 255) {
    res.status(400).json({ error: ERROR_CODES.VALIDATION_ERROR, message: 'Invalid device ID or reference number' });
    return;
  }

  try {
    const db = await getDb();
    const batchId = uuidv4();
    const results: ScanEventResult[] = [];

    await db.withTransaction(async tx => {
      // Keep idempotency checks and stock updates in one order for all scanners in the tenant.
      await tx.query('SELECT id FROM organizations WHERE id = $1 FOR NO KEY UPDATE', [orgId]);

      const device = await tx.query(
        `INSERT INTO devices (id, organization_id, user_id, label, last_seen_at)
         VALUES ($1, $2, $3, $4, NOW())
         ON CONFLICT (id) DO UPDATE SET last_seen_at = NOW(), user_id = EXCLUDED.user_id
         WHERE devices.organization_id = EXCLUDED.organization_id
         RETURNING id`,
        [deviceId, orgId, operatorId, `Device ${deviceId.slice(0, 8)}`]
      );
      if (!device.rows.length) {
        for (const item of items) {
          results.push({
            clientEventId: item.clientEventId, rawSerial: item.rawSerial,
            normalizedSerial: normalizeSerial(item.rawSerial), status: 'REJECTED',
            errorCode: ERROR_CODES.UNAUTHORIZED, errorMessage: 'Device is registered to another organization',
          });
        }
        return;
      }

      const validParty = !partyId || (await tx.query(
        `SELECT id FROM parties WHERE id = $1 AND organization_id = $2 AND active
         AND (($3 = 'INWARD' AND party_type = 'SUPPLIER')
           OR ($3 <> 'INWARD' AND party_type IN ('CUSTOMER', 'DEALER')))`,
        [partyId, orgId, transactionType]
      )).rows.length > 0;

      let transactionId: string | undefined;
      for (const item of items) {
        const existing = await tx.query<ScanEventResult>(
          `SELECT event.client_event_id AS "clientEventId", event.raw_serial AS "rawSerial",
                  event.normalized_serial AS "normalizedSerial", event.sync_status AS status,
                  event.error_code AS "errorCode", event.error_message AS "errorMessage",
                  line.serial_id AS "serialId"
           FROM scan_events event
           LEFT JOIN stock_transaction_items line
             ON line.transaction_id = event.applied_transaction_id
             AND line.organization_id = event.organization_id
             AND line.brand_id = event.brand_id AND line.serial_normalized = event.normalized_serial
           WHERE event.organization_id = $1 AND event.client_event_id = $2`,
          [orgId, item.clientEventId]
        );
        if (existing.rows.length) {
          const previous = existing.rows[0];
          results.push({
            ...previous, errorCode: previous.errorCode ?? undefined,
            errorMessage: previous.errorMessage ?? undefined, serialId: previous.serialId ?? undefined,
          });
          continue;
        }

        const normalized = normalizeSerial(item.rawSerial);
        const result: ScanEventResult = {
          clientEventId: item.clientEventId, rawSerial: item.rawSerial,
          normalizedSerial: normalized, status: 'ACCEPTED',
        };

        const reject = (errorCode: string, errorMessage: string) => {
          results.push({ ...result, status: 'REJECTED', errorCode, errorMessage });
        };
        if (!normalized || item.rawSerial.length > 255 || transactionType === 'RETURN') {
          reject(ERROR_CODES.INVALID_SCAN, transactionType === 'RETURN'
            ? 'Return intake is unavailable on this endpoint'
            : 'Serial must contain 1 to 255 characters after capture');
          continue;
        }
        if (!validParty) {
          reject(ERROR_CODES.VALIDATION_ERROR, 'Party is not active for this organization and movement type');
          continue;
        }
        const master = await tx.query<{ brand_model_valid: boolean; warehouse_valid: boolean }>(
          `SELECT EXISTS (
             SELECT 1 FROM panel_models m JOIN brands b ON b.id = m.brand_id
             WHERE m.id = $1 AND b.id = $2 AND m.organization_id = $3 AND b.organization_id = $3
               AND m.active AND b.active
           ) AS brand_model_valid, EXISTS (
             SELECT 1 FROM warehouses WHERE id = $4 AND organization_id = $3 AND active
           ) AS warehouse_valid`,
          [item.panelModelId, item.brandId, orgId, item.warehouseId]
        );
        if (!master.rows[0].warehouse_valid) {
          reject(ERROR_CODES.INVALID_WAREHOUSE, 'Select an active warehouse in this organization');
          continue;
        }
        if (!master.rows[0].brand_model_valid) {
          reject(ERROR_CODES.INVALID_BRAND_MODEL, 'Select an active model belonging to the selected brand');
          continue;
        }

        const serial = await tx.query<{ id: string; status: string; current_warehouse_id: string }>(
          `SELECT id, status, current_warehouse_id FROM inventory_serials
           WHERE organization_id = $1 AND brand_id = $2 AND serial_normalized = $3
           FOR UPDATE`,
          [orgId, item.brandId, normalized]
        );
        const target = serial.rows[0];

        if (transactionType === 'INWARD' && target) {
          result.status = 'DUPLICATE';
          result.errorCode = ERROR_CODES.DUPLICATE_SERIAL;
          result.errorMessage = `Serial ${normalized} already exists for selected brand`;
        } else if (transactionType === 'OUTWARD') {
          if (!target) {
            result.status = 'REJECTED';
            result.errorCode = ERROR_CODES.SERIAL_NOT_FOUND;
            result.errorMessage = 'Serial not found in inventory';
          } else if (target.current_warehouse_id !== item.warehouseId.toLowerCase()) {
            result.status = 'CONFLICT';
            result.errorCode = ERROR_CODES.INVALID_WAREHOUSE;
            result.errorMessage = 'Serial is not in the selected source warehouse';
          } else if (target.status !== 'AVAILABLE') {
            result.status = 'CONFLICT';
            result.errorCode = ERROR_CODES.STOCK_UNAVAILABLE;
            result.errorMessage = `Panel is already in ${target.status} state`;
          }
        }

        if (result.status === 'ACCEPTED') {
          const serialId = target?.id ?? uuidv4();
          if (!transactionId) {
            transactionId = uuidv4();
            await tx.query(
              `INSERT INTO stock_transactions (
                 id, organization_id, type, status, transaction_no, reference_no, party_id,
                 source_channel, created_by
               ) VALUES ($1, $2, $3, 'POSTED', $4, $5, $6, 'SCANNER', $7)`,
              [transactionId, orgId, transactionType, `TX-${transactionType.slice(0, 3)}-${transactionId}`,
                referenceNo || null, partyId || null, operatorId]
            );
          }

          if (transactionType === 'INWARD') {
            await tx.query(
              `INSERT INTO inventory_serials (
                 id, organization_id, brand_id, panel_model_id, serial_raw, serial_normalized,
                 status, current_warehouse_id, initial_inward_date, initial_inward_ref
               ) VALUES ($1, $2, $3, $4, $5, $6, 'AVAILABLE', $7, CURRENT_DATE, $8)`,
              [serialId, orgId, item.brandId, item.panelModelId, item.rawSerial, normalized,
                item.warehouseId, referenceNo || null]
            );
          } else {
            await tx.query(
              `UPDATE inventory_serials
               SET status = 'DISPATCHED', last_outward_date = CURRENT_DATE, last_outward_ref = $1,
                   last_outward_party_id = $2, version = version + 1
               WHERE id = $3 AND organization_id = $4`,
              [referenceNo || null, partyId || null, serialId, orgId]
            );
          }

          const inward = transactionType === 'INWARD';
          await tx.query(
            `INSERT INTO stock_transaction_items (
               id, organization_id, transaction_id, serial_id, brand_id, serial_raw, serial_normalized,
               from_state, to_state
             ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
            [uuidv4(), orgId, transactionId, serialId, item.brandId, item.rawSerial, normalized,
              inward ? null : 'AVAILABLE', inward ? 'AVAILABLE' : 'DISPATCHED']
          );
          result.serialId = serialId;
        }

        await tx.query(
          `INSERT INTO scan_events (
             organization_id, device_id, operator_id, client_event_id, raw_serial, normalized_serial,
             brand_id, panel_model_id, warehouse_id, transaction_type, local_timestamp, sync_status,
             error_code, error_message, applied_transaction_id
           ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15)`,
          [orgId, deviceId, operatorId, item.clientEventId, item.rawSerial, normalized, item.brandId,
            item.panelModelId, item.warehouseId, transactionType, item.timestamp, result.status,
            result.errorCode ?? null, result.errorMessage ?? null, result.serialId ? transactionId : null]
        );
        results.push(result);
      }

      if (transactionId) {
        await tx.query(
          `INSERT INTO excel_sync_jobs (id, organization_id, status, target_db_revision)
           VALUES ($1, $2, 'PENDING', $3)`,
          [uuidv4(), orgId, `REV-${transactionId}`]
        );
      }
    });

    const counts = { ACCEPTED: 0, PROVISIONAL: 0, DUPLICATE: 0, CONFLICT: 0, REJECTED: 0 };
    for (const result of results) counts[result.status]++;
    res.json({
      batchId,
      total: items.length,
      acceptedCount: counts.ACCEPTED,
      provisionalCount: counts.PROVISIONAL,
      duplicateCount: counts.DUPLICATE,
      conflictCount: counts.CONFLICT,
      rejectedCount: counts.REJECTED,
      results,
    });
  } catch (error) {
    console.error('Batch scan error', error);
    res.status(500).json({ error: 'INTERNAL_ERROR', message: 'Unable to save scan batch' });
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
  await bootstrapLocalDb(db);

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
