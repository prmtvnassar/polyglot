// Independent protocol models for verification/run.js.
// Written from the protocol rules, never from the programs: encoders that drive pins like a real
// device would, and decoders that read the wire. Times are in ticks unless a name ends in Us.
'use strict';
const E = require('../tools/engine.js');
const bit = (v, p) => (v >> p) & 1;

// ---------- running ----------
// How late the program sees a pin. Two flip-flops clean each pin, so a change shows up 3 clocks later at the earliest
// tick: ceil(3 / div) ticks if it came right after a tick, up to E.chipLat(div) if it came later in the tick.
// PIN_LAT=early runs the first case; verify.sh runs both. A program must work at both (findings.md F-14).
const pinLat = div => process.env.PIN_LAT === 'early' ? Math.ceil(3 / Math.max(1, div)) : E.chipLat(div);
const run = (p, world, host, ticks) => E.simulate(p, world, host || [], ticks, { lat: pinLat(p.div) });
const levels = (r, pin) => r.trace.map(x => bit(x.bus, pin));
const conflict = r => r.trace.some(x => x.who.includes('conflict'));
const usPerTick = p => p.div / 60;
// Runs of equal level: [{ v, t, n }]
function runs(lv) {
  const out = [];
  for (let t = 0; t < lv.length; t++) {
    if (out.length && out[out.length - 1].v === lv[t]) out[out.length - 1].n++;
    else out.push({ v: lv[t], t, n: 1 });
  }
  return out;
}
const quietWorld = () => ({ drive: () => [], observe() {}, quiet: () => true });
// Several worlds on one bus: drives merge, every one observes.
function both(...ws) {
  return {
    drive(t) { const e = []; for (const w of ws) w.drive(t).forEach((v, i) => { if (v !== undefined) e[i] = v; }); return e; },
    observe(t, v) { for (const w of ws) w.observe(t, v); },
    quiet: t => ws.every(w => w.quiet(t)),
  };
}
// A world that drives a pin from a function of the tick (input stimulus).
const driver = (pin, f, quietAfter) => ({ drive(t) { const e = []; const v = f(t); if (v !== undefined) e[pin] = v; return e; }, observe() {}, quiet: t => t > quietAfter });

// ---------- bits ----------
const bitsOf = (byte, n, order) => Array.from({ length: n }, (_, k) => order === 'msb' ? (byte >> (n - 1 - k)) & 1 : (byte >> k) & 1);
const fromBits = (bs, order) => bs.reduce((a, b, k) => order === 'msb' ? (a << 1) | b : a | (b << k), 0);
const ones = v => { let c = 0; while (v) { c += v & 1; v >>= 1; } return c; };
const parityBit = (v, kind) => ({ even: ones(v) & 1, odd: (ones(v) & 1) ^ 1, mark: 1, space: 0 })[kind];

// ---------- UART ----------
// fmt: { bits, parity: none|even|odd|mark|space, stop, order, inv, T (ticks per bit) }
function decodeUart(lv, fmt, from) {
  const T = fmt.T, n = fmt.bits, par = fmt.parity && fmt.parity !== 'none', idle = fmt.inv ? 0 : 1;
  const L = t => fmt.inv ? lv[t] ^ 1 : lv[t];
  const frames = [];
  let t = (from || 0) + 1;
  while (t < lv.length) {
    if (L(t - 1) === 1 && L(t) === 0) {
      const at = k => Math.floor(t + (k + 0.5) * T);
      const total = 1 + n + (par ? 1 : 0) + fmt.stop;
      if (at(total - 1) >= lv.length) break;
      const bs = Array.from({ length: total }, (_, k) => L(at(k)));
      const data = fromBits(bs.slice(1, 1 + n), fmt.order || 'lsb');
      const pb = par ? bs[1 + n] : null;
      // every edge inside the frame must fall on the bit grid: worst distance in ticks
      let dev = 0;
      for (let u = t + 1; u < Math.floor(t + (total - 1) * T + T / 2); u++)
        if (lv[u] !== lv[u - 1]) { const k = Math.round((u - t) / T); dev = Math.max(dev, Math.abs(u - t - k * T)); }
      frames.push({ t, data, startOk: bs[0] === 0, stopOk: bs.slice(total - fmt.stop).every(b => b === 1),
        parityOk: !par || fmt.parity === 'any' || pb === parityBit(data, fmt.parity), pb, dev });
      t = at(total - 1) + 1;
      while (t < lv.length && L(t) === 0) t++;   // a stop bit sampled early: wait for idle
    } else t++;
  }
  void idle;
  return frames;
}
// Level of a UART line carrying bytes, starting at tick `start`, `gap` idle ticks between frames.
function uartLevels(bytes, fmt, start, gap) {
  const n = fmt.bits, par = fmt.parity && fmt.parity !== 'none';
  const cells = [];
  for (const b of bytes) {
    cells.push(0, ...bitsOf(b, n, fmt.order || 'lsb'));
    if (par) cells.push(fmt.parityOf ? fmt.parityOf(b) : parityBit(b & ((1 << n) - 1), fmt.parity));
    for (let s = 0; s < fmt.stop; s++) cells.push(1);
    for (let g = 0; g < (gap || 0); g++) cells.push(1);   // gap in whole bits
  }
  const end = start + cells.length * fmt.T;
  const f = t => { if (t < start || t >= end) return fmt.inv ? 0 : 1; const v = cells[Math.floor((t - start) / fmt.T)]; return fmt.inv ? v ^ 1 : v; };
  return { f, end };
}
const uartSource = (pin, bytes, fmt, start, gap) => { const u = uartLevels(bytes, fmt, start, gap); return driver(pin, u.f, u.end); };

