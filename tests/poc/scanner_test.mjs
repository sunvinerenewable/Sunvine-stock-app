/**
 * POC 1: Scanner Capture & Buffer Feasibility Test
 * 
 * Tests the core barcode scanner capture requirements:
 * 1. Rapid keystroke burst ingestion without character dropping or buffer splitting.
 * 2. Enter suffix detection as scan terminator.
 * 3. Handling empty Enter (ignoring without error).
 * 4. Preservation of leading zeroes (e.g. "000987654321").
 * 5. Preservation of exact letter casing (e.g. "SV-550-TOPCon-Alpha").
 * 6. Local duplicate detection in session buffer.
 * 7. Stress test: 100, 500, and 1,000 continuous sequential scans.
 */

class ScannerBuffer {
  constructor(options = {}) {
    this.buffer = '';
    this.history = [];
    this.seenSerials = new Set();
    this.onScan = options.onScan || (() => {});
    this.onDuplicate = options.onDuplicate || (() => {});
    this.onError = options.onError || (() => {});
  }

  // Normalize string: strip control chars/line feeds, preserve case & leading zeroes
  normalize(raw) {
    if (!raw) return '';
    return raw.replace(/[\r\n\x00-\x1F\x7F]/g, '').trim();
  }

  // Feed raw characters simulating Bluetooth HID keyboard typing
  feedKey(key) {
    if (key === 'Enter') {
      this.flush();
    } else if (key.length === 1) {
      this.buffer += key;
    }
  }

  feedString(str) {
    for (let i = 0; i < str.length; i++) {
      this.feedKey(str[i]);
    }
  }

  flush() {
    const raw = this.buffer;
    this.buffer = '';
    
    // Ignore empty enter
    if (!raw || raw.trim().length === 0) {
      return null;
    }

    const normalized = this.normalize(raw);
    if (!normalized) return null;

    const event = {
      raw,
      normalized,
      timestamp: Date.now()
    };

    if (this.seenSerials.has(normalized)) {
      this.onDuplicate(event);
      return { status: 'DUPLICATE', event };
    }

    this.seenSerials.add(normalized);
    this.history.push(event);
    this.onScan(event);
    return { status: 'ACCEPTED', event };
  }
}

async function runScannerTests() {
  console.log('=== STARTING POC 1: SCANNER BUFFER & CAPTURE FEASIBILITY TESTS ===\n');

  let passed = 0;
  let failed = 0;

  function assert(condition, testName) {
    if (condition) {
      console.log(`[PASS] ${testName}`);
      passed++;
    } else {
      console.error(`[FAIL] ${testName}`);
      failed++;
    }
  }

  // Test 1: Single clean scan with Enter
  {
    const scanner = new ScannerBuffer();
    scanner.feedString('SV-600W-001\r\n');
    scanner.feedKey('Enter');
    assert(scanner.history.length === 1, 'Single scan captured successfully');
    assert(scanner.history[0].normalized === 'SV-600W-001', 'Serial string matches exact input');
  }

  // Test 2: Leading zeros preservation
  {
    const scanner = new ScannerBuffer();
    scanner.feedString('000987654321');
    scanner.feedKey('Enter');
    assert(scanner.history[0].normalized === '000987654321', 'Leading zeros preserved without truncation');
    assert(scanner.history[0].normalized.startsWith('000'), 'Explicit verification of leading zeros');
  }

  // Test 3: Exact case preservation
  {
    const scanner = new ScannerBuffer();
    scanner.feedString('SunVine-Bifacial-TOPCon-700W');
    scanner.feedKey('Enter');
    assert(scanner.history[0].normalized === 'SunVine-Bifacial-TOPCon-700W', 'Case sensitivity strictly preserved');
  }

  // Test 4: Empty Enter handling
  {
    const scanner = new ScannerBuffer();
    scanner.feedKey('Enter');
    scanner.feedKey('Enter');
    scanner.feedKey('Enter');
    assert(scanner.history.length === 0, 'Spurious empty Enter keystrokes ignored cleanly');
  }

  // Test 5: Local duplicate detection
  {
    let duplicateDetected = false;
    const scanner = new ScannerBuffer({
      onDuplicate: () => { duplicateDetected = true; }
    });
    scanner.feedString('SV-SERIAL-ABC');
    scanner.feedKey('Enter');
    scanner.feedString('SV-SERIAL-ABC');
    scanner.feedKey('Enter');
    assert(scanner.history.length === 1, 'Only first occurrence recorded in history');
    assert(duplicateDetected === true, 'Duplicate callback triggered on second occurrence');
  }

  // Test 6: 100 continuous sequential scans stress test
  {
    const scanner = new ScannerBuffer();
    const t0 = performance.now();
    for (let i = 0; i < 100; i++) {
      const pad = String(i).padStart(6, '0');
      scanner.feedString(`SV-PANEL-${pad}`);
      scanner.feedKey('Enter');
    }
    const duration = performance.now() - t0;
    assert(scanner.history.length === 100, `100 sequential scans: captured exactly 100 items in ${duration.toFixed(2)}ms`);
  }

  // Test 7: 500 continuous sequential scans stress test
  {
    const scanner = new ScannerBuffer();
    const t0 = performance.now();
    for (let i = 0; i < 500; i++) {
      const pad = String(i).padStart(6, '0');
      scanner.feedString(`SV-PANEL-500-${pad}`);
      scanner.feedKey('Enter');
    }
    const duration = performance.now() - t0;
    assert(scanner.history.length === 500, `500 sequential scans: captured exactly 500 items in ${duration.toFixed(2)}ms`);
  }

  // Test 8: 1,000 continuous sequential scans stress test
  {
    const scanner = new ScannerBuffer();
    const t0 = performance.now();
    for (let i = 0; i < 1000; i++) {
      const pad = String(i).padStart(6, '0');
      scanner.feedString(`SV-PANEL-1000-${pad}`);
      scanner.feedKey('Enter');
    }
    const duration = performance.now() - t0;
    assert(scanner.history.length === 1000, `1,000 sequential scans: captured exactly 1,000 items in ${duration.toFixed(2)}ms`);
  }

  console.log(`\n=== POC 1 RESULTS: ${passed} passed, ${failed} failed ===\n`);
  if (failed > 0) process.exit(1);
}

runScannerTests();
