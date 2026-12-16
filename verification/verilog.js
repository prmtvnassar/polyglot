// Runs every program in verification/protocols/ on the Verilog engine (src/polyglot_core.v) and on the
// simulator with the same pin inputs, comparing every register after every tick (as test/verilog.test.js
// does for firmware/). The inputs and host bytes are the ones each program's own check uses.
// Usage (needs iverilog): node verification/verilog.js [name-filter]
'use strict';
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync } = require('child_process');
const M = require('./models.js'), { CHECKS } = require('./run.js'), E = M.E;
const ROOT = path.join(__dirname, '..'), DIR = path.join(__dirname, 'protocols'), WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'pv-'));
const h = (n, w) => n.toString(16).padStart(w, '0'), MAXT = 20000;
const vvp = path.join(WORK, 'core.vvp');
execFileSync('iverilog', ['-g2012', '-o', vvp, path.join(ROOT, 'test/testbenches/tb_lockstep.v'), path.join(ROOT, 'src/polyglot_core.v')]);

// Record the first simulation each check runs, capped at MAXT ticks.
let rec = null;
const sim = E.simulate;
E.simulate = (p, world, host, ticks, opts) => { const r = sim(p, world, host, Math.min(ticks, MAXT), opts); if (!rec) rec = { p, host: host.slice(), r }; return r; };

function compare(p, host, r) {
  const mem = new Array(64).fill(0); p.words.forEach((w, i) => { mem[i] = w; });
  const lines = [];
  for (const x of r.trace) {
    if (x.pulled !== undefined) lines.push('pull ' + h(x.pulled, 2));
    if (x.pushed !== undefined) lines.push('push ' + h(x.pushed, 2));
    lines.push(`${x.t} pc=${x.nextPc} dly=${x.dly} x=${x.x} y=${x.y} osr=${h(x.osr, 2)} isr=${h(x.isr, 2)} b=${x.b} oe=${h(x.oe, 2)} out=${h(x.out, 2)} icnt=${x.icnt} ocnt=${x.ocnt} par=${x.par} rpc=${x.rpc}`);
  }
  fs.writeFileSync(path.join(WORK, 'prog.hex'), mem.map(w => h(w, 4)).join('\n') + '\n');
  fs.writeFileSync(path.join(WORK, 'inputs.hex'), r.trace.map(x => h(x.seen, 2)).join('\n') + '\n');
  fs.writeFileSync(path.join(WORK, 'tx.hex'), (host.length ? host : [0]).map(b => h(b, 2)).join('\n') + '\n');
  execFileSync('vvp', ['-n', vvp, `+ticks=${r.trace.length}`, `+ntx=${host.length}`, '+div=1'], { cwd: WORK, stdio: 'ignore' });
  const rtl = fs.readFileSync(path.join(WORK, 'rtl_trace.txt'), 'utf8').trim().split('\n');
  for (let i = 0; i < Math.max(rtl.length, lines.length); i++) if (rtl[i] !== lines[i]) return `line ${i}: verilog "${rtl[i]}" model "${lines[i]}"`;
  return null;
}

let fail = 0, n = 0, ticks = 0;
const filter = process.argv[2] || '';
for (const f of fs.readdirSync(DIR).filter(f => f.endsWith('.asm') && f.includes(filter)).sort()) {
  const src = fs.readFileSync(path.join(DIR, f), 'utf8'), spec = JSON.parse(src.match(/^; check: (.*)$/m)[1]);
  rec = null;
  try { CHECKS[spec.kind](E.assemble(src), spec); } catch (e) { /* the check's verdict is run.js's job */ }
  const d = rec ? compare(rec.p, rec.host, rec.r) : 'no simulation recorded';
  n++; ticks += rec ? rec.r.trace.length : 0;
  if (d) { fail++; console.log(`MISMATCH ${f}: ${d}`); }
}
fs.rmSync(WORK, { recursive: true, force: true });
console.log(`${n - fail} of ${n} programs: Verilog matches the simulator on every register, every tick (${ticks} ticks)`);
process.exit(fail ? 1 : 0);
