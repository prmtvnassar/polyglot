// Shrinks a failing case to the fewest words, pin changes and ticks that still fail the same way, so a
// person can read it. Input: a case file in the regressions/ format, or a failure taken from a
// simcheck result file. "Fails" means simcheck.js --case exits 1 (a mismatch or a broken rule).
// Usage: node verification/shrink.js case.json [-o small.json]
//        node verification/shrink.js run/verify/simcheck-icarus.json --pick 0 [-o small.json]
'use strict';
const fs = require('fs'), path = require('path'), os = require('os'), { spawnSync } = require('child_process');
const arg = (k, d) => { const i = process.argv.indexOf(k); return i < 0 ? d : process.argv[i + 1]; };
let c = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (c.fails) { const f = c.fails[+arg('--pick', 0)]; if (!f || !f.pins) throw new Error('that failure has no saved inputs (only random and regression cases do)'); c = { words: f.words, pins: f.pins, tx: f.tx, ticks: f.ticks, div: f.div }; }
c = { why: c.why || 'shrunk failing case', words: c.words.slice(), div: c.div === undefined ? 1 : c.div, ticks: c.ticks || 300, tx: (c.tx || []).slice(), pins: (c.pins || []).slice() };
const tmp = path.join(os.tmpdir(), `shrink-${process.pid}.json`);
let runs = 0;
const fails = k => { fs.writeFileSync(tmp, JSON.stringify(k)); runs++; return spawnSync('node', [path.join(__dirname, 'simcheck.js'), '--case', tmp], { encoding: 'utf8' }).status === 1; };
if (!fails(c)) { console.log('this case does not fail'); process.exit(2); }
const tryIt = k => { if (fails(k)) { c = k; return true; } return false; };
// fewer ticks (halve while it still fails), then one list at a time: drop chunks, then single items
while (c.ticks > 4 && tryIt(Object.assign({}, c, { ticks: Math.ceil(c.ticks / 2) }))) ;
for (const key of ['pins', 'tx']) for (let n = Math.ceil(c[key].length / 2); n >= 1; n = Math.floor(n / 2))
  for (let i = 0; i < c[key].length;) { if (!tryIt(Object.assign({}, c, { [key]: c[key].slice(0, i).concat(c[key].slice(i + n)) }))) i += n; }
// words: turn each into 0000 (jmp 0) from the end, then cut the tail of zeros
for (let i = c.words.length - 1; i >= 0; i--) if (!/^0+$/.test(String(c.words[i]))) { const w = c.words.slice(); w[i] = '0000'; tryIt(Object.assign({}, c, { words: w })); }
while (c.words.length > 1 && /^0+$/.test(String(c.words[c.words.length - 1]))) c.words.pop();
for (let t = c.ticks - 1; t >= 2 && tryIt(Object.assign({}, c, { ticks: t })); t--) ;
fs.unlinkSync(tmp);
const out = arg('-o', '');
if (out) fs.writeFileSync(out, JSON.stringify(c, null, 1) + '\n');
console.log(JSON.stringify(c));
console.log(`shrunk in ${runs} runs: ${c.words.filter(w => !/^0+$/.test(String(w))).length} words, ${c.pins.length} pin changes, ${c.tx.length} host bytes, ${c.ticks} ticks`);
