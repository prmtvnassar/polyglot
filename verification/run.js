// Runs every program in verification/protocols/ on the simulator (tools/engine.js) with the chip's pin
// delay, against the independent models in models.js. Each program names its check in a line
//   ; check: { "kind": "...", ... }
// Pass or fail comes from the models reading the wire, never from the program's own idea of what it sent.
// Usage: node verification/run.js [name-filter]      Prints a table; exits 1 if any program fails.
'use strict';
const fs = require('fs'), path = require('path');
const M = require('./models.js');
const { E, bit, run, levels, runs, conflict } = M;
const DIR = path.join(__dirname, 'protocols');
const V = [0x00, 0xFF, 0x55, 0xAA, 0x01, 0x80, 0x3C, 0xA5, 0x96, 0x7E, 0x12, 0xED];   // test bytes
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const hx = a => a.map(b => b.toString(16).padStart(2, '0')).join(' ');
const want = (got, exp, what) => same(got, exp) ? null : `${what}: got [${hx(got)}], want [${hx(exp)}]`;
const mask = n => (1 << n) - 1;

// Edges must sit on the bit grid, exactly unless the program's check line allows `tol` ticks.
const timing = (f, tol) => { const d = Math.max(0, ...f.map(x => x.dev)); return d > (tol || 0) ? `an edge is ${d} ticks off the bit grid (allowed ${tol || 0})` : null; };
// I2C bus timing from the wire, against the I2C specification (UM10204 table 10), in microseconds.
const I2C_MIN = { standard: { sclLow: 4.7, sclHigh: 4.0, startHold: 4.0, stopSetup: 4.0, busFree: 4.7, restartSetup: 4.7 },
  fast: { sclLow: 1.3, sclHigh: 0.6, startHold: 0.6, stopSetup: 0.6, busFree: 1.3, restartSetup: 0.6 } };
