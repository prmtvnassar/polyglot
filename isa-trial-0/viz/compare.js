const fs = require('fs');
for (const s of ['uart_tx', 'uart_rx', 'spi', 'i2c']) {
  const d = `run/${s}-check/`;
  const js = JSON.parse(fs.readFileSync(d + 'js.json')).trace;
  const L = fs.readFileSync(d + 'rtl.txt', 'utf8').trim().split('\n').map(l => l.split(' '));
  let k = 0, bad = 0, ticksSeen = 0, gaps = new Set();
  let lastTick = -1;
  for (let c = 0; c < L.length - 1; c++) {
    if (L[c][2] !== '1') continue;
    if (lastTick >= 0) gaps.add(c - lastTick); lastTick = c;
    const a = L[c + 1], j = js[k++]; ticksSeen++;
    if (!j) break;
    const got = { pc: +a[3], dly: +a[5], x: +a[9], y: +a[10], osr: parseInt(a[11], 16), isr: parseInt(a[12], 16), b: +a[13], oe: parseInt(a[16], 16), out: parseInt(a[15], 16) & parseInt(a[16], 16) };
    for (const f in got) if (got[f] !== j[f]) { if (bad++ < 3) console.log(s, 'tick', k - 1, f, 'rtl', got[f], 'js', j[f]); }
  }
  console.log(s, 'ticks compared', ticksSeen, 'of', js.length, 'mismatches', bad, 'tick spacing (clocks)', [...gaps].join(','));
}