// ---------- SPI ----------
// A device with clock polarity/phase: mode 0-3, bit order, frame bytes per select.
// respond(rx, k): byte to send as the k-th byte of this select, given bytes received so far.
function spiDevice(pins, mode, order, respond) {
  // CPHA 0: sample on the leading edge (idle -> active), show the next bit on the trailing edge.
  // CPHA 1: show a bit on the leading edge, sample on the trailing edge.
  const cpol = mode >> 1, cpha = mode & 1;
  const m = { cs: 1, sck: cpol, sel: false, inBits: [], k: 0, total: 0, outByte: 0, outIdx: 0, cur: 1, rx: [], sessions: [], s: null, badIdle: 0 };
  const show = () => { m.cur = bitsOf(m.outByte, 8, order)[m.outIdx]; };
  const nextByte = () => { m.outByte = respond(m.rx, m.k, m.total); m.outIdx = 0; };   // total: bytes received before this one, all selects
  return {
    model: m,
    drive() { const e = []; if (m.sel && pins.miso !== undefined) e[pins.miso] = m.cur; return e; },
    observe(t, v) {
      const cs = pins.cs === undefined ? 0 : bit(v, pins.cs), sck = bit(v, pins.sck);
      if (t === 0) { m.cs = cs; m.sck = sck; }   // pins float until the program drives them: no edge at reset
      if (m.cs === 1 && cs === 0) {
        m.sel = true; m.rx = []; m.k = 0; m.inBits = []; nextByte(); if (!cpha) show(); else m.cur = 1;
        if (sck !== cpol) m.badIdle++;
        m.s = { t, rx: m.rx }; m.sessions.push(m.s);
      }
      if (m.sel && cs === 0 && sck !== m.sck) {
        const leading = m.sck === cpol;
        if (leading !== !!cpha) {   // sampling edge
          m.inBits.push(bit(v, pins.mosi));
          if (m.inBits.length === 8) { m.rx.push(fromBits(m.inBits, order)); m.inBits = []; m.k++; m.total++; }
          if (!cpha) { m.outIdx++; }
        } else {                    // shifting edge
          if (cpha) { if (m.outIdx === 8) nextByte(); show(); m.outIdx++; }
          else { if (m.outIdx === 8) nextByte(); show(); }
        }
      }
      if (m.cs === 0 && cs === 1) { m.sel = false; if (m.s) { m.s.partial = m.inBits.length; if (sck !== cpol) m.badIdle++; } }
      m.cs = cs; m.sck = sck;
    },
    quiet: () => !m.sel,
  };
}
// Plain SPI controller on the bus, the chip being the target. Sends bytes per select, captures MISO.
function spiController(pins, mode, order, sessions, halfTicks, start, gap) {
  const cpol = mode >> 1, cpha = mode & 1, ev = [];
  let t = start;
  for (const s of sessions) {
    ev.push({ t, cs: 0, sck: cpol }); t += 2 * halfTicks;
    for (const byte of s) {
      for (const b of bitsOf(byte, 8, order)) {
        // CPHA 0: data before the leading edge; CPHA 1: data at the leading edge, sampled on the trailing one
        ev.push({ t, cs: 0, sck: cpha ? cpol ^ 1 : cpol, mosi: b }); t += halfTicks;
        ev.push({ t, cs: 0, sck: cpha ? cpol : cpol ^ 1, mosi: b, sample: true }); t += halfTicks;
      }
      t += 2 * halfTicks;
    }
    ev.push({ t, cs: 1, sck: cpol }); t += gap || 4 * halfTicks;
  }
  const end = t, m = { miso: [], bitsIn: [], end };
  const at = tt => { let e = { cs: 1, sck: cpol, mosi: 1 }; for (const x of ev) { if (x.t <= tt) e = x; else break; } return e; };
  return {
    model: m,
    drive(tt) { const x = at(tt), e = []; e[pins.cs] = x.cs; e[pins.sck] = x.sck; if (pins.mosi !== undefined) e[pins.mosi] = x.mosi ?? 1; return e; },
    observe(tt, v) {
      // controller samples MISO at the sampling edge
      const x = at(tt);
      if (x.sample && x.t === tt) { m.bitsIn.push(bit(v, pins.miso)); if (m.bitsIn.length === 8) { m.miso.push(fromBits(m.bitsIn, order)); m.bitsIn = []; } }
    },
    quiet: tt => tt > end,
  };
}

