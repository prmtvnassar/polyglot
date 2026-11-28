// Instruction set v1 programs (firmware/v1/) against independent protocol models, with the chip's
// real input delay (tools/engine.js chipLat). The host only gives payload bytes and counts.
// Usage: node v1.test.js
const fs = require('fs'), path = require('path');
const { E, ROOT, bit, assemble, rng } = require('./common');
const DIR = path.join(ROOT, 'firmware', 'v1');
let checks = 0;
const ok = (c, msg) => { checks++; if (!c) { console.error('FAIL ' + msg); process.exit(1); } };
const same = (a, b, msg) => ok(JSON.stringify(a) === JSON.stringify(b), `${msg}: got ${JSON.stringify(a)}, want ${JSON.stringify(b)}`);
const FILES = { uart_tx: 'uart_tx', uart_rx: 'uart_rx', spi: 'spi', i2c_write: 'i2c_write', i2c_read: 'i2c_read', usb: 'usb', eth: 'eth_tx' };
const src = k => fs.readFileSync(path.join(DIR, FILES[k] + '.asm'), 'utf8');
const load = (k, div) => assemble(div ? src(k).replace(/^\.div \d+/m, '.div ' + div) : src(k), k);
const run = (p, world, host, ticks) => E.simulate(p, world, host, ticks, { lat: E.chipLat(p.div) });
const runLong = (p, world, host, ticks) => E.simulate(p, world, host, ticks, { lat: E.chipLat(p.div), lite: true });
const conflict = r => r.trace.some(x => x.conflict || (x.who && x.who.includes('conflict')));
const ALL = Array.from({ length: 256 }, (_, i) => i);
const sizes = [];

// ---------- the page's copies, and the checksums ----------
for (const k in FILES) same(E.PROGRAMS_V1[k], src(k), `tools/engine.js PROGRAMS_V1.${k} is a copy of firmware/v1/${FILES[k]}.asm`);
const shown = fs.readFileSync(path.join(ROOT, 'ref-only-learning', 'sim.html'), 'utf8').match(/<pre class="src" id="vsrc">([\s\S]*?)<\/pre>/)[1]
  .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
ok(shown === fs.readFileSync(path.join(ROOT, 'src', 'te16_core.v'), 'utf8'), 'ref-only-learning/sim.html shows src/te16_core.v as it is (copy the file, escaped, into <pre id="vsrc">)');
const nine = [...'123456789'].map(c => c.charCodeAt(0));
same(E.crc5usb(E.bitsOf(nine)), 0x19, 'CRC-5/USB check value');
same(E.crc16usb(nine), 0xB4C8, 'CRC-16/USB check value');
same(E.crc32(nine), 0xCBF43926, 'CRC-32 check value');
console.log('checksums   CRC-5/USB, CRC-16/USB, CRC-32 match the RevEng catalogue check values');

// ---------- UART send ----------
for (const div of [1, 26]) {
  const p = load('uart_tx', div), r = run(p, E.uartTxWorld(), ALL, 256 * 200 + 300);
  const f = E.decodeUart(r.trace, 0, div, E.CLK_HZ / div / 20);
  same(f.map(x => x.byte), ALL, `uart_tx div ${div} bytes`);
  ok(f.every(x => x.startOk && x.stopOk), `uart_tx div ${div} start and stop bits`);
  const tx = r.trace.map(x => bit(x.bus, 0)), edges = [];
  for (let t = 1; t < tx.length; t++) if (tx[t] !== tx[t - 1]) edges.push(t);
  ok(edges.every(t => (t - edges[0]) % 20 === 0), `uart_tx div ${div}: every edge on a 20-tick bit boundary`);
  ok(f[255].start - f[0].start === 255 * 200, `uart_tx div ${div}: back to back, exactly 10 bits per byte`);
  sizes.push(['uart_tx', p.count]);
}
console.log('uart_tx     all 256 bytes at 3,000,000 and 115,385 baud; every bit 20 ticks; 10 bits per byte back to back');

// ---------- UART receive ----------
{
  const p = load('uart_rx');
  const good = (err, phase) => run(p, E.uartRxWorld(0, 1, 3e6, ALL, err, 100 + phase), [], 256 * 230 + 400).rx.join() === ALL.join();
  for (const phase of [0, 3, 7, 11, 19]) for (const err of [-3, 0, 3]) ok(good(err, phase), `uart_rx clock ${err}% phase ${phase}`);
  let lo = 0, hi = 0;
  for (let e = 3.5; e <= 10; e += 0.25) { if (good(e, 0) && good(e, 11)) hi = e; else break; }
  for (let e = -3.5; e >= -10; e -= 0.25) { if (good(e, 0) && good(e, 11)) lo = e; else break; }
  ok(lo <= -4 && hi >= 4, `uart_rx tolerates at least +-4% (got ${lo} to ${hi})`);
  sizes.push(['uart_rx', p.count]);
  console.log(`uart_rx     all 256 bytes at 3,000,000 baud, 5 arrival offsets, sender clock ${lo}% to +${hi}%`);
}

