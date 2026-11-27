// Deliberately broken copies of src/te16_core.v, one bug in each instruction set v1 feature.
// The lockstep cases must catch every one, which shows they test the v1 hardware.
// Usage (needs iverilog): node v1_broken.js [random programs, default 200]
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync } = require('child_process');
const SRC = path.join(__dirname, '..', '..', 'src');
const core = fs.readFileSync(path.join(SRC, 'te16_core.v'), 'utf8');
const breaks = [
  ['side-set value inverted', 'else begin n_out[n_spin] = sv;', 'else begin n_out[n_spin] = !sv;'],
  ['side-set open drain drives', "if (n_sod) begin n_out[n_spin] = 1'b0; n_oe[n_spin] = !sv; end", "if (n_sod) begin n_out[n_spin] = 1'b0; n_oe[n_spin] = 1'b1; end"],
  ['pair drives the same level', "if (a[5]) begin n_out[pin1] = ~bit_; n_oe[pin1] = 1'b1; end\n              end\n              hold", "if (a[5]) begin n_out[pin1] = bit_; n_oe[pin1] = 1'b1; end\n              end\n              hold"],
  ['set both ignores the second pin', "if (a[5]) begin n_oe[pin1] = !a[4];", "if (1'b0) begin n_oe[pin1] = !a[4];"],
  ['rep never repeats', "hold = a[7] && n_ocnt != 4'd0;", "hold = 1'b0;"],
  ['in rep stops early', "hold = a[5] && !done;", "hold = 1'b0;"],
  ['NRZI does not flip on 0', 'n_lvl  = bit_ ? lvl : ~lvl;', 'n_lvl  = lvl;'],
  ['no bit stuffing', "if (mode == 2'd1 && ones == 3'd6) begin         // NRZI", "if (1'b0) begin         // NRZI"],
  ['stuffing after 5 ones', "if (mode == 2'd1 && ones == 3'd6) begin         // NRZI", "if (mode == 2'd1 && ones == 3'd5) begin         // NRZI"],
  ['receive keeps stuffed bits', "else if (ones == 3'd6) n_ones = 3'd0;", "else if (1'b0) n_ones = 3'd0;"],
  ['no SE0 detection', "se0 = !inbit && !pin_in[pin1];", "se0 = 1'b0;"],
  ['hunt never ends', "if (hunt) begin if (v) n_hunt = 1'b0;", "if (hunt) begin if (1'b0) n_hunt = 1'b0;"],
  ['no autopush', "rx_push = 1'b1; rx_data = n_isr; n_isr = 8'd0; done = 1'b1;", "done = 1'b1;"],
  ['Manchester never flips', "n_out = n_out ^ mmask; n_mpend = 1'b0;", "n_mpend = 1'b0;"],
  ['Manchester flips late', "if (mpend && pt == {2'b0, bp[4:1]}) begin", "if (mpend && pt == {2'b0, bp[4:1]} - 6'd1) begin"],
  ['bit clock off by one', "if (paced) n_pt = {1'b0, bp} - 6'd1;\n          end\n\n          OP_IN", "if (paced) n_pt = {1'b0, bp};\n          end\n\n          OP_IN"],
  ['no edge re-centring', "if (op == OP_IN && (pin_in[pin] ^ prev[pin])) n_pt = half1;", ""],
  ['wait change waits for the same level', "want  = a[5] ? ~lvl : a[3];", "want  = a[5] ? lvl : a[3];"],
  ['wait limit one tick longer', "end else if (timed && wc >= d) n_b = 1'b0;", "end else if (timed && wc > d) n_b = 1'b0;"],
  ['CRC-16 wrong polynomial', "m == 2'd2 ? 32'h0000_A001", "m == 2'd2 ? 32'h0000_A003"],
  ['CRC-32 wrong start', "m == 2'd2 ? 32'h0000_FFFF : 32'hFFFF_FFFF;", "m == 2'd2 ? 32'h0000_FFFF : 32'hFFFF_FFFE;"],
  ['crcok ignores the residue', "4'd4: n_b = !fed || crc == crc_res(crcm);", "4'd4: n_b = 1'b1;"],
  ['mov osr, crc not inverted', "n_osr = ~crc[7:0];", "n_osr = crc[7:0];"],
  ['eop SE0 one bit', "n_ep = 2'd1; n_pt = {bp, 1'b0} - 6'd1;", "n_ep = 2'd1; n_pt = {1'b0, bp} - 6'd1;"],
  ['eop does not let go', "n_oe[pin] = 1'b0; n_oe[pin1] = 1'b0; n_lvl = 1'b1; n_ep = 2'd0;", "n_lvl = 1'b1; n_ep = 2'd0;"],
  ['pull x loads osr', "2'd1: n_x = tx_data;", "2'd1: n_osr = tx_data;"],
  ['pull nowait stalls', "end else if (a[3]) n_b = 1'b0;", "end else if (1'b0) n_b = 1'b0;"],
  ['mov y loads x', "4'd2: n_y = a;", "4'd2: n_x = a;"],
  ['bits ignored', "4'd7: n_ocnt = a[3:0];", "4'd7: ;"],
  ['push b pushes isr', "rx_data = {7'd0, b}; end", "rx_data = isr; end"],
  ['counters 7 bits', "2'd1: n_x = tx_data;", "2'd1: n_x = {1'b0, tx_data[6:0]};"],
];
const WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'te16-v1broken-'));
let caught = 0; const missed = [];
breaks.forEach(([what, from, to], k) => {
  if (!core.includes(from)) { console.log(`SETUP ERROR: text for "${what}" not found`); missed.push(what); return; }
  const f = path.join(WORK, `core${k}.v`);
  fs.writeFileSync(f, core.replace(from, to));
  try {
    execFileSync('node', [path.join(__dirname, 'lockstep.js'), process.argv[2] || '200'],
      { env: { ...process.env, ENGINE_V: `${f} ${path.join(SRC, 'te16_imem.v')}` }, stdio: 'pipe' });
    missed.push(what);
  } catch (e) { caught++; }
});
console.log(`v1 broken   ${caught} of ${breaks.length} deliberately broken copies of src/te16_core.v caught` + (missed.length ? '; MISSED: ' + missed.join(', ') : ''));
if (missed.length) process.exit(1);