// ---------- pulse codes ----------
// High pulses and the gaps after them, in ticks.
function pulses(lv, from) {
  const rs = runs(lv).filter(r => r.t >= (from || 0));
  const out = [];
  for (let i = 0; i < rs.length; i++) if (rs[i].v === 1 && i > 0) out.push({ t: rs[i].t, hi: rs[i].n, lo: rs[i + 1] ? rs[i + 1].n : Infinity });
  return out;
}

// WS2812-style: bit = high width; frames split by a low of at least resetTicks.
function decodePwmBits(lv, oneMin, resetTicks) {
  const frames = [[]];
  for (const p of pulses(lv)) {
    frames[frames.length - 1].push({ b: p.hi >= oneMin ? 1 : 0, hi: p.hi, lo: p.lo });
    if (p.lo >= resetTicks && p.lo !== Infinity) frames.push([]);
  }
  return frames.filter(f => f.length);
}

// Cells of a line code: the levels at 1/4 and 3/4 of each cell, from the first tick t0.
const cells = (lv, t0, T, n) => Array.from({ length: n }, (_, k) => [lv[Math.floor(t0 + (k + 0.25) * T)], lv[Math.floor(t0 + (k + 0.75) * T)]]);
const firstChange = (lv, from) => { for (let t = (from || 0) + 1; t < lv.length; t++) if (lv[t] !== lv[t - 1]) return t; return -1; };
// Level codes: each returns the data bits from cells, or null if a rule is broken.
const lineCodes = {
  // IEEE 802.3: 0 = high then low, 1 = low then high
  manchester_ieee: (cs) => cs.every(c => c[0] !== c[1]) ? cs.map(c => c[1]) : null,
  manchester_thomas: (cs) => cs.every(c => c[0] !== c[1]) ? cs.map(c => c[0]) : null,
  // a change at the start of the cell = 0; always a change in the middle
  diff_manchester: (cs, idle) => { let prev = idle; const out = []; for (const c of cs) { if (c[0] === c[1]) return null; out.push(c[0] === prev ? 1 : 0); prev = c[1]; } return out; },
  // biphase mark: a change at every cell start; 1 = also a change in the middle
  biphase_mark: (cs, idle) => { let prev = idle; const out = []; for (const c of cs) { if (c[0] === prev) return null; out.push(c[0] !== c[1] ? 1 : 0); prev = c[1]; } return out; },
  // NRZI (USB): 0 = change, 1 = no change; one level per cell
  nrzi: (cs, idle) => { let prev = idle; const out = []; for (const c of cs) { if (c[0] !== c[1]) return null; out.push(c[0] === prev ? 1 : 0); prev = c[0]; } return out; },
  nrz: (cs) => cs.every(c => c[0] === c[1]) ? cs.map(c => c[0]) : null,
  // return to zero: 1 = high in the first half, low in the second; 0 = low throughout
  rz: (cs) => cs.every(c => c[1] === 0) ? cs.map(c => c[0]) : null,
  // MFM: a pulse (high level) in the middle for 1; at the cell start for a 0 after a 0. Here as levels
  // of a pulse line: first half high = clock pulse, second half high = data pulse.
  mfm: (cs) => { let prev = 0; const out = []; for (const c of cs) { const d = c[1], clk = c[0]; if (d && clk) return null; if (!d && clk !== (prev === 0 ? 1 : 0)) return null; out.push(d); prev = d; } return out; },
  // FM (single density): a clock pulse in every first half, data pulse in the second half for 1
  fm: (cs) => cs.every(c => c[0] === 1) ? cs.map(c => c[1]) : null,
};
// Inverse, for driving a line into a receiver: bits -> half-cell levels.
function lineHalves(code, bits, idle) {
  const out = []; let prev = idle;
  for (const b of bits) {
    let h;
    if (code === 'manchester_ieee') h = b ? [0, 1] : [1, 0];
    else if (code === 'manchester_thomas') h = b ? [1, 0] : [0, 1];
    else if (code === 'nrzi') { const l = b ? prev : prev ^ 1; h = [l, l]; }
    else if (code === 'nrz') h = [b, b];
    else if (code === 'biphase_mark') { const a = prev ^ 1; h = [a, b ? a ^ 1 : a]; }
    else throw new Error('no encoder for ' + code);
    out.push(...h); prev = h[1];
  }
  return out;
}

