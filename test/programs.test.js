// Every translator in firmware/ against independent models of the devices on both ends (no Verilog here),
// with the chip's real input delay (tools/engine.js chipLat). Every byte value goes through every program.
// Pass or fail is decided by those models and by rules measured on the wire, never by comparing with the
// program's own idea of what it sends.
// Usage: node test/programs.test.js
const fs = require('fs'), path = require('path');
const { E, ROOT, FIRMWARE, bit, source, assemble } = require('./common.js');
let checks = 0;
const ok = (c, msg) => { checks++; if (!c) { console.error('FAIL ' + msg); process.exit(1); } };
const same = (a, b, msg) => ok(JSON.stringify(a) === JSON.stringify(b), `${msg}: got ${JSON.stringify(a)}, want ${JSON.stringify(b)}`);
const load = (k, div) => assemble(div ? source(k).replace(/^\.div \d+/m, '.div ' + div) : source(k), k);
const run = (p, world, host, ticks) => E.simulate(p, world, host, ticks, { lat: E.chipLat(p.div) });
const conflict = r => r.trace.some(x => x.conflict || (x.who && x.who.includes('conflict')));
const ALL = Array.from({ length: 256 }, (_, i) => i);
const NAMES = fs.readdirSync(FIRMWARE).filter(f => f.endsWith('.asm')).map(f => f.slice(0, -4)).sort();

// ---------- the page's copies ----------
same(Object.keys(E.PROGRAMS_V1).sort(), NAMES, 'tools/engine.js PROGRAMS_V1 has every program in firmware/');
same(Object.keys(E.V1).sort(), NAMES, 'tools/engine.js V1 has a scenario for every program in firmware/');
for (const k of NAMES) same(E.PROGRAMS_V1[k], source(k), `tools/engine.js PROGRAMS_V1.${k} is a copy of firmware/${k}.asm`);
const shown = fs.readFileSync(path.join(ROOT, 'ref-only-learning', 'sim.html'), 'utf8').match(/<pre class="src" id="vsrc">([\s\S]*?)<\/pre>/)[1]
  .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
ok(shown === fs.readFileSync(path.join(ROOT, 'src', 'polyglot_core.v'), 'utf8'), 'ref-only-learning/sim.html shows src/polyglot_core.v as it is (copy the file, escaped, into <pre id="vsrc">)');

// ---------- the assembler: every word turns back into text that assembles to the same word ----------
for (const k of NAMES) {
  const p = load(k);
  ok(p.count <= E.MEM, `${k} fits in memory`);
  p.words.forEach((w, i) => {
    const text = E.disasm(w).replace(/^jmp (.*?)(\d+)( \[\d+\])?$/, (m, c, a, d) => `jmp ${c}L${a}${d || ''}`);
    const q = E.assemble(Array.from({ length: 64 }, (_, n) => `L${n}: ` + (n === 0 ? text : 'set 0, z')).join('\n'));
    ok(q.errors.length === 0 && q.words[0] === w, `${k} word ${i} (${text}) round trip`);
  });
}
// the worked example in docs/isa.md
same(E.assemble('.pin tx 0\nset tx, 0 [13]\nout tx, lsb [12]').words, [0x4D00, 0x6C00], 'encoding example');

// ---------- mov dest, src ----------
{
  const R = ['osr', 'isr', 'x', 'y'];
  for (const d of R) for (const r of R) {
    const w = E.assemble(`mov ${d}, ${r}`).words[0];
    same(E.disasm(w), `mov ${d}, ${r}`, `mov ${d}, ${r} disassembles back`);
    ok(w === (0xE300 | (R.indexOf(d) << 3) | R.indexOf(r)), `mov ${d}, ${r} is ctl 3, destination bits 5-3, source bits 2-0`);
  }
  ok(E.assemble('mov b, isr').errors.length === 1 && E.assemble('mov isr, 5').errors.length === 1, 'mov rejects a register it cannot copy and a number into isr');
  ok(E.simulate({ words: [0xE340] }, E.uartTxWorld(), [], 5).halted, 'mov with a reserved register stops the simulator');
}

// ---------- SPI to UART ----------
{
  const pins = { sck: 0, mosi: 1, miso: 2, cs: 3 }, TX = 4;
  for (const div of [1, 26]) {
    const p = load('spi_to_uart', div), w = E.spiWorld(pins, ALL), r = run(p, w, [], 256 * 270 + 30);
    const f = E.decodeUart(r.trace, TX, div, E.CLK_HZ / div / 20);
    same(f.slice(0, 256).map(x => x.byte), ALL, `spi_to_uart div ${div}: every byte from the SPI device comes out on UART, in order`);
    ok(f.slice(0, 256).every(x => x.startOk && x.stopOk), `spi_to_uart div ${div}: start and stop bits`);
    same(r.rx, [], `spi_to_uart div ${div}: nothing goes to the host`);
    ok(!conflict(r), `spi_to_uart div ${div}: no two drivers fighting`);
    const v = n => r.trace.map(x => bit(x.bus, pins[n])), sck = v('sck'), cs = v('cs'), mosi = v('mosi');
    let falls = 0;
    for (let t = 1; t < sck.length; t++) {
      if (cs[t - 1] && !cs[t]) { falls++; ok(sck[t] === 0, `spi_to_uart div ${div}: clock low when select falls`); }
      if (!cs[t]) ok(mosi[t] === 0, `spi_to_uart div ${div}: MOSI stays 0 while selected`);
    }
    ok(falls >= 256, `spi_to_uart div ${div}: one select per byte (${falls})`);
  }
  console.log(`spi_to_uart all 256 bytes from an SPI device out as UART, at 7.5 MHz / 3,000,000 baud and 288 kHz / 115,385 baud; no host (${load('spi_to_uart').count} of 64 slots)`);
}

console.log('assembler   every word of every program round-trips; mov round-trips for all 16 register pairs');
console.log(`PROGRAMS PASS (${checks} checks)`);
