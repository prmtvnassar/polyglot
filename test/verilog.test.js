// Runs the software model (tools/engine.js) and the Verilog engine (src/polyglot_core.v) on the
// same program with the same pin inputs, and compares every register after every tick, plus every
// byte to and from the host. A difference names the exact tick and register.
//   1. every program in firmware/, at several divider settings
//   2. random programs with random pin activity (only encodings that have a meaning)
//   3. deliberately broken copies of the Verilog, one bug each, which the same cases must catch:
//      this shows the comparison can fail
// Usage: node test/verilog.test.js [random programs, default 400] [random programs per broken copy, default 200]
const fs = require('fs'), path = require('path'), os = require('os');
const { execFileSync } = require('child_process');
const { E, CORE, SRC_CORE, source, assemble, rng } = require('./common.js');
const WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'polyglot_core-verilog-'));
const h = (n, w) => n.toString(16).padStart(w, '0');

function compile(coreFiles, tag) {
  const out = path.join(WORK, tag + '.vvp');
  execFileSync('iverilog', ['-g2012', '-o', out, path.join(__dirname, 'testbenches', 'tb_lockstep.v'), ...coreFiles], { stdio: 'pipe' });
  return out;
}

// Build one case: run the software model, write the files the testbench replays.
function makeCase(name, prog, world, tx, maxTicks) {
  const r = E.simulate(prog, world, tx, maxTicks);
  const mem = new Array(64).fill(0); prog.words.forEach((w, i) => { mem[i] = w; });
  const lines = [];
  for (const x of r.trace) {
    if (x.pulled !== undefined) lines.push('pull ' + h(x.pulled, 2));
    if (x.pushed !== undefined) lines.push('push ' + h(x.pushed, 2));
    lines.push(`${x.t} pc=${x.nextPc} dly=${x.dly} x=${x.x} y=${x.y} osr=${h(x.osr, 2)} isr=${h(x.isr, 2)} b=${x.b} oe=${h(x.oe, 2)} out=${h(x.out, 2)}` +
      ` icnt=${x.icnt} ocnt=${x.ocnt} par=${x.par} rpc=${x.rpc}`);
  }
  return { name, ticks: r.trace.length, ntx: tx.length, model: lines,
    prog: mem.map(w => h(w, 4)).join('\n') + '\n',
    inputs: r.trace.map(x => h(x.seen, 2)).join('\n') + '\n',
    tx: (tx.length ? tx : [0]).map(b => h(b, 2)).join('\n') + '\n' };
}

// Run one case on a compiled Verilog engine. Returns null if it matches, else the first difference.
function runCase(vvp, c, div) {
  fs.writeFileSync(path.join(WORK, 'prog.hex'), c.prog);
  fs.writeFileSync(path.join(WORK, 'inputs.hex'), c.inputs);
  fs.writeFileSync(path.join(WORK, 'tx.hex'), c.tx);
  execFileSync('vvp', ['-n', vvp, `+ticks=${c.ticks}`, `+ntx=${c.ntx}`, `+div=${div}`], { cwd: WORK, stdio: 'ignore' });
  const rtl = fs.readFileSync(path.join(WORK, 'rtl_trace.txt'), 'utf8').trim().split('\n');
  for (let i = 0; i < Math.max(rtl.length, c.model.length); i++)
    if (rtl[i] !== c.model[i]) return `line ${i}: verilog "${rtl[i]}" model "${c.model[i]}"`;
  return null;
}

// ---- the cases ----
const cases = [];
// Programs that use an instruction the Verilog does not have yet. mov dest, src (ctl 3) is in the
// simulator only until Youssef adds it to src/polyglot_core.v (Y-21); then delete it from here (Y-23).
const NOT_IN_VERILOG_YET = ['spi_to_uart'];
for (const k of Object.keys(E.V1)) {
  if (NOT_IN_VERILOG_YET.includes(k)) { console.log(`skipped     ${k}: uses mov, which the Verilog does not have yet (Y-21, Y-23)`); continue; }
  const p = assemble(source(k), k);
  const S = E.V1[k], cfg = S.build(Object.fromEntries(S.controls.map(c => [c.id, c.value])), p);
  cases.push(makeCase(k, p, cfg.world, cfg.host, Math.min(cfg.ticks, 6000)));
}
const nProgramCases = cases.length;

