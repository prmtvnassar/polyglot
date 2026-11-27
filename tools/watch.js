// Live monitor for the instruction set v1 programs: assembles firmware/v1/<name>.asm, runs it against
// its protocol model (tools/engine.js V1 scenarios), and redraws whenever the program or engine.js changes.
//   node tools/watch.js all          one line per protocol
//   node tools/watch.js usb [tick]   one protocol: verdict, waveform overview, and a 1-tick-per-column
//                                    close-up starting at [tick] (default: the first activity)
//   add --once to draw once and exit (no watching)
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
const ENGINE = path.join(__dirname, 'engine.js');
const FILES = { uart_tx: 'uart_tx', uart_rx: 'uart_rx', spi: 'spi', i2c_write: 'i2c_write', i2c_read: 'i2c_read', usb: 'usb', eth: 'eth_tx' };
const TITLE = { uart_tx: 'UART send', uart_rx: 'UART receive', spi: 'SPI controller', i2c_write: 'I2C write', i2c_read: 'I2C read',
  usb: 'USB low speed (host)', eth: 'Ethernet 10BASE-T send' };
const once = process.argv.includes('--once');
const [name = 'all', from] = process.argv.slice(2).filter(a => a !== '--once');
if (name !== 'all' && !FILES[name]) { console.error('usage: node tools/watch.js all|' + Object.keys(FILES).join('|') + ' [tick]'); process.exit(1); }
const C = { blue: '\x1b[94m', yellow: '\x1b[93m', grey: '\x1b[90m', red: '\x1b[91m', green: '\x1b[92m', bold: '\x1b[1m', off: '\x1b[0m' };
const asmPath = k => path.join(ROOT, 'firmware', 'v1', FILES[k] + '.asm');

function runOne(E, k) {
  const p = E.assemble(fs.readFileSync(asmPath(k), 'utf8'));
  if (p.errors.length) return { p, err: p.errors.slice(0, 5).join('\n') };
  const S = E.V1[k], cfg = S.build(Object.fromEntries(S.controls.map(c => [c.id, c.value])), p);
  const r = E.simulate(p, cfg.world, cfg.host.slice(), cfg.ticks, { lat: cfg.lat });
  const out = Object.assign({ marks: [], events: [] }, cfg);
  const [ok, msg] = S.check(r, p, out);
  return { p, r, ok, msg, events: out.events, lat: cfg.lat };
}

// One row per pin. A column covers `per` ticks: high, low, or a change inside it. Colour = who drives.
function wave(r, p, start, cols, per) {
  const col = { engine: C.blue, both: C.blue, world: C.yellow, pullup: C.grey, conflict: C.red };
  return Object.entries(p.pins).sort((a, b) => a[1] - b[1]).map(([n, pin]) => {
    let s = '';
    for (let c = 0; c < cols; c++) {
      const a = start + c * per, b = Math.min(a + per, r.trace.length);
      if (a >= r.trace.length) break;
      const lv = new Set(), who = new Set();
      for (let t = a; t < b; t++) { lv.add((r.trace[t].bus >> pin) & 1); who.add(r.trace[t].who[pin]); }
      const w = who.has('conflict') ? 'conflict' : who.has('world') ? 'world' : who.has('engine') || who.has('both') ? 'engine' : 'pullup';
      s += col[w] + (lv.size > 1 ? '|' : lv.has(1) ? '‾' : '_') + C.off;
    }
    return n.padEnd(5) + s;
  }).join('\n');
}

function draw() {
  delete require.cache[require.resolve(ENGINE)];
  let E;
  try { E = require(ENGINE); } catch (e) { return show(`${C.red}tools/engine.js does not load:${C.off} ${e.message}`); }
  const W = Math.max(60, (process.stdout.columns || 120) - 6), stamp = new Date().toTimeString().slice(0, 8);
  if (name === 'all') {
    const rows = Object.keys(FILES).map(k => {
      let x; try { x = runOne(E, k); } catch (e) { x = { err: String(e) }; }
      const v = x.err ? `${C.red}ERROR${C.off} ${x.err.split('\n')[0]}` : `${x.ok ? C.green + 'PASS' : C.red + 'FAIL'}${C.off} ${x.msg}`;
      return `${C.bold}${TITLE[k].padEnd(24)}${C.off}${x.p ? String(x.p.count).padStart(3) + '/64' : '      '}  ${v}`.slice(0, W + 40);
    });
    return show(`${C.bold}TE-16 v1 monitor, all protocols${C.off}   ${stamp}   (instructions used / 64)\n\n${rows.join('\n\n')}`);
  }
  let x; try { x = runOne(E, name); } catch (e) { return show(`${C.red}${e.stack}${C.off}`); }
  const head = `${C.bold}${TITLE[name]}${C.off}  firmware/v1/${FILES[name]}.asm   ${stamp}`;
  if (x.err) return show(`${head}\n\n${C.red}ASSEMBLY ERROR${C.off}\n${x.err}`);
  const T = x.r.trace.length, p = x.p;
  const first = from !== undefined ? +from : Math.max(0, (x.events[0] ? x.events[0].t : 0) - 10);
  const per = Math.max(1, Math.ceil(T / W));
  const ev = x.events.slice(0, 14).map(e => `  tick ${String(e.t).padStart(5)}  ${(e.t * p.div / 60).toFixed(2).padStart(8)} us  ${e.label}`).join('\n');
  show([head, '',
    `${p.count}/64 instructions   .div ${p.div} (one tick = ${(p.div / 60 * 1000).toFixed(1)} ns)   pins seen ${x.lat} ticks late (chip)   ${T} ticks simulated`,
    `${x.ok ? C.green + 'CHECK PASSED' : C.red + 'CHECK FAILED'}${C.off}  ${x.msg}`, '',
    `${C.bold}whole run${C.off}, one column = ${per} ticks   (${C.blue}engine drives${C.off}, ${C.yellow}other side drives${C.off}, ${C.grey}nobody: pulled up${C.off}, | = changes)`,
    wave(x.r, p, 0, W, per), '',
    `${C.bold}close-up${C.off}, one column = 1 tick, from tick ${first}   (node tools/watch.js ${name} <tick> to move)`,
    wave(x.r, p, first, W, 1), '',
    `${C.bold}what the other side saw${C.off}`, ev || '  (nothing)'].join('\n'));
}

function show(text) {
  if (once) return process.stdout.write(text + '\n');
  process.stdout.write('\x1b[2J\x1b[H' + text + '\n\n' + C.grey + 'watching for changes; Ctrl+C to stop' + C.off + '\n');
}

if (once) { draw(); return; }
let timer = null;
const again = () => { clearTimeout(timer); timer = setTimeout(draw, 150); };
for (const f of [ENGINE, ...(name === 'all' ? Object.keys(FILES).map(asmPath) : [asmPath(name)])]) fs.watch(f, again);
process.stdout.on('resize', again);
draw();
