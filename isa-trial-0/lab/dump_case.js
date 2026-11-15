// node dump_case.js <program> <outdir> : writes prog.hex, inputs.hex, tx.hex, js_trace.txt, and prints "ticks ntx"
const fs = require('fs'), path = require('path');
const E = require('./engine.js');
const [name, out] = process.argv.slice(2);
const p = E.assemble(E.PROGRAMS[name === 'i2c_nack' ? 'i2c' : name]);
const cases = {
  uart_tx: () => [E.uartTxWorld(), [0x48, 0x69]],
  uart_rx: () => [E.uartRxWorld(0, p.div, 115200, [0x5A, 0xC3], 2, 317), []],
  spi: () => [E.spiWorld({ sck: 0, mosi: 1, miso: 2, cs: 3 }, [0xA5, 0x3C]), [0x9F, 0x00]],
  i2c: () => [E.i2cWorld({ scl: 0, sda: 1 }, 0x50, 12), [0xA0, 0x42]],
  i2c_nack: () => [E.i2cWorld({ scl: 0, sda: 1 }, 0x50, 0), [0xA2]],
};
const prg = name === 'i2c_nack' ? E.assemble(E.PROGRAMS.i2c) : p;
const [world, tx] = cases[name]();
const r = E.simulate(prg, world, tx, 4000);
const h = (n, w) => n.toString(16).padStart(w, '0');
const mem = new Array(64).fill(0); prg.words.forEach((w, i) => mem[i] = w);
fs.writeFileSync(path.join(out, 'prog.hex'), mem.map(w => h(w, 4)).join('\n') + '\n');
fs.writeFileSync(path.join(out, 'inputs.hex'), r.trace.map(x => h(x.seen, 2)).join('\n') + '\n');
fs.writeFileSync(path.join(out, 'tx.hex'), (tx.length ? tx : [0]).map(b => h(b, 2)).join('\n') + '\n');
fs.writeFileSync(path.join(out, 'js_trace.txt'), r.trace.map(x =>
  `${x.t} pc=${x.nextPc} dly=${x.dly} x=${x.x} y=${x.y} osr=${h(x.osr, 2)} isr=${h(x.isr, 2)} b=${x.b} oe=${h(x.oe, 2)} out=${h(x.out & x.oe, 2)}`).join('\n') + '\n');
console.log(r.trace.length, tx.length);