// ---------- SPI ----------
{
  const p = load('spi'), pins = { sck: 0, mosi: 1, miso: 2, cs: 3 }, resp = ALL.map(i => (i * 37 + 11) & 255);
  const send = ALL.slice(0, 255);
  const w = E.spiWorld(pins, resp), r = run(p, w, [255, ...send], 256 * 45 + 200);
  same(w.model.received, send, 'spi peripheral received');
  same(r.rx, resp.slice(0, 255), 'spi engine received');
  const v = n => r.trace.map(x => bit(x.bus, pins[n])), sck = v('sck'), mosi = v('mosi'), cs = v('cs');
  let rises = 0, hi = Infinity, lo = Infinity, lastR = -1, lastF = -1, csFalls = 0;
  for (let t = 1; t < sck.length - 1; t++) {
    if (cs[t - 1] && !cs[t]) { csFalls++; ok(sck[t] === 0, 'spi clock low when select falls'); }
    if (!sck[t - 1] && sck[t]) {
      rises++; ok(cs[t] === 0, 'spi clock only while selected');
      ok(mosi[t - 1] === mosi[t] && mosi[t] === mosi[t + 1], 'spi MOSI steady around the rising edge');
      if (lastF >= 0 && rises % 8 !== 1) lo = Math.min(lo, t - lastF); lastR = t;
    }
    if (sck[t - 1] && !sck[t]) { hi = Math.min(hi, t - lastR); lastF = t; }
  }
  ok(csFalls === 1 && rises === 255 * 8, `spi one select for 255 bytes, 2040 clocks (got ${csFalls}, ${rises})`);
  ok(hi === 2 && lo === 2, `spi clock 2 ticks high, 2 low inside a byte (got ${hi}, ${lo})`);
  ok(!conflict(r), 'spi no two drivers fighting');
  const w2 = E.spiWorld(pins, [0xA5, 0x3C, 0x81]), r2 = run(p, w2, [1, 0x9F, 3, 1, 2, 3, 2, 0xAA, 0x55], 1000);
  same(w2.model.received, [0x9F, 1, 2, 3, 0xAA, 0x55], 'spi three transfers');
  same(r2.rx.length, 6, 'spi one answer byte per byte sent');
  same(w2.model.events.filter(e => e.label === 'CS low').length, 3, 'spi one select per transfer');
  sizes.push(['spi', p.count]);
  console.log('spi         255 bytes each way in one transfer at 15 MHz, mode 0 rules hold; transfers of 1, 3, 2 bytes');
}

