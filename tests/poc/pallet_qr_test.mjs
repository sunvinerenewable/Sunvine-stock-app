import { splitPalletSerials, normalizeSerial } from '@sunvine/shared';

function runPalletTests() {
  console.log('=== TESTING MULTI-SERIAL & PALLET QR SPLITTING ENGINE ===\n');

  let passed = 0;
  let failed = 0;

  function assert(condition, name) {
    if (condition) {
      console.log(`[PASS] ${name}`);
      passed++;
    } else {
      console.error(`[FAIL] ${name}`);
      failed++;
    }
  }

  // Test 1: Single Barcode
  const single = splitPalletSerials('SV550-2026-001');
  assert(single.length === 1 && single[0] === 'SV550-2026-001', 'Single barcode correctly parsed');

  // Test 2: 36-Panel Pallet QR with Newlines
  const palletLines = [];
  for (let i = 1; i <= 36; i++) {
    palletLines.push(`SV550-TOPCON-${String(i).padStart(4, '0')}`);
  }
  const palletPayload = 'PALLET:SUNVINE-PL-99\r\nQTY:36\r\n' + palletLines.join('\r\n');
  const extracted = splitPalletSerials(palletPayload);

  assert(extracted.length === 36, 'Pallet QR with 36 serials correctly extracted into exactly 36 individual items');
  assert(extracted[0] === 'SV550-TOPCON-0001', 'Leading zeros in serial preserved: SV550-TOPCON-0001');
  assert(extracted[35] === 'SV550-TOPCON-0036', 'Last pallet serial preserved: SV550-TOPCON-0036');

  // Test 3: Comma-separated Pallet QR
  const commaPayload = 'WAR-540-001,WAR-540-002,WAR-540-003,WAR-540-004,WAR-540-005';
  const commaExtracted = splitPalletSerials(commaPayload);
  assert(commaExtracted.length === 5, 'Comma-separated serials correctly split into 5 individual items');

  // Test 4: Tab and Semicolon Separated
  const mixedPayload = 'GLD-550-A01\tGLD-550-A02;GLD-550-A03|GLD-550-A04';
  const mixedExtracted = splitPalletSerials(mixedPayload);
  assert(mixedExtracted.length === 4, 'Mixed delimiter (Tab, Semicolon, Pipe) correctly split into 4 individual items');

  // Test 5: Empty and whitespace safety
  const emptyExtracted = splitPalletSerials('   \r\n\t  ');
  assert(emptyExtracted.length === 0, 'Blank payload safely yields 0 items');

  console.log(`\n=== PALLET QR TEST RESULTS: ${passed} passed, ${failed} failed ===\n`);
  if (failed > 0) process.exit(1);
}

runPalletTests();
