// Protocol tests for the five programs in firmware/, run in the software copy of the engine.
// Every byte value goes through every program. Pass or fail is decided by independent
// models of the other device and by rules measured on the wire.
const assert = require('assert');
const { E, bit, source, assemble, load, i2cTarget, i2cRules } = require('./common.js');
const ALL = Array.from({ length: 256 }, (_, i) => i);
const same = (a, b, m) => assert.deepStrictEqual(a, b, m);
let checks = 0;
const ok = (c, m) => { checks++; assert(c, m); };

// ---------------- UART send ----------------
{
  const p = load('uart_tx');
  const r = E.simulate(p, E.uartTxWorld(), ALL, 256 * 150 + 200);
  const f = E.decodeUart(r.trace, 0, p.div, 115200);
  same(f.map(x => x.byte), ALL, 'uart_tx bytes');
  ok(f.every(x => x.startOk && x.stopOk), 'uart_tx start/stop bits');
  // Exact shape: every one of the 10 bits of every frame is 14 ticks wide, and frames are 143 ticks apart.
  const line = r.trace.map(x => bit(x.bus, 0));
  let s = line.indexOf(0);
  for (let k = 0; k < 256; k++) {
    const bits = [0, ...Array.from({ length: 8 }, (_, i) => (k >> i) & 1), 1];
    for (let i = 0; i < 10; i++) for (let j = 0; j < 14; j++) ok(line[s + 14 * i + j] === bits[i], `uart_tx byte ${k} bit ${i} tick ${j}`);
    if (k < 255) { ok(line.slice(s + 140, s + 143).every(v => v === 1), 'uart_tx idle gap'); s += 143; }
  }
  ok(line.slice(s + 140).every(v => v === 1), 'uart_tx line idles high at the end');
  ok(p.div * 14 === 434, 'uart_tx 434 clocks per bit');
  // A different speed only changes the divider: 9,600 bits per second.
  const p2 = assemble(source('uart_tx').replace('.div 31', '.div 372'));
  const r2 = E.simulate(p2, E.uartTxWorld(), [0x00, 0xFF, 0x55, 0xAA], 2000);
  same(E.decodeUart(r2.trace, 0, p2.div, 9600).map(x => x.byte), [0x00, 0xFF, 0x55, 0xAA], 'uart_tx 9600');
  console.log(`uart_tx     all 256 bytes, every bit exactly 14 ticks (${p.count} instructions)`);
}

// ---------------- UART receive ----------------
{
  const p = load('uart_rx');
  const run = (err, phase) => E.simulate(p, E.uartRxWorld(0, p.div, 115200, ALL, err, 300 + phase), [], 256 * 11 * 15 + 2000).rx;
  const good = (err) => [0, 5, 10, 15, 20, 25, 30].every(ph => JSON.stringify(run(err, ph)) === JSON.stringify(ALL));
  for (const err of [-3, -2, -1, 0, 1, 2, 3]) ok(good(err), `uart_rx all bytes at ${err}% clock mismatch`);
  let lo = 0, hi = 0;
  for (let e = 3.5; e <= 10; e += 0.5) { if (good(e)) hi = e; else break; }
  for (let e = -3.5; e >= -10; e -= 0.5) { if (good(e)) lo = e; else break; }
  if (!hi) hi = 3; if (!lo) lo = -3;
  console.log(`uart_rx     all 256 bytes, 7 arrival offsets, sender clock ${lo}% to +${hi}% (${p.count} instructions)`);
}

