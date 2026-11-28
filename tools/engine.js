// TE-16 teaching engine: assembler, cycle model, and independent protocol models.
// The same file runs in the browser (ref-only-learning/sim.html loads it directly) and in node (test/engine/).
//
// Instruction set v1 (2026-11-26, docs/isa.md section 11) adds to v0 only in bits v0 leaves at 0,
// so every v0 program assembles to the same words and runs the same way:
//   side-set            .side name N [od]: every instruction also drives pin N (bit 12; delays 0-15)
//   out ..., pair|crc|rep   pair: also drive pin+1 opposite; crc: feed the bit to the CRC unit;
//                       rep: repeat until OSR is empty (one instruction sends a byte)
//   in ..., crc|rep     crc: feed the CRC unit; rep: repeat until a byte is complete
//   set ..., both       also set pin+1 the same way, in the same tick
//   wait lvl|change, pin [, N]   change: wait for the opposite of the last level read; N: give up after N ticks
//   pull [x|y] [, nowait]        load a counter from the host; nowait: never stall, b = 1 if a byte came
//   instruction 7 (ctl), sub-operation in bits 11-8, operand in bits 7-0, no delay:
//     mov osr|x|y, n   mov osr, crc   crc off|usb5|usb16|eth   crcok   code mode, P [, level]
//     bits n   eop pin   push b   (side configuration, inserted by the assembler)
//   The line coder (code): none, nrzi (USB: 0 flips the line, a 0 after six 1s), manchester (Ethernet),
//   hunt (nrzi that first skips a USB SYNC). With P > 0, in and out wait for the bit clock (one bit
//   every P ticks), and a waiting in re-centres on every edge it sees.
(function (root) {
  'use strict';
  const CLK_HZ = 60e6;
  const MEM = 64;
  const OP = { jmp: 0, wait: 1, set: 2, out: 3, in: 4, ld: 5, fifo: 6, ctl: 7 };
  const COND = { '': 0, 'x--': 1, 'y--': 2, b: 3 };
  const NAMES = ['jmp', 'wait', 'set', 'out', 'in', 'ld', 'fifo', 'ctl'];
  const CTL = { movosr: 0, movx: 1, movy: 2, crc: 3, crcok: 4, movcrc: 5, code: 6, bits: 7, eop: 8, pushb: 9, side: 10 };
  const CRC_MODE = { off: 0, usb5: 1, usb16: 2, eth: 3 };
  const CODE_MODE = { none: 0, nrzi: 1, manchester: 2, hunt: 3 };
  // CRC unit: reflected polynomials, start values, widths, and the value left after a message plus its
  // CRC has gone through (RevEng catalogue: CRC-5/USB, CRC-16/USB, CRC-32/ISO-HDLC).
  const CRC_POLY = [0, 0x14, 0xA001, 0xEDB88320], CRC_INIT = [0, 0x1F, 0xFFFF, 0xFFFFFFFF];
  const CRC_WIDTH = [0, 5, 16, 32], CRC_RESIDUE = [0, 0x06, 0xB001, 0xDEBB20E3];
  // On the chip a pin change reaches the engine 2 clocks late (pin_sync.v) on top of the 1-tick
  // registered input the cycle model always has. In ticks that is 1 + ceil(2 / div).
  const chipLat = div => 1 + Math.ceil(2 / Math.max(1, div));

  // ---------- assembler: two passes, like DDCA 6.5.4 ----------
  const num = s => /^0x[0-9a-f]+$/i.test(s) ? parseInt(s, 16) : /^\d+$/.test(s) ? +s : NaN;
  function assemble(src) {
    const labels = {}, pins = {}, items = [], errors = [];
    let div = 1, side = null;
    src.split('\n').forEach((raw, i) => {
      let line = raw.replace(/;.*$/, '').trim();
      let m;
      while ((m = line.match(/^([A-Za-z_]\w*):\s*/))) {
        const name = m[1].toLowerCase();   // names are not case-sensitive (operands are lowercased below)
        if (name in labels) errors.push(`line ${i + 1}: label "${m[1]}" defined twice`);
        labels[name] = items.length;
        line = line.slice(m[0].length);
      }
      if (!line) return;
      if (line[0] === '.') {
        const p = line.split(/\s+/);
        const name = /^[A-Za-z_]\w*$/.test(p[1] || '') && /^[0-7]$/.test(p[2] || '');
        if (p[0] === '.div' && /^\d+$/.test(p[1]) && +p[1] >= 1 && +p[1] <= 65535) div = +p[1];
        else if (p[0] === '.pin' && name && p.length === 3) pins[p[1].toLowerCase()] = +p[2];
        else if (p[0] === '.side' && name && !items.length && (p.length === 3 || (p.length === 4 && p[3].toLowerCase() === 'od'))) {
          pins[p[1].toLowerCase()] = +p[2]; side = { pin: +p[2], od: p.length === 4 };
        } else errors.push(`line ${i + 1}: bad directive "${line}" (use .div N, .pin name 0-7 or .side name 0-7 [od] before the first instruction)`);
        return;
      }
      let delay = null, sv = null;
      m = line.match(/\[\s*(\d+)\s*\]\s*$/);
      if (m) { delay = +m[1]; line = line.slice(0, m.index).trim(); }
      m = line.match(/\s+side\s+([01])$/i);
      if (m) { sv = +m[1]; line = line.slice(0, m.index).trim(); }
      const sp = line.search(/\s/);
      const mnem = (sp < 0 ? line : line.slice(0, sp)).toLowerCase();
      const args = sp < 0 ? [] : line.slice(sp).split(',').map(s => s.trim().toLowerCase()).filter(Boolean);
      items.push({ line: i, mnem, args, delay, sv });
    });
    // Side-set is switched on by the program itself: a ctl instruction in slot 0, before everything else.
    if (side) {
      for (const k in labels) labels[k]++;
      items.unshift({ line: -1, mnem: '.side', args: [], delay: null, sv: 0 });
    }
    if (items.length > MEM) errors.push(`program has ${items.length} instructions; memory holds ${MEM}`);

    const words = [];
    const maxDelay = side ? 15 : 31;
    const pinOf = s => {
      if (s in pins) return pins[s];
      if (/^[0-7]$/.test(s)) return +s;
      throw `unknown pin "${s}" (declare it with .pin ${s} N)`;
    };
    const dir = s => { if (s === 'lsb') return 0; if (s === 'msb') return 1; throw `expected lsb or msb, got "${s}"`; };
    const want = (it, n) => { if (it.args.length !== n) throw `${it.mnem} takes ${n} operand${n === 1 ? '' : 's'}`; };
    const flags = (it, from, allowed) => {
      const f = {};
      for (const a of it.args.slice(from)) { if (!allowed.includes(a) || f[a]) throw `unknown or repeated flag "${a}" (allowed: ${allowed.join(', ')})`; f[a] = 1; }
      return f;
    };
    const imm = (s, max) => { const v = num(s); if (!(v >= 0 && v <= max)) throw `"${s}" must be a number 0-${max}`; return v; };
    for (const it of items) {
      try {
        let delay = it.delay || 0, op, a, sub = null;
        if (delay > maxDelay) throw `delay [${delay}] too large; the field holds 0-${maxDelay}${side ? ' (side-set uses its top bit)' : ''}`;
        if (side && it.sv === null) throw 'this program has .side, so every instruction needs "side 0" or "side 1"';
        if (!side && it.sv !== null) throw '"side" needs a .side line at the top of the program';
        switch (it.mnem) {
          case '.side': sub = CTL.side; a = 0x10 | (side.od << 3) | side.pin; break;
          case 'jmp': {
            let cond = '', target;
            if (it.args.length === 1) target = it.args[0];
            else { want(it, 2); cond = it.args[0]; target = it.args[1]; }
            if (!(cond in COND)) throw `unknown condition "${cond}" (use x--, y-- or b)`;
            if (!(target in labels)) throw `unknown label "${target}"`;
            op = OP.jmp; a = (COND[cond] << 6) | labels[target]; break;
          }
          case 'wait': {
            if (it.args.length !== 2 && it.args.length !== 3) throw 'wait takes level (0, 1 or change), pin [, most ticks]';
            const lv = it.args[0];
            if (!/^(0|1|change)$/.test(lv)) throw 'wait level must be 0, 1 or change';
            op = OP.wait; a = (lv === 'change' ? 1 << 5 : +lv << 3) | pinOf(it.args[1]);
            if (it.args.length === 3) {
              const n = num(it.args[2]);
              if (!(n >= 1 && n <= maxDelay + 1)) throw `time limit must be 1-${maxDelay + 1} ticks`;
              if (it.delay !== null) throw 'a wait with a time limit cannot also have [n]: the limit uses the delay field';
              a |= 1 << 4; delay = n - 1;
            }
            break;
          }
          case 'set': {
            if (it.args.length !== 2 && !(it.args.length === 3 && it.args[2] === 'both')) throw 'set takes pin, 0|1|z [, both]';
            const mode = { '0': 0, '1': 1, z: 2 }[it.args[1]];
            if (mode === undefined) throw 'set value must be 0, 1 or z';
            op = OP.set; a = ((it.args.length === 3) << 5) | (mode << 3) | pinOf(it.args[0]); break;
          }
          case 'out': {
            if (it.args.length < 2) throw 'out takes pin, lsb|msb [, od|pair] [, crc] [, rep]';
            const f = flags(it, 2, ['od', 'pair', 'crc', 'rep']);
            if (f.od && f.pair) throw 'out cannot be both od and pair';
            op = OP.out; a = (f.rep << 7) | (f.crc << 6) | (f.pair << 5) | (f.od << 4) | (dir(it.args[1]) << 3) | pinOf(it.args[0]);
            break;
          }
          case 'in': {
            if (it.args.length < 2) throw 'in takes pin, lsb|msb [, crc] [, rep]';
            const f = flags(it, 2, ['crc', 'rep']);
            op = OP.in; a = ((f.rep | 0) << 5) | ((f.crc | 0) << 4) | (dir(it.args[1]) << 3) | pinOf(it.args[0]); break;
          }
          case 'ld': {
            want(it, 2);
            const reg = { x: 0, y: 1 }[it.args[0]];
            if (reg === undefined) throw 'ld register must be x or y';
            op = OP.ld; a = (reg << 7) | imm(it.args[1], 127); break;
          }
          case 'pull': {
            const rest = it.args.filter(s => s !== 'nowait');
            if (rest.length > 1 || it.args.length - rest.length > 1) throw 'pull takes [x|y] [, nowait]';
            const reg = { undefined: 0, x: 1, y: 2 }[rest[0]];
            if (reg === undefined) throw 'pull loads OSR, x or y';
            op = OP.fifo; a = ((rest.length !== it.args.length) << 3) | (reg << 1); break;
          }
          case 'push':
            if (it.args.length === 1 && it.args[0] === 'b') { sub = CTL.pushb; a = 0; break; }
            want(it, 0); op = OP.fifo; a = 1; break;
          case 'mov': {
            want(it, 2);
            const r = it.args[0];
            if (r === 'osr' && it.args[1] === 'crc') { sub = CTL.movcrc; a = 0; break; }
            sub = { osr: CTL.movosr, x: CTL.movx, y: CTL.movy }[r];
            if (sub === undefined) throw 'mov loads osr, x or y';
            a = imm(it.args[1], 255); break;
          }
          case 'crc': want(it, 1); if (!(it.args[0] in CRC_MODE)) throw 'crc mode is off, usb5, usb16 or eth'; sub = CTL.crc; a = CRC_MODE[it.args[0]]; break;
          case 'crcok': want(it, 0); sub = CTL.crcok; a = 0; break;
          case 'code': {
            if (it.args.length < 2 || it.args.length > 3) throw 'code takes mode, ticks per bit [, starting level]';
            if (!(it.args[0] in CODE_MODE)) throw 'code mode is none, nrzi, manchester or hunt';
            const lvl = it.args.length === 3 ? imm(it.args[2], 1) : 1;
            sub = CTL.code; a = (imm(it.args[1], 31) << 3) | (lvl << 2) | CODE_MODE[it.args[0]]; break;
          }
          case 'bits': want(it, 1); sub = CTL.bits; a = imm(it.args[0], 8); break;
          case 'eop': want(it, 1); sub = CTL.eop; a = pinOf(it.args[0]); break;
          default: throw `unknown instruction "${it.mnem}"`;
        }
        if (sub !== null) {
          if (it.delay !== null) throw `${it.mnem} takes no [delay]: its delay field holds the sub-operation`;
          op = OP.ctl; delay = sub;
        }
        const field = side ? (it.sv << 4) | delay : delay;
        words.push((op << 13) | (field << 8) | a);
      } catch (e) {
        errors.push(`line ${it.line + 1}: ${e}`);
        words.push(0);
      }
    }
    const lineOfAddr = items.map(it => it.line);
    return { words, errors, labels, pins, div, side, lineOfAddr, count: items.length };
  }

  function disasm(w, pinNames, side) {
    const op = w >> 13, a = w & 255;
    const d = side ? (w >> 8) & 15 : (w >> 8) & 31, sv = (w >> 12) & 1, sub = (w >> 8) & 15;
    const pn = p => (pinNames && pinNames[p]) || String(p);
    const timed = op === 1 && (a >> 4) & 1;
    const sd = side ? ` side ${sv}` : '';
    const tail = sd + (d && !timed && op !== 7 ? ` [${d}]` : '');
    const fl = (...f) => f.filter(Boolean).map(s => ', ' + s).join('');
    switch (op) {
      case 0: return `jmp ${['', 'x--, ', 'y--, ', 'b, '][a >> 6]}${a & 63}${tail}`;
      case 1: return `wait ${(a >> 5) & 1 ? 'change' : (a >> 3) & 1}, ${pn(a & 7)}${timed ? ', ' + (d + 1) : ''}${tail}`;
      case 2: return `set ${pn(a & 7)}, ${['0', '1', 'z', '?'][(a >> 3) & 3]}${fl((a >> 5) & 1 && 'both')}${tail}`;
      case 3: return `out ${pn(a & 7)}, ${(a >> 3) & 1 ? 'msb' : 'lsb'}${fl((a >> 5) & 1 ? 'pair' : (a >> 4) & 1 && 'od', (a >> 6) & 1 && 'crc', (a >> 7) && 'rep')}${tail}`;
      case 4: return `in ${pn(a & 7)}, ${(a >> 3) & 1 ? 'msb' : 'lsb'}${fl((a >> 4) & 1 && 'crc', (a >> 5) & 1 && 'rep')}${tail}`;
      case 5: return `ld ${a >> 7 ? 'y' : 'x'}, ${a & 127}${tail}`;
      case 6: return (a & 1 ? 'push' : 'pull' + ['', ' x', ' y', ' ?'][(a >> 1) & 3] + ((a >> 3) & 1 ? ((a >> 1) & 3 ? ',' : '') + ' nowait' : '')) + tail;
      default: {
        const s = ['mov osr, ' + a, 'mov x, ' + a, 'mov y, ' + a, 'crc ' + ['off', 'usb5', 'usb16', 'eth'][a & 3], 'crcok', 'mov osr, crc',
          `code ${['none', 'nrzi', 'manchester', 'hunt'][a & 3]}, ${a >> 3}, ${(a >> 2) & 1}`, 'bits ' + a, 'eop ' + pn(a & 7), 'push b',
          `side-set on pin ${a & 7}${(a >> 3) & 1 ? ' od' : ''}${(a >> 4) & 1 ? '' : ' (off)'}`][sub];
        return (s || 'halt') + sd;
      }
    }
  }

  // ---------- cycle model ----------
  // One loop iteration = one tick (clk / div). Every executed instruction takes 1 + delay ticks.
  // wait, pull and paced in/out stall (repeat the same tick) until ready.
  // Inputs read at tick t see the bus as resolved at tick t - lat (default 1: a registered input).
  // Pass opts.lat = chipLat(div) to see pins as late as the chip does. opts.lite keeps only
  // { bus, conflict } per tick, for runs of millions of ticks.
  // tools/engine.js and src/te16_core.v must do exactly the same thing on every tick:
  // test/engine/lockstep.js compares them register by register.
  function simulate(prog, world, hostBytes, maxTicks, opts) {
    const lat = (opts && opts.lat) || 1, lite = !!(opts && opts.lite);
    const mem = new Array(MEM).fill(0);
    prog.words.forEach((w, i) => { mem[i] = w; });
    const st = { pc: 0, dly: 0, x: 0, y: 0, osr: 0, isr: 0, b: 0, out: 0, oe: 0, last: 0, wc: 0,
      sen: 0, spin: 0, sod: 0,                               // side-set configuration
      mode: 0, P: 0, lvl: 0, prev: 1, ones: 0, icnt: 0, ocnt: 0, pt: 0, ep: 0,  // line coder and bit clock
      mpend: 0, mpin: 0, mpair: 0,                           // Manchester: second half still to come
      crcm: 0, crc: 0, crem: 0, fed: 0 };                    // CRC unit
    const txq = hostBytes.slice(), rx = [], hist = [];
    const trace = [];
    let idle = 0, halted = false;
    const bitAt = (v, p) => (v >> (p & 7)) & 1;
    const half1 = () => Math.max(0, (st.P >> 1) - 1);   // ticks until half a bit from now
    const drive = (p, v) => { st.oe |= 1 << p; st.out = (st.out & ~(1 << p)) | (v << p); };
    const crcFeed = bit => {
      if (!st.crcm) return;
      const fb = (st.crc ^ bit) & 1;
      st.crc = ((st.crc >>> 1) ^ (fb ? CRC_POLY[st.crcm] : 0)) >>> 0;
      st.fed = 1;
    };
    for (let t = 0; t < maxTicks; t++) {
      const seen = t - lat >= 0 ? hist[t - lat] : 0xff;   // everything pulled up before tick 0
      const rec = lite ? {} : { t, seen, txValid: txq.length > 0 };
      const pt0 = st.pt;
      let ptNext = pt0 > 0 ? pt0 - 1 : 0, timing = false;
      // Manchester: the middle of the bit, half a bit clock after the out
      if (st.mpend && pt0 === (st.P >> 1)) {
        const m = (1 << st.mpin) | (st.mpair ? 1 << ((st.mpin + 1) & 7) : 0);
        st.out ^= m; st.mpend = 0;
      }
      if (st.dly > 0) { st.dly--; rec.kind = 'delay'; rec.pc = st.last; }
      else {
        const pc = st.pc, w = mem[pc], op = w >> 13, a = w & 255;
        const d = st.sen ? (w >> 8) & 15 : (w >> 8) & 31, sv = (w >> 12) & 1, sub = (w >> 8) & 15;
        const pin = a & 7, inbit = bitAt(seen, pin), paced = st.P !== 0 && (op === 3 || op === 4);
        let next = (pc + 1) % MEM, stall = false, post = d, hold = false, sen = st.sen;
        const prevIn = st.prev;                      // what the last in saw on its pin
        if (op === 4) st.prev = inbit;
        if (paced && pt0 !== 0) {
          stall = true; timing = true;
          // a waiting in re-centres on an edge: the next sample comes half a bit after it
          if (op === 4 && inbit !== prevIn) ptNext = half1();
        } else switch (op) {
          case 0: {
            const c = a >> 6;
            const take = c === 0 || (c === 1 && st.x !== 0) || (c === 2 && st.y !== 0) || (c === 3 && st.b === 1);
            if (take && c === 1) st.x--;
            if (take && c === 2) st.y--;
            if (take) next = a & 63;
            break;
          }
          case 1: {
            const timed = (a >> 4) & 1, change = (a >> 5) & 1;
            const want = change ? st.lvl ^ 1 : (a >> 3) & 1;
            if (timed) post = 0;                       // the delay field is the time limit
            if (inbit === want) { if (timed) st.b = 1; if (change && st.P) ptNext = half1(); }
            else if (timed && st.wc >= d) st.b = 0;    // gave up after d + 1 ticks
            else { stall = true; if (timed) { st.wc++; timing = true; } }
            break;
          }
          case 2: {
            const mode = (a >> 3) & 3;
            for (const q of (a >> 5) & 1 ? [pin, (pin + 1) & 7] : [pin]) {
              if (mode === 2) st.oe &= ~(1 << q);
              else if (mode < 2) drive(q, mode);
            }
            break;
          }
          case 3: {
            const msb = (a >> 3) & 1, od = (a >> 4) & 1, pair = (a >> 5) & 1, crc = (a >> 6) & 1, rep = a >> 7;
            const q = (pin + 1) & 7;
            if ((st.mode & 1) && st.ones === 6) {        // NRZI (modes 1 and 3): a 0 after six 1s; no data used
              st.lvl ^= 1; drive(pin, st.lvl); if (pair) drive(q, st.lvl ^ 1);
              st.ones = 0; hold = true;
            } else {
              const bit = msb ? (st.osr >> 7) & 1 : st.osr & 1;
              st.osr = msb ? (st.osr << 1) & 255 : st.osr >> 1;
              if (st.ocnt) st.ocnt--;
              if (crc) crcFeed(bit);
              if (st.mode & 1) {
                st.lvl = bit ? st.lvl : st.lvl ^ 1;
                st.ones = bit ? st.ones + 1 : 0;
                drive(pin, st.lvl); if (pair) drive(q, st.lvl ^ 1);
              } else if (st.mode === 2) {                // Manchester: first half is the opposite of the bit
                drive(pin, bit ^ 1); if (pair) drive(q, bit);
                st.mpend = 1; st.mpin = pin; st.mpair = pair;
              } else if (od) { st.out &= ~(1 << pin); if (bit) st.oe &= ~(1 << pin); else st.oe |= 1 << pin; }
              else { drive(pin, bit); if (pair) drive(q, bit ^ 1); }
              hold = rep && st.ocnt !== 0;
            }
            if (paced) ptNext = st.P - 1;
            break;
          }
          case 4: {
            const msb = (a >> 3) & 1, crc = (a >> 4) & 1, rep = (a >> 5) & 1;
            const shift = v => { st.isr = msb ? ((st.isr << 1) | v) & 255 : (st.isr >> 1) | (v << 7); };
            let done = false;
            if (st.mode & 1) {
              const se0 = !inbit && !bitAt(seen, pin + 1);
              st.b = se0 ? 1 : 0;
              if (se0) done = true;
              else {
                const v = inbit === st.lvl ? 1 : 0;
                if (st.mode === 3) { if (v) st.mode = 1; st.ones = 0; }          // skip SYNC up to its last bit
                else if (st.ones === 6) st.ones = 0;                         // a stuffed 0: drop it
                else {
                  shift(v); st.ones = v ? st.ones + 1 : 0; if (crc) crcFeed(v);
                  st.icnt = (st.icnt + 1) & 7;
                  if (!st.icnt) { rx.push(st.isr); rec.pushed = st.isr; st.isr = 0; done = true; }   // a whole byte: to the host
                }
              }
              st.lvl = inbit;
            } else {
              shift(inbit); st.b = inbit; st.lvl = inbit; if (crc) crcFeed(inbit);
              st.icnt = (st.icnt + 1) & 7; done = st.icnt === 0;
            }
            hold = rep && !done;
            if (paced) ptNext = st.P - 1;
            break;
          }
          case 5: if (a >> 7) st.y = a & 127; else st.x = a & 127; break;
          case 6: {
            const reg = (a >> 1) & 3, nowait = (a >> 3) & 1;
            if (a & 1) { rx.push(st.isr); rec.pushed = st.isr; st.isr = 0; st.icnt = 0; }
            else if (txq.length) {
              const v = txq.shift(); rec.pulled = v;
              if (reg === 1) st.x = v; else if (reg === 2) st.y = v; else { st.osr = v; st.ocnt = 8; }
              if (nowait) st.b = 1;
            } else if (nowait) st.b = 0;
            else stall = true;
            break;
          }
          default: {
            post = 0;
            switch (sub) {
              case 0: st.osr = a; st.ocnt = 8; break;
              case 1: st.x = a; break;
              case 2: st.y = a; break;
              case 3: st.crcm = a & 3; st.crc = CRC_INIT[st.crcm]; st.crem = CRC_WIDTH[st.crcm]; st.fed = 0; break;
              case 4: st.b = (!st.fed || st.crc === CRC_RESIDUE[st.crcm]) ? 1 : 0; break;
              case 5: { const n = Math.min(8, st.crem); st.osr = ~st.crc & 255; st.crc >>>= 8; st.crem -= n; st.ocnt = n; break; }
              case 6: st.mode = a & 3; st.lvl = (a >> 2) & 1; st.P = a >> 3; st.ones = 0; st.icnt = 0; break;
              case 7: st.ocnt = a & 15; break;
              case 8: {                                   // end of a USB packet: SE0, SE0, J, then let go
                const q = (pin + 1) & 7;
                if (pt0 !== 0) { stall = true; timing = true; }
                else if (st.ep === 0 && (st.mode & 1) && st.ones === 6) {
                  st.lvl ^= 1; drive(pin, st.lvl); drive(q, st.lvl ^ 1); st.ones = 0; ptNext = (st.P - 1) & 63; stall = true; timing = true;
                } else if (st.ep === 0) { drive(pin, 0); drive(q, 0); st.ep = 1; ptNext = (2 * st.P - 1) & 63; stall = true; timing = true; }
                else if (st.ep === 1) { drive(pin, 1); drive(q, 0); st.ep = 2; ptNext = (st.P - 1) & 63; stall = true; timing = true; }
                else { st.oe &= ~((1 << pin) | (1 << q)); st.lvl = 1; st.ep = 0; }
                break;
              }
              case 9: rx.push(st.b); rec.pushed = st.b; break;
              case 10: st.sen = (a >> 4) & 1; st.spin = a & 7; st.sod = (a >> 3) & 1; break;
              default: stall = true; halted = true;
            }
          }
        }
        // side-set: on every tick the instruction is tried, stalled or not; it wins over the instruction's own pin write
        if (sen) {
          const m = 1 << st.spin;
          if (st.sod) { st.out &= ~m; if (sv) st.oe &= ~m; else st.oe |= m; }
          else { st.oe |= m; st.out = (st.out & ~m) | (sv << st.spin); }
        }
        rec.pc = pc;
        if (stall) rec.kind = 'stall';
        else { rec.kind = 'exec'; st.dly = post; st.pc = hold ? pc : next; st.last = pc; st.wc = 0; }
      }
      st.pt = ptNext;
      // resolve the bus: the engine's drive plus whatever the outside world drives
      const ext = world.drive(t);
      let v = 0, bad = false;
      const who = lite ? null : [];
      for (let p = 0; p < 8; p++) {
        const eng = (st.oe >> p) & 1 ? ((st.out >> p) & 1) : null;
        let e = ext[p];                   // undefined, 'low', 0, 1, or 'pd' (a weak pull-down)
        let val, w;
        if (e === 'pd') e = eng === null ? 'pd' : undefined;
        if (e === 'pd') { val = 0; w = 'pullup'; }
        else if (eng !== null && e !== undefined) {
          val = (eng === 0 || e === 'low' || e === 0) ? 0 : 1;
          w = (eng === 0 && (e === 'low' || e === 0)) ? 'both' : (eng === 0 ? 'engine' : (val === 0 ? 'conflict' : 'engine'));
        } else if (eng !== null) { val = eng; w = 'engine'; }
        else if (e !== undefined) { val = e === 'low' ? 0 : e; w = 'world'; }
        else { val = 1; w = 'pullup'; }
        v |= val << p;
        if (w === 'conflict') bad = true;
        if (!lite) who.push(w);
      }
      hist.push(v);
      world.observe(t, v);
      if (lite) { trace.push({ bus: v, conflict: bad }); }
      else {
        rec.who = who;
        Object.assign(rec, { bus: v, x: st.x, y: st.y, osr: st.osr, isr: st.isr, b: st.b, out: st.out, oe: st.oe, nextPc: st.pc, dly: st.dly,
          pt: st.pt, lvl: st.lvl, ones: st.ones, icnt: st.icnt, ocnt: st.ocnt, crc: st.crc, ep: st.ep });
        trace.push(rec);
      }
      if (halted) { if (!lite) rec.halt = true; break; }
      idle = (rec.kind === 'stall' && !timing && txq.length === 0 && world.quiet(t)) ? idle + 1 : 0;   // a timed wait is not stuck
      if (idle > 24) break;
    }
    return { trace, rx, halted };
  }

  // ---------- independent protocol models (written from the protocol rules, not from the programs) ----------
  const bitOf = (bus, p) => (bus >> p) & 1;
  const conflict = r => r.trace.some(x => x.who.includes('conflict'));

  // UART receiver used as a checker for TX: find the start edge, sample mid-bit.
  function decodeUart(trace, pin, div, baud) {
    const bitClk = CLK_HZ / baud, frames = [];
    let t = 1;
    while (t < trace.length) {
      if (bitOf(trace[t - 1].bus, pin) === 1 && bitOf(trace[t].bus, pin) === 0) {
        const edge = t * div, bits = [], ticks = [];
        let ok = true;
        for (let k = 0; k < 10; k++) {
          const st = Math.floor((edge + (k + 0.5) * bitClk) / div);
          if (st >= trace.length) { ok = false; break; }
          bits.push(bitOf(trace[st].bus, pin)); ticks.push(st);
        }
        if (!ok) break;
        let byte = 0;
        for (let k = 0; k < 8; k++) byte |= bits[k + 1] << k;
        frames.push({ start: t, byte, startOk: bits[0] === 0, stopOk: bits[9] === 1, ticks, bits });
        t = ticks[9] + 1;
      } else t++;
    }
    return frames;
  }

  function uartTxWorld() {
    return { drive: () => [], observe() {}, quiet: () => true };
  }

  // A UART transmitter with its own clock, possibly mismatched by errPct.
  function uartRxWorld(pin, div, baud, bytes, errPct, startClk) {
    const bitClk = (CLK_HZ / baud) / (1 + errPct / 100);
    const frameClk = 11 * bitClk;            // 10 bits + one idle bit between frames
    const end = startClk + bytes.length * frameClk;
    return {
      bitClk,
      level(c) {
        if (c < startClk || c >= end) return 1;
        const f = Math.floor((c - startClk) / frameClk);
        const k = Math.floor((c - startClk - f * frameClk) / bitClk);
        if (k === 0) return 0;
        if (k >= 1 && k <= 8) return (bytes[f] >> (k - 1)) & 1;
        return 1;
      },
      drive(t) { const e = []; e[pin] = this.level(t * div); return e; },
      observe() {},
      quiet(t) { return t * div > end; },
    };
  }

  // SPI mode 0 peripheral: MISO changes after SCK falls (and when CS falls), MOSI is sampled when SCK rises.
  // It answers with responses[0], [1], ... in turn; the next byte is loaded after every 8th rising edge,
  // so it also works when select stays low for several bytes.
  function spiWorld(pins, responses) {
    const resp = k => responses.length ? responses[k % responses.length] : 0xff;
    const m = { cs: 1, sck: 0, k: 0, cur: resp(0), pending: null, outIdx: 0, rxBits: 0, rxCount: 0, received: [], events: [] };
    const takeNext = () => { if (m.pending !== null) { m.cur = m.pending; m.pending = null; m.outIdx = 0; return true; } return false; };
    return {
      model: m,
      drive() { const e = []; if (m.cs === 0) e[pins.miso] = (m.cur >> (7 - Math.min(m.outIdx, 7))) & 1; return e; },
      observe(t, bus) {
        const cs = bitOf(bus, pins.cs), sck = bitOf(bus, pins.sck);
        if (m.cs === 1 && cs === 0) { takeNext(); m.outIdx = 0; m.rxBits = 0; m.rxCount = 0; m.events.push({ t, label: 'CS low' }); }
        if (cs === 0 && m.sck === 0 && sck === 1) {
          m.rxBits = ((m.rxBits << 1) | bitOf(bus, pins.mosi)) & 255;
          m.events.push({ t, label: String(bitOf(bus, pins.mosi)), kind: 'bit' });
          if (++m.rxCount === 8) {
            m.received.push(m.rxBits); m.events.push({ t, label: 'got 0x' + hex2(m.rxBits), kind: 'byte' });
            m.rxCount = 0; m.pending = resp(++m.k);   // shown from the next falling edge on
          }
        }
        if (cs === 0 && m.sck === 1 && sck === 0 && !takeNext()) m.outIdx++;
        if (m.cs === 0 && cs === 1) m.events.push({ t, label: 'CS high' });
        m.cs = cs; m.sck = sck;
      },
      quiet: () => m.cs === 1,
    };
  }

  // I2C target (peripheral) at address addr7: ACKs its address and every data byte,
  // optionally stretches SCL after acknowledging the address.
  function i2cWorld(pins, addr7, stretchTicks) {
    const m = { scl: 1, sda: 1, state: 'idle', n: 0, sh: 0, ackPhase: false, matched: false, isAddr: false,
      sdaLow: false, holdUntil: -1, received: [], events: [] };
    return {
      model: m,
      drive(t) {
        const e = [];
        if (m.sdaLow) e[pins.sda] = 'low';
        if (t <= m.holdUntil) e[pins.scl] = 'low';
        return e;
      },
      observe(t, bus) {
        const scl = bitOf(bus, pins.scl), sda = bitOf(bus, pins.sda);
        if (m.scl === 1 && scl === 1 && m.sda !== sda) {
          if (sda === 0) { m.state = 'addr'; m.n = 0; m.sh = 0; m.ackPhase = false; m.events.push({ t, label: 'START', kind: 'cond' }); }
          else { m.state = 'idle'; m.sdaLow = false; m.events.push({ t, label: 'STOP', kind: 'cond' }); }
        }
        if (m.scl === 0 && scl === 1 && (m.state === 'addr' || m.state === 'data' || m.state === 'ignore')) {
          if (!m.ackPhase) { m.sh = ((m.sh << 1) | sda) & 255; m.n++; m.events.push({ t, label: String(sda), kind: 'bit' }); }
          else m.events.push({ t, label: sda ? 'NACK' : 'ACK', kind: sda ? 'nack' : 'ack' });
        }
        if (m.scl === 1 && scl === 0 && m.state !== 'idle') {
          if (!m.ackPhase && m.n === 8) {
            m.ackPhase = true; m.n = 0;
            if (m.state === 'addr') {
              m.isAddr = true;
              m.matched = (m.sh >> 1) === addr7 && (m.sh & 1) === 0;
              m.events.push({ t, label: `addr 0x${hex2(m.sh >> 1)} ${m.sh & 1 ? 'R' : 'W'}`, kind: 'byte' });
              m.sdaLow = m.matched;
            } else if (m.state === 'data') {
              m.isAddr = false; m.received.push(m.sh); m.sdaLow = true;
              m.events.push({ t, label: 'data 0x' + hex2(m.sh), kind: 'byte' });
            }
          } else if (m.ackPhase) {
            m.ackPhase = false; m.sdaLow = false;
            if (m.state === 'addr') {
              m.state = m.matched ? 'data' : 'ignore';
              if (m.matched && stretchTicks > 0) { m.holdUntil = t + stretchTicks; m.events.push({ t, label: `stretch ${stretchTicks}`, kind: 'cond' }); }
            }
          }
        }
        m.scl = scl; m.sda = sda;
      },
      quiet: () => m.state === 'idle',
    };
  }

  // I2C target that accepts writes and reads (moved here from test/engine/common.js so the page can use it).
  //   data: bytes it returns when read (cycles).  stretch: ticks it holds SCL low after every
  //   acknowledge clock.  refuse: 'reg' or 'read' makes it not acknowledge that byte.
  function i2cTarget(pins, addr7, data, stretch, refuse) {
    const m = { scl: 1, sda: 1, state: 'idle', n: 0, sh: 0, ack: false, sdaLow: false, hold: -1, events: [],
      written: [], sent: [], di: 0, cur: 0, rd: false, matched: false, mack: false, marks: [] };
    const next = () => { m.cur = data[m.di++ % data.length]; m.sent.push(m.cur); m.n = 0; };
    const drv = () => { m.sdaLow = !((m.cur >> (7 - m.n)) & 1); };
    return { model: m,
      drive(t) { const e = []; if (m.sdaLow) e[pins.sda] = 'low'; if (t <= m.hold) e[pins.scl] = 'low'; return e; },
      observe(t, bus) {
        const scl = bitOf(bus, pins.scl), sda = bitOf(bus, pins.sda);
        if (m.scl === 1 && scl === 1 && m.sda !== sda) {
          if (sda === 0) { m.state = 'addr'; m.n = 0; m.sh = 0; m.ack = false; m.sdaLow = false; m.events.push('START'); m.marks.push({ t, label: 'START', kind: 'cond' }); }
          else { m.state = 'idle'; m.sdaLow = false; m.events.push('STOP'); m.marks.push({ t, label: 'STOP', kind: 'cond' }); }
        } else if (m.scl === 0 && scl === 1) {
          if (m.state === 'addr' || m.state === 'wdata') { if (!m.ack) { m.sh = ((m.sh << 1) | sda) & 255; m.n++; } }
          else if (m.state === 'rdata' && m.ack) { m.mack = sda === 0; m.events.push(m.mack ? 'ctrlACK' : 'ctrlNACK'); m.marks.push({ t, label: m.mack ? 'ACK' : 'NACK', kind: m.mack ? 'ack' : 'nack' }); }
        } else if (m.scl === 1 && scl === 0) {
          if (m.state === 'addr' || m.state === 'wdata') {
            if (!m.ack && m.n === 8) {
              m.ack = true; m.n = 0;
              if (m.state === 'addr') {
                m.rd = !!(m.sh & 1);
                m.matched = (m.sh >> 1) === addr7 && !(m.rd && refuse === 'read');
                m.events.push('addr' + (m.sh >> 1).toString(16) + (m.rd ? 'R' : 'W') + (m.matched ? '+ACK' : '+NACK'));
                m.marks.push({ t, label: `addr 0x${hex2(m.sh >> 1)} ${m.rd ? 'R' : 'W'}`, kind: m.matched ? 'byte' : 'nack' });
                m.sdaLow = m.matched;
              } else {
                const ok = refuse !== 'reg';
                if (ok) m.written.push(m.sh);
                m.events.push('data' + m.sh.toString(16) + (ok ? '+ACK' : '+NACK'));
                m.marks.push({ t, label: 'data 0x' + hex2(m.sh), kind: ok ? 'byte' : 'nack' });
                m.sdaLow = ok;
                if (!ok) m.state = 'ignore';
              }
            } else if (m.ack) {
              m.ack = false; m.sdaLow = false;
              if (m.state === 'addr') {
                if (!m.matched) m.state = 'ignore';
                else { if (stretch) m.hold = t + stretch; if (m.rd) { m.state = 'rdata'; next(); drv(); m.marks.push({ t, label: 'sends 0x' + hex2(m.cur), kind: 'byte' }); } else m.state = 'wdata'; }
              } else if (stretch) m.hold = t + stretch;
            }
          } else if (m.state === 'rdata') {
            if (!m.ack) { m.n++; if (m.n === 8) { m.ack = true; m.sdaLow = false; m.n = 0; } else drv(); }
            else { m.ack = false; if (stretch) m.hold = t + stretch; if (m.mack) { next(); drv(); m.marks.push({ t, label: 'sends 0x' + hex2(m.cur), kind: 'byte' }); } else { m.state = 'ignore'; m.sdaLow = false; } }
          }
        }
        m.scl = scl; m.sda = sda;
      },
      quiet: () => m.state === 'idle' || m.state === 'ignore' };
  }

  // I2C bus rules measured on the wire, in ticks. Returns the smallest value seen for each.
  function i2cRules(trace, pins) {
    const scl = trace.map(r => bitOf(r.bus, pins.scl)), sda = trace.map(r => bitOf(r.bus, pins.sda));
    const r = { sclLow: Infinity, sclHigh: Infinity, startHold: Infinity, stopSetup: Infinity, busFree: Infinity,
      dataSetup: Infinity, restartSetup: Infinity, starts: 0, stops: 0, conflict: trace.some(x => x.who.includes('conflict')) };
    let lastSclRise = -1, lastSclFall = -1, lastSdaChange = -1, lastStop = -1, startAt = -1, active = false;
    for (let t = 1; t < trace.length; t++) {
      const sclRise = !scl[t - 1] && scl[t], sclFall = scl[t - 1] && !scl[t], sdaCh = sda[t - 1] !== sda[t];
      if (sdaCh && scl[t - 1] && scl[t]) {
        if (!sda[t]) {
          r.starts++; if (active && lastSclRise >= 0) r.restartSetup = Math.min(r.restartSetup, t - lastSclRise);
          startAt = t; active = true; if (lastStop >= 0) r.busFree = Math.min(r.busFree, t - lastStop);
        } else { r.stops++; lastStop = t; active = false; if (lastSclRise >= 0) r.stopSetup = Math.min(r.stopSetup, t - lastSclRise); }
      }
      if (sclFall) {
        if (startAt >= 0) { r.startHold = Math.min(r.startHold, t - startAt); startAt = -1; }
        else if (active && lastSclRise >= 0) r.sclHigh = Math.min(r.sclHigh, t - lastSclRise);
        lastSclFall = t;
      }
      if (sclRise) {
        if (active && lastSclFall >= 0) r.sclLow = Math.min(r.sclLow, t - lastSclFall);
        if (active && lastSdaChange >= 0) r.dataSetup = Math.min(r.dataSetup, t - lastSdaChange);
        lastSclRise = t;
      }
      if (sdaCh) lastSdaChange = t;
    }
    return r;
  }

  // ---------- checksums (CRC RevEng catalogue parameters; checked against its "check" values in the tests) ----------
  const bitsOf = bytes => bytes.flatMap(B => [0, 1, 2, 3, 4, 5, 6, 7].map(i => (B >> i) & 1));   // LSB first
  const crcBits = (bits, rpoly, init, xorout) => {
    let r = init;
    for (const b of bits) { const fb = (r ^ b) & 1; r >>>= 1; if (fb) r ^= rpoly; }
    return (r ^ xorout) >>> 0;
  };
  const crc5usb = bits => crcBits(bits, 0x14, 0x1f, 0x1f);                       // CRC-5/USB
  const crc16usb = bytes => crcBits(bitsOf(bytes), 0xA001, 0xffff, 0xffff);      // CRC-16/USB
  const crc32 = bytes => crcBits(bitsOf(bytes), 0xEDB88320, 0xffffffff, 0xffffffff);  // CRC-32/ISO-HDLC (Ethernet)
  const numBits = (v, n) => Array.from({ length: n }, (_, i) => (v >> i) & 1);
  const packBits = bits => { const out = []; for (let i = 0; i < bits.length; i += 8) { let v = 0; for (let k = 0; k < 8 && i + k < bits.length; k++) v |= bits[i + k] << k; out.push(v); } return out; };

  // ---------- USB low speed, the host computer's half (encoding and decoding the engine leaves to it) ----------
  const USB = {
    PID: { OUT: 1, IN: 9, SOF: 5, SETUP: 13, DATA0: 3, DATA1: 11, ACK: 2, NAK: 10, STALL: 14 },
    pidByte: pid => pid | ((~pid & 15) << 4),
    pidBits: pid => numBits(USB.pidByte(pid), 8),
    token: (pid, addr, endp) => { const f = [...numBits(addr, 7), ...numBits(endp, 4)]; return [...USB.pidBits(pid), ...f, ...numBits(crc5usb(f), 5)]; },
    data: (pid, bytes) => [...USB.pidBits(pid), ...bitsOf(bytes), ...numBits(crc16usb(bytes), 16)],
    handshake: pid => USB.pidBits(pid),
    // packet bits (after SYNC) -> line levels, 1 = J, 0 = K: SYNC, bit stuffing, NRZI from idle J
    line(bits) {
      const all = [0, 0, 0, 0, 0, 0, 0, 1, ...bits], stuffed = [];
      let ones = 0;
      for (const b of all) { stuffed.push(b); ones = b ? ones + 1 : 0; if (ones === 6) { stuffed.push(0); ones = 0; } }
      let lv = 1;
      return stuffed.map(b => (lv = b ? lv : lv ^ 1));
    },
    // levels (J/K, ending before SE0) -> { pid, fields } or { error }
    parse(levels) {
      const bits = []; let prev = 1, ones = 0, skip = false;
      for (const s of levels) {
        const b = s === prev ? 1 : 0; prev = s;
        if (skip) { if (b) return { error: 'bit stuffing broken' }; skip = false; ones = 0; continue; }
        bits.push(b); ones = b ? ones + 1 : 0; if (ones === 6) skip = true;
      }
      if (bits.slice(0, 8).join('') !== '00000001') return { error: 'no SYNC' };
      const body = bits.slice(8), val = (from, n) => body.slice(from, from + n).reduce((v, b, i) => v | (b << i), 0);
      const pid = val(0, 4);
      if (val(4, 4) !== (~pid & 15)) return { error: 'PID check bits wrong' };
      const name = Object.keys(USB.PID).find(k => USB.PID[k] === pid) || '?';
      if (pid === USB.PID.DATA0 || pid === USB.PID.DATA1) {
        const n = (body.length - 24) / 8;
        if (n !== Math.floor(n) || n < 0) return { error: `data length ${body.length - 8} bits is not whole bytes + CRC` };
        const bytes = Array.from({ length: n }, (_, i) => val(8 + i * 8, 8));
        return { pid, name, bytes, crcOk: val(8 + n * 8, 16) === crc16usb(bytes) };
      }
      if (body.length === 8) return { pid, name };
      if (body.length === 24) { const f = body.slice(8, 19); return { pid, name, addr: val(8, 7), endp: val(15, 4), crcOk: val(19, 5) === crc5usb(f) }; }
      return { error: `odd packet length ${body.length} bits` };
    },
    // what firmware/v1/usb.asm wants from the host: kind, PID byte, fields (no coding, no CRC)
    send: {
      handshake: pid => [0, USB.pidByte(pid)],
      data: (pid, bytes) => [1, USB.pidByte(pid), bytes.length, ...bytes],
      token: (pid, addr, endp, answer) => [answer ? 3 : 2, USB.pidByte(pid), addr, endp],
    },
  };

  // A USB low-speed device on D-/D+, written from the line rules: it decodes the host's packets by
  // their transitions, checks every bit lasts exactly tb ticks, and answers (if reply() says so)
  // after gap bit times with its own clock off by err (a fraction, e.g. 0.015).
  function usbDevice(pins, tb, opt) {
    const m = { last: 'J', lastT: 0, rx: false, segs: [], received: [], events: [], errors: [], tx: null };
    const state = bus => { const dm = bitOf(bus, pins.dm), dp = bitOf(bus, pins.dp); return dm && !dp ? 'J' : !dm && dp ? 'K' : !dm ? 'SE0' : 'SE1'; };
    const tbd = tb * (1 + (opt.err || 0));
    return { model: m,
      drive(t) {
        const e = [];
        if (m.tx && t >= m.tx.start && t < m.tx.end) {
          const s = m.tx.states[Math.floor((t - m.tx.start) / tbd)];
          e[pins.dm] = s === 'J' ? 1 : 0; e[pins.dp] = s === 'K' ? 1 : 0;
        } else e[pins.dp] = 'pd';          // the host's 15 kilohm pull-down; D- has the device's 1.5 kilohm pull-up
        return e;
      },
      observe(t, bus) {
        if (m.tx && t < m.tx.end + 2) { m.last = 'J'; m.lastT = t; return; }   // our own answer
        const s = state(bus);
        if (s === m.last) return;
        const dur = t - m.lastT;
        if (m.rx) m.segs.push([m.last, dur]);
        else if (m.last === 'J' && s === 'K') { m.rx = true; m.segs = []; m.events.push({ t, label: 'SOP', kind: 'cond' }); }
        if (m.rx && m.last === 'SE0' && s === 'J') {
          m.rx = false;
          const levels = [];
          for (const [st, d] of m.segs.slice(0, -1)) {
            if (d % tb) m.errors.push(`a ${st} lasted ${d} ticks, not a whole number of ${tb}-tick bits`);
            for (let k = 0; k < Math.round(d / tb); k++) levels.push(st === 'J' ? 1 : 0);
          }
          const se0 = m.segs[m.segs.length - 1][1];
          if (se0 < 2 * tb - 1 || se0 > 2 * tb) m.errors.push(`end of packet lasted ${se0} ticks, not 2 bits`);
          const pkt = USB.parse(levels);
          m.received.push(pkt);
          m.events.push({ t, label: pkt.error ? 'bad packet: ' + pkt.error : pkt.name + (pkt.bytes ? ' ' + pkt.bytes.map(hex2).join(' ') : ''), kind: pkt.error ? 'nack' : 'byte' });
          const ans = !pkt.error && opt.reply ? opt.reply(pkt) : null;
          if (ans) {
            const states = [...USB.line(ans).map(l => l ? 'J' : 'K'), 'SE0', 'SE0', 'J'];
            const start = Math.round(t + tb + (opt.gap || 3) * tbd);
            m.tx = { start, end: Math.round(start + states.length * tbd), states };
            m.events.push({ t: start, label: 'device answers', kind: 'cond' });
          }
        }
        m.last = s; m.lastT = t;
      },
      quiet: t => !m.rx && (!m.tx || t > m.tx.end) };
  }

  // ---------- Ethernet 10BASE-T, sending: the host's half and an independent receiver ----------
  const ETH = {
    // destination, source (6 bytes each), type, payload -> the frame the host gives (padded to 60)
    body(dst, src, type, payload) {
      const f = [...dst, ...src, type >> 8, type & 255, ...payload];
      while (f.length < 60) f.push(0);
      return f;
    },
    // the frame on the wire: body + its CRC-32, lowest byte first (what the receiver should see)
    withFcs(f) { const c = crc32(f); return [...f, c & 255, (c >>> 8) & 255, (c >>> 16) & 255, c >>> 24]; },
    // what firmware/v1/eth_tx.asm wants from the host: length (low, high), then the frame
    hostBytes: f => [f.length & 255, f.length >> 8, ...f],
  };
  // Reads the TD+/TD- wires from a trace: frames (decoded and checked) and link pulses.
  function decodeEth(trace, pins, half) {
    const lv = x => { const p = bitOf(x.bus, pins.tdp), m = bitOf(x.bus, pins.tdm); return p && !m ? 1 : !p && m ? -1 : 0; };
    const segs = [];
    for (let t = 0; t < trace.length; t++) {
      const v = lv(trace[t]);
      if (segs.length && segs[segs.length - 1].v === v) segs[segs.length - 1].n++;
      else segs.push({ v, t, n: 1 });
    }
    const frames = [], pulses = [];
    for (let i = 0; i < segs.length; i++) {
      if (segs[i].v === 0) continue;
      let j = i; while (j < segs.length && segs[j].v !== 0) j++;
      const run = segs.slice(i, j);
      if (run.length === 1 && run[0].v === 1 && run[0].n <= 2 * half) { pulses.push({ t: run[0].t, n: run[0].n }); i = j; continue; }
      const f = { t: run[0].t, errors: [] }, halves = [];
      for (const s of run) { if (s.n % half) f.errors.push(`a level lasted ${s.n} ticks at tick ${s.t}`); for (let k = 0; k < Math.round(s.n / half); k++) halves.push(s.v); }
      // The frame ends with the start of idle: a high level. Part of the last high run may be the
      // last data half (a final 1 bit ends high), so take away whatever leaves an even count of halves.
      const last = run[run.length - 1], L = Math.round(last.n / half);
      const idleH = last.v !== 1 ? 0 : (halves.length - L) % 2 === 0 ? L : L - 1;
      if (last.v !== 1) f.errors.push('frame does not end with a high start of idle');
      f.idle = idleH * half;
      halves.length -= idleH;
      const bits = [];
      for (let k = 0; k + 1 < halves.length; k += 2) {
        if (halves[k] === -1 && halves[k + 1] === 1) bits.push(1);
        else if (halves[k] === 1 && halves[k + 1] === -1) bits.push(0);
        else { f.errors.push(`no transition in the middle of bit ${k / 2}`); break; }
      }
      const bytes = packBits(bits);
      f.preambleOk = bytes.slice(0, 8).join() === [0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0xD5].join();
      f.frame = bytes.slice(8);
      const body = f.frame.slice(0, -4), fcs = f.frame.slice(-4);
      const c = crc32(body);
      f.crcOk = f.frame.length >= 64 && fcs.join() === [c & 255, (c >>> 8) & 255, (c >>> 16) & 255, c >>> 24].join();
      frames.push(f);
      i = j;
    }
    return { frames, pulses };
  }

  const hex2 = n => n.toString(16).toUpperCase().padStart(2, '0');

  // ---------- the example programs ----------
  const PROGRAMS = {
    uart_tx: `; UART transmitter, 8N1, LSB first, 115200 baud
; 60 MHz / 37 = one tick every 0.62 us.  14 ticks = 518 clocks = 1 bit (115,830 baud, +0.55%).
.div 37
.pin tx 0

        set tx, 1               ; idle line is high
start:  pull                    ; wait for a byte from the host -> OSR
        ld x, 7                 ; 8 data bits: loop runs while x-- != 0
        set tx, 0       [13]    ; start bit: 1 + 13 = 14 ticks
bit:    out tx, lsb     [12]    ; data bit: 13 ticks here...
        jmp x--, bit            ; ...+ 1 tick here = 14
        set tx, 1       [13]    ; stop bit (the line stays high until the next start)
        jmp start
`,
    uart_rx: `; UART receiver, 8N1, LSB first, 115200 baud
.div 37
.pin rx 0

start:  wait 0, rx              ; stall until the start bit pulls the line low
        ld x, 7         [19]    ; wait 1.5 bits so we sample in the middle of bit 0
bit:    in rx, lsb      [12]    ; shift the line into ISR (13 ticks)...
        jmp x--, bit            ; ...+ 1 = 14 ticks per bit
        push                    ; hand the byte to the host, clear ISR
        wait 1, rx              ; stop bit must be high before looking for a new start
        jmp start
`,
    spi: `; SPI controller, mode 0 (CPOL=0, CPHA=0), MSB first, full duplex
; 60 MHz / 2 = 30 MHz ticks; SCK period 8 ticks = 3.75 MHz
.div 2
.pin sck 0
.pin mosi 1
.pin miso 2
.pin cs 3

        set sck, 0
        set cs, 1
start:  pull                    ; byte to send -> OSR
        set cs, 0               ; select the peripheral
        ld x, 7
bit:    out mosi, msb   [1]     ; SCK low: change MOSI       (2 ticks)
        set sck, 1      [1]     ; rising edge: both sides sample (2 ticks)
        in miso, msb    [1]     ; we sample MISO while SCK is high (2 ticks)
        set sck, 0              ; falling edge: peripheral changes MISO
        jmp x--, bit            ; low time = 1 + 1 + 2 = 4 ticks
        push                    ; received byte -> host
        set cs, 1
        jmp start
`,
    i2c: `; I2C controller: START, address byte, data byte, STOP, 100 kHz
; Open drain: "0" pulls the line low, "z" releases it and the pull-up makes it 1.
; 60 MHz / 60 = 1 MHz ticks. SCL low 5 ticks + high 5 ticks = 10 us = 100 kHz.
.div 60
.pin scl 0
.pin sda 1

        set scl, z
        set sda, z
start:  ld y, 1                 ; two bytes per transfer: address, then data
        pull                    ; first byte from the host: (address << 1) | R/W
        set sda, 0      [4]     ; START: SDA falls while SCL is high
        set scl, 0
byte:   ld x, 7
bit:    out sda, msb, od [2]    ; SCL low: put the bit on SDA (0 = pull, 1 = release)
        set scl, z              ; release SCL
        wait 1, scl     [3]     ; clock stretching: wait until SCL really is high
        set scl, 0
        jmp x--, bit
        set sda, z      [2]     ; 9th clock: let go of SDA so the target can ACK
        set scl, z
        wait 1, scl     [2]
        in sda, msb             ; sample ACK (0) or NACK (1); also sets flag b
        set scl, 0
        jmp b, stop             ; NACK: give up
        jmp y--, more
        jmp stop
more:   pull                    ; next byte from the host
        jmp byte
stop:   set sda, 0      [2]     ; SDA low while SCL is low...
        set scl, z
        wait 1, scl     [3]
        set sda, z      [4]     ; STOP: SDA rises while SCL is high
        push                    ; ACK bits -> host (0 = all acknowledged)
        jmp start
`,
  };

  // ---------- instruction set v1 programs (copies of firmware/v1/*.asm; a test keeps them equal) ----------
  const PROGRAMS_V1 = {
    uart_tx: `; UART send, 8N1 (8 data bits, no parity, 1 stop bit), lowest bit first.
;
; The line idles high. Each byte is a start bit (low), 8 data bits, and a stop bit (high).
; There is no clock wire: the receiver times every bit from the start bit's falling edge,
; so every bit must last exactly the same time.
;
; Speed: one bit = 20 ticks, so baud = 60 MHz / div / 20.
;   .div 1  -> 3,000,000 baud, exact
;   .div 26 -> 115,385 baud, +0.16% off 115,200 (the v0 program was +0.55%)
; Back to back, a byte takes exactly 10 bits: 200 ticks.
;
; New in v1: "rep" repeats the out until OSR is empty, so one instruction sends all 8 bits
; (v0 needed an out and a jmp per bit, and a counter). 6 instructions, v0 had 8.
.div 1
.pin tx 0

        set tx, 1               ; idle: line high
start:  pull                    ; wait for the next byte from the host -> OSR (stalls while there is none)
        set tx, 0       [19]    ; start bit: low for 1 + 19 = 20 ticks
        out tx, lsb, rep [19]   ; 8 data bits, lowest first, 20 ticks each
        set tx, 1       [17]    ; stop bit: 18 ticks here, + jmp + pull = 20 when the next byte is waiting
        jmp start               ; (if the host is late, the line just stays high: a longer stop bit is legal)
`,
    uart_rx: `; UART receive, 8N1, lowest bit first.
;
; Wait for the start bit's falling edge, then sample every bit in its middle, timed by our clock.
; The far side's clock is never exactly ours, so the error adds up over the frame: the last
; sample is 8.5 bits after the edge, which allows about +-5% mismatch.
;
; Speed: one bit = 20 ticks, baud = 60 MHz / div / 20 (div 1: 3,000,000 baud; div 26: 115,385).
; The pin reaches the engine a few clocks late, but the wait and the samples are late by the same
; amount, so it cancels out.
;
; New in v1: "rep" repeats the in until a byte is complete. 5 instructions, v0 had 7.
.div 1
.pin rx 0

start:  wait 0, rx      [29]    ; the start bit pulls the line low; then hold 29 ticks, so the
                                ;   first sample lands 30 ticks = 1.5 bits after the edge: mid bit 0
        in rx, lsb, rep [19]    ; 8 samples, 20 ticks apart, each into the top of ISR (ISR shifts right)
        push                    ; hand the byte to the host (ISR is cleared)
        wait 1, rx              ; wait for the stop bit, so a 0 in bit 7 is not taken for a new start
        jmp start
`,
    spi: `; SPI controller, mode 0 (clock idles low; both sides sample on the rising edge), highest bit first,
; sending and receiving at the same time. Select stays low for the whole transfer, so multi-byte
; commands work (read ID, read flash: "9F 00 00 00").
;
; Speed: one bit = 4 ticks, SCK = 60 MHz / div / 4.  .div 1 -> 15 MHz (v0: 3.75 MHz).
;
; Host sends: the number of bytes in the transfer (1-255), then the bytes. Gets back one byte
; for every byte sent.
;
; New in v1:
;   .side sck 0      every instruction also sets SCK, in the same tick. The clock costs no instructions.
;   pull y           the host says how many bytes the transfer has, instead of one select pulse per byte.
;
; Why the receive looks one bit late: on the chip a pin change reaches the engine 3 clocks later
; (pin cleaning). At 4 ticks per bit, "in" therefore reads what MISO showed at the end of the previous
; bit's high half: the previous bit, safely settled. So each pass reads the bit before, the first pass
; reads a spare copy of bit 7 (it falls off the top of the 8-bit ISR), and one more "in" after the
; loop collects bit 0. If a board needs more settling time, this is the knob: add a tick before that
; last "in" and to the clock's high half.
.div 1
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3

        set cs, 1       side 0          ; idle: not selected, clock low
start:  pull y          side 0          ; host: bytes in this transfer
        jmp y--, go     side 0          ; one less, so the loop below runs exactly that many times
go:     set cs, 0       side 0          ; select the peripheral: it puts bit 7 of its answer on MISO
        ld x, 7         side 0
byte:   pull            side 0          ; the byte to send -> OSR (stalls with SCK low: SPI allows pauses)
bit:    out mosi, msb   side 0 [1]      ; SCK low for 2 ticks: put our next bit on MOSI
        in miso, msb    side 1          ; SCK rises: the peripheral samples MOSI. We read MISO (the bit before)
        jmp x--, bit    side 1          ; SCK high for 2 ticks. 1 + 1 + 1 + 1 = 4 ticks per bit
        ld x, 7         side 0 [1]      ; SCK falls; reload the bit count while MISO settles
        in miso, msb    side 0          ; read the last bit (bit 0)
        push            side 0          ; received byte -> host
        jmp y--, byte   side 0          ; more bytes in this transfer?
        set cs, 1       side 0          ; done: deselect
        jmp start       side 0
`,
    i2c_write: `; I2C controller write: START, address byte, data bytes, STOP. Any number of bytes per transfer.
;
; Both lines are open drain: a device pulls a line low or lets go, and a pull-up resistor makes it 1.
; SDA may change only while SCL is low, except for the two markers: START (SDA falls while SCL is
; high) and STOP (SDA rises while SCL is high). The receiver acknowledges each byte by pulling SDA
; low on a 9th clock. A busy target may hold SCL low (clock stretching), so after letting go of SCL
; we wait until it really is high before timing the high half.
;
; Speed: SCL low 6 ticks + high 4 ticks = 10 ticks. All three standard speeds, same program:
;   .div 6  -> 0.1 us ticks, 1 MHz   (Fast-mode Plus: low >= 0.5 us, high >= 0.26 us)
;   .div 15 -> 0.25 us ticks, 400 kHz (Fast-mode:     low >= 1.3 us, high >= 0.6 us)
;   .div 60 -> 1 us ticks, 100 kHz    (Standard-mode: low >= 4.7 us, high >= 4.0 us)
; (minimums from NXP UM10204, the I2C-bus specification). The 4-tick high counts from when the
; engine sees SCL high, 2 ticks after it lets go, so a slow rise only stretches the clock.
;
; New in v1:
;   .side scl 0 od   every instruction also sets SCL: "side 0" pulls it low, "side 1" lets it go.
;   pull y           the host says how many bytes; the old program had the count written in.
;
; Host sends: the number of bytes (1-255, the address byte counts), then (address << 1) | 0,
; then the data bytes.
; Host gets back one status byte: the acknowledge bits, 0 = every byte acknowledged.
.div 6
.side scl 0 od
.pin sda 1

start:  pull y           side 1         ; bytes in this transfer (the address byte counts)
        jmp y--, go      side 1         ; one less, so the byte loop runs exactly that many times
go:     set sda, 0       side 1 [3]     ; START: SDA falls while SCL is high, held 4 ticks
byte:   pull             side 0         ; SCL low. The next byte -> OSR
        ld x, 7          side 0
bit:    out sda, msb, od side 0 [4]     ; SDA = next bit (0 pulls low, 1 lets go). SCL low 1 + 5 = 6 ticks
        wait 1, scl      side 1 [1]     ; let SCL go; wait until it is high (stretching); high for 4 ticks
        jmp x--, bit     side 0         ; SCL falls: next bit
        set sda, z       side 0 [4]     ; 9th clock: let go of SDA so the target can acknowledge
        wait 1, scl      side 1
        in sda, msb      side 1         ; 0 = acknowledged, 1 = not. Goes into ISR and b
        jmp b, stop      side 0         ; not acknowledged: give up on this transfer
        jmp y--, byte    side 0         ; more bytes?
stop:   set sda, 0       side 0 [4]     ; SDA low while SCL is low...
        wait 1, scl      side 1 [2]     ; ...SCL high for 5 ticks before the STOP...
        set sda, z       side 1 [5]     ; ...STOP: SDA rises while SCL is high. Bus free for 6+ ticks
        push             side 1         ; status -> host
        jmp start        side 1
`,
    i2c_read: `; I2C controller read from a register: START, address+write, register, repeated START,
; address+read, N bytes, STOP. N comes from the host, so one program reads any length.
;
; The rules, the timing (SCL low 6 + high 4 ticks) and the speeds are the same as i2c_write.asm:
;   .div 6 -> 1 MHz,  .div 15 -> 400 kHz,  .div 60 -> 100 kHz.
; A controller reading acknowledges every byte it wants more after (pulls SDA low on the 9th
; clock) and leaves the last one unacknowledged, which tells the target to stop sending.
;
; Host sends four bytes: (address << 1), register, (address << 1) | 1, N (1-255).
; Host gets back: the N bytes, then one status byte (0 = every byte acknowledged).
; If the target refuses, the host gets only a status byte that is not 0, and must drop the bytes
; of that transfer the program did not take (the program cannot know how many the host sent).
.div 6
.side scl 0 od
.pin sda 1

start:  pull             side 1         ; address + write: wait for the host before touching the bus
        ld y, 3          side 1         ; three bytes to send; y is counted down twice per byte (see "next")
        set sda, 0       side 1 [3]     ; START: SDA falls while SCL is high, held 4 ticks
        jmp wbits        side 0         ; SCL falls; the first byte is already in OSR

; ---- send one byte, then read the acknowledge ----
wbyte:  pull             side 0         ; SCL low. Next byte to send -> OSR
wbits:  ld x, 7          side 0
wbit:   out sda, msb, od side 0 [4]     ; SDA = next bit, SCL low 6 ticks
        wait 1, scl      side 1 [1]     ; let SCL go, wait until it is high (stretching), high 4 ticks
        jmp x--, wbit    side 0
        set sda, z       side 0 [4]     ; 9th clock: let go of SDA for the target's answer
        wait 1, scl      side 1
        in sda, msb      side 1         ; 0 = acknowledged. Into ISR and b
        jmp b, stop      side 0         ; refused: stop
        jmp y--, next    side 0         ; bytes 1 and 2 go to "next"; after byte 3, y is 0: read

; ---- read N bytes ----
read:   pull y           side 0         ; host: N (SCL stays low until it arrives, which I2C allows)
        jmp y--, rbyte   side 0         ; one less, so exactly N bytes are read
rbyte:  set sda, z       side 0         ; let go of SDA: the target drives it now
        ld x, 7          side 0 [3]     ; SCL low 6 ticks before the first bit
rbit:   wait 1, scl      side 1         ; let SCL go, wait until it is high
        in sda, msb      side 1         ; sample SDA while SCL is high (high = 4 ticks)
        jmp x--, rbit    side 0 [5]     ; SCL low 6 ticks; the target puts its next bit on SDA
        push             side 0         ; byte -> host
        jmp y--, ack     side 0         ; more wanted: acknowledge
        wait 1, scl      side 1 [3]     ; last byte: 9th clock with SDA let go = "no more"
        ld x, 0          side 0         ; SCL falls (a do-nothing step, so SDA only moves once SCL is low)

stop:   set sda, 0       side 0 [4]     ; SDA low while SCL is low...
        wait 1, scl      side 1 [2]     ; ...SCL high for 5 ticks...
        set sda, z       side 1 [5]     ; ...STOP: SDA rises while SCL is high. Bus free 6+ ticks
        push             side 1         ; status -> host
        jmp start        side 1

ack:    set sda, 0       side 0 [3]     ; pull SDA low = "send me another"
        wait 1, scl      side 1 [1]
        jmp rbyte        side 0

; ---- after an acknowledged byte while sending ----
next:   jmp y--, wbyte   side 0         ; after the address: send the register byte
        set sda, z       side 0 [4]     ; after the register: repeated START. SDA high while SCL is low...
        wait 1, scl      side 1 [3]     ; ...SCL high for 6 ticks (setup >= 4.7 us at 100 kHz)...
        set sda, 0       side 1 [3]     ; ...SDA falls while SCL is high: START again, held 4 ticks
        jmp wbyte        side 0
`,
    usb: `; USB low speed (1.5 Mbit/s), host side: sends packets and decodes the device's answers.
; The host computer only says what to send; everything on the wire is done here.
;
; USB uses two wires, D+ and D-, driven in opposite directions. On a low-speed bus the idle
; state "J" is D- high (the device's 1.5 kilohm pull-up holds it there), and "K" is the opposite.
; Both low ("SE0") for 2 bits, then J, ends a packet. Bits are sent as changes: a 0 flips the
; line, a 1 keeps it, and after six 1s in a row a 0 is inserted, so the line changes at least every
; 7 bits; a receiver uses those changes to keep in step with a clock that may be 1.5% off.
; A packet is SYNC (00000001), a PID byte (packet type and its complement), the fields, a CRC.
; With no traffic, the host must send an end-of-packet at least every 1 ms (keep-alive), or the
; device goes to sleep after 3 ms.
;
; Host sends, per packet: its kind, the PID byte, then the fields:
;   kind 0  handshake (ACK, NAK, STALL)       nothing more; no answer expected
;   kind 1  data packet (DATA0, DATA1)        number of bytes (0-8), the bytes; the answer is captured
;   kind 2  token, no answer (OUT, SETUP)     device address (0-127), endpoint (0-15)
;   kind 3  token, answer expected (IN)       device address, endpoint
; Host gets back, for each answer: the PID byte, the data bytes, the 2 CRC bytes (data packets
; only; already checked here), then a status byte:
;   1 = good (CRC correct, or a handshake), 0 = CRC wrong or no answer within about 19 bits.
;
; Speed: .div 2 -> 30 MHz ticks, one bit = 20 ticks = 1.5 Mbit/s exactly.
;
; New in v1 (all in docs/isa.md section 11):
;   code nrzi, 20     line coder: 0 flips the line, six 1s get a 0 inserted, one bit every 20 ticks.
;                     in and out wait for that bit clock, so loop overhead never changes the timing.
;   out ..., pair     drives D- with the line level and D+ (the next pin) with the opposite, together.
;   out ..., rep      sends the whole byte in OSR (or the bits "bits" says) with one instruction.
;   crc usb5/usb16, mov osr, crc, crcok   the CRC unit.
;   eop dm            end of packet: SE0, SE0, J, then let go (and a last inserted 0 if one is due).
;   code hunt, 20     receive: skip the SYNC, decode, drop inserted 0s, push each byte to the host,
;                     and re-centre the sampling on every edge.
;   pull y, nowait    look for a host byte without stopping, so the keep-alive timer keeps running.
.div 2
.pin dm 0                       ; D-   ("pair" drives D+ = pin 1 with the opposite level)
.pin dp 1                       ; D+

        code nrzi, 20           ; NRZI with bit stuffing, one bit every 20 ticks, line starts at J

; ---- idle: wait for the host, with a keep-alive every 3 x 256 x 34 ticks = 0.87 ms ----
idle:   mov y, 2
outer:  mov x, 255
inner:  pull y, nowait          ; a packet from the host? Its first byte (the kind) lands in y
        jmp b, go
        jmp x--, inner   [31]
        jmp y--, outer
        eop dm                  ; nothing for 0.87 ms: keep-alive (an end-of-packet)
        jmp idle

; ---- send: SYNC and PID, then the fields of this kind ----
go:     code nrzi, 20           ; line level back to J, no 1s counted (receiving changes both)
        mov osr, 0x80           ; SYNC: 00000001, lowest bit first
        out dm, lsb, pair, crc, rep
        pull                    ; PID byte
        out dm, lsb, pair, crc, rep
        jmp y--, notack         ; kind 0: a handshake has nothing more
        jmp end
notack: jmp y--, token          ; kind 1 falls through: a data packet
        crc usb16
        pull y                  ; number of data bytes
        jmp y--, dbyte          ; one less, so the loop runs exactly that many times (0 skips it)
        jmp dcrc
dbyte:  pull
        out dm, lsb, pair, crc, rep
        jmp y--, dbyte
dcrc:   mov osr, crc            ; CRC-16, low byte first (the unit inverts it)
        out dm, lsb, pair, rep  ; no crc flag: the high byte is still in the CRC unit
        mov osr, crc
        out dm, lsb, pair, rep
        ld y, 1                 ; a data packet is always answered (ACK, NAK or STALL)
        jmp end
token:  crc usb5                ; kinds 2 and 3; y is now 0 (no answer) or 1 (answer)
        pull                    ; device address: 7 bits
        bits 7
        out dm, lsb, pair, crc, rep
        pull                    ; endpoint: 4 bits
        bits 4
        out dm, lsb, pair, crc, rep
        mov osr, crc            ; CRC-5 (mov sets 5 bits to send)
        out dm, lsb, pair, rep
end:    eop dm                  ; end of packet, then the wires are let go
        jmp y--, listen
        jmp idle

; ---- receive the answer ----
listen: code hunt, 20           ; decode from the next start of packet, skipping its SYNC
        ld y, 11                ; give up after 12 x 32 ticks, about 19 bits (USB allows 16-18)
look:   wait change, dm, 32     ; start of packet: D- leaves J. The next sample is half a bit later
        jmp b, sop
        jmp y--, look
status: push b                  ; status -> host: 1 good, 0 bad (b is 0 after a timeout)
        jmp idle
sop:    in dm, lsb, rep         ; SYNC, then the PID byte, which goes to the host
        crc usb16               ; the CRC covers what follows the PID
data:   in dm, lsb, crc         ; one bit; every 8 data bits go to the host. b = 1: end of packet
        jmp b, check
        jmp data
check:  wait 1, dm      [31]    ; let the device finish its end of packet (D- back high)...
        crcok                   ; b = 1 if the CRC is right, or if no data came (a handshake)
        jmp status      [31]    ; ...and keep at least 2 bits of quiet before we send again
`,
    eth: `; Ethernet 10BASE-T, sending only (like fpga4fun's and Pico-10BASE-T's 10BASE-T senders).
; The host computer only gives the frame; preamble, Manchester code, CRC-32, the end of frame
; and the link pulses are all done here.
;
; 10 Mbit/s on one twisted pair, TD+ and TD-, always driven in opposite directions while sending.
; Every bit has a change in its middle (Manchester code): a 1 is low then high, a 0 high then low,
; each half 50 ns. A frame is seven 0x55 bytes, 0xD5, then 64 to 1518 bytes ending in a CRC-32.
; After the frame the line goes high for about 3 bit times (the start of idle), then 0 V (both
; wires low). While idle, a 100 ns link pulse every 16 ms +- 8 ms tells the other end the cable is
; there. Wiring: two pins through resistors (Pico-10BASE-T uses 47 + 47 + 470 ohms) to the RJ45
; pins 1 and 2; a pulse transformer is advised.
;
; Host sends: the frame length, low byte then high byte (60-1514: destination to the end of the
; data, padded to 60), then the frame. The chip adds the preamble and the CRC-32.
;
; Speed: .div 1 -> one bit = 6 ticks = 100 ns, 10 Mbit/s exactly.
;
; New in v1 (all in docs/isa.md section 11):
;   code manchester, 6   line coder: each out sends a whole bit, first half the opposite, and
;                        waits for the bit clock, so loop overhead never changes the timing.
;   out ..., pair        drives TD+ and TD- (the next pin) in opposite directions, together.
;   out ..., crc, rep    feeds the CRC unit and sends the whole byte with one instruction.
;   crc eth, mov osr, crc   the CRC unit (CRC-32), sent lowest byte first.
;   pull x, nowait       look for a frame without stopping, so the link pulse timer keeps running.
.div 1
.pin tdp 0                      ; TD+  ("pair" drives TD- = pin 1 with the opposite level)
.pin tdm 1                      ; TD-

        set tdp, 0, both        ; idle: both wires low in the same tick, 0 V across the pair

; ---- idle: wait for the host, with a link pulse every 111 x 256 x 34 ticks = 16.1 ms ----
idle:   mov y, 110
outer:  mov x, 255
inner:  pull x, nowait          ; a frame? Its first byte (length, low byte) lands in x
        jmp b, frame
        jmp x--, inner   [31]
        jmp y--, outer
        set tdp, 1       [5]    ; link pulse: TD+ high for 6 ticks = 100 ns
        set tdp, 0
        jmp idle

; ---- send a frame ----
frame:  pull y                  ; length, high byte: taken now, so the host can queue the first
                                ;   frame byte during the preamble (the host link holds one byte)
        crc eth                 ; CRC-32 from the first byte after the preamble
        code manchester, 6      ; one bit every 6 ticks; the middle change comes 3 ticks in
        mov osr, 0x55           ; preamble: seven 0x55 (no crc flag: not part of the CRC).
        out tdp, lsb, pair, rep ;   Written out in full: x and y hold the length, so there is
        mov osr, 0x55           ;   no counter left for a loop
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0xD5           ; start frame delimiter
        out tdp, lsb, pair, rep
        jmp x--, byte           ; one less in x: the loop runs x + 1 times, then 256 more per y
        jmp y--, more           ; low byte was 0: borrow 256 from the high byte
        jmp fcs                 ; length 0 (not a real frame): just end it
more:   mov x, 255
byte:   pull                    ; next byte of the frame
        out tdp, lsb, pair, crc, rep
        jmp x--, byte
        jmp y--, more
fcs:    ld y, 3                 ; the CRC-32: 4 bytes, lowest first (the unit inverts it)
crcb:   mov osr, crc
        out tdp, lsb, pair, rep
        jmp y--, crcb

        mov osr, 0xFF           ; start of idle: TD+ high...
        code none, 6            ; ...(plain bits now, still on the bit clock)...
        out tdp, lsb, pair [17] ; ...for 18 ticks = 300 ns, starting exactly when the last bit ends
        set tdp, 0, both        ; idle: 0 V
        jmp idle
`,
  };

  // ---------- v1 scenarios: what the host sends, who is on the other end, and what counts as working ----------
  // Each has the shape sim.html's labs use: build(values, prog) -> { world, host, lat, ticks }, check(r, prog, run) -> [ok, message].
  const parseHex = s => s.trim().split(/[\s,]+/).filter(Boolean).map(p => { if (!/^(0x)?[0-9a-f]{1,2}$/i.test(p)) throw `"${p}" is not a hex byte`; return parseInt(p.replace(/^0x/i, ''), 16); });
  const hx = n => '0x' + hex2(n);
  const V1 = {
    uart_tx: {
      controls: [{ id: 'text', label: 'Text the host sends', value: 'Hi!', type: 'text' }],
      build(v, p) {
        if (!v.text.length || v.text.length > 16) throw 'enter 1 to 16 characters';
        const host = [...v.text].map(c => c.charCodeAt(0) & 255);
        return { world: uartTxWorld(), host, lat: chipLat(p.div), ticks: host.length * 230 + 100 };
      },
      check(r, p, run) {
        const pin = p.pins.tx ?? 0, baud = CLK_HZ / p.div / 20;
        const f = decodeUart(r.trace, pin, p.div, baud);
        run.marks = f.flatMap(fr => fr.ticks.map((t, k) => ({ t, row: pin, label: k === 0 ? 'S' : k === 9 ? 'P' : String(fr.bits[k]) })));
        run.events = f.map(fr => ({ t: fr.start, label: hx(fr.byte), kind: 'byte' }));
        const ok = f.length === run.host.length && f.every((fr, i) => fr.byte === run.host[i] && fr.startOk && fr.stopOk);
        return [ok, `${Math.round(baud).toLocaleString('en-US')} baud. Receiver decoded ${f.map(fr => hx(fr.byte)).join(' ') || 'nothing'}; host sent ${run.host.map(hx).join(' ')}.`];
      },
    },
    uart_rx: {
      controls: [
        { id: 'bytes', label: 'Bytes the far side sends (hex)', value: '5A C3 00 FF', type: 'text' },
        { id: 'err', label: 'Far-side clock error', value: 0, type: 'range', min: -6, max: 6, step: 0.25, unit: '%' },
      ],
      build(v, p) {
        const bytes = parseHex(v.bytes);
        if (!bytes.length || bytes.length > 8) throw 'enter 1 to 8 bytes';
        const baud = CLK_HZ / p.div / 20;
        return { world: uartRxWorld(p.pins.rx ?? 0, p.div, baud, bytes, +v.err, 100 * p.div), host: [], sent: bytes, lat: chipLat(p.div), ticks: bytes.length * 240 + 300 };
      },
      check(r, p, run) {
        const pin = p.pins.rx ?? 0;
        run.marks = r.trace.filter(x => x.kind === 'exec' && (p.words[x.pc] >> 13) === 4).map(x => ({ t: x.t, row: pin, label: String((x.seen >> pin) & 1) }));
        run.events = r.trace.filter(x => x.pushed !== undefined).map(x => ({ t: x.t, label: 'push ' + hx(x.pushed), kind: 'byte' }));
        return [r.rx.join() === run.sent.join(), `Engine pushed ${r.rx.map(hx).join(' ') || 'nothing'}; far side sent ${run.sent.map(hx).join(' ')}.`];
      },
    },
    spi: {
      controls: [
        { id: 'send', label: 'Controller sends, one transfer (hex)', value: '9F 00 00 00', type: 'text' },
        { id: 'resp', label: 'Peripheral answers (hex)', value: 'FF EF 40 18', type: 'text' },
      ],
      build(v, p) {
        const send = parseHex(v.send), resp = parseHex(v.resp);
        if (!send.length || send.length > 16) throw 'send 1 to 16 bytes';
        const pins = { sck: p.pins.sck ?? 0, mosi: p.pins.mosi ?? 1, miso: p.pins.miso ?? 2, cs: p.pins.cs ?? 3 };
        return { world: spiWorld(pins, resp), host: [send.length, ...send], send, resp, lat: chipLat(p.div), ticks: send.length * 45 + 100 };
      },
      check(r, p, run) {
        const m = run.world.model;
        run.events = m.events.filter(e => e.kind !== 'bit').map(e => ({ t: e.t, label: e.label, kind: e.kind || 'cond' }));
        run.marks = m.events.filter(e => e.kind === 'bit').map(e => ({ t: e.t, row: p.pins.mosi ?? 1, label: e.label }));
        const want = run.send.map((_, i) => run.resp[i % run.resp.length]);
        const csLow = m.events.filter(e => e.label === 'CS low').length;
        const ok = m.received.join() === run.send.join() && r.rx.join() === want.join() && csLow === 1 && !conflict(r);
        return [ok, `${CLK_HZ / p.div / 4 / 1e6} MHz clock, select low once for ${run.send.length} bytes. Peripheral got ${m.received.map(hx).join(' ')}; engine pushed ${r.rx.map(hx).join(' ')}.`];
      },
    },
    i2c_write: {
      controls: [
        { id: 'bytes', label: 'Address byte, then data (hex)', value: 'A0 10 42 43', type: 'text' },
        { id: 'stretch', label: 'Target holds SCL low after each acknowledge', value: 0, type: 'range', min: 0, max: 30, step: 1, unit: ' ticks' },
      ],
      build(v, p) {
        const bytes = parseHex(v.bytes);
        if (bytes.length < 1 || bytes.length > 8) throw 'enter 1 to 8 bytes';
        const world = i2cTarget({ scl: p.pins.scl ?? 0, sda: p.pins.sda ?? 1 }, 0x50, [0], +v.stretch);
        return { world, host: [bytes.length, ...bytes], bytes, lat: chipLat(p.div), ticks: bytes.length * (12 * 9 + 2 * v.stretch) + 200 };
      },
      check(r, p, run) {
        const m = run.world.model;
        run.events = m.marks;
        const addrOk = (run.bytes[0] >> 1) === 0x50 && !(run.bytes[0] & 1);
        const acked = r.rx.length === 1 && r.rx[0] === 0;
        const ok = addrOk ? acked && m.written.join() === run.bytes.slice(1).join() : r.rx.length === 1 && r.rx[0] !== 0;
        return [ok && !conflict(r), `Target stored ${m.written.map(hx).join(' ') || 'nothing'}; status ${r.rx.map(hx).join(' ') || 'none'} (0 = every byte acknowledged).`];
      },
    },
    i2c_read: {
      controls: [
        { id: 'reg', label: 'Register to read from (hex)', value: '10', type: 'text' },
        { id: 'n', label: 'Bytes to read', value: 3, type: 'range', min: 1, max: 8, step: 1, unit: '' },
        { id: 'stretch', label: 'Target holds SCL low after each acknowledge', value: 0, type: 'range', min: 0, max: 30, step: 1, unit: ' ticks' },
      ],
      build(v, p) {
        const reg = parseHex(v.reg)[0], n = +v.n, data = [0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x80, 0x5C, 0x3A];
        const world = i2cTarget({ scl: p.pins.scl ?? 0, sda: p.pins.sda ?? 1 }, 0x50, data, +v.stretch);
        return { world, host: [0xA0, reg, 0xA1, n], reg, n, data, lat: chipLat(p.div), ticks: (n + 4) * (12 * 9 + 2 * v.stretch) + 300 };
      },
      check(r, p, run) {
        const m = run.world.model;
        run.events = m.marks;
        const want = [...run.data.slice(0, run.n), 0];
        const ok = r.rx.join() === want.join() && m.written.join() === String(run.reg) && !conflict(r);
        return [ok, `Engine pushed ${r.rx.map(hx).join(' ')} (${run.n} data bytes, then status 0 = all acknowledged).`];
      },
    },
    usb: {
      controls: [
        { id: 'err', label: 'Device clock error', value: 0, type: 'range', min: -1.5, max: 1.5, step: 0.25, unit: '%' },
        { id: 'gap', label: 'Device answers after (bit times)', value: 3, type: 'range', min: 2, max: 6.5, step: 0.5, unit: '' },
        { id: 'report', label: 'Device sends this report (hex)', value: '00 00 04 00 00 00 00 00', type: 'text' },
      ],
      build(v, p) {
        const report = parseHex(v.report);
        if (report.length > 8) throw 'low speed sends at most 8 data bytes';
        const tb = Math.round(CLK_HZ / p.div / 1.5e6);
        const world = usbDevice({ dm: p.pins.dm ?? 0, dp: p.pins.dp ?? 1 }, tb, {
          err: +v.err / 100, gap: +v.gap,
          reply: pkt => pkt.name === 'IN' ? USB.data(USB.PID.DATA0, report) : null });
        const host = [...USB.send.token(USB.PID.IN, 0, 1, true), ...USB.send.handshake(USB.PID.ACK)];
        return { world, host, report, lat: chipLat(p.div), ticks: 140 * tb + report.length * 9 * tb };
      },
      check(r, p, run) {
        const m = run.world.model;
        run.events = m.events;
        const got = m.received.map(k => k.error ? 'bad' : k.name).join(' then ');
        const c = crc16usb(run.report), want = [USB.pidByte(USB.PID.DATA0), ...run.report, c & 255, c >> 8, 1];
        const ok = got === 'IN then ACK' && m.errors.length === 0 && r.rx.join() === want.join() && !conflict(r);
        return [ok, `Device received ${got || 'nothing'}${m.errors.length ? ' (' + m.errors[0] + ')' : ''}; the engine pushed ${r.rx.map(hex2).join(' ') || 'nothing'} (PID, data, CRC, status 1 = CRC good).`];
      },
    },
    eth: {
      controls: [{ id: 'text', label: 'Payload text (in a broadcast frame)', value: 'Hello from TE-16', type: 'text' }],
      build(v, p) {
        const body = ETH.body([255, 255, 255, 255, 255, 255], [0x02, 0x54, 0x45, 0x31, 0x36, 0x00], 0x88B5, [...v.text].map(c => c.charCodeAt(0) & 255));
        return { world: uartTxWorld(), host: ETH.hostBytes(body), frame: ETH.withFcs(body), lat: chipLat(p.div), ticks: (body.length + 12) * 48 + 400 };
      },
      check(r, p, run) {
        const pins = { tdp: p.pins.tdp ?? 0, tdm: p.pins.tdm ?? 1 }, half = Math.round(CLK_HZ / p.div / 20e6);
        const d = decodeEth(r.trace, pins, half), f = d.frames[0];
        run.events = d.frames.map(fr => ({ t: fr.t, label: `frame ${fr.frame.length} bytes ${fr.crcOk ? 'CRC good' : 'CRC BAD'}`, kind: fr.crcOk ? 'byte' : 'nack' }));
        const ok = d.frames.length === 1 && f.errors.length === 0 && f.preambleOk && f.crcOk && f.frame.join() === run.frame.join() && f.idle === 6 * half;
        return [ok, f ? `Receiver got a ${f.frame.length}-byte frame: preamble ${f.preambleOk ? 'good' : 'BAD'}, CRC-32 (made by the chip) ${f.crcOk ? 'good' : 'BAD'}, start of idle ${f.idle} ticks${f.errors.length ? '; ' + f.errors[0] : ''}. Link pulses come every 16 ms while idle.` : 'No frame on the wire.'];
      },
    },
  };

  const api = { CLK_HZ, MEM, NAMES, chipLat, assemble, disasm, simulate, decodeUart, uartTxWorld, uartRxWorld, spiWorld, i2cWorld,
    i2cTarget, i2cRules, crc5usb, crc16usb, crc32, bitsOf, packBits, CRC_POLY, CRC_INIT, CRC_RESIDUE, USB, usbDevice, ETH, decodeEth, PROGRAMS, PROGRAMS_V1, V1, hex2 };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.TE16 = api;
})(this);
