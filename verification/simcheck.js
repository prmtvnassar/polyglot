// Second lockstep, with the rules switched on and coverage measured.
//
// test/verilog.test.js already compares the Verilog with the simulator on Icarus. This does the same
// comparison again, on its own stimulus, with three additions:
//   1. the rules in formal/engine_props.vh (and formal/isa_spec.v, if present) run as live assertions
//   2. functional coverage: which instruction forms the stimulus really exercised (the bins below)
//   3. with --sim verilator: a second, unrelated Verilog simulator, and line coverage of the Verilog
// Stimulus: saved failing cases (regressions/), every program in firmware/, the 100 protocol programs,
// and random programs.
//
// Usage: node verification/simcheck.js [--sim icarus|verilator] [--random N] [--seed S] [--out file.json]
//        [--core file.v] [--no-protocols] [--no-spec] [--show N]
//        node verification/simcheck.js --case file.json [--trace]     one case, in the regressions/ format
// A case file: { "why": "...", "words": ["4008", ...], "div": 1, "ticks": 300, "tx": [65], "pins": [[tick, pin, level], ...] }
// with level 0, 1, "low" (pulled low) or null (let go again). Slots not listed hold 0000.
// Needs iverilog, or verilator for --sim verilator. Exits 1 on a mismatch or a broken rule.
'use strict';
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync, spawnSync } = require('child_process');
const ROOT = path.join(__dirname, '..'), E = require(path.join(ROOT, 'tools', 'engine.js'));
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i < 0 ? d : process.argv[i + 1]; };
const has = k => process.argv.includes('--' + k);
const SIM = arg('sim', 'icarus'), NRAND = +arg('random', 300), SEED = +arg('seed', 1), OUT = arg('out', '');
const CORE = path.resolve(arg('core', path.join(ROOT, 'src', 'polyglot_core.v')));
const FORMAL = path.join(__dirname, 'formal'), SPEC = path.join(FORMAL, 'isa_spec.v'), useSpec = fs.existsSync(SPEC) && !has('no-spec');
const WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'simcheck-'));
const h = (n, w) => n.toString(16).padStart(w, '0');

// ---------- the engine with the rules included (a scratch copy; src/ is not touched) ----------
function checkedCore() {
  const lines = fs.readFileSync(CORE, 'utf8').replace(/\r/g, '').split('\n');
  let e = lines.length - 1; while (e >= 0 && !/^endmodule/.test(lines[e])) e--;
  if (e < 0) throw new Error('no endmodule in ' + CORE);
  lines.splice(e, 0, '// verilator coverage_off', '`include "engine_props.vh"', '// verilator coverage_on');
  const f = path.join(WORK, 'checked_core.v'); fs.writeFileSync(f, lines.join('\n'));
  return { file: f, firstAdded: e + 1 };   // 1-based line where the added text starts
}
function build() {
  const cc = checkedCore(), tb = path.join(ROOT, 'test', 'testbenches', 'tb_lockstep.v');
  const src = [tb, cc.file].concat(useSpec ? [SPEC] : []), defs = useSpec ? ['-DF_SPEC'] : [];
  if (SIM === 'verilator') {
    const r = spawnSync('verilator', ['--binary', '--timing', '--assert', '--coverage-line', '-Wno-fatal', '-Wno-WIDTH', '-Wno-UNUSED', '-Wno-STMTDLY',
      '-Wno-INFINITELOOP', '-Wno-BLKSEQ', '-Wno-DECLFILENAME', '--top-module', 'tb_lockstep', '-I' + FORMAL, ...defs, '--Mdir', path.join(WORK, 'obj'), '-o', 'simcheck', ...src],
      { encoding: 'utf8' });
    if (r.status !== 0) throw new Error('verilator build failed:\n' + (r.stdout + r.stderr).slice(-3000));
    return { cc, run: (args, i) => spawnSync(path.join(WORK, 'obj', 'simcheck'), args.concat('+verilator+coverage+file+' + path.join(WORK, `cov${i}.dat`)), { cwd: WORK, encoding: 'utf8' }) };
  }
  const vvp = path.join(WORK, 'checked.vvp');
  const r = spawnSync('iverilog', ['-g2012', '-I', FORMAL, ...defs, '-o', vvp, ...src], { encoding: 'utf8' });
  if (r.status !== 0) throw new Error('iverilog build failed:\n' + (r.stdout + r.stderr).slice(-3000));
  return { cc, run: args => spawnSync('vvp', ['-n', vvp, ...args], { cwd: WORK, encoding: 'utf8' }) };
}

