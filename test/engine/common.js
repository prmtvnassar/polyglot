// Shared helpers for the engine tests: load programs from firmware/, plus the I2C target and
// bus-rule checker from tools/engine.js. Everything here is written from the protocol
// rules, not from the programs it checks.
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', '..');
// What is under test. Programs default to firmware/; the engine defaults to the known-good reference:
//   FIRMWARE   folder of .asm programs            (default firmware)
//   ENGINE_V   Verilog file(s), space separated   (default test/engine/reference/te16_core.v)
//   ENGINE_JS  assembler + software model         (default tools/engine.js)
const from = (v, dflt) => v ? path.resolve(v) : path.join(ROOT, dflt);
const REF_CORE = path.join(__dirname, 'reference', 'te16_core.v');
const FIRMWARE = from(process.env.FIRMWARE, 'firmware');
const MODEL = from(process.env.ENGINE_JS, 'tools/engine.js');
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

// The I2C target (reads and writes) and the I2C bus-rule checker live in tools/engine.js, so the page can use them too.
const { i2cTarget, i2cRules } = E;

module.exports = { E, ROOT, FIRMWARE, MODEL, CORE, REF_CORE, bit, source, assemble, load, rng, i2cTarget, i2cRules };
