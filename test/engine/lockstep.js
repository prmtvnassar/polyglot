// Runs the software model and the Verilog engine on the same program with the same pin
// inputs, and compares every register after every tick, plus every byte to and from the host.
//   1. the five programs in firmware/, at several divider settings
//   2. random programs with random pin activity (any 16-bit word, including unused bits)
//   3. deliberately broken copies of the Verilog, which the same cases must catch
// Usage: node lockstep.js [number of random programs, default 400]
const fs = require('fs'), path = require('path'), os = require('os');
const { execFileSync } = require('child_process');
const { E, CORE, REF_CORE, load, source, assemble, rng, i2cTarget } = require('./common.js');
const WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'te16-lockstep-'));
// The reference engine is v0. Any other engine under test is v1: it is also compared on the v1
// registers, runs the firmware/v1 programs, and gets random words with the v1 bits left in.
const isRef = CORE.length === 1 && CORE[0] === REF_CORE, V1 = !isRef;
const h = (n, w) => n.toString(16).padStart(w, '0');

function compile(coreFiles, tag) {
  const out = path.join(WORK, tag + '.vvp');
  execFileSync('iverilog', ['-g2012', ...(V1 ? ['-DV1'] : []), '-o', out, path.join(__dirname, '..', 'testbenches', 'tb_lockstep.v'), ...coreFiles]);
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
      (V1 ? ` pt=${x.pt} lvl=${x.lvl} ones=${x.ones} icnt=${x.icnt} ocnt=${x.ocnt} crc=${h(x.crc >>> 0, 8)} ep=${x.ep}` : ''));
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
const ALL = Array.from({ length: 256 }, (_, i) => i);
cases.push(makeCase('uart_tx', load('uart_tx'), E.uartTxWorld(), [0x00, 0xFF, 0x55, 0xAA, 0x48, 0x69, 0x80, 0x01], 4000));
cases.push(makeCase('uart_rx', load('uart_rx'), E.uartRxWorld(0, 31, 115200, [0x00, 0xFF, 0x5A, 0xC3, 0x80, 0x01], 2, 317), [], 4000));
cases.push(makeCase('spi_master', load('spi_master'), E.spiWorld({ sck: 0, mosi: 1, miso: 2, cs: 3 }, [0xA5, 0x3C, 0x00, 0xFF, 0x81]), [0x9F, 0x00, 0xFF, 0x55, 0x7E], 4000));
cases.push(makeCase('i2c_master', load('i2c_master'), i2cTarget({ scl: 0, sda: 1 }, 0x50, [0], 7), [0xA0, 0x42, 0xA0, 0xFF, 0xA0, 0x00], 6000));
cases.push(makeCase('i2c_master refused', load('i2c_master'), i2cTarget({ scl: 0, sda: 1 }, 0x50, [0], 0), [0xA2], 2000));
cases.push(makeCase('i2c_read', assemble(source('i2c_read').replace(/ld y, 1 /, 'ld y, 3 ')), i2cTarget({ scl: 0, sda: 1 }, 0x50, [0xDE, 0xAD, 0x00, 0xFF], 5), [0xA0, 0x10, 0xA1, 0xA0, 0x20, 0xA1], 6000));
cases.push(makeCase('i2c_read refused', load('i2c_read'), i2cTarget({ scl: 0, sda: 1 }, 0x50, [0], 0, 'read'), [0xA0, 0x10, 0xA1], 3000));
if (V1) for (const k of Object.keys(E.V1)) {
  const file = { eth: 'eth_tx' }[k] || k;
  const p = assemble(fs.readFileSync(path.join(__dirname, '..', '..', 'firmware', 'v1', file + '.asm'), 'utf8'), k);
  const S = E.V1[k], cfg = S.build(Object.fromEntries(S.controls.map(c => [c.id, c.value])), p);
  cases.push(makeCase('v1 ' + k, p, cfg.world, cfg.host, Math.min(cfg.ticks, 6000)));
  if (k === 'usb') {   // runs of 1s both ways, so 0s are inserted when sending and dropped when receiving
    const U = E.USB, ff = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF];
    const dev = E.usbDevice({ dm: 0, dp: 1 }, 20, { gap: 3, reply: q => q.name === 'DATA0' ? U.handshake(U.PID.ACK) : q.name === 'IN' ? U.data(U.PID.DATA1, ff) : null });
    cases.push(makeCase('v1 usb 1s', p, dev, [...U.send.token(U.PID.OUT, 127, 15, false), ...U.send.data(U.PID.DATA0, ff), ...U.send.token(U.PID.IN, 127, 15, true)], 12000));
    // an answer with one CRC bit wrong: crcok must say so (status 0)
    const bad = E.usbDevice({ dm: 0, dp: 1 }, 20, { gap: 3, reply: q => q.name === 'IN' ? U.data(U.PID.DATA0, [1, 2, 3]).map((x, i, all) => i === all.length - 1 ? x ^ 1 : x) : null });
    cases.push(makeCase('v1 usb bad CRC', p, bad, U.send.token(U.PID.IN, 1, 1, true), 4000));
  }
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
    if (r() < 0.35) { w = pick(65536); if (!V1 && (w >> 13) === 7 && r() < 0.9) w &= 0x1FFF | (pick(7) << 13); }
    else { const d = r() < 0.7 ? pick(4) : pick(32); w = (pick(V1 ? 8 : 7) << 13) | (d << 8) | pick(256); }
    const op = w >> 13;
    if (V1) {
      // only defined encodings: ctl sub-operations 0-10, set modes 0-2 (11-15 and mode 3 are reserved)
      if (op === 7) w = (w & 0xF0FF) | (pick(11) << 8);
      if (op === 2 && ((w >> 3) & 3) === 3) w &= ~0x08;
    } else {
      // v0 engine: clear the bits v1 gave a meaning, and make every instruction 7 a halt
      w &= ~[0, 0x30, 0x20, 0xE0, 0x30, 0, 0x0E, 0][op];
      if (op === 7) w |= 0x0F00;
    }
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
// These are text edits to the reference engine, so they only run when it is the one under test.
const src = fs.readFileSync(REF_CORE, 'utf8');
const breaks = [
  ['jmp x-- tests x > 1', 'take = x != 0;', 'take = x > 1;'],
  ['jmp y-- tests x', 'take = y != 0;', 'take = x != 0;'],
  ['jmp b inverted', 'default: take = b;', 'default: take = !b;'],
  ['jmp x-- does not count down', "if (a[7:6] == 2'd1) x <= x - 8'd1;", ''],
  ['jmp y-- does not count down', "if (a[7:6] == 2'd2) y <= y - 8'd1;", ''],
  ['jmp target drops a bit', 'pc <= a[5:0];', "pc <= {1'b0, a[4:0]};"],
  ['wait level inverted', "(op == 3'd1 && inbit != a[3])", "(op == 3'd1 && inbit == a[3])"],
  ['wait never stalls', "(op == 3'd1 && inbit != a[3])", "1'b0"],
  ['pull does not stall', "(op == 3'd6 && !a[0] && !tx_valid)", "1'b0"],
  ['reserved instruction does not halt', "|| (op == 3'd7);", ';'],
  ['delay not loaded', 'dly <= d;', "dly <= 5'd0;"],
  ['delay off by one', 'dly <= d;', "dly <= d + 5'd1;"],
  ['delay counts on stall', "end else if (tick && dly != 0) begin", "end else if (tick && (dly != 0 || stall)) begin"],
  ['set 1 drives 0', "2'd1: begin pin_oe[pin] <= 1'b1; pin_out[pin] <= 1'b1; end", "2'd1: begin pin_oe[pin] <= 1'b1; pin_out[pin] <= 1'b0; end"],
  ['set z keeps driving', "2'd2: pin_oe[pin] <= 1'b0;", "2'd2: pin_oe[pin] <= 1'b1;"],
  ['set mode 3 lets go', 'default: ;\n              endcase', "default: pin_oe[pin] <= 1'b0;\n              endcase"],
  ['out shifts the wrong way', "osr <= msb ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};", "osr <= msb ? {1'b0, osr[7:1]} : {osr[6:0], 1'b0};"],
  ['out sends the wrong end', 'wire        outbit = msb ? osr[7] : osr[0];', 'wire        outbit = msb ? osr[0] : osr[7];'],
  ['out od drives high', "if (a[4]) begin pin_out[pin] <= 1'b0; pin_oe[pin] <= ~outbit; end", "if (a[4]) begin pin_out[pin] <= outbit; pin_oe[pin] <= 1'b1; end"],
  ['out od ignored bit polarity', 'pin_oe[pin] <= ~outbit; end', 'pin_oe[pin] <= outbit; end'],
  ['in shifts the wrong way', 'isr <= msb ? {isr[6:0], inbit} : {inbit, isr[7:1]};', 'isr <= msb ? {inbit, isr[7:1]} : {isr[6:0], inbit};'],
  ['in does not set b', 'b   <= inbit;', ''],
  ['in reads the wrong pin', 'wire        inbit = pin_in[pin];', 'wire        inbit = pin_in[pin ^ 3\'d1];'],
  ['ld loads the other counter', "if (a[7]) y <= {1'b0, a[6:0]}; else x <= {1'b0, a[6:0]};", "if (a[7]) x <= {1'b0, a[6:0]}; else y <= {1'b0, a[6:0]};"],
  ['ld drops the top bit', "x <= {1'b0, a[6:0]};", "x <= {2'b0, a[5:0]};"],
  ['push does not clear', "if (a[0]) isr <= 8'd0; else osr <= tx_data;", 'if (a[0]) ; else osr <= tx_data;'],
  ['pull and push swapped', "assign tx_pop  = exec && op == 3'd6 && !a[0];", "assign tx_pop  = exec && op == 3'd6 &&  a[0];"],
  ['push fires on a stall', "assign rx_push = exec && op == 3'd6 &&  a[0];", "assign rx_push = tick && op == 3'd6 &&  a[0];"],
  ['pc does not advance', "pc  <= pc + 6'd1;", "pc  <= pc + 6'd2;"],
  ['divider off by one', "wire tick = run && (divcnt + 16'd1 >= div);", 'wire tick = run && (divcnt >= div);'],
  ['opcode field shifted', 'wire [2:0]  op  = w[15:13];', 'wire [2:0]  op  = w[14:12];'],
  ['delay field one bit short', 'wire [4:0]  d   = w[12:8];', "wire [4:0]  d   = {1'b0, w[11:8]};"],
];
let caught = 0; const missed = [];
if (isRef) breaks.forEach(([what, from, to], k) => {
  if (!src.includes(from)) { console.log(`SETUP ERROR: text for "${what}" not found in te16_core.v`); fail++; return; }
  const file = path.join(WORK, `broken${k}.v`);
  fs.writeFileSync(file, src.replace(from, to));
  let vvp;
  try { vvp = compile([file], 'broken' + k); } catch (e) { console.log(`SETUP ERROR: "${what}" does not compile`); fail++; return; }
  let hit = cases.some(c => runCase(vvp, c, 1));
  for (let seed = 1; !hit && seed <= nFuzz; seed++) hit = !!runCase(vvp, fuzzCase(seed), fuzzDiv(seed));
  if (hit) caught++; else missed.push(what);
});
if (isRef) console.log(`broken      ${caught} of ${breaks.length} deliberately broken copies caught` + (missed.length ? '; MISSED: ' + missed.join(', ') : ''));
else console.log('broken      skipped (only runs on the reference engine)');
fs.rmSync(WORK, { recursive: true, force: true });
if (fail || missed.length) { console.log('LOCKSTEP FAILED'); process.exit(1); }
console.log('LOCKSTEP PASS');
