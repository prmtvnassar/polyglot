// Deliberately broken copies of src/te16_core.v, one bug in each instruction set v1 feature.
// The lockstep cases must catch every one, which shows they test the v1 hardware.
// Usage (needs iverilog): node v1_broken.js [random programs, default 200]
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync } = require('child_process');
const SRC = path.join(__dirname, '..', '..', 'src');
const core = fs.readFileSync(path.join(SRC, 'te16_core.v'), 'utf8');
const breaks = [
  ['side-set value inverted', "pin_out[i] <= sv && !so;", "pin_out[i] <= !sv && !so;"],
  ['side-set open drain drives', "pin_oe[i] <= !(so && sv);", "pin_oe[i] <= 1'b1;"],
  ['pair drives the same level', "OUT ? ~oval : estuf && lvl;", "OUT ? oval : estuf && lvl;"],
  ['set both ignores the second pin', "wire wb   = (SET && a[5]) ||", "wire wb   = (SET && 1'b0) ||"],
  ['rep never repeats', "stuff || (a[7] && ocnt[3:1] != 3'd0)", "stuff"],
  ['in rep stops early', ": IN && a[5] && !(se0 || ifull);", ": 1'b0;"],
  ['NRZI does not flip on 0', "nrzi ? lvl ~^ ob :", "nrzi ? lvl ~^ (ob | !stuff) :"],
  ['no bit stuffing', "wire stuff = nrzi && ones == 3'd6;", "wire stuff = 1'b0;"],
  ['stuffing after 5 ones', "wire stuff = nrzi && ones == 3'd6;", "wire stuff = nrzi && ones == 3'd5;"],
  ['receive keeps stuffed bits', "!(se0 || mode[1] || ones == 3'd6);", "!(se0 || mode[1]);"],
  ['no SE0 detection', "wire       se0   = nrzi && !inb && !pin_in[pin1];", "wire       se0   = 1'b0;"],
  ['hunt never ends', "if (mode == 2'd3 && !se0 && ibit) mode <= 2'd1;", ""],
  ['no autopush', " || (IN && !gate && nrzi && ifull)", ""],
  ['Manchester never flips', "pin_out[i] <= ~pin_out[i];", "pin_out[i] <= pin_out[i];"],
  ['Manchester flips late', "if (mpend && pt == {2'b0, bp[4:1]}) begin", "if (mpend && pt == {2'b0, bp[4:1]} - 6'd1) begin"],
  ['bit clock off by one', "if (bp != 5'd0) pt <= bpm1;", "if (bp != 5'd0) pt <= {1'b0, bp};"],
  ['no edge re-centring', "if (IN && inb != prev) pt <= half1;", ""],
  ['wait change waits for the same level', "(a[5] ? ~lvl : a[3])", "(a[5] ? lvl : a[3])"],
  ['wait limit one tick longer', "wc == d)", "wc == d + 5'd1)"],
  ['timed wait count not cleared', "dly <= post; wc <= 5'd0;", "dly <= post;"],
  ['CRC-16 wrong polynomial', "32'h0000A001", "32'h0000A003"],
  ['CRC-32 wrong start', "{5{a[1] | a[0]}}};", "{5{a[1] | a[0]}}} ^ {31'd0, a[1] & a[0]};"],
  ['CRC-32 sends 3 bytes', "crem <= {a[1] & a[0], a[1] & !a[0], !a[1] & a[0]};", "crem <= {1'b0, a[1], a[0]};"],
  ['crcok ignores the residue', "4'd4: b <= crcok;", "4'd4: b <= 1'b1;"],
  ['mov osr, crc not inverted', "osr <= ~crc[7:0];", "osr <= crc[7:0];"],
  ['eop SE0 one bit', "pt <= {bpm1[4:0], 1'b1};", "pt <= bpm1;"],
  ['eop does not let go', "OUT ? !(od && obit) : !ep[1];\n  wire eb   = SET ? !a[4] : OUT || !ep[1];", "OUT ? !(od && obit) : 1'b1;\n  wire eb   = 1'b1;"],
  ['letting go changes the level', "if (!keep) pin_out[i] <= va;", "pin_out[i] <= va;"],
  ['pull x loads osr', "2'd1: x <= tx_data;", "2'd1: osr <= tx_data;"],
  ['pull nowait stalls', "(FIFO && !a[0] && !a[3] && !tx_valid)", "(FIFO && !a[0] && !tx_valid)"],
  ['mov y loads x', "4'd2: y <= a;", "4'd2: x <= a;"],
  ['bits ignored', "4'd7: ocnt <= a[3:0];", "4'd7: ;"],
  ['push b pushes isr', "assign rx_data = CTL ? {7'd0, b} : IN ? isr_sh : isr;", "assign rx_data = IN ? isr_sh : isr;"],
  ['counters 7 bits', "2'd1: x <= tx_data;", "2'd1: x <= {1'b0, tx_data[6:0]};"],
  ['divider one clock slow', "divcnt[15:1] == 15'd0", "divcnt == 16'd0"],
];
const WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'te16-v1broken-'));
let caught = 0; const missed = [];
breaks.forEach(([what, from, to], k) => {
  if (!core.includes(from)) { console.log(`SETUP ERROR: text for "${what}" not found`); missed.push(what); return; }
  const f = path.join(WORK, `core${k}.v`);
  fs.writeFileSync(f, core.replace(from, to));
  try { execFileSync('iverilog', ['-g2012', '-o', path.join(WORK, 'c.vvp'), f], { stdio: 'pipe' }); }
  catch (e) { console.log(`SETUP ERROR: "${what}" does not compile`); missed.push(what); return; }
  try {
    execFileSync('node', [path.join(__dirname, 'lockstep.js'), process.argv[2] || '200'],
      { env: { ...process.env, ENGINE_V: f }, stdio: 'pipe' });
    missed.push(what);
  } catch (e) { caught++; }
});
console.log(`v1 broken   ${caught} of ${breaks.length} deliberately broken copies of src/te16_core.v caught` + (missed.length ? '; MISSED: ' + missed.join(', ') : ''));
if (missed.length) process.exit(1);
