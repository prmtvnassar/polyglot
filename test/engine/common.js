// Shared helpers for the engine tests: load programs from firmware/, an I2C target that
// can be read from, and bus-rule checkers. Everything here is written from the protocol
// rules, not from the programs it checks.
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', '..');
// What is under test. By default the known-good reference; set these to test your own work:
//   FIRMWARE   folder of .asm programs            (default firmware/reference)
//   ENGINE_V   Verilog file(s), space separated   (default isa-trial-0/lab/te16_core.v)
//   ENGINE_JS  assembler + software model         (default isa-trial-0/lab/engine.js)
const from = (v, dflt) => v ? path.resolve(v) : path.join(ROOT, dflt);
const REF_CORE = path.join(ROOT, 'isa-trial-0', 'lab', 'te16_core.v');
const FIRMWARE = from(process.env.FIRMWARE, 'firmware/reference');
const MODEL = from(process.env.ENGINE_JS, 'isa-trial-0/lab/engine.js');
const CORE = process.env.ENGINE_V ? process.env.ENGINE_V.trim().split(/\s+/).map(f => path.resolve(f)) : [REF_CORE];
const E = require(MODEL);
const bit = (bus, p) => (bus >> p) & 1;

function source(name) { return fs.readFileSync(path.join(FIRMWARE, name + '.asm'), 'utf8'); }
function assemble(src, what) {
  const p = E.assemble(src);
  if (!p.count) throw new Error((what || 'program') + ' is empty: nothing to test yet (looked in ' + FIRMWARE + ')');
  if (p.errors.length) throw new Error((what || 'program') + ': ' + p.errors.join('; '));
  return p;
}
const load = name => assemble(source(name), name);

// Small repeatable random number generator, so a failing case can be re-run from its seed.
function rng(seed) {
  let a = seed >>> 0;
  return () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}

// I2C target that accepts writes and reads.
//   data: bytes it returns when read (cycles).  stretch: ticks it holds SCL low after every
//   acknowledge clock.  refuse: 'reg' or 'read' makes it not acknowledge that byte.
function i2cTarget(pins, addr7, data, stretch, refuse) {
  const m = { scl: 1, sda: 1, state: 'idle', n: 0, sh: 0, ack: false, sdaLow: false, hold: -1, events: [],
    written: [], sent: [], di: 0, cur: 0, rd: false, matched: false, mack: false };
  const next = () => { m.cur = data[m.di++ % data.length]; m.sent.push(m.cur); m.n = 0; };
  const drv = () => { m.sdaLow = !((m.cur >> (7 - m.n)) & 1); };
  return { model: m,
    drive(t) { const e = []; if (m.sdaLow) e[pins.sda] = 'low'; if (t <= m.hold) e[pins.scl] = 'low'; return e; },
    observe(t, bus) {
      const scl = bit(bus, pins.scl), sda = bit(bus, pins.sda);
      if (m.scl === 1 && scl === 1 && m.sda !== sda) {
        if (sda === 0) { m.state = 'addr'; m.n = 0; m.sh = 0; m.ack = false; m.sdaLow = false; m.events.push('START'); }
        else { m.state = 'idle'; m.sdaLow = false; m.events.push('STOP'); }
      } else if (m.scl === 0 && scl === 1) {
        if (m.state === 'addr' || m.state === 'wdata') { if (!m.ack) { m.sh = ((m.sh << 1) | sda) & 255; m.n++; } }
        else if (m.state === 'rdata' && m.ack) { m.mack = sda === 0; m.events.push(m.mack ? 'ctrlACK' : 'ctrlNACK'); }
      } else if (m.scl === 1 && scl === 0) {
        if (m.state === 'addr' || m.state === 'wdata') {
          if (!m.ack && m.n === 8) {
            m.ack = true; m.n = 0;
            if (m.state === 'addr') {
              m.rd = !!(m.sh & 1);
              m.matched = (m.sh >> 1) === addr7 && !(m.rd && refuse === 'read');
              m.events.push('addr' + (m.sh >> 1).toString(16) + (m.rd ? 'R' : 'W') + (m.matched ? '+ACK' : '+NACK'));
              m.sdaLow = m.matched;
            } else {
              const ok = refuse !== 'reg';
              if (ok) m.written.push(m.sh);
              m.events.push('data' + m.sh.toString(16) + (ok ? '+ACK' : '+NACK'));
              m.sdaLow = ok;
              if (!ok) m.state = 'ignore';
            }
          } else if (m.ack) {
            m.ack = false; m.sdaLow = false;
            if (m.state === 'addr') {
              if (!m.matched) m.state = 'ignore';
              else { if (stretch) m.hold = t + stretch; if (m.rd) { m.state = 'rdata'; next(); drv(); } else m.state = 'wdata'; }
            } else if (stretch) m.hold = t + stretch;
          }
        } else if (m.state === 'rdata') {
          if (!m.ack) { m.n++; if (m.n === 8) { m.ack = true; m.sdaLow = false; m.n = 0; } else drv(); }
          else { m.ack = false; if (stretch) m.hold = t + stretch; if (m.mack) { next(); drv(); } else { m.state = 'ignore'; m.sdaLow = false; } }
        }
      }
      m.scl = scl; m.sda = sda;
    },
    quiet: () => m.state === 'idle' || m.state === 'ignore' };
}

// I2C bus rules measured on the wire, in ticks. Returns the smallest value seen for each.
function i2cRules(trace, pins) {
  const scl = trace.map(r => bit(r.bus, pins.scl)), sda = trace.map(r => bit(r.bus, pins.sda));
  const r = { sclLow: Infinity, sclHigh: Infinity, startHold: Infinity, stopSetup: Infinity, busFree: Infinity,
    dataSetup: Infinity, starts: 0, stops: 0, conflict: trace.some(x => x.who.includes('conflict')) };
  let lastSclRise = -1, lastSclFall = -1, lastSdaChange = -1, lastStop = -1, startAt = -1, active = false;
  for (let t = 1; t < trace.length; t++) {
    const sclRise = !scl[t - 1] && scl[t], sclFall = scl[t - 1] && !scl[t], sdaCh = sda[t - 1] !== sda[t];
    if (sdaCh && scl[t - 1] && scl[t]) {
      if (!sda[t]) { r.starts++; startAt = t; active = true; if (lastStop >= 0) r.busFree = Math.min(r.busFree, t - lastStop); }
      else { r.stops++; lastStop = t; active = false; if (lastSclRise >= 0) r.stopSetup = Math.min(r.stopSetup, t - lastSclRise); }
    }
    if (sclFall) {
      if (startAt >= 0) { r.startHold = Math.min(r.startHold, t - startAt); startAt = -1; }
      else if (active && lastSclRise >= 0) r.sclHigh = Math.min(r.sclHigh, t - lastSclRise);
      lastSclFall = t;
    }
    if (sclRise) {
      if (active && lastSclFall >= 0) r.sclLow = Math.min(r.sclLow, t - lastSclFall);
      if (active && lastSdaChange >= 0) r.dataSetup = Math.min(r.dataSetup, t - lastSdaChange);
      lastSclRise = t;
    }
    if (sdaCh) lastSdaChange = t;
  }
  return r;
}

module.exports = { E, ROOT, FIRMWARE, MODEL, CORE, REF_CORE, bit, source, assemble, load, rng, i2cTarget, i2cRules };