// ---------------- SPI ----------------
{
  const p = load('spi_master'), pins = { sck: 0, mosi: 1, miso: 2, cs: 3 };
  const resp = ALL.map(i => (i * 37 + 11) & 255);
  const w = E.spiWorld(pins, resp);
  const r = E.simulate(p, w, ALL, 256 * 80 + 200);
  same(w.model.received, ALL, 'spi bytes the peripheral received');
  same(r.rx, resp, 'spi bytes the engine received');
  // Mode 0 rules on the wire.
  const v = n => r.trace.map(x => bit(x.bus, pins[n])), sck = v('sck'), mosi = v('mosi'), cs = v('cs');
  let rises = 0, hi = Infinity, lo = Infinity, lastR = -1, lastF = -1, csFalls = 0;
  for (let t = 1; t < sck.length - 1; t++) {
    if (cs[t - 1] && !cs[t]) { csFalls++; ok(sck[t] === 0, 'spi clock is low when select falls'); rises = 0; lastR = lastF = -1; }
    if (!cs[t - 1] && cs[t]) { ok(sck[t] === 0, 'spi clock is low when select rises'); ok(rises === 8, 'spi 8 clocks per byte, got ' + rises); }
    if (!sck[t - 1] && sck[t]) {
      rises++; ok(cs[t] === 0, 'spi clock only moves while selected');
      ok(mosi[t - 1] === mosi[t] && mosi[t] === mosi[t + 1], 'spi data steady around the rising edge');
      if (lastF >= 0) lo = Math.min(lo, t - lastF); lastR = t;
    }
    if (sck[t - 1] && !sck[t]) { if (lastR >= 0) hi = Math.min(hi, t - lastR); lastF = t; }
  }
  ok(csFalls === 256, 'spi one select pulse per byte');
  ok(hi === 4 && lo === 4, `spi clock 4 ticks high, 4 low (got ${hi}, ${lo})`);
  ok(!r.trace.some(x => x.who.includes('conflict')), 'spi no two drivers fighting');
  console.log(`spi_master  all 256 bytes each way, mode 0 rules hold (${p.count} instructions)`);
}

// I2C timing limits for 100 kHz with 1 microsecond ticks: low >= 4.7, high >= 4.0, start hold >= 4.0,
// stop setup >= 4.0, bus free >= 4.7 microseconds. Rounded up to whole ticks.
function i2cTiming(r, what, starts, stops, stretched) {
  const k = i2cRules(r.trace, { scl: 0, sda: 1 });
  ok(!k.conflict, what + ': two drivers fighting');
  ok(k.starts === starts && k.stops === stops, `${what}: ${k.starts} starts, ${k.stops} stops (want ${starts}, ${stops})`);
  ok(k.sclLow >= 5, `${what}: clock low ${k.sclLow} ticks`);
  ok(k.sclHigh >= 4, `${what}: clock high ${k.sclHigh} ticks`);
  ok(k.startHold >= 4, `${what}: start hold ${k.startHold}`);
  ok(k.stopSetup >= 4, `${what}: stop setup ${k.stopSetup}`);
  ok(k.busFree >= 5, `${what}: bus free ${k.busFree}`);
  ok(k.dataSetup >= 1, `${what}: data setup ${k.dataSetup}`);
  return k;
}

// ---------------- I2C write ----------------
{
  const p = load('i2c_master'), pins = { scl: 0, sda: 1 };
  for (const stretch of [0, 1, 2, 3, 5, 8, 13, 20]) {
    const w = i2cTarget(pins, 0x50, [0], stretch), tx = [];
    ALL.forEach(d => tx.push(0xA0, d));
    const r = E.simulate(p, w, tx, 256 * 400 + 500);
    same(w.model.written, ALL, 'i2c write data, stretch ' + stretch);
    same(r.rx, ALL.map(() => 0), 'i2c write status, stretch ' + stretch);
    i2cTiming(r, 'i2c write stretch ' + stretch, 256, 256);
  }
  for (let a = 0; a < 128; a++) {
    let w = i2cTarget(pins, a, [0], 0), r = E.simulate(p, w, [a << 1, 0x42], 2000);
    same([w.model.written, r.rx], [[0x42], [0]], 'i2c write to address ' + a);
    w = i2cTarget(pins, (a + 1) % 128, [0], 0); r = E.simulate(p, w, [a << 1], 2000);
    same([w.model.written, r.rx], [[], [1]], 'i2c write, nobody at address ' + a);
    i2cTiming(r, 'i2c write nobody home', 1, 1);
  }
  { // the target refuses the data byte
    const w = i2cTarget(pins, 0x50, [0], 0, 'reg'), r = E.simulate(p, w, [0xA0, 0x42], 2000);
    same([w.model.written, r.rx], [[], [1]], 'i2c write, data refused');
  }
  console.log(`i2c_master  all 256 data bytes x 8 clock-hold lengths, all 128 addresses, refusals (${p.count} instructions)`);
}

