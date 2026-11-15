// node viz_dump.js <scenario> <outdir>: writes prog.hex inputs.hex tx.hex js.json; prints "ticks ntx late loop"
const fs = require('fs'), path = require('path');
const E = require('../lab/engine.js');
const [name, out, lateArg] = process.argv.slice(2);
const late = +(lateArg || 0);
const S = {
  uart_tx: () => ({ prog: 'uart_tx', world: E.uartTxWorld(), tx: [0x48], loop: 1 }),
  uart_rx: () => { const p = E.assemble(E.PROGRAMS.uart_rx); return { prog: 'uart_rx', world: E.uartRxWorld(0, p.div, 115200, [0x5A], 0, 200), tx: [] }; },
  spi:     () => ({ prog: 'spi', world: E.spiWorld({ sck: 0, mosi: 1, miso: 2, cs: 3 }, [0xA5]), tx: [0x9F] }),
  i2c:     () => ({ prog: 'i2c', world: E.i2cWorld({ scl: 0, sda: 1 }, 0x50, 4), tx: [0xA0, 0x42] }),
};
const s = S[name]();
const p = E.assemble(E.PROGRAMS[s.prog]);
const r = E.simulate(p, s.world, s.tx.slice(), 4000);
const h = (n, w) => n.toString(16).padStart(w, '0');
const mem = new Array(64).fill(0); p.words.forEach((w, i) => mem[i] = w);
fs.writeFileSync(path.join(out, 'prog.hex'), mem.map(w => h(w, 4)).join('\n') + '\n');
fs.writeFileSync(path.join(out, 'inputs.hex'), r.trace.map(x => h(x.seen, 2)).join('\n') + '\n');
fs.writeFileSync(path.join(out, 'tx.hex'), (s.tx.length ? s.tx : [0]).map(b => h(b, 2)).join('\n') + '\n');
fs.writeFileSync(path.join(out, 'js.json'), JSON.stringify({ src: E.PROGRAMS[s.prog], pins: p.pins, words: p.words,
  trace: r.trace.map(x => ({ pc: x.nextPc, dly: x.dly, x: x.x, y: x.y, osr: x.osr, isr: x.isr, b: x.b, oe: x.oe, out: x.out & x.oe, bus: x.bus, who: x.who })) }));
console.log(r.trace.length, s.tx.length, late, s.loop || 0);
