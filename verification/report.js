// Turns one run of verification/verify.sh into a verdict, and (with --write) into docs/verification.md.
//
// VERIFIED needs all of these (the gates):
//   1. every stage passed; a skipped stage needs a waiver
//   2. every instruction form in the coverage list was exercised, or has a waiver
//   3. every line coverage point in the Verilog was reached, or has a waiver
//   4. every mutant was caught, or has a waiver saying why the edit is harmless
//   5. no open finding of kind "bug" in findings.md
// Waivers live in waivers.md: one row per hole, with a reason a reader can check.
// Usage: node verification/report.js <run folder> [--write]
'use strict';
const fs = require('fs'), path = require('path');
const dir = process.argv[2], write = process.argv.includes('--write'), V = __dirname, ROOT = path.join(V, '..');
const read = f => fs.existsSync(f) ? fs.readFileSync(f, 'utf8').replace(/\r/g, '') : '';
const json = f => fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, 'utf8')) : null;
// rows of a markdown table, as arrays of cell text
const table = (text, heading) => {
  const t = heading ? (text.split(new RegExp('^#+ ' + heading + '.*$', 'm'))[1] || '').split(/^#+ /m)[0] : text;
  return t.split('\n').filter(l => /^\|/.test(l) && !/^\|\s*-/.test(l)).slice(1).map(l => l.split('|').slice(1, -1).map(c => c.trim()));
};

const stages = read(path.join(dir, 'results.tsv')).trim().split('\n').filter(Boolean).map(l => { const [name, method, status, secs, numbers] = l.split('\t'); return { name, method, status, secs: +secs, numbers }; });
const size = read(path.join(dir, 'size.txt')).trim(), commit = read(path.join(dir, 'commit.txt')).trim().split('\n');
const sc = json(path.join(dir, 'simcheck-verilator.json')) || json(path.join(dir, 'simcheck-icarus.json')), mut = json(path.join(dir, 'mutants.json'));
const waivers = Object.fromEntries(table(read(path.join(V, 'waivers.md'))).map(r => [r[0].replace(/`/g, ''), r[1]]));
const findings = table(read(path.join(V, 'findings.md'))).map(r => ({ id: r[0], status: r[1], kind: r[2], what: r[3], evidence: r[4] }));
const gapsText = read(path.join(V, 'formal', 'spec_gaps.md'));
const gaps = table(gapsText).length, adopted = table(gapsText, 'Taken from the implementations').length;

const reasons = [], used = new Set();
const need = (id, what) => { if (waivers[id]) used.add(id); else reasons.push(what + ' (no waiver `' + id + '`)'); };
stages.filter(s => s.status === 'FAIL').forEach(s => reasons.push(`stage ${s.name} failed`));
stages.filter(s => s.status === 'SKIPPED').forEach(s => need('stage:' + s.name, `stage ${s.name} was skipped`));
if (sc && size !== 'quick') sc.missingBins.forEach(b => need('bin:' + b, `instruction form ${b} was never exercised`));
if (sc && sc.lines) sc.lines.missed.forEach(m => need('line:' + m.line, `line ${m.line} of the Verilog was never reached`));
if (mut) mut.survivors.forEach(s => need('mutant:' + s.id, `mutant ${s.id} survived`));
findings.filter(f => /open/i.test(f.status) && /bug/i.test(f.kind)).forEach(f => reasons.push(`open finding ${f.id}: ${f.what}`));
const stale = Object.keys(waivers).filter(w => !used.has(w) && size !== 'quick' && !(w.startsWith('mutant:') && mut && mut.tried < mut.possible));

const verdict = size === 'quick' ? (reasons.length ? 'QUICK RUN FAILED' : 'QUICK RUN PASSED') : (reasons.length ? 'NOT VERIFIED' : 'VERIFIED');
console.log(`\n${verdict}${size === 'quick' ? ' (a quick run gives no verdict; run full for one)' : ''}`);
reasons.forEach(r => console.log('  - ' + r));
if (stale.length) console.log('  waivers no longer needed: ' + stale.join(', '));

if (write) {
  const when = new Date().toISOString().slice(0, 10), L = [];
  L.push('# Verification report', '',
    `Written by \`bash verification/verify.sh ${size}\` on ${when}, on commit \`${commit[0]}\`${commit[1] ? ' plus uncommitted changes' : ''}. Do not edit by hand: the next run rewrites it.`, '',
    `**Verdict: ${verdict}.**` + (reasons.length ? '' : ' Every gate below is met.'), '');
  reasons.forEach(r => L.push('- ' + r)); if (reasons.length) L.push('');
  L.push('How the loop works, and what each method means: [verification/README.md](../verification/README.md).', '',
    '## What was checked', '', '| Method | Result | Numbers | Seconds |', '| --- | --- | --- | ---: |');
  stages.forEach(s => L.push(`| ${s.method} | ${s.status} | ${s.numbers || ''} | ${s.secs} |`));
  L.push('| Chip build: timing, layout rules, gate-level test | See GitHub | The `gds` workflow runs these on every push | |', '');
  L.push('## The gates', '', '| Gate | Met? |', '| --- | --- |',
    `| Every stage passed | ${stages.every(s => s.status === 'PASS') ? 'Yes' : stages.some(s => s.status === 'FAIL') ? '**No**' : 'Yes, with waived skips'} |`,
    sc ? `| Every instruction form exercised | ${sc.binsHit} of ${sc.bins}${sc.missingBins.length ? ': ' + sc.missingBins.map(b => '`' + b + '`').join(', ') : ''} |` : '| Every instruction form exercised | not measured |',
    sc && sc.lines ? `| Every line of the Verilog reached | ${sc.lines.points - sc.lines.missed.length} of ${sc.lines.points} coverage points${sc.lines.missed.length ? '; missed lines ' + sc.lines.missed.map(m => m.line).join(', ') : ''} |` : '| Every line of the Verilog reached | not measured |',
    mut ? `| Every mutant caught | ${mut.tried - mut.survivors.length} of ${mut.tried} tried (${mut.possible} possible): ${mut.caughtByLockstep} by lockstep, ${mut.caughtBySimcheck} more by simcheck, ${mut.caughtByRules} more by the proofs, ${mut.survivors.length} survived |` : '| Every mutant caught | not measured |',
    `| No open bug | ${findings.filter(f => /open/i.test(f.status) && /bug/i.test(f.kind)).length ? '**No**' : 'Yes'} |`, '');
  if (mut && mut.survivors.length) {
    L.push('## Mutants that survived', '', 'Each is one small edit to `src/polyglot_core.v` that no check noticed. A waiver says why the edit changes nothing a pin or the host can see.', '',
      '| Mutant | The edit | Waiver |', '| --- | --- | --- |');
    mut.survivors.forEach(s => L.push(`| \`${s.id}\` | \`${s.was.replace(/\|/g, '\\|')}\` → \`${s.now.replace(/\|/g, '\\|')}\` | ${waivers['mutant:' + s.id] || '**none**'} |`));
    L.push('');
  }
  const openF = findings.filter(f => /open/i.test(f.status));
  L.push('## Open findings', '');
  if (openF.length) { L.push('| ID | Kind | What | Evidence |', '| --- | --- | --- | --- |'); openF.forEach(f => L.push(`| ${f.id} | ${f.kind} | ${f.what} | ${f.evidence} |`)); }
  else L.push('None.');
  L.push('', `Closed findings: ${findings.length - openF.length}. All of them: [verification/findings.md](../verification/findings.md).`, '',
    '## Gaps in the written instruction set', '',
    `The independent spec reader found ${gaps} places where \`docs/isa.md\` is silent, unclear or out of date. In ${adopted} of them the proof uses what the Verilog and the simulator both do, because the document does not say. The list: [verification/formal/spec_gaps.md](../verification/formal/spec_gaps.md).`, '',
    '## Waivers in use', '');
  if (used.size) { L.push('| Hole | Reason |', '| --- | --- |'); [...used].forEach(w => L.push(`| \`${w}\` | ${waivers[w]} |`)); } else L.push('None.');
  L.push('', '## Run it yourself', '', '```bash', 'bash verification/verify.sh quick   # about 1 minute', 'bash verification/verify.sh full    # about 10 minutes, rewrites this file', '```', '');
  fs.writeFileSync(path.join(ROOT, 'docs', 'verification.md'), L.join('\n'));
  console.log('wrote docs/verification.md');
}
process.exit(reasons.length ? 1 : 0);