// ---------- I2C (the target model lives in tools/engine.js, written from the I2C rules) ----------
const i2cTarget = E.i2cTarget, i2cRules = E.i2cRules;

// Data on a clock line: sample `data` on each rising (or falling) edge of `clk` while `en` (if given) is at level enLevel.
function clocked(r, pins, edge, enLevel) {
  const c = levels(r, pins.clk), d = levels(r, pins.data), en = pins.en === undefined ? null : levels(r, pins.en);
  const out = [];
  for (let t = 1; t < c.length; t++) {
    const rise = !c[t - 1] && c[t], fall = c[t - 1] && !c[t];
    if ((edge === 'rise' ? rise : fall) && (en === null || en[t] === enLevel)) out.push({ t, b: d[t] });
  }
  return out;
}
// Group bits into frames separated by `en` changes (chip select, latch) or long gaps.
function framesByEnable(r, pins, edge, enLevel) {
  const bitsAll = clocked(r, pins, edge, enLevel), en = levels(r, pins.en), out = [];
  let cur = null;
  for (let t = 1; t < en.length; t++) {
    if (en[t - 1] !== enLevel && en[t] === enLevel) { cur = { start: t, bits: [] }; out.push(cur); }
    if (en[t - 1] === enLevel && en[t] !== enLevel && cur) { cur.end = t; cur = null; }
  }
  for (const b of bitsAll) { const f = out.find(f => f.start <= b.t && (f.end === undefined || b.t < f.end)); if (f) f.bits.push(b.b); }
  return out;
}
const bytesOf = (bs, order) => { const out = []; for (let i = 0; i + 8 <= bs.length; i += 8) out.push(fromBits(bs.slice(i, i + 8), order)); return out; };

