const fs = require('fs');
const META = {
  uart_tx: { label: 'UART TX', what: "Sends 'H' (0x48) on tx. The host's byte arrives 40 clocks late, so the first pull stalls." },
  uart_rx: { label: 'UART RX', what: 'Receives 0x5A on rx. wait 0, rx stalls until the start bit arrives.' },
  spi:     { label: 'SPI',     what: 'Sends 0x9F on MOSI while the peripheral answers 0xA5 on MISO.' },
  i2c:     { label: 'I2C',     what: 'Writes 0x42 to address 0x50. The target holds SCL low for 4 extra ticks after the address ACK.' },
};
const data = {};
for (const s in META) {
  const d = `run/${s}-viz/`;
  const js = JSON.parse(fs.readFileSync(d + 'js.json'));
  const loop = s === 'uart_tx';
  const rows = fs.readFileSync(d + 'rtl.txt', 'utf8').trim().split('\n').map(l => l.split(' '));
  const H = new Set([4, 11, 12, 14, 15, 16, 23]);
  const clocks = rows.map(r => r.slice(1).map((v, i) => H.has(i + 1) ? parseInt(v, 16) : +v));
  // pin level and who drives it, per clock
  let k = 0; const lv = [], wm = [], pm = [];
  rows.forEach((r, c) => {
    if (loop) {
      const oe = parseInt(r[16], 16), out = parseInt(r[15], 16);
      lv.push(((oe & 1) ? (out & 1) : 1) | 0xfe); wm.push(0); pm.push(0xff & ~(oe & 1 ? 1 : 0));
    } else {
      const t = k > 0 ? js.trace[k - 1] : null;
      lv.push(t ? t.bus : 0xff);
      let w = 0, p = 0;
      if (t) t.who.forEach((x, i) => { if (x === 'world' || x === 'both') w |= 1 << i; if (x === 'pullup') p |= 1 << i; });
      else p = 0xff;
      wm.push(w); pm.push(p);
    }
    if (r[2] === '1') k++;
  });
  data[s] = { ...META[s], src: js.src, pins: js.pins, words: js.words, clocks, lv, wm, pm };
}
let html = fs.readFileSync('viz.src.html', 'utf8');
html = html.replace('{{ENGINE}}', () => fs.readFileSync('../lab/engine.js', 'utf8'))
  .replace('{{DATA}}', () => JSON.stringify(data))
  .replace('{{VERILOG}}', () => JSON.stringify(fs.readFileSync('../lab/te16_core.v', 'utf8')));
fs.writeFileSync('core.html', html);
console.log('built', html.length, 'bytes;', Object.entries(data).map(([k, v]) => k + ' ' + v.clocks.length).join(', '));
