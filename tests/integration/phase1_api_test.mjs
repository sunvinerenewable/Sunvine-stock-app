import http from 'node:http';
import { v4 as uuidv4 } from 'uuid';

const API_BASE = 'http://localhost:4000';

async function request(path, options = {}) {
  const url = `${API_BASE}${path}`;
  const headers = { 'Content-Type': 'application/json', ...(options.headers || {}) };
  const res = await fetch(url, {
    method: options.method || 'GET',
    headers,
    body: options.body ? JSON.stringify(options.body) : undefined,
  });
  const data = await res.json().catch(() => null);
  return { status: res.status, ok: res.ok, data };
}

async function runPhase1ApiTests() {
  console.log('=== STARTING PHASE 1: BACKEND API & POSTGRESQL ENGINE TESTS ===\n');

  let passed = 0;
  let failed = 0;

  function assert(condition, name, details) {
    if (condition) {
      console.log(`[PASS] ${name}`);
      passed++;
    } else {
      console.error(`[FAIL] ${name}`, details || '');
      failed++;
    }
  }

  // 1. Healthcheck
  const health = await request('/health');
  assert(health.ok && health.data.status === 'ok', 'Healthcheck endpoint responsive');

  // 2. Authentication Login
  const loginRes = await request('/api/v1/auth/login', {
    method: 'POST',
    body: { identifier: 'operator@sunvine.in', password: 'Sunvine@2026' }
  });
  assert(loginRes.ok && Boolean(loginRes.data.token), 'Operator login successful and returned JWT');

  const token = loginRes.data?.token;
  const authHeaders = { Authorization: `Bearer ${token}` };

  // 3. User Profile
  const meRes = await request('/api/v1/me', { headers: authHeaders });
  assert(meRes.ok && meRes.data.user.username === 'operator', 'Authenticated /me returns correct operator profile');

  // 4. Masters
  const brandsRes = await request('/api/v1/masters/brands', { headers: authHeaders });
  assert(brandsRes.ok && brandsRes.data.brands.length >= 3, 'Masters: Brands fetched (Sunvine Solar, Waaree, Goldi Solar)');

  const sunvineBrand = brandsRes.data.brands.find(b => b.name === 'Sunvine Solar');
  assert(Boolean(sunvineBrand), 'Sunvine Solar brand present in masters');

  const modelsRes = await request(`/api/v1/masters/panel-models?brandId=${sunvineBrand.id}`, { headers: authHeaders });
  assert(modelsRes.ok && modelsRes.data.panelModels.length >= 2, 'Masters: Panel models filtered by brand');
  const model = modelsRes.data.panelModels[0];

  const whRes = await request('/api/v1/masters/warehouses', { headers: authHeaders });
  assert(whRes.ok && whRes.data.warehouses.length >= 2, 'Masters: Warehouses fetched (Surat, Ahmedabad)');
  const warehouse = whRes.data.warehouses[0];

  const partiesRes = await request('/api/v1/masters/parties?type=DEALER', { headers: authHeaders });
  assert(partiesRes.ok && partiesRes.data.parties.length >= 2, 'Masters: Dealer parties fetched');
  const dealer = partiesRes.data.parties[0];

  // 5. Inward Scan Batch
  const serial1 = `SV-TEST-INW-${Date.now().toString().slice(-4)}-01`;
  const serial2 = `SV-TEST-INW-${Date.now().toString().slice(-4)}-02`;

  const inwardBatch = await request('/api/v1/scan-events/batch', {
    method: 'POST',
    headers: authHeaders,
    body: {
      organizationId: meRes.data.user.organizationId,
      deviceId: 'TEST-ANDROID-GUN-01',
      operatorId: meRes.data.user.id,
      transactionType: 'INWARD',
      referenceNo: 'GRN-P1-9001',
      items: [
        {
          clientEventId: uuidv4(),
          rawSerial: serial1,
          normalizedSerial: serial1,
          brandId: sunvineBrand.id,
          panelModelId: model.id,
          wattageWp: model.wattage_wp,
          warehouseId: warehouse.id,
          timestamp: new Date().toISOString()
        },
        {
          clientEventId: uuidv4(),
          rawSerial: serial2,
          normalizedSerial: serial2,
          brandId: sunvineBrand.id,
          panelModelId: model.id,
          wattageWp: model.wattage_wp,
          warehouseId: warehouse.id,
          timestamp: new Date().toISOString()
        }
      ]
    }
  });

  assert(inwardBatch.ok && inwardBatch.data.acceptedCount === 2, 'Inward batch: 2 panels accepted into AVAILABLE inventory');

  // 6. Duplicate Inward Rejection
  const dupInward = await request('/api/v1/scan-events/batch', {
    method: 'POST',
    headers: authHeaders,
    body: {
      organizationId: meRes.data.user.organizationId,
      deviceId: 'TEST-ANDROID-GUN-01',
      operatorId: meRes.data.user.id,
      transactionType: 'INWARD',
      referenceNo: 'GRN-P1-9002',
      items: [
        {
          clientEventId: uuidv4(),
          rawSerial: serial1,
          normalizedSerial: serial1,
          brandId: sunvineBrand.id,
          panelModelId: model.id,
          wattageWp: model.wattage_wp,
          warehouseId: warehouse.id,
          timestamp: new Date().toISOString()
        }
      ]
    }
  });

  assert(
    dupInward.ok && dupInward.data.duplicateCount === 1 && dupInward.data.results[0].errorCode === 'DUPLICATE_SERIAL',
    'Duplicate inward: identical brand+serial rejected with DUPLICATE_SERIAL'
  );

  // 7. Inventory Summary Counts
  const summaryRes = await request('/api/v1/inventory/summary', { headers: authHeaders });
  assert(summaryRes.ok && summaryRes.data.summary.AVAILABLE >= 2, 'Summary counts: Available count updated');

  // 8. Outward Dispatch Batch
  const outwardBatch = await request('/api/v1/scan-events/batch', {
    method: 'POST',
    headers: authHeaders,
    body: {
      organizationId: meRes.data.user.organizationId,
      deviceId: 'TEST-ANDROID-GUN-01',
      operatorId: meRes.data.user.id,
      transactionType: 'OUTWARD',
      partyId: dealer.id,
      referenceNo: 'DISP-P1-8801',
      items: [
        {
          clientEventId: uuidv4(),
          rawSerial: serial1,
          normalizedSerial: serial1,
          brandId: sunvineBrand.id,
          panelModelId: model.id,
          wattageWp: model.wattage_wp,
          warehouseId: warehouse.id,
          timestamp: new Date().toISOString()
        }
      ]
    }
  });

  assert(outwardBatch.ok && outwardBatch.data.acceptedCount === 1, 'Outward batch: Available panel dispatched to dealer party');

  // 9. Concurrency / Already Dispatched Conflict Test
  const secondOutward = await request('/api/v1/scan-events/batch', {
    method: 'POST',
    headers: authHeaders,
    body: {
      organizationId: meRes.data.user.organizationId,
      deviceId: 'TEST-ANDROID-GUN-02',
      operatorId: meRes.data.user.id,
      transactionType: 'OUTWARD',
      partyId: dealer.id,
      referenceNo: 'DISP-P1-8802',
      items: [
        {
          clientEventId: uuidv4(),
          rawSerial: serial1, // Already dispatched!
          normalizedSerial: serial1,
          brandId: sunvineBrand.id,
          panelModelId: model.id,
          wattageWp: model.wattage_wp,
          warehouseId: warehouse.id,
          timestamp: new Date().toISOString()
        }
      ]
    }
  });

  assert(
    secondOutward.ok && secondOutward.data.conflictCount === 1 && secondOutward.data.results[0].errorCode === 'STOCK_UNAVAILABLE',
    'Outward conflict: already-dispatched panel rejected with STOCK_UNAVAILABLE'
  );

  // 10. Sync Jobs Verification
  const syncRes = await request('/api/v1/sync/status', { headers: authHeaders });
  assert(syncRes.ok && syncRes.data.recentJobs.length > 0, 'Durable sync jobs enqueued for Excel worker');

  console.log(`\n=== PHASE 1 BACKEND API TESTS: ${passed} passed, ${failed} failed ===\n`);
  if (failed > 0) process.exit(1);
}

runPhase1ApiTests().catch(err => {
  console.error('Test run failed', err);
  process.exit(1);
});