// ---------- 1-Wire device (DS18B20-like), times in ticks of 1 us ----------
// Presence after reset; records written bytes (LSB first); answers Read ROM (0x33) with `rom`.
function oneWireDevice(pin, rom, us) {
  const m = { last: 1, fallAt: -1, holdUntil: -1, presenceFrom: -1, presenceTo: -1, bits: [], bytes: [], resets: 0, sendBits: [], reads: 0, readBack: [] };
  const U = x => Math.round(x / us);   // us -> ticks
  return {
    model: m,
    drive(t) { const e = []; if ((t >= m.presenceFrom && t < m.presenceTo) || t < m.holdUntil) e[pin] = 'low'; return e; },
    observe(t, v) {
      const l = bit(v, pin);
      if (m.last === 1 && l === 0 && !(t >= m.presenceFrom && t < m.presenceTo)) {
        m.fallAt = t; m.sampleAt = t + U(30);
        if (m.sendBits.length) { const b = m.sendBits.shift(); m.sending = b; if (!b) m.holdUntil = t + U(30); m.reads++; } else m.sending = null;
      }
      if (m.last === 0 && l === 1 && m.fallAt >= 0) {
        const low = t - m.fallAt;
        if (low >= U(480) - 1) { m.resets++; m.presenceFrom = t + U(30); m.presenceTo = t + U(150); m.bits = []; m.mode = 'cmd'; m.sendBits = []; }
        m.fallAt = -1;
      }
      if (t === m.sampleAt && m.sending === null) {
        // a write slot: low past 30 us = 0
        m.bits.push(l);
        if (m.bits.length === 8) {
          const b = fromBits(m.bits, 'lsb'); m.bits = []; m.bytes.push(b);
          if (m.mode === 'cmd' && b === 0x33) for (const r of rom) m.sendBits.push(...bitsOf(r, 8, 'lsb'));
          m.mode = 'data';
        }
      }
      m.last = l;
    },
    quiet: t => t > m.presenceTo && t > m.holdUntil && !m.sendBits.length,
  };
}

// ---------- two-wire, no address (TM1637): bytes between START and STOP, ACK after every byte ----------
function twoWireTarget(pins, order) {
  const m = { c: 1, d: 1, on: false, bits: [], ack: false, low: false, frames: [], cur: null };
  return {
    model: m,
    drive() { const e = []; if (m.low) e[pins.dio] = 'low'; return e; },
    observe(t, v) {
      const c = bit(v, pins.clk), d = bit(v, pins.dio);
      if (t === 0) { m.c = c; m.d = d; }
      if (m.c && c && m.d !== d) {
        if (!d) { m.on = true; m.bits = []; m.cur = []; m.frames.push(m.cur); } else { m.on = false; m.low = false; }
      } else if (m.on && !m.c && c && !m.ack) m.bits.push(d);
      else if (m.on && m.c && !c) {
        if (m.ack) { m.ack = false; m.low = false; }
        else if (m.bits.length === 8) { m.cur.push(fromBits(m.bits, order)); m.bits = []; m.ack = true; m.low = true; }
      }
      m.c = c; m.d = d;
    },
    quiet: () => !m.on,
  };
}

// ---------- I2C controller on the bus (the chip being a target): writes [address byte, data...] per transfer ----------
function i2cController(pins, txns, H, start) {
  const ev = [];   // { t, scl, sda, sample }
  let t = start;
  const at = (scl, sda, sample) => { ev.push({ t, scl, sda, sample }); };
  for (const bytes of txns) {
    at(1, 1); t += 2 * H; at(1, 0); t += H; at(0, 0); t += H / 2;          // START
    for (const b of bytes) {
      for (const k of bitsOf(b, 8, 'msb')) { at(0, k); t += H / 2; at(1, k); t += H; at(0, k); t += H / 2; }
      at(0, 1); t += H / 2; at(1, 1, 'ack'); t += H; at(0, 1); t += H / 2;   // ACK clock, SDA released
    }
    at(0, 0); t += H / 2; at(1, 0); t += H; at(1, 1); t += 3 * H;         // STOP
  }
  const end = t, m = { acks: [], end };
  let i = 0;
  return {
    model: m,
    drive(tt) { while (i + 1 < ev.length && ev[i + 1].t <= tt) i++; const x = tt >= ev[0].t ? ev[i] : { scl: 1, sda: 1 }, e = []; if (!x.scl) e[pins.scl] = 'low'; if (!x.sda) e[pins.sda] = 'low'; return e; },
    observe(tt, v) { const x = ev[i]; if (x && x.sample && tt === x.t + Math.floor(H / 2)) m.acks.push(bit(v, pins.sda) ? 'N' : 'A'); },
    quiet: tt => tt > end,
  };
}