function i2cTiming(r, p, s) {
  const got = M.i2cRules(r.trace, s.pins), us = M.usPerTick(p);
  if (got.conflict) return 'drive conflict';
  for (const [k, min] of Object.entries(I2C_MIN[s.mode || 'standard'])) if (got[k] !== Infinity && got[k] * us < min) return `I2C ${k} ${(got[k] * us).toFixed(2)} us, below ${min}`;
  return null;
}
// Senders for receive tests: bit time factor, idle bits between frames. A receiver must cope with all.
const SENDERS = [[1, 2], [1.03, 0], [0.97, 0]];
// Each check: (program, spec) -> { err, note }. err null means pass.
const CHECKS = {
  // Host bytes out as UART. spec: pin, fmt, [bytes], [pair], [de]
  uart_tx(p, s) {
    const bytes = s.host || s.bytes || V, fmt = s.fmt;
    const r = run(p, M.quietWorld(), bytes, bytes.length * fmt.T * 16 + 200);
    const lv = levels(r, s.pin), f = M.decodeUart(lv, fmt);
    let err = want(f.map(x => x.data), s.expect || bytes.map(b => b & mask(fmt.bits)), 'frames') ||
      (f.every(x => x.startOk && x.stopOk && x.parityOk) ? null : 'a start, stop or parity bit is wrong') ||
      (s.ninth && !same(f.map(x => x.pb), s.ninth) ? `9th bits ${f.map(x => x.pb).join('')}, want ${s.ninth.join('')}` : null) ||
      timing(f, s.tol) || (conflict(r) ? 'drive conflict' : null);
    if (!err && s.pair !== undefined) { const q = levels(r, s.pair); if (lv.some((v, t) => r.trace[t].oe >> s.pair & 1 && q[t] === v)) err = 'pair pin is not the opposite level'; }
    if (!err && s.de !== undefined) { const de = levels(r, s.de); if (f.some(x => de[x.t] !== 1 || de[Math.floor(x.t + fmt.T * (fmt.bits + 1.5))] !== 1)) err = 'driver enable not high during a frame'; else if (f.some(x => de[x.t - 3] !== 0) || de[de.length - 1] !== 0) err = 'driver enable does not let go of the bus between frames'; }
    return { err, note: `${f.length} frames` };
  },
  // UART into the chip, bytes to the host. spec: pin, fmt, [gap], [expect: "data"|"data+parity"|"data+stop"]
  uart_rx(p, s) {
    const bytes = s.bytes || V, exp = bytes.map(b => b & mask(s.fmt.bits));
    for (const [k, gap] of SENDERS) {
      const fmt = Object.assign({}, s.fmt, { T: s.fmt.T * k }), src = M.uartLevels(bytes, fmt, 50, gap);
      const r = run(p, M.driver(s.pin, src.f, src.end), [], src.end + 400);
      const e = want(r.rx, exp, `sender bit time ${((k - 1) * 100).toFixed(0)}%, gap ${gap}: host got`); if (e) return { err: e };
    }
    return { note: `${bytes.length} bytes at -3%, 0%, +3% baud` };
  },
  // UART with deliberately bad parity on some frames: chip pushes byte then 1 = ok / 0 = bad
  uart_rx_parity(p, s) {
    const fmt = s.fmt, bytes = V, bad = [1, 0, 0, 1, 0, 1, 0, 0, 1, 1, 0, 0];
    for (const [k, gap] of SENDERS) {
      const f2 = Object.assign({}, fmt, { T: fmt.T * k, parityOf: b => M.parityBit(b & mask(fmt.bits), fmt.parity) ^ bad[bytes.indexOf(b)] });
      const src = M.uartLevels(bytes, f2, 50, gap);
      const r = run(p, M.driver(s.pin, src.f, src.end), [], src.end + 400);
      const e = want(r.rx, bytes.flatMap((b, i) => [b & mask(fmt.bits), bad[i] ^ 1]), `sender bit time ${((k - 1) * 100).toFixed(0)}%, gap ${gap}: host got`); if (e) return { err: e };
    }
    return { note: 'bad parity flagged, at -3%, 0%, +3% baud' };
  },
  // Break-framed packets (DMX512, LIN): a low of at least breakUs, a high of at least markUs, then UART frames.
  // spec: pin, fmt, packets (bytes after the fixed first byte), first (start code / sync), breakUs, markUs
  break_frames(p, s) {
    const host = s.packets.flatMap(pk => [pk.length - 1, ...pk]);
    const r = run(p, M.quietWorld(), host, 20000 + host.length * s.fmt.T * 14);
    const lv = levels(r, s.pin), us = M.usPerTick(p), rs = runs(lv);
    const brk = rs.filter(x => x.v === 0 && x.n * us >= s.breakUs);
    if (brk.length !== s.packets.length) return { err: `${brk.length} breaks of at least ${s.breakUs} us, want ${s.packets.length}` };
    const got = [];
    for (let i = 0; i < brk.length; i++) {
      const mab = rs[rs.indexOf(brk[i]) + 1];
      if (!mab || mab.n * us < s.markUs) return { err: `mark after break ${mab ? (mab.n * us).toFixed(1) : 0} us, want at least ${s.markUs}` };
      const end = i + 1 < brk.length ? brk[i + 1].t : lv.length;
      const f = M.decodeUart(lv.slice(mab.t - 1, end), s.fmt);
      if (!f.every(x => x.startOk && x.stopOk)) return { err: 'bad start or stop bit' };
      const e = timing(f, s.tol); if (e) return { err: e };
      got.push(f.map(x => x.data));
    }
    return { err: want(got.flat(), s.packets.flatMap(pk => [s.first, ...pk]), 'packets'), note: `${brk.length} packets, break ${(brk[0].n * us).toFixed(0)} us` };
  },
  // IrDA SIR: a 0 bit is a pulse of 3/16 of a bit, a 1 bit is no pulse. spec: pin, T
  irda(p, s) {
    const bytes = V, r = run(p, M.quietWorld(), bytes, bytes.length * s.T * 14 + 200);
    const ps = M.pulses(levels(r, s.pin)), got = [], w = Math.round(3 * s.T / 16);
    let i = 0;
    while (i < ps.length) {
      const t0 = ps[i].t, cellOf = t => Math.round((t - t0) / s.T);
      const inFrame = ps.filter(q => q.t >= t0 && q.t < t0 + 9.5 * s.T);
      if (inFrame.some(q => Math.abs(q.t - t0 - cellOf(q.t) * s.T) > 0 || q.hi !== w)) return { err: `pulse off the bit grid or not ${w} ticks wide` };
      const zero = new Set(inFrame.map(q => cellOf(q.t)));
      let b = 0; for (let k = 1; k <= 8; k++) if (!zero.has(k)) b |= 1 << (k - 1);
      if (zero.has(9)) return { err: 'pulse in the stop bit' };
      got.push(b); i += inFrame.length;
    }
    return { err: want(got, bytes, 'bytes'), note: `${got.length} frames, pulses ${w} ticks` };
  },
  // UART in with a break (12 bit-times low) between bytes: chip pushes byte then the stop-bit level.
  uart_rx_break(p, s) {
    const fmt = s.fmt, a = M.uartLevels([0x41], fmt, 50, 2), brkFrom = a.end, brkTo = brkFrom + 12 * fmt.T;
    const b = M.uartLevels([0x42], fmt, brkTo + 3 * fmt.T, 2);
    const f = t => t < brkFrom ? a.f(t) : t < brkTo ? 0 : b.f(t);
    const r = run(p, M.driver(s.pin, f, b.end), [], b.end + 400);
    return { err: want(r.rx, [0x41, 1, 0x00, 0, 0x42, 1], 'host got'), note: 'break flagged' };
  },
  // ---------- SPI, the chip as controller ----------
  // spec: pins {sck,mosi,miso,cs}, mode, order, per (bytes per select), [host], [push] (received bytes go to host)
  spi_ctrl(p, s) {
    const host = s.host || V, R = [0x5A, 0xC3, 0x0F, 0xF0, 0x81, 0x7E, 0x24, 0xDB, 0x33, 0xCC, 0x99, 0x66];
    const dev = M.spiDevice(s.pins, s.mode, s.order || 'msb', (rx, k, total) => R[total % R.length]);
    const r = run(p, dev, host, 400 * host.length + 400), m = dev.model;
    const sess = m.sessions.map(x => x.rx), exp = [];
    for (let i = 0; i < host.length; i += s.per) exp.push(host.slice(i, i + s.per));
    let err = want(sess.flat(), host, 'device got') || (same(sess.map(x => x.length), exp.map(x => x.length)) ? null : `bytes per select ${sess.map(x => x.length)}, want ${s.per}`) ||
      (m.sessions.some(x => x.partial) ? 'a select ended in the middle of a byte' : null) || (m.badIdle ? 'clock not at its idle level when select changes' : null) ||
      (conflict(r) ? 'drive conflict' : null);
    if (!err && s.push) err = want(r.rx, R.slice(0, host.length), 'host got');
    if (!err && !s.push && r.rx.length) err = 'pushed to the host but should not';
    const sck = levels(r, s.pins.sck), rises = sck.filter((v, t) => t && v && !sck[t - 1]).length;
    return { err, note: `${sess.length} selects; ${(r.trace.length / Math.max(1, rises)).toFixed(1)} ticks a clock` };
  },
  // Write n bytes then read m in one select, against a flash chip model (Read ID 0x9F, Read 0x03).
  // host: [writes - 1, reads - 1, bytes to write...] per transaction. spec: pins, txns: [[write bytes], reads]
  spi_flash(p, s) {
    const JEDEC = [0xEF, 0x40, 0x18], mem = i => (i * 7 + 3) & 255;
    const dev = M.spiDevice(s.pins, 0, 'msb', (rx, k) => {
      if (rx[0] === 0x9F && k >= 1) return JEDEC[(k - 1) % 3];
      if (rx[0] === 0x03 && k >= 4) return mem(((rx[1] << 16) | (rx[2] << 8) | rx[3]) + k - 4);
      return 0xFF;
    });
    const host = s.txns.flatMap(([w, n]) => [w.length - 1, n - 1, ...w]);
    const r = run(p, dev, host, 30000);
    const expRx = s.txns.flatMap(([w, n]) => Array.from({ length: n }, (_, i) => w[0] === 0x9F ? JEDEC[i % 3] : mem(((w[1] << 16) | (w[2] << 8) | w[3]) + i)));
    const sess = dev.model.sessions.map(x => x.rx);
    const err = want(r.rx, expRx, 'host got') ||
      (same(sess.map(x => x.length), s.txns.map(([w, n]) => w.length + n)) ? null : `bytes per select ${sess.map(x => x.length)}`) ||
      want(sess.flatMap((x, i) => x.slice(0, s.txns[i][0].length)), s.txns.flatMap(([w]) => w), 'flash got') || (conflict(r) ? 'drive conflict' : null);
    return { err, note: `${sess.length} transactions` };
  },
  // 74HC595 shift register: bits shift in on SRCLK rising, outputs copy on RCLK rising. spec: pins {ser, srclk, rclk}
  hc595(p, s) {
    const m = { sr: 0, c: 0, l: 0, out: [], seen: 0 };
    const w = { drive: () => [], quiet: () => true, observe(t, v) {
      const c = bit(v, s.pins.srclk), l = bit(v, s.pins.rclk);
      if (t === 0) { m.c = c; m.l = l; }
      if (c && !m.c) { m.sr = ((m.sr << 1) | bit(v, s.pins.ser)) & 255; m.seen++; }
      if (l && !m.l) m.out.push(m.sr);
      m.c = c; m.l = l; } };
    const r = run(p, w, V, 200 * V.length);
    return { err: want(m.out, V, 'latched outputs') || (m.seen !== 8 * V.length ? `${m.seen} clocks, want ${8 * V.length}` : null), note: `${m.out.length} latches` };
  },
  // 74HC165 parallel-in shift register: PL low loads, QH shows bit 7, CLK rising shifts. spec: pins {pl, clk, qh}
  hc165(p, s) {
    const inputs = V, m = { k: 0, sr: 0xFF, c: 0, pl: 1, loads: 0 };
    const w = { drive() { const e = []; e[s.pins.qh] = (m.sr >> 7) & 1; return e; }, quiet: () => m.k >= inputs.length, observe(t, v) {
      const c = bit(v, s.pins.clk), pl = bit(v, s.pins.pl);
      if (t === 0) { m.c = c; m.pl = pl; }
      if (!pl && m.pl) { m.sr = inputs[m.k++ % inputs.length]; m.loads++; }
      else if (pl && c && !m.c) m.sr = (m.sr << 1) & 255;
      m.c = c; m.pl = pl; } };
    const r = run(p, w, [], 150 * inputs.length);
    return { err: want(r.rx.slice(0, inputs.length), inputs, 'host got'), note: `${m.loads} loads` };
  },
  // Clocked data with no select (APA102 LEDs): every rising clock edge is a bit. spec: pins {clk, data}, host, expect
  clocked_bytes(p, s) {
    const r = run(p, M.quietWorld(), s.host, 100 * s.host.length + 2000);
    const bs = M.clocked(r, s.pins, 'rise').map(x => x.b);
    return { err: want(M.bytesOf(bs, 'msb'), s.expect, 'bytes on the wire') || (bs.length % 8 ? `${bs.length} clocks, not whole bytes` : null), note: `${bs.length} clocks` };
  },
  // HX711 load-cell converter: DOUT low = ready; 24 bits out on SCK rising, MSB first; 25 pulses = channel A gain 128.
  hx711(p, s) {
    const vals = [0x123456, 0xFEDCBA, 0x800001, 0x7FFFFF], m = { k: 0, bit: 0, ready: 60, c: 0, pulses: [], cur: 0, dout: 1 };
    const w = { drive(t) { const e = []; e[s.pins.dout] = t >= m.ready && m.bit === 0 ? 0 : m.dout; return e; }, quiet: () => m.k >= vals.length, observe(t, v) {
      const c = bit(v, s.pins.sck);
      if (t === 0) m.c = c;
      if (c && !m.c && t >= m.ready) {
        if (m.bit === 0) m.cur = 0;
        m.cur++;
        if (m.bit < 24) { m.dout = (vals[m.k] >> (23 - m.bit)) & 1; m.bit++; }
        else { m.dout = 1; m.bit = 0; m.pulses.push(m.cur); m.k++; m.ready = t + 300; }
      }
      m.c = c; } };
    const r = run(p, w, [], 6000);
    const hi = runs(levels(r, s.pins.sck)).filter(x => x.v === 1).map(x => x.n * M.usPerTick(p));
    return { err: want(r.rx.slice(0, 12), vals.flatMap(x => [x >> 16, (x >> 8) & 255, x & 255]), 'host got') || want(m.pulses, vals.map(() => 25), 'pulses per reading') ||
      (Math.max(...hi) >= 60 ? 'SCK high 60 us or more powers the HX711 down' : null), note: `${m.pulses.length} readings` };
  },
  // SSI absolute encoder (16 bits): clock idles high; each rising edge shows the next bit, MSB first; after the
  // last edge the data line is low for the monoflop time (20 us), then high. spec: pins {clk, data}
  ssi(p, s) {
    const pos = [0x1234, 0xBEEF, 0x0001, 0x8000], us = M.usPerTick(p), m = { k: 0, c: 1, n: 0, d: 1, cur: 0, lastEdge: -1e9, busy: false };
    const w = { drive(t) { const e = []; if (m.busy && (t - m.lastEdge) * us > 20) { m.busy = false; m.d = 1; } e[s.pins.data] = m.d; return e; }, quiet: () => m.k >= pos.length && !m.busy, observe(t, v) {
      const c = bit(v, s.pins.clk);
      if (t === 0) m.c = c;
      if (!c && m.c && !m.busy) { m.busy = true; m.cur = pos[m.k++ % pos.length]; m.n = 0; }
      if (c && !m.c && m.busy) { m.d = m.n < 16 ? (m.cur >> (15 - m.n)) & 1 : 0; m.n++; }
      if (c !== m.c) m.lastEdge = t;
      m.c = c; } };
    const r = run(p, w, [], 8000);
    return { err: want(r.rx.slice(0, 8), pos.flatMap(x => [x >> 8, x & 255]), 'host got'), note: `4 positions` };
  },
  // The chip as an SPI target: an outside controller clocks; the chip pushes what it got and answers with host bytes.
  // spec: pins, mode, half (ticks per half clock)
  spi_target(p, s) {
    const sent = V.slice(0, 8), replies = V.slice(4, 12);
    for (const half of [s.half, s.half * 3 + 1]) {   // the fastest clock it claims, and a slow one
      const ctl = M.spiController(s.pins, s.mode, 'msb', sent.map(b => [b]), half, 40);
      const r = run(p, ctl, replies, ctl.model.end + 200);
      const err = want(r.rx, sent, `half period ${half}: chip got`) || want(ctl.model.miso, replies, `half period ${half}: controller got`) || (conflict(r) ? 'drive conflict' : null);
      if (err) return { err };
    }
    return { note: `SCK down to ${s.half * 2} ticks` };
  },
  // ---------- I2C, the chip as controller ----------
  // Write transfers: host sends [bytes incl. address - 1, address << 1, data...]; chip pushes 0 if all acknowledged.
  // spec: pins {scl, sda}, addr, mode (standard | fast), [stretch]
  i2c_write(p, s) {
    const txns = [[s.addr, [0x10, 0x20, 0x30]], [s.addr + 1, [0x99, 0x98]], [s.addr, [0xAA]], [s.addr, V]];
    const host = txns.flatMap(([a, d]) => [d.length, a << 1, ...d]);
    const tg = M.i2cTarget(s.pins, s.addr, [0], s.stretch || 0);
    const r = run(p, tg, host, 60000);
    const good = txns.filter(([a]) => a === s.addr).flatMap(([, d]) => d);
    return { err: want(tg.model.written, good, 'target got') || want(r.rx, txns.map(([a]) => a === s.addr ? 0 : 1), 'host got (0 = acknowledged)') || i2cTiming(r, p, s),
      note: `${txns.length} transfers, one refused` };
  },
  // Read transfers: host sends [bytes - 1, address << 1 | 1]; chip pushes the bytes, NACKs the last.
  i2c_read(p, s) {
    const data = [0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x80], reads = [4, 1, 6];
    // plus a read from an address nobody answers: nothing may come back
    const host = [...reads.flatMap(n => [n - 1, (s.addr << 1) | 1]).slice(0, 2), 2, ((s.addr + 1) << 1) | 1, ...reads.flatMap(n => [n - 1, (s.addr << 1) | 1]).slice(2)];
    const tg = M.i2cTarget(s.pins, s.addr, data, s.stretch || 0);
    const r = run(p, tg, host, 60000);
    const acks = tg.model.events.filter(e => /^ctrl/.test(e));
    const expAcks = reads.flatMap(n => [...Array(n - 1).fill('ctrlACK'), 'ctrlNACK']);
    return { err: want(r.rx, tg.model.sent, 'host got') || want(r.rx.length, 11, 'bytes') || (same(acks, expAcks) ? null : `acknowledges ${acks.join(' ')}`) || i2cTiming(r, p, s), note: `${reads.length} reads` };
  },
  // Register read: [address W, register, address R, count - 1]: write the register, repeated START, read.
  i2c_reg_read(p, s) {
    const data = [0x11, 0x22, 0x33, 0x44];
    const tg = M.i2cTarget(s.pins, s.addr, data, s.stretch || 0);
    const host = [s.addr << 1, 0x0F, (s.addr << 1) | 1, 1, s.addr << 1, 0x75, (s.addr << 1) | 1, 0];
    const r = run(p, tg, host, 60000), ev = tg.model.events;
    const starts = ev.filter(e => e === 'START').length, stops = ev.filter(e => e === 'STOP').length;
    return { err: want(r.rx, tg.model.sent, 'host got') || want(tg.model.written, [0x0F, 0x75], 'registers written') ||
      (starts === 4 && stops === 2 ? null : `${starts} STARTs and ${stops} STOPs, want 4 and 2 (repeated START)`) || i2cTiming(r, p, s), note: 'repeated START' };
  },
  // Bus scan: chip pushes b for every address 127..0 (0 = a device answered).
  i2c_scan(p, s) {
    const tg = M.i2cTarget(s.pins, s.addr, [0], 0);
    const r = run(p, tg, [], 40000);
    const exp = Array.from({ length: 128 }, (_, i) => 127 - i === s.addr ? 0 : 1);
    return { err: want(r.rx.slice(0, 128), exp, 'scan result') || i2cTiming(r, p, s), note: `found 0x${s.addr.toString(16)} only` };
  },
  // TM1637 display driver: like I2C without an address, lowest bit first. Host: [bytes - 1, bytes...] per transfer.
  tm1637(p, s) {
    const txns = [[0x40], [0xC0, 0x3F, 0x06, 0x5B, 0x4F], [0x8F]];
    const tg = M.twoWireTarget(s.pins, 'lsb');
    const r = run(p, tg, txns.flatMap(d => [d.length - 1, ...d]), 30000);
    return { err: want(tg.model.frames.map(f => f.join(',')), txns.map(f => f.join(',')), 'transfers') || (same(r.rx, [0, 0, 0]) ? null : `acknowledge status ${r.rx}`), note: `${txns.length} transfers` };
  },
  // The chip as an I2C target at s.addr: an outside controller writes one byte per transfer.
  i2c_target(p, s) {
    // ours, then every address one bit away, then ours with the read bit, then ours again
    const txns = [[s.addr << 1, 0x1E], ...[0, 1, 2, 3, 4, 5, 6].map(k => [(s.addr ^ (1 << k)) << 1, k]), [(s.addr << 1) | 1, 0x77], [s.addr << 1, 0xC4], [s.addr << 1, 0x01], [s.addr << 1, 0xFE]];
    for (const half of [s.half, 3 * s.half]) {
      const c = M.i2cController(s.pins, txns, half, 30), r = run(p, c, [], c.model.end + 100);
      const expAcks = txns.flatMap(([a]) => a === s.addr << 1 ? ['A', 'A'] : ['N', 'N']);
      const err = want(r.rx, txns.filter(([a]) => a === s.addr << 1).map(t => t[1]), `half ${half}: chip got`) || (same(c.model.acks, expAcks) ? null : `half ${half}: acknowledges ${c.model.acks.join('')}, want ${expAcks.join('')}`) ||
        (conflict(r) ? 'drive conflict' : null);
      if (err) return { err };
    }
    return { note: `SCL up to ${(60 / p.div / (2 * s.half) * 1000).toFixed(0)} kHz; ignores all 8 near-miss addresses and reads` };
  },
  // ---------- 1-Wire ----------
  // Reset + presence: chip pushes b (0 = a device answered).
  onewire_reset(p, s) {
    const d = M.oneWireDevice(s.pin, [], M.usPerTick(p)), r = run(p, d, [1, 1], 5000);
    const none = run(p, M.quietWorld(), [1], 3000);
    return { err: want(r.rx, [0, 0], 'presence') || want(none.rx, [1], 'with no device') || (d.model.resets !== 2 ? `${d.model.resets} resets` : null), note: 'presence seen; absence seen' };
  },
  // Transaction: host [writes - 1, reads - 1, bytes...]; chip resets, pushes presence, writes, reads, pushes reads.
  onewire_txn(p, s) {
    const rom = [0x28, 0xFF, 0x4C, 0x55, 0x91, 0x16, 0x04, 0x9E];
    const d = M.oneWireDevice(s.pin, rom, M.usPerTick(p));
    const r = run(p, d, [0, 8, 0x33, 1, 0, 0xCC, 0x44], 40000);
    return { err: want(r.rx, [0, ...rom, 0], 'host got') || want(d.model.bytes, [0x33, 0xCC, 0x44], 'device got'), note: 'Read ROM, then Skip ROM + Convert' };
  },
  // ---------- pulse-width bits (WS2812 family, DShot) ----------
  // Host: [bytes - 1, bytes...] per frame. spec: pin, us: { t0h, t1h, t0l, t1l, tol }, resetUs, frames
  pwm_bits(p, s) {
    const us = M.usPerTick(p), host = s.frames.flatMap(f => [f.length - 1, ...f]);
    const r = run(p, M.quietWorld(), host, Math.ceil(host.length * 8 * 3 / us) + Math.ceil(2 * s.resetUs / us) * s.frames.length + 500);
    const lv = levels(r, s.pin), mid = (s.us.t0h + s.us.t1h) / 2 / us;
    const fr = M.decodePwmBits(lv, mid, s.resetUs / us);
    const got = fr.map(f => M.bytesOf(f.map(x => x.b), 'msb'));
    let err = want(got.flat(), s.frames.flat(), 'frames') || want(got.map(g => g.length), s.frames.map(f => f.length), 'bytes per frame');
    const near = (v, n) => Math.abs(v * us - n) <= s.us.tol + 1e-9;
    let worst = '';
    for (const f of fr) f.forEach((x, i) => {
      const h = x.b ? s.us.t1h : s.us.t0h, l = x.b ? s.us.t1l : s.us.t0l;
      if (!near(x.hi, h)) worst = worst || `a ${x.b} bit is high ${(x.hi * us).toFixed(3)} us, want ${h} +/- ${s.us.tol}`;
      if (i < f.length - 1 && !near(x.lo, l)) worst = worst || `a ${x.b} bit is low ${(x.lo * us).toFixed(3)} us, want ${l} +/- ${s.us.tol}`;
    });
    return { err: err || worst || null, note: `${fr.length} frames, bit ${(s.us.t0h + s.us.t0l).toFixed(2)} us` };
  },
  // ---------- line codes ----------
  // One frame per host byte: start bits, then 8 data bits; idle for at least 2 cells between frames.
  // spec: pin, code, T (ticks per cell), idle, start: [bits], order, [stuff]
  line_tx(p, s) {
    const bytes = V, r = run(p, M.quietWorld(), bytes, bytes.length * s.T * 16 + 400), lv = levels(r, s.pin);
    const got = [];
    let t = 1;
    const stuff = bs => { const o = []; let n = 0; for (const b of bs) { o.push(b); n = b ? n + 1 : 0; if (n === 6) { o.push(0); n = 0; } } return o; };
    for (const byte of bytes) {
      while (t < lv.length && !(lv[t] !== s.idle && lv.slice(Math.max(0, t - 2 * s.T), t).every(v => v === s.idle))) t++;
      if (t >= lv.length) break;
      let want_ = [...s.start, ...M.bitsOf(byte, 8, s.order || 'lsb')];
      if (s.stuff) want_ = stuff(want_);
      const cs = M.cells(lv, t, s.T, want_.length), bits = M.lineCodes[s.code](cs, s.idle);
      if (!bits) return { err: `frame ${got.length}: breaks the ${s.code} rules` };
      // every edge inside the frame on the half-cell grid
      for (let u = t + 1; u < t + want_.length * s.T; u++) if (lv[u] !== lv[u - 1] && (u - t) % (s.T / 2)) return { err: `frame ${got.length}: an edge ${(u - t) % (s.T / 2)} ticks off the half-cell grid` };
      if (!same(bits, want_)) return { err: `frame ${got.length}: cells say ${bits.join('')}, want ${want_.join('')}` };
      got.push(byte); t += want_.length * s.T;
    }
    return { err: want(got, bytes, 'frames'), note: `${got.length} frames, ${s.T} ticks a cell` };
  },
  // The chip decodes a line code; one byte per frame to the host. Senders at -3%, 0, +3%.
  line_rx(p, s) {
    const bytes = V;
    for (const k of [1, 1.03, 0.97]) {
      const half = s.T * k / 2, gap = 3 * s.T, frames = [];
      let t = 40;
      for (const b of bytes) { frames.push({ t, h: M.lineHalves(s.code, [...s.start, ...M.bitsOf(b, 8, 'lsb')], s.idle) }); t += frames[frames.length - 1].h.length * half + gap; }
      const f = u => { for (const fr of frames) { const i = Math.floor((u - fr.t) / half); if (u >= fr.t && i < fr.h.length) return fr.h[i]; } return s.idle; };
      const r = run(p, M.driver(s.pin, f, t), [], t + 200);
      const e = want(r.rx, bytes, `sender ${((k - 1) * 100).toFixed(0)}%: host got`); if (e) return { err: e };
    }
    return { note: `${bytes.length} frames at -3%, 0, +3%` };
  },
  // ---------- infrared remotes (envelope: 1 = carrier on) ----------
  // NEC: 9 ms mark, 4.5 ms space, 32 bits (562 us mark; space 562 = 0, 1687 = 1), final mark.
  nec_tx(p, s) {
    const frames = [[0x00, 0xFF, 0x45, 0xBA], [0x04, 0xFB, 0x08, 0xF7]], us = M.usPerTick(p);
    const r = run(p, M.quietWorld(), frames.flat(), Math.ceil(2 * 120000 / us)), rs = runs(levels(r, s.pin));
    const near = (n, v) => Math.abs(n * us - v) <= v * s.tol;
    const got = [];
    for (let i = 0; i < rs.length; i++) {
      if (!(rs[i].v === 1 && near(rs[i].n, 9000))) continue;
      if (!near(rs[i + 1].n, 4500)) return { err: `leader space ${(rs[i + 1].n * us).toFixed(0)} us` };
      const bs = [];
      for (let k = 0; k < 32; k++) {
        const mk = rs[i + 2 + 2 * k], sp = rs[i + 3 + 2 * k];
        if (!mk || !near(mk.n, 562.5)) return { err: `bit ${k}: mark ${mk ? (mk.n * us).toFixed(0) : '-'} us` };
        if (near(sp.n, 562.5)) bs.push(0); else if (near(sp.n, 1687.5)) bs.push(1); else return { err: `bit ${k}: space ${(sp.n * us).toFixed(0)} us` };
      }
      if (!near(rs[i + 66].n, 562.5)) return { err: 'final mark' };
      got.push(M.bytesOf(bs, 'lsb')); i += 66;
    }
    return { err: want(got.flat(), frames.flat(), 'frames'), note: `${got.length} frames, within ${s.tol * 100}%` };
  },
  // NEC receive from an IR receiver module (output low while the carrier is on).
  nec_rx(p, s) {
    const frames = [[0x00, 0xFF, 0x45, 0xBA], [0x04, 0xFB, 0x08, 0xF7], [0x80, 0x7F, 0x13, 0xEC]], us = M.usPerTick(p), seg = [];
    let t = 3000 / us;
    const mark = d => { seg.push([t, t + d / us]); t += d / us; }, space = d => { t += d / us; };
    for (const f of frames) { mark(9000); space(4500); for (const b of M.bitsOf(f[0], 8, 'lsb').concat(...f.slice(1).map(x => M.bitsOf(x, 8, 'lsb')))) { mark(562.5); space(b ? 1687.5 : 562.5); } mark(562.5); space(40000); }
    const r = run(p, M.driver(s.pin, u => seg.some(([a, b]) => u >= a && u < b) ? 0 : 1, t), [], Math.ceil(t) + 100);
    return { err: want(r.rx, frames.flat(), 'host got'), note: `${frames.length} frames` };
  },
  // Sony SIRC 12-bit: 2.4 ms start mark, then 7 command + 5 address bits lowest first; 1 = 1.2 ms mark, 0 = 0.6; 0.6 ms spaces.
  sirc_tx(p, s) {
    const frames = [[0x15, 0x01], [0x12, 0x01], [0x7F, 0x1F], [0x00, 0x00]], us = M.usPerTick(p);
    const r = run(p, M.quietWorld(), frames.flat(), Math.ceil(frames.length * 60000 / us)), rs = runs(levels(r, s.pin));
    const near = (n, v) => Math.abs(n * us - v) <= v * s.tol, got = [];
    for (let i = 0; i < rs.length; i++) {
      if (!(rs[i].v === 1 && near(rs[i].n, 2400))) continue;
      const bs = [];
      for (let k = 0; k < 12; k++) {
        const sp = rs[i + 1 + 2 * k], mk = rs[i + 2 + 2 * k];
        if (!sp || !near(sp.n, 600)) return { err: `bit ${k}: space ${sp ? (sp.n * us).toFixed(0) : '-'} us` };
        if (!mk) return { err: 'frame cut short' };
        if (near(mk.n, 600)) bs.push(0); else if (near(mk.n, 1200)) bs.push(1); else return { err: `bit ${k}: mark ${(mk.n * us).toFixed(0)} us` };
      }
      got.push([M.fromBits(bs.slice(0, 7), 'lsb'), M.fromBits(bs.slice(7), 'lsb')]); i += 24;
    }
    return { err: want(got.flat(), frames.flat(), 'frames'), note: `${got.length} frames` };
  },
  // ---------- Wiegand (card readers): D0 pulses low for a 0, D1 for a 1 ----------
  wiegand_tx(p, s) {
    const frames = [[0x80, 0x12, 0x34, 0x56], [0x40, 0xFF, 0x00, 0xA5]], us = M.usPerTick(p);
    const r = run(p, M.quietWorld(), frames.flat(), Math.ceil(frames.length * 120000 / us));
    const d0 = levels(r, s.pins.d0), d1 = levels(r, s.pins.d1), ev = [];
    for (let t = 1; t < d0.length; t++) {
      if (!d0[t] && !d1[t]) return { err: 'both lines low at once' };
      if (d0[t - 1] && !d0[t]) ev.push({ t, b: 0 }); if (d1[t - 1] && !d1[t]) ev.push({ t, b: 1 });
    }
    const widths = [...runs(d0), ...runs(d1)].filter(x => x.v === 0 && x.t > 0).map(x => x.n * us);
    if (widths.some(w => w < 20 || w > 100)) return { err: `pulse width ${widths.find(w => w < 20 || w > 100)} us, want 20-100` };
    const got = [[]];
    ev.forEach((e, i) => { if (i && (e.t - ev[i - 1].t) * us > 20000) got.push([]); else if (i && (e.t - ev[i - 1].t) * us < 200) got.push(['too close']); got[got.length - 1].push(e.b); });
    const exp = frames.map(f => [...M.bitsOf(f[0], 8, 'msb').slice(0, 2), ...f.slice(1).flatMap(b => M.bitsOf(b, 8, 'msb'))]);
    return { err: want(got.map(g => g.join('')), exp.map(g => g.join('')), 'bits'), note: `${got.length} frames of 26 bits` };
  },
  wiegand_rx(p, s) {
    const frames = [0x2468ACF, 0x0000001, 0x3FFFFFE], us = M.usPerTick(p), seg = [];
    let t = 200 / us;
    for (const f of frames) { for (let k = 25; k >= 0; k--) { seg.push([t, t + 50 / us, (f >> k) & 1]); t += 2000 / us; } t += 30000 / us; }
    const lineAt = (u, b) => seg.some(([a, e, v]) => v === b && u >= a && u < e) ? 0 : 1;
    const w = { drive(u) { const e = []; e[s.pins.d0] = lineAt(u, 0); e[s.pins.d1] = lineAt(u, 1); return e; }, observe() {}, quiet: u => u > t };
    const r = run(p, w, [], Math.ceil(t) + 100);
    return { err: want(r.rx, frames.flatMap(f => [f >> 24, (f >> 16) & 255, (f >> 8) & 255, f & 255]), 'host got'), note: `${frames.length} frames` };
  },
  // ---------- PS/2: 11-bit frames (start 0, 8 data lowest first, odd parity, stop 1), sampled on the falling clock ----------
  ps2_tx(p, s) {
    const r = run(p, M.quietWorld(), V, V.length * 12 * 100 / M.usPerTick(p) + 500), us = M.usPerTick(p);
    const c = levels(r, s.pins.clk), d = levels(r, s.pins.dat), bs = [];
    for (let t = 1; t < c.length; t++) if (c[t - 1] && !c[t]) { if (d[t - 1] !== d[t]) return { err: 'data changes at the falling edge' }; bs.push(d[t]); }
    const got = [];
    for (let i = 0; i + 11 <= bs.length; i += 11) {
      const f = bs.slice(i, i + 11), b = M.fromBits(f.slice(1, 9), 'lsb');
      if (f[0] !== 0 || f[10] !== 1 || f[9] !== M.parityBit(b, 'odd')) return { err: `frame ${got.length}: start, parity or stop wrong (${f.join('')})` };
      got.push(b);
    }
    const per = runs(c).filter(x => x.v === 0).map(x => x.n * us);
    return { err: want(got, V, 'bytes') || (per.some(x => x < 30 || x > 50) ? 'clock low time outside 30-50 us' : null), note: `${got.length} frames` };
  },
  ps2_rx(p, s) {
    const us = M.usPerTick(p), H = 40 / us, ev = [];
    let t = 100 / us;
    for (const b of V) { const f = [0, ...M.bitsOf(b, 8, 'lsb'), M.parityBit(b, 'odd'), 1]; for (const k of f) { ev.push({ t, clk: 1, d: k }); ev.push({ t: t + H / 2, clk: 1, d: k }); ev.push({ t: t + H, clk: 0, d: k }); t += 2 * H; } t += 500 / us; }
    const at = u => { let e = { clk: 1, d: 1 }; for (const x of ev) { if (x.t <= u) e = x; else break; } return e; };
    const w = { drive(u) { const x = at(u), e = []; e[s.pins.clk] = x.clk; e[s.pins.dat] = x.d; return e; }, observe() {}, quiet: u => u > t };
    const r = run(p, w, [], Math.ceil(t) + 100);
    return { err: want(r.rx, V, 'host got'), note: `${V.length} frames from a keyboard` };
  },
  // ---------- JTAG: read the 32-bit IDCODE through a TAP state machine ----------
  jtag(p, s) {
    const ID = 0x4BA00477, N = { TLR: ['RTI', 'TLR'], RTI: ['RTI', 'SelDR'], SelDR: ['CapDR', 'SelIR'], CapDR: ['ShDR', 'Ex1DR'], ShDR: ['ShDR', 'Ex1DR'],
      Ex1DR: ['PauseDR', 'UpdDR'], PauseDR: ['PauseDR', 'Ex2DR'], Ex2DR: ['ShDR', 'UpdDR'], UpdDR: ['RTI', 'SelDR'], SelIR: ['CapIR', 'TLR'], CapIR: ['ShIR', 'Ex1IR'],
      ShIR: ['ShIR', 'Ex1IR'], Ex1IR: ['PauseIR', 'UpdIR'], PauseIR: ['PauseIR', 'Ex2IR'], Ex2IR: ['ShIR', 'UpdIR'], UpdIR: ['RTI', 'SelDR'] };
    const m = { st: 'TLR', c: 0, dr: 0, tdo: 1, path: [] };
    const w = { drive() { const e = []; e[s.pins.tdo] = m.tdo; return e; }, quiet: () => true, observe(t, v) {
      const c = bit(v, s.pins.tck);
      if (t === 0) m.c = c;
      if (c && !m.c) {
        if (m.st === 'CapDR') m.dr = ID >>> 0;
        if (m.st === 'ShDR') m.dr = ((m.dr >>> 1) | (bit(v, s.pins.tdi) << 31)) >>> 0;
        m.st = N[m.st][bit(v, s.pins.tms)]; m.path.push(m.st);
      }
      if (!c && m.c) m.tdo = m.st === 'ShDR' ? m.dr & 1 : 1;
      m.c = c; } };
    const r = run(p, w, [1, 1], 4000);
    const exp = [0, 0].flatMap(() => [ID & 255, (ID >>> 8) & 255, (ID >>> 16) & 255, ID >>> 24]);
    return { err: want(r.rx, exp, 'IDCODE bytes') || (m.st !== 'RTI' ? `TAP ends in ${m.st}, want RTI` : null) || (m.path.includes('TLR') ? null : 'never reset the TAP'), note: 'IDCODE 0x4BA00477 read twice' };
  },
  // ---------- I2S: 16-bit stereo, sampled on rising BCLK. Philips: MSB one clock after WS changes; left-justified: with it ----------
  i2s(p, s) {
    const words = [0x1234, 0xFEDC, 0x8001, 0x7FFE, 0x0000, 0xFFFF], host = words.flatMap(x => [x >> 8, x & 255]);
    const r = run(p, M.quietWorld(), host, 2000);
    const b = M.clocked(r, { clk: s.pins.bclk, data: s.pins.sd }, 'rise'), ws = M.clocked(r, { clk: s.pins.bclk, data: s.pins.ws }, 'rise');
    const got = [], chans = [], d = s.format === 'philips' ? 1 : 0;
    for (let k = 1; k < ws.length; k++) if (ws[k].b !== ws[k - 1].b && k + d + 16 <= b.length) { got.push(M.fromBits(b.slice(k + d, k + d + 16).map(x => x.b), 'msb')); chans.push(ws[k].b ? 'R' : 'L'); }
    return { err: want(got.slice(0, words.length), words, 'words') || (chans.slice(0, words.length).join('') === 'LRLRLR' ? null : `channels ${chans.join('')}`), note: `${words.length / 2} stereo frames` };
  },
  // ---------- HD44780 character LCD, 4-bit bus: nibbles latched on the falling edge of E ----------
  hd44780(p, s) {
    const text = [72, 101, 108, 108, 111, 33], us = M.usPerTick(p), m = { e: 0, nib: [], at: [] };
    const w = { drive: () => [], quiet: () => true, observe(t, v) {
      const e = bit(v, s.pins.e);
      if (!e && m.e) m.nib.push({ t, n: (bit(v, s.pins.d7) << 3) | (bit(v, s.pins.d6) << 2) | (bit(v, s.pins.d5) << 1) | bit(v, s.pins.d4), rs: bit(v, s.pins.rs) });
      m.e = e; } };
    const r = run(p, w, text, 4000);
    const bytes = [];
    for (let i = 0; i + 1 < m.nib.length; i += 2) bytes.push({ b: (m.nib[i].n << 4) | m.nib[i + 1].n, rs: m.nib[i].rs & m.nib[i + 1].rs, t: m.nib[i + 1].t });
    const gaps = bytes.slice(1).map((x, i) => (x.t - bytes[i].t) * us), eHigh = runs(levels(r, s.pins.e)).filter(x => x.v === 1).map(x => x.n * us);
    return { err: want(bytes.map(x => x.b), text, 'characters') || (bytes.every(x => x.rs) ? null : 'RS not 1 (data)') || (Math.min(...gaps) < 37 ? `only ${Math.min(...gaps)} us between characters, need 37` : null) ||
      (Math.min(...eHigh) < 0.45 ? 'E pulse shorter than 450 ns' : null), note: `"Hello!", ${Math.min(...gaps).toFixed(0)} us apart` };
  },
  // ---------- motion ----------
  // Hobby servo: pulse 1000 + 4 * host byte us, about every 20 ms.
  servo(p, s) {
    const pos = [0, 255, 128, 64], us = M.usPerTick(p);
    const r = run(p, M.quietWorld(), pos, Math.ceil((pos.length + 1) * 21000 / us)), hi = runs(levels(r, s.pin)).filter(x => x.v === 1);
    const got = hi.map(x => Math.round(x.n * us)), per = hi.slice(1).map((x, i) => (x.t - hi[i].t) * us);
    return { err: want(got.slice(0, 4), pos.map(b => 1000 + 4 * b), 'pulse widths (us)') || (per.slice(0, 3).some(x => x < 18000 || x > 22000) ? `frame ${per.map(x => x.toFixed(0))} us, want 18000-22000` : null), note: 'pulses 1000-2020 us, 20 ms frames' };
  },
  // Stepper driver (DRV8825-style): host [direction, steps - 1]; DIR set up 1 us before STEP rises; STEP high and low at least 1.9 us.
  stepper(p, s) {
    const moves = [[0, 4], [1, 9], [1, 0], [0, 2]], us = M.usPerTick(p);
    const r = run(p, M.quietWorld(), moves.flat(), 20000), st = levels(r, s.pins.step), dr = levels(r, s.pins.dir), got = [];
    for (let t = 2; t < st.length; t++) if (!st[t - 1] && st[t]) { if (dr[t - 1] !== dr[t] || dr[t - 2] !== dr[t]) return { err: 'DIR changes within 1 us of a step' }; got.push(dr[t]); }
    const w = runs(st).filter(x => x.t > 0).map(x => x.n * us);
    const exp = moves.flatMap(([d, n]) => Array(n + 1).fill(d));
    return { err: want(got, exp, 'steps (direction of each)') || (Math.min(...w) < 1.9 ? 'STEP pulse or gap under 1.9 us' : null), note: `${got.length} steps` };
  },
  // Quadrature encoder output: host [direction, cycles - 1]; A leads B forward. Count with a decoder.
  quad_tx(p, s) {
    const moves = [[0, 2], [1, 0], [1, 4], [0, 0]];
    const r = run(p, M.quietWorld(), moves.flat(), 6000), a = levels(r, s.pins.a), b = levels(r, s.pins.b);
    const seq = [0, 1, 3, 2], counts = [];
    let pos = 0;
    for (let t = 4; t < a.length; t++) {   // from tick 4: before the program sets A and B they float high
      const p0 = seq.indexOf(a[t - 1] | (b[t - 1] << 1)), p1 = seq.indexOf(a[t] | (b[t] << 1));
      if (p0 === p1) continue;
      const d = (p1 - p0 + 4) % 4;
      if (d === 2) return { err: 'A and B changed together' };
      pos += d === 1 ? 1 : -1; counts.push(pos);
    }
    const exp = moves.reduce((acc, [d, n]) => acc + (d ? -1 : 1) * 4 * (n + 1), 0);
    return { err: pos === exp ? null : `ended at ${pos}, want ${exp}`, note: `${counts.length} edges, net ${pos}` };
  },
  // Quadrature input, x1: one push per rising edge of A: 0 forward (B low), 1 backward (B high).
  quad_rx(p, s) {
    const steps = [1, 1, 1, 1, 1, 1, -1, -1, -1, 1, 1, -1, -1, -1, -1, -1, -1, -1, 1, 1], seq = [0, 1, 3, 2], ev = [];
    let pos = 0, t = 20;
    for (const d of steps) { pos += d; ev.push({ t, s: seq[((pos % 4) + 4) % 4] }); t += s.gap; }
    const at = u => { let x = 0; for (const e of ev) { if (e.t <= u) x = e.s; else break; } return x; };
    const w = { drive(u) { const e = []; const v = at(u); e[s.pins.a] = v & 1; e[s.pins.b] = v >> 1; return e; }, observe() {}, quiet: u => u > t };
    const r = run(p, w, [], t + 50), exp = [];
    pos = 0; for (const d of steps) { const before = seq[((pos % 4) + 4) % 4]; pos += d; const after = seq[((pos % 4) + 4) % 4]; if (!(before & 1) && (after & 1)) exp.push(after >> 1); }
    return { err: want(r.rx, exp, 'directions'), note: `${exp.length} rising edges of A, ${s.gap} ticks apart` };
  },
  // DHT22 temperature/humidity sensor: host byte = one reading; chip pulls low >= 1 ms, sensor answers 40 bits.
  dht(p, s) {
    const data = [[0x02, 0x8C, 0x01, 0x5F, 0xEE], [0x01, 0xF4, 0x80, 0x65, 0xDA]], us = M.usPerTick(p);
    const m = { last: 1, fall: -1, k: 0, sched: [] };
    const lowAt = u => m.sched.some(([a, b]) => u >= a && u < b);
    const w = { drive(u) { const e = []; if (lowAt(u)) e[s.pin] = 'low'; return e; }, quiet: () => true, observe(t, v) {
      const l = bit(v, s.pin);
      if (m.last && !l && !lowAt(t)) m.fall = t;
      if (!m.last && l && m.fall >= 0 && (t - m.fall) * us >= 800 && m.k < data.length) {
        let u = t + 30 / us; const seg = [[u, u + 80 / us]]; u += 160 / us;
        for (const b of data[m.k++].flatMap(x => M.bitsOf(x, 8, 'msb'))) { seg.push([u, u + 50 / us]); u += (50 + (b ? 70 : 26)) / us; }
        seg.push([u, u + 50 / us]); m.sched = seg.map(([a, b]) => [Math.round(a), Math.round(b)]); m.fall = -1;
      }
      m.last = l; } };
    const r = run(p, w, [1, 1], Math.ceil(2 * 8000 / us));
    return { err: want(r.rx, data.flat(), 'host got'), note: `${data.length} readings` };
  },
  // ---------- translators: one protocol in, another out, no host ----------
  // spec.src builds the device that feeds the chip; spec.dst reads what comes out. Pass = every byte
  // in arrives out, in order, with nothing sent to or taken from the host.
  xlate(p, s) {
    const src = SOURCES[s.src.kind](p, s.src), dst = DESTS[s.dst.kind](p, s.dst);
    const world = M.both(...[src.world, dst.world].filter(Boolean));
    const r = run(p, world, [], src.ticks + (s.extra || 2000));
    const got = dst.read(r), exp = src.expect;
    const e = want(got.slice(0, exp.length), exp, `${s.src.kind} in -> ${s.dst.kind} out`) || (r.rx.length ? 'pushed to the host' : null) || (conflict(r) ? 'drive conflict' : null) || (dst.rules ? dst.rules(r) : null);
    return { err: e, note: `${exp.length} bytes, ${s.src.kind} -> ${s.dst.kind}` };
  },
};