// A random case is rebuilt from its seed each time it is needed instead of being kept,
// so thousands of them fit in memory. The same seed always gives the same case.
const nFuzz = +process.argv[2] || 400;
const fuzzDiv = seed => [1, 1, 2, 3, 5, 0][(nProgramCases + seed - 1) % 6];
function fuzzCase(seed) {
  const r = rng(seed), pick = n => Math.floor(r() * n);
  const words = [];
  for (let i = 0; i < 64; i++) {
    let w;
    if (r() < 0.35) w = pick(65536);
    else { const d = r() < 0.7 ? pick(4) : pick(32); w = (pick(8) << 13) | (d << 8) | pick(256); }
    const op = w >> 13;
    // only defined encodings: ctl sub-operations 0-3 (mov: source 0-4, destination 0-3), 7, 9, 10;
    // set modes 0-2; and none of the bits freed when USB and Ethernet were cut (wait 5, out 6, in 4,
    // pull 3). The rest is reserved.
    if (op === 7) w = (w & 0xF0FF) | ([0, 1, 2, 3, 3, 4, 5, 7, 8, 9, 10, 11, 12][pick(13)] << 8);
    if (op === 7 && ((w >> 8) & 15) === 3) w = (w & 0xFF00) | (pick(6) << 4) | pick(4);
    if (op === 2 && ((w >> 3) & 3) === 3) w &= ~0x08;
    w &= ~[0, 0x20, 0, 0x40, 0, 0, 0x08, 0][op];
    words.push(w);
  }
  const lv = new Array(8).fill(undefined), change = 0.02 + r() * 0.3;
  const world = { drive() { for (let p = 0; p < 8; p++) if (r() < change) lv[p] = [undefined, 'low', 0, 1][pick(4)]; return lv.slice(); }, observe() {}, quiet: () => false };
  const tx = Array.from({ length: seed % 5 === 0 ? pick(4) : 50 + pick(400) }, () => pick(256));
  return Object.assign(makeCase('random ' + seed, { words }, world, tx, 700), { words });
}

// ---- 1 and 2: the real Verilog must match on every case ----
const good = compile(CORE, 'good');
let fail = 0;
const check = (c, div) => {
  const d = runCase(good, c, div);
  if (d) { fail++; if (fail <= 5) console.log(`MISMATCH ${c.name} div ${div}: ${d}`); }
};
cases.forEach(c => [1, 2, 3, 7, 0].forEach(div => check(c, div)));
const count = new Array(8).fill(0); let fuzzTicks = 0;
for (let seed = 1; seed <= nFuzz; seed++) {
  const c = fuzzCase(seed);
  c.words.forEach(w => count[w >> 13]++); fuzzTicks += c.ticks;
  check(c, fuzzDiv(seed));
}
console.log(`programs    ${nProgramCases} cases x 5 divider settings, ${cases.slice(0, nProgramCases).reduce((a, c) => a + c.ticks, 0)} ticks each pass`);
console.log(`random      ${nFuzz} programs, ${fuzzTicks} ticks, instruction mix ${count.map((n, i) => E.NAMES[i] + ' ' + n).join(', ')}`);


