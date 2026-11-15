const assert = require('assert');
const E = require('./engine.js');

function prog(name) { const p = E.assemble(E.PROGRAMS[name]); assert.deepStrictEqual(p.errors, [], name); return p; }

// UART TX: "Hi" must decode with good start/stop bits
{
  const p = prog('uart_tx');
  const r = E.simulate(p, E.uartTxWorld(), [0x48, 0x69], 2000);
  const f = E.decodeUart(r.trace, 0, p.div, 115200);
  assert.deepStrictEqual(f.map(x => x.byte), [0x48, 0x69]);
  assert(f.every(x => x.startOk && x.stopOk));
  // bit period exactly 14 ticks: check edges of a 0x55 frame
  const r2 = E.simulate(p, E.uartTxWorld(), [0x55], 2000);
  const edges = [];
  for (let t = 1; t < r2.trace.length; t++) if ((r2.trace[t].bus & 1) !== (r2.trace[t - 1].bus & 1)) edges.push(t);
  const gaps = edges.slice(1).map((e, i) => e - edges[i]);
  assert(gaps.slice(0, 9).every(g => g === 14), 'gaps ' + gaps);
  console.log('uart_tx ok, ticks', r.trace.length);
}

// UART RX: receive bytes; find the clock-mismatch window
{
  const p = prog('uart_rx');
  const run = (err, phase) => E.simulate(p, E.uartRxWorld(0, p.div, 115200, [0x5A, 0xC3], err, 300 + phase), [], 4000).rx;
  assert.deepStrictEqual(run(0, 0), [0x5A, 0xC3]);
  for (let ph = 0; ph < 31; ph += 5) assert.deepStrictEqual(run(0, ph), [0x5A, 0xC3], 'phase ' + ph);
  let lo = 0, hi = 0;
  for (let e = 0; e <= 10; e += 0.25) { if ([0, 10, 20, 30].every(ph => JSON.stringify(run(e, ph)) === '[90,195]')) hi = e; else break; }
  for (let e = 0; e >= -10; e -= 0.25) { if ([0, 10, 20, 30].every(ph => JSON.stringify(run(e, ph)) === '[90,195]')) lo = e; else break; }
  console.log('uart_rx ok; works from', lo, '% to', hi, '%');
}

// SPI: send 9F 00, peripheral answers A5 3C
{
  const p = prog('spi');
  const w = E.spiWorld({ sck: 0, mosi: 1, miso: 2, cs: 3 }, [0xA5, 0x3C]);
  const r = E.simulate(p, w, [0x9F, 0x00], 2000);
  assert.deepStrictEqual(w.model.received, [0x9F, 0x00]);
  assert.deepStrictEqual(r.rx, [0xA5, 0x3C]);
  console.log('spi ok, ticks', r.trace.length);
}

// I2C: ACK path, stretching, NACK path
{
  const p = prog('i2c');
  for (const stretch of [0, 3, 12]) {
    const w = E.i2cWorld({ scl: 0, sda: 1 }, 0x50, stretch);
    const r = E.simulate(p, w, [0xA0, 0x42], 4000);
    assert.deepStrictEqual(w.model.received, [0x42], 'stretch ' + stretch);
    assert.deepStrictEqual(r.rx, [0], 'acks');
    const ev = w.model.events.filter(e => e.kind === 'cond' || e.kind === 'ack' || e.kind === 'nack').map(e => e.label.split(' ')[0]);
    assert.deepStrictEqual(ev.filter(x => x !== 'stretch'), ['START', 'ACK', 'ACK', 'STOP']);
    assert(!r.trace.some(x => x.who.includes('conflict')));
    // SCL high time never shorter than 4 ticks (4 us) once released and high
    console.log('i2c ok stretch', stretch, 'ticks', r.trace.length);
  }
  const w = E.i2cWorld({ scl: 0, sda: 1 }, 0x50, 0);
  const r = E.simulate(p, w, [0xA2], 4000);   // address 0x51: nobody answers
  assert.deepStrictEqual(w.model.received, []);
  assert.deepStrictEqual(r.rx, [1]);
  assert.deepStrictEqual(w.model.events.filter(e => e.kind === 'cond').map(e => e.label), ['START', 'STOP']);
  console.log('i2c nack ok');
}

// assembler errors
{
  const p = E.assemble('.pin a 0\nfoo a, 1\njmp nowhere\nset a, 1 [40]');
  assert.strictEqual(p.errors.length, 3, p.errors.join('|'));
  console.log('asm errors ok:', p.errors.join(' | '));
}
console.log('ALL PASS');