// Sources for translators: { world, expect (bytes that must come out), ticks }
const SOURCES = {
  uart(p, s) { const bytes = s.bytes || V, u = M.uartLevels(bytes, s.fmt, 60, s.gap ?? 2); return { world: M.driver(s.pin, u.f, u.end), expect: bytes, ticks: u.end }; },
  // groups of bytes with long gaps between groups (e.g. 3 bytes per LED)
  uart_groups(p, s) {
    const fs = [], exp = []; let t = 60;
    for (const g of s.groups) { const u = M.uartLevels(g, s.fmt, t, 0); fs.push(u); exp.push(...g); t = u.end + s.groupGap; }
    return { world: M.driver(s.pin, u => { for (const x of fs) if (u < x.end) return x.f(u); return 1; }, t), expect: exp, ticks: t };
  },
  spi_ctl(p, s) { const bytes = V.slice(0, 8), c = M.spiController(s.pins, 0, 'msb', bytes.map(b => [b]), s.half, 40, s.gap); return { world: c, expect: bytes, ticks: c.model.end }; },
  nec(p, s) {
    const frames = [[0x00, 0xFF, 0x45, 0xBA], [0x04, 0xFB, 0x08, 0xF7], [0x80, 0x7F, 0x13, 0xEC]], us = M.usPerTick(p), seg = [];
    let t = 3000 / us;
    const mark = d => { seg.push([t, t + d / us]); t += d / us; };
    for (const f of frames) { mark(9000); t += 4500 / us; for (const b of f.flatMap(x => M.bitsOf(x, 8, 'lsb'))) { mark(562.5); t += (b ? 1687.5 : 562.5) / us; } mark(562.5); t += 40000 / us; }
    return { world: M.driver(s.pin, u => seg.some(([a, b]) => u >= a && u < b) ? 0 : 1, t), expect: frames.map(f => f[2]), ticks: Math.ceil(t) };
  },
  ps2(p, s) {
    const us = M.usPerTick(p), H = 40 / us, ev = [], bytes = [0x1C, 0x32, 0x21, 0xF0, 0x1C, 0x5A];
    let t = 100 / us;
    for (const b of bytes) { for (const k of [0, ...M.bitsOf(b, 8, 'lsb'), M.parityBit(b, 'odd'), 1]) { ev.push({ t, clk: 1, d: k }); ev.push({ t: t + H, clk: 0, d: k }); t += 2 * H; } t += 1000 / us; }
    const at = u => { let e = { clk: 1, d: 1 }; for (const x of ev) { if (x.t <= u) e = x; else break; } return e; };
    return { world: { drive(u) { const x = at(u), e = []; e[s.pins.clk] = x.clk; e[s.pins.dat] = x.d; return e; }, observe() {}, quiet: u => u > t }, expect: bytes, ticks: Math.ceil(t) };
  },
  wiegand(p, s) {
    const frames = [0x2468ACF, 0x3FFFFFE], us = M.usPerTick(p), seg = [];
    let t = 200 / us;
    for (const f of frames) { for (let k = 25; k >= 0; k--) { seg.push([t, t + 50 / us, (f >> k) & 1]); t += 2000 / us; } t += 30000 / us; }
    const lineAt = (u, b) => seg.some(([a, e, v]) => v === b && u >= a && u < e) ? 0 : 1;
    return { world: { drive(u) { const e = []; e[s.pins.d0] = lineAt(u, 0); e[s.pins.d1] = lineAt(u, 1); return e; }, observe() {}, quiet: u => u > t },
      expect: frames.flatMap(f => [f >> 24, (f >> 16) & 255, (f >> 8) & 255, f & 255]), ticks: Math.ceil(t) };
  },
  quad(p, s) {
    const steps = [1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1, -1, 1, 1, 1, 1], seq = [0, 1, 3, 2], ev = [], exp = [];
    let pos = 0, t = 40;
    for (const d of steps) { const before = seq[((pos % 4) + 4) % 4]; pos += d; const after = seq[((pos % 4) + 4) % 4]; ev.push({ t, v: after }); if (!(before & 1) && (after & 1)) exp.push(after >> 1 ? 0x2D : 0x2B); t += s.gap; }
    const at = u => { let x = 0; for (const e of ev) { if (e.t <= u) x = e.v; else break; } return x; };
    return { world: { drive(u) { const e = [], v = at(u); e[s.pins.a] = v & 1; e[s.pins.b] = v >> 1; return e; }, observe() {}, quiet: u => u > t }, expect: exp, ticks: t };
  },
  line(p, s) {
    const half = s.T / 2, frames = []; let t = 40;
    for (const b of V) { frames.push({ t, h: M.lineHalves(s.code, [...s.start, ...M.bitsOf(b, 8, 'lsb')], s.idle) }); t += frames[frames.length - 1].h.length * half + s.gap; }
    const f = u => { for (const fr of frames) { const i = Math.floor((u - fr.t) / half); if (u >= fr.t && i < fr.h.length) return fr.h[i]; } return s.idle; };
    return { world: M.driver(s.pin, f, t), expect: V, ticks: t };
  },
  hc165(p, s) {
    const inputs = V, m = { k: 0, sr: 0xFF, c: 0, pl: 1 };
    return { world: { drive() { const e = []; e[s.pins.qh] = (m.sr >> 7) & 1; return e; }, quiet: () => true, observe(t, v) {
      const c = bit(v, s.pins.clk), pl = bit(v, s.pins.pl); if (t === 0) { m.c = c; m.pl = pl; }
      if (!pl && m.pl) m.sr = inputs[m.k++ % inputs.length]; else if (pl && c && !m.c) m.sr = (m.sr << 1) & 255;
      m.c = c; m.pl = pl; } }, expect: inputs, ticks: inputs.length * 260 };
  },
  i2c_sensor(p, s) {
    const data = [0x19, 0x1A, 0x1B, 0x80, 0x7F, 0x00], tg = M.i2cTarget(s.pins, s.addr, data, 0);
    return { world: tg, expect: data, ticks: 25000 };
  },
  flash(p, s) {
    const mem = i => (i * 7 + 3) & 255, dev = M.spiDevice(s.pins, 0, 'msb', (rx, k) => rx[0] === 0x03 && k >= 4 ? mem(((rx[1] << 16) | (rx[2] << 8) | rx[3]) + k - 4) : 0xFF);
    return { world: dev, expect: Array.from({ length: 16 }, (_, i) => mem(i)), ticks: 4000 };
  },
  onewire(p, s) {
    const rom = [0x28, 0xFF, 0x4C, 0x55, 0x91, 0x16, 0x04, 0x9E];
    return { world: M.oneWireDevice(s.pin, rom, M.usPerTick(p)), expect: [...rom, ...rom], ticks: Math.ceil(16000 / M.usPerTick(p)) };
  },
};
// Destinations for translators: { world (optional), read(run) -> bytes, rules(run) -> error or null }
const DESTS = {
  uart(p, s) { return { read: r => { const f = M.decodeUart(levels(r, s.pin), s.fmt); return f.every(x => x.startOk && x.stopOk) ? f.map(x => x.data) : ['bad frame']; } }; },
  rs485(p, s) { return { read: r => { const f = M.decodeUart(levels(r, s.pins.a), s.fmt), q = levels(r, s.pins.b), a = levels(r, s.pins.a), de = levels(r, s.pins.de);
    return f.every(x => de[x.t] === 1 && a.every((v, t) => !(r.trace[t].oe >> s.pins.b & 1) || q[t] !== v)) ? f.map(x => x.data) : ['pair or enable wrong']; } }; },
  spi_dev(p, s) { const d = M.spiDevice(s.pins, s.mode || 0, 'msb', () => 0); return { world: d, read: () => d.model.sessions.flatMap(x => x.rx), rules: () => d.model.badIdle ? 'clock not idle at select' : null }; },
  i2c_target(p, s) { const t = M.i2cTarget(s.pins, s.addr, [0], 0); return { world: t, read: () => t.model.written, rules: r => i2cTiming(r, p, s) }; },
  ws2812(p, s) { return { read: r => M.decodePwmBits(levels(r, s.pin), 0.6 / M.usPerTick(p), 50 / M.usPerTick(p)).flatMap(f => M.bytesOf(f.map(x => x.b), 'msb')),
    rules: r => { const fr = M.decodePwmBits(levels(r, s.pin), 0.6 / M.usPerTick(p), 50 / M.usPerTick(p)); return fr.every(f => f.length === 24) ? null : `LED frames of ${fr.map(f => f.length)} bits, want 24`; } }; },
  hc595(p, s) {
    const m = { sr: 0, c: 0, l: 0, out: [] };
    return { world: { drive: () => [], quiet: () => true, observe(t, v) { const c = bit(v, s.pins.srclk), l = bit(v, s.pins.rclk); if (t === 0) { m.c = c; m.l = l; }
      if (c && !m.c) m.sr = ((m.sr << 1) | bit(v, s.pins.ser)) & 255; if (l && !m.l) m.out.push(m.sr); m.c = c; m.l = l; } }, read: () => m.out };
  },
  line(p, s) { return { read: r => { const lv = levels(r, s.pin), out = []; let t = 1;
    while (t < lv.length) { while (t < lv.length && !(lv[t] !== s.idle && lv.slice(Math.max(0, t - 2 * s.T), t).every(v => v === s.idle))) t++; if (t >= lv.length) break;
      const n = s.start.length + 8, bits = M.lineCodes[s.code](M.cells(lv, t, s.T, n), s.idle); if (!bits) { out.push('bad'); break; } out.push(M.fromBits(bits.slice(s.start.length), 'lsb')); t += n * s.T; }
    return out; } }; },
};

