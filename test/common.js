// Shared helpers for the tests: load programs from firmware/ and say which Verilog is under test.
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
// What is under test:
//   ENGINE_V   Verilog file(s), space separated       (default src/polyglot_core.v)
const FIRMWARE = path.join(ROOT, 'firmware');
const SRC_CORE = path.join(ROOT, 'src', 'polyglot_core.v');
const CORE = process.env.ENGINE_V ? process.env.ENGINE_V.trim().split(/\s+/).map(f => path.resolve(f)) : [SRC_CORE];
const E = require(path.join(ROOT, 'tools', 'engine.js'));
const bit = (bus, p) => (bus >> p) & 1;

function source(name) { return fs.readFileSync(path.join(FIRMWARE, name + '.asm'), 'utf8'); }
function assemble(src, what) {
  const p = E.assemble(src);
  if (!p.count) throw new Error((what || 'program') + ' is empty: nothing to test yet (looked in ' + FIRMWARE + ')');
  if (p.errors.length) throw new Error((what || 'program') + ': ' + p.errors.join('; '));
  return p;
}

// Small repeatable random number generator, so a failing case can be re-run from its seed.
function rng(seed) {
  let a = seed >>> 0;
  return () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}

module.exports = { E, ROOT, FIRMWARE, CORE, SRC_CORE, bit, source, assemble, rng };