// ---------- I2C: timing limits in ticks (NXP UM10204), scaled so one program meets all three speeds ----------
const I2C_MIN = { sclLow: 6, sclHigh: 4, startHold: 4, stopSetup: 4, busFree: 6, restartSetup: 5, dataSetup: 1 };
const i2cTiming = (r, what) => {
  const m = E.i2cRules(r.trace, { scl: 0, sda: 1 });
  for (const k in I2C_MIN) if (m[k] !== Infinity) ok(m[k] >= I2C_MIN[k], `${what}: ${k} ${m[k]} ticks, need ${I2C_MIN[k]}`);
  ok(!m.conflict, what + ': no two drivers fighting');
  return m;
};
{
  const pins = { scl: 0, sda: 1 };
  for (const div of [6, 15, 60]) {
    const p = load('i2c_write', div);
    for (const stretch of [0, 1, 5, 20]) {
      // the most one count allows: the address byte + 254 data bytes
      const w = E.i2cTarget(pins, 0x50, [0], stretch), r = run(p, w, [255, 0xA0, ...ALL.slice(0, 254)], 256 * 9 * 14 + 2000);
      same(w.model.written, ALL.slice(0, 254), `i2c_write div ${div} stretch ${stretch} data`);
      same(r.rx, [0], `i2c_write div ${div} stretch ${stretch} status`);
      i2cTiming(r, `i2c_write div ${div} stretch ${stretch}`);
    }
  }
  const p = load('i2c_write');
  for (let a = 0; a < 128; a++) {
    const w = E.i2cTarget(pins, a, [0], 0), r = run(p, w, [2, a << 1, 0x42], 600);
    same(w.model.written, [0x42], `i2c_write address ${a}`); same(r.rx, [0], `i2c_write address ${a} status`);
    const w2 = E.i2cTarget(pins, (a + 1) % 128, [0], 0), r2 = run(p, w2, [2, a << 1, 0x42], 600);
    ok(r2.rx.length === 1 && r2.rx[0] !== 0, `i2c_write address ${a} refused`);
  }
  const w = E.i2cTarget(pins, 0x50, [0], 0, 'reg'), r = run(p, w, [3, 0xA0, 0x10, 0x11], 800);
  ok(r.rx.length === 1 && r.rx[0] !== 0, 'i2c_write data byte refused');
  sizes.push(['i2c_write', p.count]);
  console.log('i2c_write   255 bytes per transfer at 1 MHz, 400 kHz, 100 kHz x 4 clock-hold lengths, timing limits hold; all 128 addresses; refusals');
}
{
  const pins = { scl: 0, sda: 1 }, R = rng(7);
  for (const div of [6, 15, 60]) {
    const p = load('i2c_read', div);
    for (const stretch of [0, 3, 20]) for (const n of [1, 2, 8]) {
      const data = Array.from({ length: n }, () => Math.floor(R() * 256));
      const w = E.i2cTarget(pins, 0x50, data, stretch), r = run(p, w, [0xA0, 0x10, 0xA1, n], (n + 4) * 9 * 40 + 1000);
      same(r.rx, [...data, 0], `i2c_read div ${div} stretch ${stretch} n ${n}`);
      same(w.model.written, [0x10], `i2c_read div ${div} register`);
      same(w.model.events.filter(e => e === 'START').length, 2, 'i2c_read START, then repeated START');
      i2cTiming(r, `i2c_read div ${div} stretch ${stretch} n ${n}`);
    }
  }
  const p = load('i2c_read'), w = E.i2cTarget(pins, 0x50, ALL, 0), r = run(p, w, [0xA0, 0x00, 0xA1, 255], 260 * 120 + 1000);
  same(r.rx, [...ALL.slice(0, 255), 0], 'i2c_read 255 bytes in one transfer');
  for (const [refuse, host] of [['read', [0xA0, 0x10, 0xA1]], ['reg', [0xA0, 0x10]]]) {
    const w2 = E.i2cTarget(pins, 0x50, [0], 0, refuse), r2 = run(p, w2, host, 1500);
    ok(r2.rx.length === 1 && r2.rx[0] !== 0, `i2c_read refused at ${refuse}`);
  }
  sizes.push(['i2c_read', p.count]);
  console.log('i2c_read    1, 2, 8 bytes at 1 MHz, 400 kHz, 100 kHz x 3 clock-hold lengths; 255 bytes in one read; refusals');
}

// ---------- USB low speed: the host only says what to send ----------
{
  const p = load('usb'), pins = { dm: 0, dp: 1 }, tb = 20, R = rng(3), U = E.USB;
  let cases = 0;
  for (const err of [-0.015, -0.0075, 0, 0.0075, 0.015]) for (const gap of [2, 3.5, 5, 6.5]) for (const n of [0, 1, 8]) {
    const report = Array.from({ length: n }, () => [0x00, 0xFF, Math.floor(R() * 256)][Math.floor(R() * 3)]);
    const dev = E.usbDevice(pins, tb, { err, gap, reply: k => k.name === 'IN' ? U.data(U.PID.DATA1, report) : null });
    const host = [...U.send.token(U.PID.IN, 5, 1, true), ...U.send.handshake(U.PID.ACK)];
    const r = run(p, dev, host, 12000), c = E.crc16usb(report);
    const what = `usb clock ${err * 100}% gap ${gap} report ${n} bytes`;
    same(dev.model.errors, [], what + ': host timing');
    same(dev.model.received.map(k => k.name), ['IN', 'ACK'], what + ': device received');
    ok(dev.model.received[0].addr === 5 && dev.model.received[0].endp === 1 && dev.model.received[0].crcOk, what + ': token fields and the chip-made CRC-5');
    same(r.rx, [U.pidByte(U.PID.DATA1), ...report, c & 255, c >> 8, 1], what + ': PID, data, CRC, status');
    ok(!conflict(r), what + ': no two drivers fighting');
    cases++;
  }
  // OUT + DATA0 (one full of 1s, so 0s must be inserted; one empty): the device acknowledges
  for (const bytes of [[1, 2, 3, 0xFF, 0xFF], [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF], []]) {
    const dev = E.usbDevice(pins, tb, { gap: 3, reply: k => k.name === 'DATA0' ? U.handshake(U.PID.ACK) : null });
    const r = run(p, dev, [...U.send.token(U.PID.OUT, 1, 0, false), ...U.send.data(U.PID.DATA0, bytes)], 8000);
    same(dev.model.errors, [], `usb DATA0 of ${bytes.length} bytes: host timing`);
    same(dev.model.received.map(k => k.name + (k.bytes ? ':' + k.bytes.join('.') + (k.crcOk ? '' : ' BADCRC') : '')), ['OUT', 'DATA0:' + bytes.join('.')], `usb OUT then DATA0 of ${bytes.length} bytes`);
    same(r.rx, [U.pidByte(U.PID.ACK), 1], `usb ACK captured after ${bytes.length} bytes`);
  }
  // a device that never answers
  const mute = E.usbDevice(pins, tb, { reply: () => null }), r3 = run(p, mute, U.send.token(U.PID.IN, 0, 1, true), 4000);
  same(r3.rx, [0], 'usb no answer: status 0');
  // keep-alive: with nothing to send, an end of packet (SE0 for 2 bits, then J) at least every 1 ms
  const quiet = runLong(p, E.usbDevice(pins, tb, { reply: () => null }), [], 120000), se0 = [];
  quiet.trace.forEach((x, t) => { if (!(x.bus & 3) && (t === 0 || (quiet.trace[t - 1].bus & 3))) se0.push(t); });
  ok(se0.length >= 3, `usb keep-alive: ${se0.length} end-of-packets in 4 ms`);
  for (let i = 1; i < se0.length; i++) ok(se0[i] - se0[i - 1] <= 30000, `usb keep-alive every ${((se0[i] - se0[i - 1]) / 30000).toFixed(2)} ms (at most 1 ms)`);
  for (const t of se0) {
    let n = 0; while (t + n < quiet.trace.length && !(quiet.trace[t + n].bus & 3)) n++;
    ok(n === 40 && (quiet.trace[t + n].bus & 3) === 1, `usb keep-alive: SE0 ${n} ticks (2 bits), then J`);
  }
  const every = Math.max(...se0.slice(1).map((t, i) => t - se0[i])) / 30000;
  sizes.push(['usb', p.count]);
  console.log(`usb         ${cases} IN transactions (device clock -1.5% to +1.5%, answer after 2 to 6.5 bits, 0-8 bytes); OUT + DATA0 of 0, 5, 8 bytes acknowledged; no answer; keep-alive every ${every.toFixed(2)} ms`);
}