// ---------------- I2C read ----------------
{
  const pins = { scl: 0, sda: 1 };
  const prog = n => assemble(source('i2c_read').replace(/ld y, 1 /, `ld y, ${n - 1} `), 'i2c_read');
  ok(source('i2c_read').match(/ld y, 1 /g).length === 1, 'i2c_read has one byte-count line');
  const words = prog(2).count;
  // every byte value, 8 bytes per transfer
  for (const stretch of [0, 1, 2, 3, 5, 8, 13, 20]) {
    const w = i2cTarget(pins, 0x50, ALL, stretch), tx = [], want = [];
    for (let k = 0; k < 32; k++) { tx.push(0xA0, k, 0xA1); want.push(...ALL.slice(8 * k, 8 * k + 8), 0); }
    const r = E.simulate(prog(8), w, tx, 32 * 2500 + 500);
    same(r.rx, want, 'i2c read data, stretch ' + stretch);
    same(w.model.written, ALL.slice(0, 32), 'i2c read register bytes');
    i2cTiming(r, 'i2c read stretch ' + stretch, 64, 32);
  }
  // every transfer length the counter allows at the small end, and a long one
  for (const n of [1, 2, 3, 4, 5, 6, 7, 8, 16, 128]) {
    const data = ALL.map(i => (i * 73 + 5) & 255), w = i2cTarget(pins, 0x2A, data, 0);
    const r = E.simulate(prog(n), w, [0x54, 0x10, 0x55], n * 120 + 1000);
    same(r.rx, [...data.slice(0, n), 0], 'i2c read ' + n + ' bytes');
    const ev = ['START', 'addr2aW+ACK', 'data10+ACK', 'START', 'addr2aR+ACK'];
    for (let i = 0; i < n; i++) ev.push(i < n - 1 ? 'ctrlACK' : 'ctrlNACK');
    same(w.model.events, [...ev, 'STOP'], 'i2c read ' + n + ' bytes: what the target saw');
    i2cTiming(r, 'i2c read ' + n, 2, 1);
  }
  for (let a = 0; a < 128; a++) {
    const w = i2cTarget(pins, a, [0xC3, 0x3C], 0), r = E.simulate(prog(2), w, [a << 1, 0x00, (a << 1) | 1], 3000);
    same(r.rx, [0xC3, 0x3C, 0], 'i2c read from address ' + a);
  }
  // each of the three places the target can refuse
  const refuse = (target, tx, events) => {
    const r = E.simulate(prog(2), target, tx, 3000);
    same(r.rx, [1], 'i2c read refusal status'); same(target.model.events, events, 'i2c read refusal events');
    i2cTiming(r, 'i2c read refusal', events.filter(e => e === 'START').length, 1);
  };
  refuse(i2cTarget(pins, 0x51, [0], 0), [0xA0], ['START', 'addr50W+NACK', 'STOP']);
  refuse(i2cTarget(pins, 0x50, [0], 0, 'reg'), [0xA0, 0x10], ['START', 'addr50W+ACK', 'data10+NACK', 'STOP']);
  refuse(i2cTarget(pins, 0x50, [0], 0, 'read'), [0xA0, 0x10, 0xA1], ['START', 'addr50W+ACK', 'data10+ACK', 'START', 'addr50R+NACK', 'STOP']);
  console.log(`i2c_read    all 256 data bytes x 8 clock-hold lengths, 10 lengths, all 128 addresses, 3 refusals (${words} instructions)`);
}

// ---------------- assembler ----------------
{
  for (const name of ['uart_tx', 'uart_rx', 'spi_master', 'i2c_master', 'i2c_read']) {
    const p = load(name);
    ok(p.count <= 64, name + ' fits in memory');
    // every word turns back into text that assembles to the same word
    p.words.forEach((w, i) => {
      const text = E.disasm(w).replace(/^jmp (.*?)(\d+)( \[\d+\])?$/, (m, c, a, d) => `jmp ${c}L${a}${d || ''}`);
      const src = Array.from({ length: 64 }, (_, k) => `L${k}: ` + (k === 0 ? text : 'set 0, z')).join('\n');
      const q = E.assemble(src);
      ok(q.errors.length === 0 && q.words[0] === w, `${name} word ${i} (${text}) round trip`);
    });
    // unused bits are 0
    p.words.forEach((w, i) => {
      const op = w >> 13, a = w & 255, mask = [0, 0xF0, 0xE0, 0xE0, 0xF0, 0, 0xFE, 0xFF][op];
      ok((a & mask) === 0, `${name} word ${i} has unused bits set`);
      ok(op !== 7, `${name} word ${i} uses the reserved instruction`);
      ok(!(op === 2 && ((a >> 3) & 3) === 3), `${name} word ${i} uses the unused set mode`);
    });
  }
  // the worked example in docs/isa.md
  same(E.assemble('.pin tx 0\nset tx, 0 [13]\nout tx, lsb [12]').words, [0x4D00, 0x6C00], 'encoding example');
  console.log('assembler   every word of every program round-trips; no unused bits set');
}
console.log(`PROGRAMS PASS (${checks} checks)`);