// ---------- checksums, from the standards (bit by bit, no tables) ----------
// USB CRC5 over the 11 token bits, lowest first: x^5 + x^2 + 1, start all ones, sent inverted.
function crc5usb(value11) { let c = 0x1F; for (let i = 0; i < 11; i++) { const b = ((value11 >> i) & 1) ^ (c & 1); c >>= 1; if (b) c ^= 0x14; } return (~c) & 0x1F; }
// USB CRC16 over data bytes: x^16 + x^15 + x^2 + 1 (reflected 0xA001), start 0xFFFF, sent inverted, low byte first.
function crc16usb(bytes) { let c = 0xFFFF; for (const x of bytes) { c ^= x; for (let k = 0; k < 8; k++) c = c & 1 ? (c >>> 1) ^ 0xA001 : c >>> 1; } return (~c) & 0xFFFF; }
// Ethernet CRC-32 (reflected 0xEDB88320), start 0xFFFFFFFF, inverted, low byte first.
function crc32(bytes) { let c = 0xFFFFFFFF; for (const x of bytes) { c ^= x; for (let k = 0; k < 8; k++) c = c & 1 ? (c >>> 1) ^ 0xEDB88320 : c >>> 1; } return (~c) >>> 0; }
// CAN CRC-15: x^15 + x^14 + x^10 + x^8 + x^7 + x^4 + x^3 + 1 (0x4599) over the bits SOF..data, highest first.
function crc15can(bits) { let c = 0; for (const b of bits) { const n = b ^ ((c >> 14) & 1); c = (c << 1) & 0x7FFF; if (n) c ^= 0x4599; } return c; }

// ---------- USB low speed ----------
// Bits of a packet (SYNC 0x80 then the bytes), lowest bit first, with a 0 after every six 1s.
function usbStuffedBits(bytes) {
  const out = []; let ones = 0;
  for (const by of [0x80, ...bytes]) for (let k = 0; k < 8; k++) { const b = (by >> k) & 1; out.push(b); ones = b ? ones + 1 : 0; if (ones === 6) { out.push(0); ones = 0; } }
  return out;
}
// NRZI levels (1 = K: D+ high), starting from idle J: a 0 changes the level, a 1 keeps it.
function usbLevels(bits) { const out = []; let l = 0; for (const b of bits) { if (!b) l ^= 1; out.push(l); } return out; }
// Read a low-speed packet off D+ / D-: from the first change away from idle J, sample bit centres,
// undo NRZI and stuffing, stop at an end-of-packet (SE0 for 2 bits, then J). Returns null on any rule broken.
function usbDecode(dp, dm, from, T) {
  let t0 = -1;
  for (let t = Math.max(1, from); t < dp.length; t++) if (dp[t] === 1 && dm[t] === 0 && dp[t - 1] === 0 && dm[t - 1] === 1) { t0 = t; break; }
  if (t0 < 0) return null;
  const bits = []; let prev = 0, ones = 0, k = 0;
  for (;; k++) {
    const s = Math.floor(t0 + (k + 0.5) * T); if (s + 2 * T >= dp.length) return null;
    if (dp[s] === 0 && dm[s] === 0) {
      const s2 = Math.floor(t0 + (k + 1.5) * T), s3 = Math.floor(t0 + (k + 2.5) * T);
      if (!(dp[s2] === 0 && dm[s2] === 0 && dp[s3] === 0 && dm[s3] === 1)) return { err: 'end of packet is not SE0 for 2 bits then J' };
      if (bits.length % 8) return { err: `${bits.length} bits, not whole bytes` };
      const bytes = []; for (let i = 0; i < bits.length; i += 8) bytes.push(fromBits(bits.slice(i, i + 8), 'lsb'));
      return { bytes, start: t0, end: Math.floor(t0 + (k + 3) * T) };
    }
    if (dp[s] === dm[s]) return { err: 'D+ and D- equal in the middle of a bit' };
    const l = dp[s], b = l === prev ? 1 : 0; prev = l;
    if (ones === 6) { if (b) return { err: 'missing stuffed bit' }; ones = 0; continue; }
    bits.push(b); ones = b ? ones + 1 : 0;
  }
}