// ---------- Ethernet send: the host only gives the frame ----------
{
  const p = load('eth'), pins = { tdp: 0, tdm: 1 }, R = rng(11);
  for (const n of [0, 1, 46, 101, 300, 1500]) {
    const payload = Array.from({ length: n }, () => Math.floor(R() * 256));
    const body = E.ETH.body([255, 255, 255, 255, 255, 255], [2, 0, 0, 0, 0, 1], 0x0800, payload);
    const r = runLong(p, E.uartTxWorld(), E.ETH.hostBytes(body), (body.length + 20) * 48 + 500), d = E.decodeEth(r.trace, pins, 3);
    same(d.frames.length, 1, `eth payload ${n}: one frame`);
    const f = d.frames[0];
    same(f.errors, [], `eth payload ${n}: every half bit exactly 3 ticks with a mid-bit change`);
    ok(f.preambleOk && f.crcOk, `eth payload ${n}: preamble and the chip-made CRC-32`);
    same(f.frame, E.ETH.withFcs(body), `eth payload ${n}: frame bytes`);
    same(f.idle, 18, `eth payload ${n}: start of idle 300 ns`);
    ok(!conflict(r), `eth payload ${n}: no two drivers fighting`);
  }
  // link pulses: 100 ns, every 16 +- 8 ms while idle, also after a frame
  const body = E.ETH.body([255, 255, 255, 255, 255, 255], [2, 0, 0, 0, 0, 1], 0x0800, []);
  const r = runLong(p, E.uartTxWorld(), E.ETH.hostBytes(body), 2100000), d = E.decodeEth(r.trace, pins, 3);
  same(d.frames.length, 1, 'eth link pulses: the frame');
  ok(d.pulses.length === 2 && d.pulses.every(x => x.n === 6), `eth link pulses: ${d.pulses.length} of 100 ns in 35 ms`);
  const gap = (d.pulses[1].t - d.pulses[0].t) / 60000;
  ok(gap >= 8 && gap <= 24, `eth link pulses every ${gap.toFixed(2)} ms (8-24 allowed)`);
  sizes.push(['eth_tx', p.count]);
  console.log(`eth_tx      frames with 0 to 1500 payload bytes at 10 Mbit/s: preamble, CRC-32, every half bit 50 ns, start of idle 300 ns; link pulses 100 ns every ${gap.toFixed(2)} ms`);
}

const seen = {}; for (const [k, n] of sizes) seen[k] = n;
console.log('sizes       ' + Object.entries(seen).map(([k, n]) => `${k} ${n}`).join(', ') + ' (of 64)');
console.log(`V1 PASS (${checks} checks)`);