// ---------- cases ----------
// A case is a program, a divider, host bytes and what the outside world does to the pins.
// `pins` is a list of [tick, pin, level] changes; level is 0, 1, "low" (pulled low) or null (let go).
function rng(seed) {
  let a = seed >>> 0;
  return () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
const worldFromPins = pins => {
  const lv = new Array(8).fill(undefined); let k = 0;
  return { drive(t) { while (k < pins.length && pins[k][0] <= t) { lv[pins[k][1]] = pins[k][2] === null ? undefined : pins[k][2]; k++; } return lv.slice(); }, observe() {}, quiet: () => false };
};
// Random programs from the encodings docs/isa.md defines. One word in ten ignores the "bits not listed
// must be 0" rule, as test/verilog.test.js does, because the engine must ignore those bits the same way.
function randomCase(seed) {
  const r = rng(seed), pick = n => Math.floor(r() * n), words = [];
  const side = r() < 0.3;                       // three programs in ten switch side-set on in slot 0
  for (let i = 0; i < 64; i++) {
    const op = pick(8), loose = r() < 0.1;
    let d = r() < 0.6 ? pick(4) : r() < 0.5 ? pick(32) : 31, a = pick(256);
    if (!loose) a &= [0xFF, 0x1F, 0x3F, 0xBF, 0x3F, 0xFF, 0x07, 0xFF][op];
    if (op === 2 && ((a >> 3) & 3) === 3) a &= ~0x08;                 // set mode 3 is reserved
    if (op === 6 && ((a >> 1) & 3) === 3) a &= ~0x02;                 // pull target 3 is reserved
    if (op === 3) a &= ~0x40;
    if (op === 0 && r() < 0.5) a = (a & 0xC0) | Math.max(0, Math.min(63, i + pick(9) - 6));   // short loops
    if (op === 7) {
      const sub = [0, 1, 2, 3, 3, 3, 4, 5, 7, 8, 9, 10, 11, 12][pick(14)];
      d = (d & 0x10) | sub;
      if (sub === 3) a = (pick(6) << 4) | pick(4);
      if (sub === 4) a &= 0x08;
      if (sub === 7) a = pick(9);
      if (sub === 10) a &= 0x1F;
    }
    words.push((op << 13) | (d << 8) | a);
  }
  if (side) words[0] = 0xEA10 | (r() < 0.4 ? 8 : 0) | pick(8);
  const pins = [], change = 0.02 + r() * 0.3;
  for (let t = 0; t < 700; t++) for (let p = 0; p < 8; p++) if (r() < change) pins.push([t, p, [null, 'low', 0, 1][pick(4)]]);
  const tx = Array.from({ length: seed % 5 === 0 ? pick(4) : 50 + pick(400) }, () => pick(256));
  return { name: 'random ' + seed, words, pins, tx, ticks: 700, div: [1, 1, 2, 3, 5, 0, 7][seed % 7] };
}
const fromFile = (f, name) => { const c = JSON.parse(fs.readFileSync(f, 'utf8'));
  return { name, words: c.words.map(w => typeof w === 'string' ? parseInt(w, 16) : w), pins: c.pins || [], tx: c.tx || [], ticks: c.ticks || 300, div: c.div === undefined ? 1 : c.div }; };
function allCases() {
  if (arg('case', '')) return [fromFile(arg('case'), 'case ' + path.basename(arg('case')))];   // one case only: for shrinking and for the attacker
  const cases = [];
  const regDir = path.join(__dirname, 'regressions');
  for (const f of fs.existsSync(regDir) ? fs.readdirSync(regDir).filter(f => f.endsWith('.json')).sort() : []) {
    cases.push(fromFile(path.join(regDir, f), 'regression ' + f.replace('.json', '')));
  }
  for (const k of Object.keys(E.V1)) {             // firmware/, with the scenario the simulator page uses
    const p = E.assemble(fs.readFileSync(path.join(ROOT, 'firmware', k + '.asm'), 'utf8').replace(/\r/g, ''));
    const S = E.V1[k], cfg = S.build(Object.fromEntries(S.controls.map(c => [c.id, c.value])), p);
    for (const div of [1, 2, 3, 7, 0]) cases.push({ name: `firmware ${k}`, prog: p, world: cfg.world, tx: cfg.host, ticks: Math.min(cfg.ticks, 6000), div, rebuild: () => S.build(Object.fromEntries(S.controls.map(c => [c.id, c.value])), p).world });
  }
  if (!has('no-protocols')) {                      // the 100 protocol programs, with the inputs their own checks use
    const { CHECKS } = require('./run.js'), DIR = path.join(__dirname, 'protocols'), sim = E.simulate;
    for (const f of fs.readdirSync(DIR).filter(f => f.endsWith('.asm')).sort()) {
      const src = fs.readFileSync(path.join(DIR, f), 'utf8').replace(/\r/g, ''), spec = JSON.parse(src.match(/^; check: (.*)$/m)[1]);
      let rec = null;
      E.simulate = (p, world, host, ticks, opts) => { const r = sim(p, world, host, Math.min(ticks, 20000), opts); if (!rec) rec = { p, host: host.slice(), r }; return r; };
      try { CHECKS[spec.kind](E.assemble(src), spec); } catch (e) { /* pass or fail of the protocol is run.js's job */ }
      E.simulate = sim;
      if (rec) cases.push({ name: 'protocol ' + f.replace('.asm', ''), prog: rec.p, trace: rec.r.trace, tx: rec.host, div: 1 });
    }
  }
  for (let s = SEED; s < SEED + NRAND; s++) cases.push(randomCase(s));
  return cases;
}

// ---------- functional coverage ----------
// One bin per instruction form in docs/isa.md sections 4 and 11, with the outcomes that matter.
const REG = ['osr', 'x', 'y', 'isr', 'pins', 'zero'];
const BINS = [];
const bin = n => BINS.push(n);
['always', 'x.taken', 'x.zero', 'y.taken', 'y.zero', 'b.taken', 'b.not'].forEach(c => bin('jmp.' + c));
[0, 1].forEach(l => ['passed', 'stalled'].forEach(o => bin(`wait.${l}.${o}`)));
['came', 'gave_up', 'limit_1', 'limit_max'].forEach(o => bin('wait.timed.' + o));
['low', 'high', 'z'].forEach(m => ['one', 'both'].forEach(n => bin(`set.${m}.${n}`)));
['lsb', 'msb'].forEach(d => ['plain', 'od', 'pair'].forEach(k => ['once', 'rep'].forEach(n => bin(`out.${d}.${k}.${n}`))));
['od.sends_0', 'od.sends_1', 'empty', 'rep.finishes'].forEach(o => bin('out.' + o));
['lsb', 'msb'].forEach(d => ['plain', 'inv'].forEach(k => ['once', 'rep'].forEach(n => bin(`in.${d}.${k}.${n}`))));
bin('in.rep.finishes'); bin('ld.x'); bin('ld.y');
['osr', 'x', 'y'].forEach(t => ['ready', 'stalled'].forEach(o => bin(`pull.${t}.${o}`)));
bin('push');
['osr', 'x', 'y'].forEach(t => bin(`ctl.mov_${t}_n`));
REG.forEach(s => REG.slice(0, 4).forEach(d => bin(`ctl.mov.${d}<-${s}`)));
['lsb', 'msb'].forEach(d => bin('ctl.out_b.' + d));
[0, 1].forEach(v => bin('ctl.mov_b_par.' + v));
for (let n = 0; n <= 8; n++) bin('ctl.bits.' + n);
['call', 'ret', 'ret_after_call', 'push_b.0', 'push_b.1', 'cmp.equal', 'cmp.differ', 'side.on.driven', 'side.on.od', 'side.off'].forEach(o => bin('ctl.' + o));
['value_0', 'value_1', 'while_stalled', 'on_instruction_pin', 'od.lets_go', 'setup_while_on.to_od', 'setup_while_on.to_driven'].forEach(o => bin('side.' + o));
['0', '1', '31', '15_with_side'].forEach(o => bin('delay.' + o));
bin('pc.wraps');
[0, 1, 2, 3, 5, 7].forEach(d => bin('div.' + d));
const hits = Object.fromEntries(BINS.map(b => [b, 0]));
const hit = b => { if (!(b in hits)) throw new Error('unknown bin ' + b); hits[b]++; };

function cover(mem, trace, div) {
  if ('div.' + div in hits) hit('div.' + div);
  let sen = 0, sod = 0, spin = 0, called = false, prev = { x: 0, y: 0, osr: 0, isr: 0, b: 0, ocnt: 0, icnt: 0, par: 0, oe: 0, nextPc: 0 };
  for (const x of trace) {
    if (x.kind === 'delay' || x.halt) { prev = x; continue; }
    const w = mem[x.pc], op = w >> 13, a = w & 255, sub = (w >> 8) & 15, d = sen ? (w >> 8) & 15 : (w >> 8) & 31, stalled = x.kind === 'stall';
    const dir = (a >> 3) & 1 ? 'msb' : 'lsb';
    if (sen) {
      hit('side.value_' + ((w >> 12) & 1));
      if (stalled) hit('side.while_stalled');
      if ((op === 2 || op === 3) && (a & 7) === spin) hit('side.on_instruction_pin');
      if (sod && (w >> 12) & 1 && (prev.oe >> spin) & 1) hit('side.od.lets_go');
    }
    if (!stalled && op !== 7 && !(op === 1 && (a >> 4) & 1)) {
      if (d === 0) hit('delay.0'); if (d === 1) hit('delay.1');
      if (!sen && d === 31) hit('delay.31'); if (sen && d === 15) hit('delay.15_with_side');
    }
    if (!stalled && x.pc === 63 && x.nextPc === 0 && op !== 0 && op !== 7) hit('pc.wraps');
    switch (op) {
      case 0: { const c = a >> 6;
        hit(c === 0 ? 'jmp.always' : c === 1 ? (prev.x ? 'jmp.x.taken' : 'jmp.x.zero') : c === 2 ? (prev.y ? 'jmp.y.taken' : 'jmp.y.zero') : prev.b ? 'jmp.b.taken' : 'jmp.b.not');
        break; }
      case 1: { const lvl = (a >> 3) & 1;
        if ((a >> 4) & 1) { if (!stalled) { hit(x.b ? 'wait.timed.came' : 'wait.timed.gave_up'); if (d === 0) hit('wait.timed.limit_1'); if (d === (sen ? 15 : 31)) hit('wait.timed.limit_max'); } }
        else hit(`wait.${lvl}.${stalled ? 'stalled' : 'passed'}`);
        break; }
      case 2: { const m = (a >> 3) & 3; if (m < 3) hit(`set.${['low', 'high', 'z'][m]}.${(a >> 5) & 1 ? 'both' : 'one'}`); break; }
      case 3: { const od = (a >> 4) & 1, pair = (a >> 5) & 1, rep = (a >> 7) & 1, obit = (a >> 3) & 1 ? (prev.osr >> 7) & 1 : prev.osr & 1;
        if (!(od && pair)) hit(`out.${dir}.${od ? 'od' : pair ? 'pair' : 'plain'}.${rep ? 'rep' : 'once'}`);
        if (od) hit('out.od.sends_' + obit);
        if (prev.ocnt === 0) hit('out.empty');
        if (rep && x.nextPc !== x.pc && prev.ocnt === 1) hit('out.rep.finishes');
        break; }
      case 4: { const inv = (a >> 4) & 1, rep = (a >> 5) & 1;
        hit(`in.${dir}.${inv ? 'inv' : 'plain'}.${rep ? 'rep' : 'once'}`);
        if (rep && x.nextPc !== x.pc && prev.icnt === 7) hit('in.rep.finishes');
        break; }
      case 5: hit(a >> 7 ? 'ld.y' : 'ld.x'); break;
      case 6: if (a & 1) hit('push'); else if (((a >> 1) & 3) < 3) hit(`pull.${['osr', 'x', 'y'][(a >> 1) & 3]}.${stalled ? 'stalled' : 'ready'}`); break;
      case 7:
        if (sub <= 2) hit(`ctl.mov_${['osr', 'x', 'y'][sub]}_n`);
        else if (sub === 3) { if (((a >> 4) & 7) < 6 && !(a & 0x8C)) hit(`ctl.mov.${REG[a & 3]}<-${REG[(a >> 4) & 7]}`); }
        else if (sub === 4) hit('ctl.out_b.' + dir);
        else if (sub === 5) hit('ctl.mov_b_par.' + prev.par);
        else if (sub === 7) { if ((a & 15) <= 8) hit('ctl.bits.' + (a & 15)); }
        else if (sub === 8) { hit('ctl.call'); called = true; }
        else if (sub === 9) hit('ctl.push_b.' + prev.b);
        else if (sub === 10) { if (sen && (a >> 4) & 1) hit((a >> 3) & 1 ? 'side.setup_while_on.to_od' : 'side.setup_while_on.to_driven');
          hit((a >> 4) & 1 ? ((a >> 3) & 1 ? 'ctl.side.on.od' : 'ctl.side.on.driven') : 'ctl.side.off'); sen = (a >> 4) & 1; sod = (a >> 3) & 1; spin = a & 7; }
        else if (sub === 11) { hit('ctl.ret'); if (called) hit('ctl.ret_after_call'); }
        else if (sub === 12) hit(prev.isr === prev.y ? 'ctl.cmp.equal' : 'ctl.cmp.differ');
        break;
    }
    prev = x;
  }
}

// ---------- run ----------
const sim = build();
let n = 0, ticks = 0; const fails = [], broken = {};
for (const c of allCases()) {
  const prog = c.prog || { words: c.words };
  const trace = c.trace || E.simulate(prog, c.rebuild ? c.rebuild() : c.world || worldFromPins(c.pins), c.tx, c.ticks).trace;
  const mem = new Array(64).fill(0); prog.words.forEach((w, i) => { mem[i] = w; });
  const model = [];
  for (const x of trace) {
    if (x.pulled !== undefined) model.push('pull ' + h(x.pulled, 2));
    if (x.pushed !== undefined) model.push('push ' + h(x.pushed, 2));
    model.push(`${x.t} pc=${x.nextPc} dly=${x.dly} x=${x.x} y=${x.y} osr=${h(x.osr, 2)} isr=${h(x.isr, 2)} b=${x.b} oe=${h(x.oe, 2)} out=${h(x.out, 2)} icnt=${x.icnt} ocnt=${x.ocnt} par=${x.par} rpc=${x.rpc}`);
  }
  cover(mem, trace, c.div);
  if (has('trace')) console.log(model.slice(0, +arg('trace-lines', 60)).join('\n'));   // the simulator's view, for whoever is studying one case
  fs.writeFileSync(path.join(WORK, 'prog.hex'), mem.map(w => h(w, 4)).join('\n') + '\n');
  fs.writeFileSync(path.join(WORK, 'inputs.hex'), trace.map(x => h(x.seen, 2)).join('\n') + '\n');
  fs.writeFileSync(path.join(WORK, 'tx.hex'), (c.tx.length ? c.tx : [0]).map(b => h(b, 2)).join('\n') + '\n');
  const r = sim.run([`+ticks=${trace.length}`, `+ntx=${c.tx.length}`, `+div=${c.div}`], n);
  const rtl = fs.readFileSync(path.join(WORK, 'rtl_trace.txt'), 'utf8').trim().split('\n');
  let diff = null;
  for (let i = 0; i < Math.max(rtl.length, model.length) && !diff; i++) if (rtl[i] !== model[i]) diff = `line ${i}: verilog "${rtl[i]}" model "${model[i]}"`;
  const rules = [...new Set(((r.stdout || '').match(/ASSERT FAIL \w+/g) || []).map(s => s.slice(12)))];
  rules.forEach(k => { broken[k] = (broken[k] || 0) + 1; });
  const why = [...new Set(((r.stdout || '').match(/SPEC DIFF.*/g) || []).map(l => l.replace(/ (\w+) (\w+)\/\2(?= |$)/g, '')))].slice(0, 3);   // keep only the registers that differ
  if (diff || rules.length || r.status !== 0) fails.push({ name: c.name, div: c.div, diff, rules, why, status: r.status, words: mem.map(w => h(w, 4)), pins: c.pins, tx: c.tx, ticks: trace.length });
  n++; ticks += trace.length;
}

// ---------- line coverage of the Verilog (verilator only) ----------
let lines = null;
if (SIM === 'verilator') {
  const dats = fs.readdirSync(WORK).filter(f => /^cov\d+\.dat$/.test(f)).map(f => path.join(WORK, f)), merged = path.join(WORK, 'merged.dat');
  for (let i = 0; i < dats.length; i += 200) {
    const part = dats.slice(i, i + 200).concat(fs.existsSync(merged) ? [merged] : []);
    execFileSync('verilator_coverage', ['--write', merged + '.new', ...part]); fs.renameSync(merged + '.new', merged);
  }
  execFileSync('verilator_coverage', ['--annotate', path.join(WORK, 'ann'), '--annotate-all', '--annotate-min', '1', merged], { stdio: 'pipe' });
  const ann = fs.readFileSync(path.join(WORK, 'ann', 'checked_core.v'), 'utf8').split('\n').slice(0, sim.cc.firstAdded - 1);
  const pts = ann.map((l, i) => ({ line: i + 1, m: l.match(/^([ %~])(\d{6})\s(.*)$/) })).filter(p => p.m);
  lines = { points: pts.length, missed: pts.filter(p => +p.m[2] === 0).map(p => ({ line: p.line, text: p.m[3].trim().slice(0, 110) })) };
}

const missing = BINS.filter(b => !hits[b]);
const result = { sim: SIM, spec: useSpec, cases: n, ticks, mismatches: fails.filter(f => f.diff).length, brokenRules: broken,
  bins: BINS.length, binsHit: BINS.length - missing.length, missingBins: missing, lines, fails: fails.slice(0, 20) };
if (OUT) fs.writeFileSync(OUT, JSON.stringify(result, null, 1));
if (!has("keep")) fs.rmSync(WORK, { recursive: true, force: true }); else console.log("work dir kept: " + WORK);
console.log(`simcheck    ${SIM}${useSpec ? ' + isa_spec' : ''}: ${n} cases, ${ticks} ticks; mismatches ${result.mismatches}; rules broken ${Object.keys(broken).length ? JSON.stringify(broken) : 'none'}`);
console.log(`coverage    ${result.binsHit} of ${BINS.length} instruction forms exercised` + (missing.length ? '; missing: ' + missing.join(', ') : ''));
if (lines) console.log(`lines       ${lines.points - lines.missed.length} of ${lines.points} coverage points in the Verilog reached` + (lines.missed.length ? '; missed lines: ' + lines.missed.map(m => m.line).join(', ') : ''));
for (const f of fails.slice(0, +arg('show', 5))) { console.log(`FAIL ${f.name} div ${f.div}: ${f.diff || ''} ${f.rules.length ? 'rules ' + f.rules.join(',') : ''} ${f.status ? 'exit ' + f.status : ''}`); f.why.forEach(l => console.log('  ' + l)); }
process.exit(fails.length ? 1 : 0);
