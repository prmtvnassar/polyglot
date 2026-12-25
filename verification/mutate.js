// Mutation testing, automatic: makes one small edit to the engine at a time and checks that something
// notices. test/verilog.test.js has 62 hand-picked broken copies; this makes every edit of a few simple
// kinds, so nobody chooses which bugs get tried.
//
// Each mutant goes through, in order, until one catches it:
//   1. lockstep   test/verilog.test.js: the firmware programs and random programs against the simulator
//   2. simcheck   simcheck.js: the saved cases in regressions/ and different random programs, with live rules
//   3. rules      the formal proof of formal/engine_props.vh (and isa_spec.v) on the mutant
// A mutant nobody catches is a survivor. Each survivor is either harmless (the edit does not change what
// the engine does: give the reason in waivers.md) or a hole in the checks (add a test or a rule).
//
// Usage: node verification/mutate.js [--max N] [--seed S] [--jobs J] [--out file.json] [--list] [--only <id>] [--proofs-only]
// --proofs-only skips steps 1 and 2: how many bugs do the formal proofs catch with no simulation at all?
// Needs iverilog; the rules step needs sby (OSS CAD Suite) on the PATH and is skipped without it.
'use strict';
const fs = require('fs'), path = require('path'), os = require('os'), { execFile, spawnSync } = require('child_process');
const ROOT = path.join(__dirname, '..'), CORE = path.join(ROOT, 'src', 'polyglot_core.v'), FORMAL = path.join(__dirname, 'formal');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i < 0 ? d : process.argv[i + 1]; };
const PROOFS = process.argv.includes('--proofs-only'), ONLY = arg('only', ''), MAX = +arg('max', 0), SEED = +arg('seed', 1), JOBS = +arg('jobs', Math.max(1, Math.min(os.cpus().length - 2, Math.floor(os.freemem() / 1.2e9)))), OUT = arg('out', '');
const PROOF_SECS = 60;    // the real engine proves in about 3 s
const WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'mutate-'));
const src = fs.readFileSync(CORE, 'utf8').replace(/\r/g, ''), lines = src.split('\n');