// Broken copies of a program: one word changed each. The check must catch them, or it proves nothing.
// Changes: one more tick of delay, a set to the other level, a wait for the other level, lsb <-> msb,
// a jump to the next slot, the other side-set value.
function mutants(p) {
  const out = [];
  p.words.forEach((w, i) => {
    const op = w >> 13, a = w & 255, d = p.side ? (w >> 8) & 15 : (w >> 8) & 31, max = p.side ? 15 : 31;
    const timedWait = op === 1 && (a >> 4) & 1;
    if (op !== 7 && !timedWait && d < max) out.push([i, w + 0x100]);
    if (op === 2 && ((a >> 3) & 3) < 2) out.push([i, w ^ 0x08]);
    if (op === 1) out.push([i, w ^ 0x08]);   // wait for the other level
    if ((op === 3 || op === 4) ) out.push([i, w ^ 0x08]);
    if (op === 0 && (a & 63) !== (i + 1) % 64) out.push([i, (w & ~63) | ((i + 1) % 64)]);
    if (p.side && op !== 7) out.push([i, w ^ 0x1000]);
  });
  return out;
}
const QUICK = process.argv.includes('--quick'), SHOW = process.argv.includes('--survivors');

module.exports = { CHECKS };
if (require.main !== module) return;
let fail = 0;
const filter = process.argv.slice(2).find(a => !a.startsWith('--')) || '';
const files = fs.readdirSync(DIR).filter(f => f.endsWith('.asm') && f.includes(filter)).sort();
const rows = [];
for (const f of files) {
  const name = f.slice(0, -4), src = fs.readFileSync(path.join(DIR, f), 'utf8');
  const m = src.match(/^; check: (.*)$/m);
  let res;
  try {
    if (!m) throw 'no "; check:" line';
    const spec = JSON.parse(m[1]);
    const p = E.assemble(src);
    if (p.errors.length) throw 'assembler: ' + p.errors.join('; ');
    if (!CHECKS[spec.kind]) throw 'unknown check kind ' + spec.kind;
    res = CHECKS[spec.kind](p, spec);
    res.slots = p.count; res.div = p.div;
    if (!res.err && !QUICK) {
      const ms = mutants(p);
      let killed = 0;
      for (const [i, w] of ms) {
        const q = Object.assign({}, p, { words: p.words.map((x, j) => j === i ? w : x) });
        let r2; try { r2 = CHECKS[spec.kind](q, spec); } catch (e) { r2 = { err: 'crash' }; }
        const isDelay = w - p.words[i] === 0x100;
        if (isDelay) { res.dTot = (res.dTot || 0) + 1; if (r2.err) res.dK = (res.dK || 0) + 1; } else { res.lTot = (res.lTot || 0) + 1; if (r2.err) res.lK = (res.lK || 0) + 1; }
        if (r2.err) killed++; else if (SHOW) console.log(`      survives: slot ${i} ${E.disasm(p.words[i])} -> ${E.disasm(w)}`);
      }
      res.mut = `${killed}/${ms.length}`;
      res.mutPct = ms.length ? killed / ms.length : 1;
    }
  } catch (e) { res = { err: String(e && e.stack || e) }; }
  if (res.err) fail++;
  rows.push(res);
  res.name = name;
  console.log(`${res.err ? 'FAIL' : 'pass'}  ${name.padEnd(26)} ${String(res.slots ?? '-').padStart(2)} slots  div ${String(res.div ?? '-').padStart(5)}  caught ${(res.mut || '-').padStart(7)}  ${res.err || res.note || ''}`);
}
const ms = rows.filter(r => r.mut);
const tot = ms.reduce((a, r) => a + +r.mut.split('/')[1], 0), k = ms.reduce((a, r) => a + +r.mut.split('/')[0], 0);
const sum = f => rows.reduce((a, r) => a + (r[f] || 0), 0);
console.log(`\n${files.length - fail} of ${files.length} programs pass; broken copies caught: ${k} of ${tot}`);
console.log(`  logic changes (other level, other bit order, wrong jump, other side-set value): caught ${sum('lK')} of ${sum('lTot')}`);
console.log(`  one more tick of delay (often still within the protocol's tolerance): caught ${sum('dK')} of ${sum('dTot')}`);
if (process.argv.includes('--md')) {
  console.log('\n| Program | Slots | .div | Broken copies caught | Result |\n| --- | --- | --- | --- | --- |');
  for (const r of rows) console.log(`| \`${r.name}\` | ${r.slots ?? '-'} | ${r.div ?? '-'} | ${r.mut || '-'} | ${r.err ? 'FAIL: ' + r.err : 'pass'} |`);
}
process.exit(fail ? 1 : 0);