// ---------- CAN ----------
// A data frame's bits (standard 11-bit ID), stuffed from SOF to the end of the CRC, then the fixed tail
// (CRC delimiter, ACK slot sent recessive, ACK delimiter, 7 EOF, 3 intermission).
function canFrame(id, data) {
  const raw = [0, ...Array.from({ length: 11 }, (_, i) => (id >> (10 - i)) & 1), 0, 0, 0, ...Array.from({ length: 4 }, (_, i) => (data.length >> (3 - i)) & 1), ...data.flatMap(b => bitsOf(b, 8, 'msb'))];
  const crc = crc15can(raw), body = [...raw, ...Array.from({ length: 15 }, (_, i) => (crc >> (14 - i)) & 1)];
  const st = []; let run = 0, last = -1;
  for (const b of body) { st.push(b); run = b === last ? run + 1 : 1; last = b; if (run === 5) { st.push(b ^ 1); last = b ^ 1; run = 1; } }
  return { stuffed: st, ackIndex: st.length + 1, bits: [...st, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1] };
}
// CAN bus: wired AND of the chip's TX (seen one tick late, like a transceiver), another node and an
// acknowledging receiver. The receiver decodes the bus (hard sync on SOF, resync on every falling
// edge, sample at 60%), drives the ACK slot after a good CRC, and records each frame.
function canBus(pins, T, other) {
  const m = { tx: 1, bus: 1, frames: [], o: null, ack: [-1, -1], rx: null, lastBus: 1 };
  const otherBit = t => { if (!m.o || m.o.lost) return 1; const i = Math.floor((t - m.o.t0) / T); return i >= 0 && i < other.bits.length ? other.bits[i] : 1; };
  const level = t => m.tx & otherBit(t) & (t >= m.ack[0] && t < m.ack[1] ? 0 : 1);
  const rxStart = t => ({ t0: t, bits: [], raw: [], run: 0, last: -1, done: false });
  return {
    model: m,
    drive(t) { const e = []; e[pins.rx] = level(t); return e; },
    observe(t, v) {
      const bus = level(t);
      if (other && !m.o && m.lastBus === 1 && bus === 0) m.o = { t0: t, lost: false };
      if (m.o && !m.o.lost) { const i = Math.floor((t - m.o.t0) / T), ph = (t - m.o.t0) % T; if (i < other.bits.length && ph === Math.floor(0.6 * T) && other.bits[i] === 1 && bus === 0 && i !== other.ackIndex) m.o.lost = i; }
      // receiver
      if (!m.rx && m.lastBus === 1 && bus === 0) m.rx = rxStart(t);
      const r = m.rx;
      if (r && !r.done) {
        if (m.lastBus === 1 && bus === 0 && t > r.t0) r.t0 = t - Math.round((t - r.t0) / T) * T;   // resync
        if ((t - r.t0) % T === Math.floor(0.6 * T)) {
          r.raw.push(bus);
          if (r.run === 5) { r.run = 1; r.last = bus; }                                           // stuffed bit: drop
          else { r.bits.push(bus); r.run = bus === r.last ? r.run + 1 : 1; r.last = bus; }
          const b = r.bits;
          if (b.length >= 19) {
            const dlc = fromBits(b.slice(15, 19), 'msb'), n = 19 + 8 * Math.min(dlc, 8) + 15;
            if (b.length === n) {
              const id = fromBits(b.slice(1, 12), 'msb'), data = []; for (let i = 0; i < Math.min(dlc, 8); i++) data.push(fromBits(b.slice(19 + 8 * i, 27 + 8 * i), 'msb'));
              const crcOk = crc15can(b.slice(0, 19 + 8 * data.length)) === fromBits(b.slice(n - 15), 'msb');
              m.frames.push({ id, data, crcOk, wireBits: r.raw.length });
              const nb = r.t0 + r.raw.length * T;               // CRC delimiter, then the ACK slot
              if (crcOk) m.ack = [nb + T, nb + 2 * T];
              r.done = true; r.endAt = nb + 12 * T;
            }
          }
        }
      }
      if (r && r.done && t > r.endAt) m.rx = null;
      if (bit(v, pins.tx) !== undefined) m.tx = bit(v, pins.tx);
      m.lastBus = bus;
    },
    quiet: () => !m.rx,
  };
}

module.exports = { crc5usb, crc16usb, crc32, crc15can, usbStuffedBits, usbLevels, usbDecode, canFrame, canBus, E, bit, run, levels, runs, conflict, usPerTick, both, driver, quietWorld, bitsOf, fromBits, ones, parityBit,
  decodeUart, uartLevels, uartSource, spiDevice, spiController, pulses, decodePwmBits, cells, firstChange, lineCodes, lineHalves,
  i2cTarget, i2cRules, twoWireTarget, i2cController, clocked, framesByEnable, bytesOf, oneWireDevice };