// ---------- the edits ----------
// [name, pattern, replacement]. Applied to code only (comments are cut off first), one match at a time.
const KINDS = [
  ['and-to-or', /&&/g, () => '||'], ['or-to-and', /\|\|/g, () => '&&'],
  ['eq-to-ne', /==/g, () => '!='], ['ne-to-eq', /!=/g, () => '=='],
  ['drop-not', /!(?=[\w(])/g, () => ''], ['drop-invert', /~(?=[\w(])/g, () => ''],
  ['plus-to-minus', / \+ /g, () => ' - '], ['minus-to-plus', / - /g, () => ' + '],
  ['xor-to-or', / \^ /g, () => ' | '],
  ['bit-up', /\[(\d)\](?!\s*;)/g, m => `[${+m[1] + 1}]`], ['bit-down', /\[([1-9])\](?!\s*;)/g, m => `[${+m[1] - 1}]`],
  ['const-up', /(\d+)'d(\d+)/g, m => `${m[1]}'d${(+m[2] + 1) % 2 ** Math.min(+m[1], 30)}`],
  ['const-down', /(\d+)'d([1-9]\d*)/g, m => `${m[1]}'d${+m[2] - 1}`],
  ['flip-1', /1'b1/g, () => "1'b0"], ['flip-0', /1'b0/g, () => "1'b1"],
  ['swap-branches', /\? (\w+(?:\[[\d:]+\])?) : (\w+(?:\[[\d:]+\])?)(?=[;),])/g, m => `? ${m[2]} : ${m[1]}`],
];
const mutants = [];
lines.forEach((line, i) => {
  if (/^\s*(module|input|output|\)|endmodule|`|reg |integer )/.test(line) || /^\s*\/\//.test(line)) return;   // declarations, not logic
  if (/^\s*for \(/.test(line)) return;   // a loop header is not hardware, and `i = i - 1` never ends: yosys eats all memory
  const cut = line.indexOf('//'), code = cut < 0 ? line : line.slice(0, cut), rest = cut < 0 ? '' : line.slice(cut);
  for (const [kind, re, to] of KINDS) {
    re.lastIndex = 0; let m;
    while ((m = re.exec(code))) {
      const edited = code.slice(0, m.index) + to(m) + code.slice(m.index + m[0].length);
      if (edited !== code) mutants.push({ id: `L${i + 1}:${m.index + 1}:${kind}`, line: i + 1, kind, was: code.trim(), now: edited.trim(), text: lines.slice(0, i).concat(edited + rest, lines.slice(i + 1)).join('\n') });
      if (m[0].length === 0) re.lastIndex++;
    }
  }
});
if (process.argv.includes('--list')) { mutants.forEach(m => console.log(m.id.padEnd(28), m.was, ' =>', m.now)); process.exit(0); }

// A repeatable sample when --max is given; --only <id> tries one mutant (to check that a new test kills it).
let pickd = ONLY ? mutants.filter(m => m.id === ONLY) : mutants;
if (MAX && MAX < mutants.length) {
  let a = SEED >>> 0; const r = () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  pickd = mutants.map(m => [r(), m]).sort((x, y) => x[0] - y[0]).slice(0, MAX).map(x => x[1]).sort((x, y) => x.line - y.line);
}

// ---------- the checks ----------
const haveSby = spawnSync('sby', ['--help'], { stdio: 'ignore' }).status === 0;
const useSpec = fs.existsSync(path.join(FORMAL, 'isa_spec.v'));
const sh = (cmd, args, opts) => new Promise(res => execFile(cmd, args, Object.assign({ maxBuffer: 1 << 26 }, opts), (err, so, se) => res({ code: err ? (err.code || 1) : 0, out: String(so) + String(se) })));
// A mutant can make a tool eat all memory, so the tools that read it get at most 2.5 GB and then fail.
const capped = (cmd, args, opts) => sh('bash', ['-c', 'ulimit -v 2500000; exec "$@"', 'capped', cmd, ...args], opts);
async function judge(m, k) {
  const dir = path.join(WORK, 'm' + k); fs.mkdirSync(dir);
  const file = path.join(dir, 'core.v'); fs.writeFileSync(file, m.text);
  if ((await capped('iverilog', ['-g2012', '-o', path.join(dir, 'c.vvp'), path.join(ROOT, 'test', 'testbenches', 'tb_lockstep.v'), file])).code) return 'does not compile';
  if (!PROOFS) {
  const ls = await sh('node', [path.join(ROOT, 'test', 'verilog.test.js'), '150', '1'], { env: Object.assign({}, process.env, { ENGINE_V: file }) });
  if (ls.code) return 'lockstep';
  const sc = await sh('node', [path.join(__dirname, 'simcheck.js'), '--core', file, '--random', '200', '--no-protocols']);
  if (sc.code) return 'simcheck';
  }
  if (haveSby) {
    const body = m.text.split('\n'); let e = body.length - 1; while (!/^endmodule/.test(body[e])) e--;
    body.splice(e, 0, '`include "engine_props.vh"'); fs.writeFileSync(path.join(dir, 'checked_core.v'), body.join('\n'));
    fs.copyFileSync(path.join(FORMAL, 'engine_props.vh'), path.join(dir, 'engine_props.vh'));
    if (useSpec) fs.copyFileSync(path.join(FORMAL, 'isa_spec.v'), path.join(dir, 'isa_spec.v'));
    fs.writeFileSync(path.join(dir, 'm.sby'), `[options]\nmode prove\ndepth 6\ntimeout ${PROOF_SECS}\n[engines]\nsmtbmc yices\n[script]\nread_verilog -formal -sv -DFORMAL ${useSpec ? '-DF_SPEC' : ''} checked_core.v ${useSpec ? 'isa_spec.v' : ''}\nprep -top polyglot_core\n[files]\nchecked_core.v\nengine_props.vh\n${useSpec ? 'isa_spec.v\n' : ''}`);
    const f = await capped('sby', ['-f', 'm.sby'], { cwd: dir });
    const rule = (f.out.match(/Assert failed in polyglot_core: (\w+)/) || [])[1];
    // sby exits 2 when a rule fails, 4 when the proof no longer goes through. Anything else is a tool error, not a catch.
    if (f.code === 8) return 'SURVIVED (proof ran out of time)';
    if (f.code === 2 || f.code === 4) return 'rules: ' + (rule || 'proof not found');
    if (f.code) throw new Error('sby broke on mutant ' + m.id + ':\n' + f.out.slice(-1500));
  }
  return 'SURVIVED';
}

if (PROOFS && !haveSby) { console.error('--proofs-only needs sby'); process.exit(2); }
(async () => {
  // Control: the unmodified engine must come through the same judge clean, or every catch below means nothing.
  const control = await judge({ id: 'control', text: src }, 'control');
  if (control !== 'SURVIVED') throw new Error('the unmodified engine was "caught" by ' + control);
  const results = new Array(pickd.length); let next = 0;
  await Promise.all(Array.from({ length: JOBS }, async () => { while (next < pickd.length) { const k = next++; results[k] = await judge(pickd[k], k); } }));
  const tally = { lockstep: 0, simcheck: 0, rules: 0, survived: 0, stillborn: 0 }, survivors = [];
  pickd.forEach((m, k) => {
    const r = results[k];
    if (r === 'does not compile') tally.stillborn++;
    else if (r === 'lockstep') tally.lockstep++;
    else if (r === 'simcheck') tally.simcheck++;
    else if (r.startsWith('rules')) tally.rules++;
    else { tally.survived++; survivors.push({ id: m.id, line: m.line, was: m.was, now: m.now, why: r }); }
  });
  const tried = pickd.length - tally.stillborn;
  const result = { possible: mutants.length, tried, caughtByLockstep: tally.lockstep, caughtBySimcheck: tally.simcheck, caughtByRules: tally.rules, byRule: pickd.reduce((o, m, k) => { if (results[k].startsWith('rules')) { const r = results[k].slice(7); o[r] = (o[r] || 0) + 1; } return o; }, {}), survivors, rulesStep: haveSby, spec: useSpec };
  if (OUT) fs.writeFileSync(OUT, JSON.stringify(result, null, 1));
  fs.rmSync(WORK, { recursive: true, force: true });
  console.log(`mutants     ${tried} tried of ${mutants.length} possible: ${tally.lockstep} caught by lockstep, ${tally.simcheck} more by simcheck, ${tally.rules} more by the rules${haveSby ? '' : ' (rules step skipped: no sby)'}, ${survivors.length} survived`);
  survivors.forEach(s => console.log(`  ${s.why} ${s.id.padEnd(26)} ${s.was}  =>  ${s.now}`));
})();