// ---- 3: broken copies must be caught ----
// Each is one text edit to src/polyglot_core.v. A pattern must appear exactly once in the file, so after
// editing the Verilog a "SETUP ERROR" means a pattern needs updating, not that the engine is wrong.
const breaks = [
  // the seven original instructions
  ['jmp x-- tests x > 1', "(!a[6] || x != 8'd0)", "(!a[6] || x > 8'd1)"],
  ['jmp y-- tests x', "(a[6] ? b : y != 8'd0)", "(a[6] ? b : x != 8'd0)"],
  ['jmp b inverted', "(a[6] ? b :", "(a[6] ? !b :"],
  ['jmp x-- does not count down', "if (a[7:6] == 2'd1) x <= x - 8'd1;", ''],
  ['jmp y-- does not count down', "if (a[7:6] == 2'd2) y <= y - 8'd1;", ''],
  ['jmp target drops a bit', '(CALL || JMP && take) ? a[5:0] :', "(CALL || JMP && take) ? {1'b0, a[4:0]} :"],
  ['wait level inverted', 'wire wok  = inb == a[3];', 'wire wok  = inb != a[3];'],
  ['wait never stalls', 'wire stall = (WAIT && !wend) ||', "wire stall = 1'b0 ||"],
  ['pull does not stall', '(FIFO && !a[0] && !tx_valid);', "1'b0;"],
  ['delay not loaded', 'dly <= post;', "dly <= 5'd0;"],
  ['delay off by one', 'dly <= post;', "dly <= post + 5'd1;"],
  ['a stall starts the delay', "if (!stall) begin\n          dly <= post; wc <= 5'd0;", "dly <= post;\n        if (!stall) begin\n          wc <= 5'd0;"],
  ['set 1 drives 0', 'wire va   = SET ? a[3] :', "wire va   = SET ? 1'b0 :"],
  ['set z keeps driving', 'wire ea   = SET ? !a[4] :', "wire ea   = SET ? 1'b1 :"],
  ['out shifts the wrong way', "osr_sh = a[3] ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};", "osr_sh = a[3] ? {1'b0, osr[7:1]} : {osr[6:0], 1'b0};"],
  ['out sends the wrong end', 'wire obit = a[3] ? osr[7] : osr[0];', 'wire obit = a[3] ? osr[0] : osr[7];'],
  ['out od drives high', 'wire od   = a[4];', "wire od   = 1'b0;"],
  ['out od ignores the bit', '!(od && obit)', '!(od && !obit)'],
  ['in shifts the wrong way', 'a[3] ? {isr[6:0], ibit} : {ibit, isr[7:1]};', 'a[3] ? {ibit, isr[7:1]} : {isr[6:0], ibit};'],
  ['in does not set b', 'begin b <= ibit; isr', 'begin isr'],
  ['in reads the wrong pin', 'wire        inb  = pin_in[pin];', "wire        inb  = pin_in[pin ^ 3'd1];"],
  ['ld loads the other counter', "if (a[7]) y <= {1'b0, a[6:0]}; else x <= {1'b0, a[6:0]};", "if (a[7]) x <= {1'b0, a[6:0]}; else y <= {1'b0, a[6:0]};"],
  ['ld drops the top bit', "else x <= {1'b0, a[6:0]};", "else x <= {2'b0, a[5:0]};"],
  ['push does not clear', "begin isr <= 8'd0; icnt", "begin icnt"],
  ['pull and push swapped', 'assign tx_pop  = ex && FIFO && !a[0] && tx_valid;', 'assign tx_pop  = ex && FIFO && a[0] && tx_valid;'],
  ['push fires on delay ticks', 'assign rx_push = ex &&', 'assign rx_push = tick &&'],
  ['pc skips a word', "pc + 6'd1;", "pc + 6'd2;"],
  ['opcode field shifted', 'wire [2:0]  op   = w[15:13];', 'wire [2:0]  op   = w[14:12];'],
  ['delay field one bit short', ': w[12:8];', ": {1'b0, w[11:8]};"],
  ['reset does not let go of the pins', "pin_out <= 8'd0; pin_oe <= 8'd0;", "pin_out <= 8'd0;"],
  ['divider one clock slow', "divcnt[15:1] == 15'd0", "divcnt == 16'd0"],
  // the instruction set v1 additions
  ['side-set value inverted', 'pin_out[i] <= sv && !so;', 'pin_out[i] <= !sv && !so;'],
  ['side-set open drain drives', 'pin_oe[i] <= !(so && sv);', "pin_oe[i] <= 1'b1;"],
  ['pair drives the same level', 'wire vb   = SET ? a[3] : ~oval;', 'wire vb   = SET ? a[3] : oval;'],
  ['set both ignores the second pin', 'wire wb   = (SET && a[5]) ||', "wire wb   = (SET && 1'b0) ||"],
  ['rep never repeats', "OUT ? a[7] && ocnt[3:1] != 3'd0 :", "OUT ? 1'b0 :"],
  ['in rep stops early', ': IN && a[5] && !ifull;', ": 1'b0;"],
  ['wait limit one tick longer', 'wc == d)', "wc == d + 5'd1)"],
  ['timed wait count not cleared', "dly <= post; wc <= 5'd0;", 'dly <= post;'],
  ['letting go changes the level', 'if (!keep) pin_out[i] <= va;', 'pin_out[i] <= va;'],
  ['pull x loads osr', "2'd1: x <= tx_data;", "2'd1: osr <= tx_data;"],
  ['counters 7 bits', "2'd1: x <= tx_data;", "2'd1: x <= {1'b0, tx_data[6:0]};"],
  ['mov y loads x', "4'd2: y <= a;", "4'd2: x <= a;"],
  ['mov register copies the operand', "2'd1: x <= msrc;", "2'd1: x <= a;"],
  ['mov register destination from the wrong bits', "4'd3: case (a[1:0])", "4'd3: case (a[5:4])"],
  ['mov register reads y for x', '(a[4] ? x : osr)', '(a[4] ? y : osr)'],
  ['mov register reads isr for pins', '(a[4] ? 8\'d0 : pin_in)', '(a[4] ? 8\'d0 : isr)'],
  ['mov into isr ignored', 'default: isr <= msrc;', 'default: ;'],
  ['mov osr, register leaves the bit count', "2'd0: begin osr <= msrc; ocnt <= 4'd8; end", "2'd0: osr <= msrc;"],
  ['bits ignored', "4'd7: ocnt <= a[3:0];", "4'd7: ;"],
  ['in inv ignored', 'wire       ibit   = inb ^ a[4];', 'wire       ibit   = inb;'],
  ['mov zero reads the pins', "(a[4] ? 8'd0 : pin_in)", '(pin_in)'],
  ['out b leaves b', 'b <= obit; par <= par ^ obit;', 'par <= par ^ obit;'],
  ['out b does not shift', 'par <= par ^ obit; osr <= osr_sh;', 'par <= par ^ obit;'],
  ['parity ignores in', 'par <= par ^ ibit;', ''],
  ['parity ignores out', "            par <= par ^ obit;\n", ''],
  ['mov b, par does not clear', "4'd5: begin b <= par; par <= 1'b0; end", "4'd5: b <= par;"],
  ['push keeps parity', "icnt <= 3'd0; par <= 1'b0; end", "icnt <= 3'd0; end"],
  ['call returns to itself', "rpc <= 6'd1 + pc;", 'rpc <= pc;'],
  ['ret ignored', 'pc <= RET ? rpc :', 'pc <='],
  ['cmp inverted', 'b <= isr == y;', 'b <= isr != y;'],
  ['push b pushes isr', "assign rx_data = CTL ? {7'd0, b} : isr;", 'assign rx_data = isr;'],
];
const nBroken = +process.argv[3] || 200;
let caught = 0; const missed = [];
if (CORE.length === 1 && CORE[0] === SRC_CORE) {
  const core = fs.readFileSync(SRC_CORE, 'utf8');
  breaks.forEach(([what, from, to], k) => {
    const n = core.split(from).length - 1;
    if (n !== 1) { console.log(`SETUP ERROR: text for "${what}" found ${n} times in src/polyglot_core.v (must be once)`); fail++; return; }
    const file = path.join(WORK, `broken${k}.v`);
    fs.writeFileSync(file, core.split(from).join(to));
    let vvp;
    try { vvp = compile([file], 'broken' + k); } catch (e) { console.log(`SETUP ERROR: "${what}" does not compile`); fail++; return; }
    let hit = cases.some(c => [1, 2, 3, 7, 0].some(div => runCase(vvp, c, div)));
    for (let seed = 1; !hit && seed <= nBroken; seed++) hit = !!runCase(vvp, fuzzCase(seed), fuzzDiv(seed));
    if (hit) caught++; else missed.push(what);
  });
  console.log(`broken      ${caught} of ${breaks.length} deliberately broken copies of src/polyglot_core.v caught` + (missed.length ? '; MISSED: ' + missed.join(', ') : ''));
} else console.log('broken      skipped (the patterns are for src/polyglot_core.v; ENGINE_V points elsewhere)');
fs.rmSync(WORK, { recursive: true, force: true });
if (fail || missed.length) { console.log('VERILOG FAILED'); process.exit(1); }
console.log('VERILOG PASS');
