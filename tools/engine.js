// polyglot_core teaching engine: assembler, cycle model, and independent protocol models.
// The same file runs in the browser (ref-only-learning/sim.html loads it directly) and in node (test/).
//
// Instruction set v1 (docs/isa.md section 11) adds to v0 only in bits v0 leaves at 0,
// so every v0 program assembles to the same words and runs the same way:
//   side-set            .side name N [od]: every instruction also drives pin N (bit 12; delays 0-15)
//   out ..., pair|rep   pair: also drive pin+1 opposite; rep: repeat until OSR is empty (one
//                       instruction sends a byte)
//   in ..., rep         repeat until a byte is complete
//   set ..., both       also set pin+1 the same way, in the same tick
//   wait lvl, pin [, N] N: give up after N ticks; b = 1 if the level came
//   pull [x|y]          load a counter from the host
//   instruction 7 (ctl), sub-operation in bits 11-8, operand in bits 7-0, no delay:
//     mov osr|x|y, n   mov osr|x|y|isr, osr|x|y|isr|pins   bits n   push b
//     (side configuration, inserted by the assembler)
//   ctl 4 out b, 5 mov b, par, 8 call, 11 ret, 12 cmp isr, y; mov source 5 = zero; in ..., inv. Sub-operations 6 and 13-15 are reserved: the simulator stops on them.
(function (root) {
  'use strict';
  const CLK_HZ = 60e6;
  const MEM = 64;
  const OP = { jmp: 0, wait: 1, set: 2, out: 3, in: 4, ld: 5, fifo: 6, ctl: 7 };
  const COND = { '': 0, 'x--': 1, 'y--': 2, b: 3 };
  const NAMES = ['jmp', 'wait', 'set', 'out', 'in', 'ld', 'fifo', 'ctl'];
  const CTL = { movosr: 0, movx: 1, movy: 2, mov: 3, outb: 4, movbpar: 5, bits: 7, call: 8, pushb: 9, side: 10, ret: 11, cmp: 12 };
  // mov register numbers (ctl 3: source in operand bits 6-4, destination in bits 1-0)
  const REG = { osr: 0, x: 1, y: 2, isr: 3, pins: 4, zero: 5 }, REGN = ['osr', 'x', 'y', 'isr', 'pins', 'zero'];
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
            if (it.args.length !== 2 && it.args.length !== 3) throw 'wait takes level (0 or 1), pin [, most ticks]';
            const lv = it.args[0];
            if (!/^(0|1)$/.test(lv)) throw 'wait level must be 0 or 1';
            op = OP.wait; a = (+lv << 3) | pinOf(it.args[1]);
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
            if (it.args[0] === 'b') { want(it, 2); sub = CTL.outb; a = dir(it.args[1]) << 3; break; }
            if (it.args.length < 2) throw 'out takes pin, lsb|msb [, od|pair] [, rep]';
            const f = flags(it, 2, ['od', 'pair', 'rep']);
            if (f.od && f.pair) throw 'out cannot be both od and pair';
            op = OP.out; a = (f.rep << 7) | (f.pair << 5) | (f.od << 4) | (dir(it.args[1]) << 3) | pinOf(it.args[0]);
            break;
          }
          case 'in': {
            if (it.args.length < 2) throw 'in takes pin, lsb|msb [, inv] [, rep]';
            const f = flags(it, 2, ['rep', 'inv']);
            op = OP.in; a = ((f.rep | 0) << 5) | ((f.inv | 0) << 4) | (dir(it.args[1]) << 3) | pinOf(it.args[0]); break;
          }
          case 'ld': {
            want(it, 2);
            const reg = { x: 0, y: 1 }[it.args[0]];
            if (reg === undefined) throw 'ld register must be x or y';
            op = OP.ld; a = (reg << 7) | imm(it.args[1], 127); break;
          }
          case 'pull': {
            if (it.args.length > 1) throw 'pull takes [x|y]';
            const reg = { undefined: 0, x: 1, y: 2 }[it.args[0]];
            if (reg === undefined) throw 'pull loads OSR, x or y';
            op = OP.fifo; a = reg << 1; break;
          }
          case 'push':
            if (it.args.length === 1 && it.args[0] === 'b') { sub = CTL.pushb; a = 0; break; }
            want(it, 0); op = OP.fifo; a = 1; break;
          case 'mov': {
            want(it, 2);
            if (it.args[0] === 'b' && it.args[1] === 'par') { sub = CTL.movbpar; a = 0; break; }
            const dst = REG[it.args[0]], src = REG[it.args[1]];
            if (src !== undefined) {
              if (dst === undefined || dst > 3) throw 'mov copies into osr, x, y or isr';
              sub = CTL.mov; a = (src << 4) | dst; break;
            }
            if (dst === undefined || dst > 2) throw 'mov loads a number into osr, x or y';
            sub = dst; a = imm(it.args[1], 255); break;
          }
          case 'bits': want(it, 1); sub = CTL.bits; a = imm(it.args[0], 8); break;
          case 'call': want(it, 1); if (!(it.args[0] in labels)) throw `unknown label "${it.args[0]}"`; sub = CTL.call; a = labels[it.args[0]]; break;
          case 'ret': want(it, 0); sub = CTL.ret; a = 0; break;
          case 'cmp': if (it.args.join(',') !== 'isr,y') throw 'cmp takes isr, y'; sub = CTL.cmp; a = 0; break;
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
      case 1: return `wait ${(a >> 3) & 1}, ${pn(a & 7)}${timed ? ', ' + (d + 1) : ''}${tail}`;
      case 2: return `set ${pn(a & 7)}, ${['0', '1', 'z', '?'][(a >> 3) & 3]}${fl((a >> 5) & 1 && 'both')}${tail}`;
      case 3: return `out ${pn(a & 7)}, ${(a >> 3) & 1 ? 'msb' : 'lsb'}${fl((a >> 5) & 1 ? 'pair' : (a >> 4) & 1 && 'od', (a >> 7) && 'rep')}${tail}`;
      case 4: return `in ${pn(a & 7)}, ${(a >> 3) & 1 ? 'msb' : 'lsb'}${fl((a >> 4) & 1 && 'inv', (a >> 5) & 1 && 'rep')}${tail}`;
      case 5: return `ld ${a >> 7 ? 'y' : 'x'}, ${a & 127}${tail}`;
      case 6: return (a & 1 ? 'push' : 'pull' + ['', ' x', ' y', ' ?'][(a >> 1) & 3]) + tail;
      default: {
        const s = { 0: 'mov osr, ' + a, 1: 'mov x, ' + a, 2: 'mov y, ' + a, 3: `mov ${REGN[a & 3]}, ${REGN[(a >> 4) & 7] || '?'}`, 4: `out b, ${(a >> 3) & 1 ? 'msb' : 'lsb'}`, 5: 'mov b, par', 7: 'bits ' + a,
          8: 'call ' + (a & 63), 9: 'push b', 11: 'ret', 12: 'cmp isr, y',
          10: `side-set on pin ${a & 7}${(a >> 3) & 1 ? ' od' : ''}${(a >> 4) & 1 ? '' : ' (off)'}` }[sub];
        return (s || 'halt') + sd;
      }
    }
  }

  // ---------- cycle model ----------
  // One loop iteration = one tick (clk / div). Every executed instruction takes 1 + delay ticks.
  // wait and pull stall (repeat the same tick) until ready.
  // Inputs read at tick t see the bus as resolved at tick t - lat (default 1: a registered input).
  // Pass opts.lat = chipLat(div) to see pins as late as the chip does. opts.lite keeps only
  // { bus, conflict } per tick, for runs of millions of ticks.
  // tools/engine.js and src/polyglot_core.v must do exactly the same thing on every tick:
  // test/verilog.test.js compares them register by register.
  function simulate(prog, world, hostBytes, maxTicks, opts) {
    const lat = (opts && opts.lat) || 1, lite = !!(opts && opts.lite);
    const mem = new Array(MEM).fill(0);
    prog.words.forEach((w, i) => { mem[i] = w; });
    const st = { pc: 0, dly: 0, x: 0, y: 0, osr: 0, isr: 0, b: 0, out: 0, oe: 0, last: 0, wc: 0,
      sen: 0, spin: 0, sod: 0,                               // side-set configuration
      icnt: 0, ocnt: 0,                                      // bits received, bits left to send
      par: 0, rpc: 0 };                                      // parity since the last pull/push/mov b, par; return address
    const txq = hostBytes.slice(), rx = [], hist = [];
    const trace = [];
    let idle = 0, halted = false;
    const bitAt = (v, p) => (v >> (p & 7)) & 1;
    const drive = (p, v) => { st.oe |= 1 << p; st.out = (st.out & ~(1 << p)) | (v << p); };
    for (let t = 0; t < maxTicks; t++) {
      const seen = t - lat >= 0 ? hist[t - lat] : 0xff;   // everything pulled up before tick 0
      const rec = lite ? {} : { t, seen, txValid: txq.length > 0 };
      let timing = false;
      if (st.dly > 0) { st.dly--; rec.kind = 'delay'; rec.pc = st.last; }
      else {
        const pc = st.pc, w = mem[pc], op = w >> 13, a = w & 255;
        const d = st.sen ? (w >> 8) & 15 : (w >> 8) & 31, sv = (w >> 12) & 1, sub = (w >> 8) & 15;
        const pin = a & 7, inbit = bitAt(seen, pin);
        let next = (pc + 1) % MEM, stall = false, post = d, hold = false, sen = st.sen;
        switch (op) {
          case 0: {
            const c = a >> 6;
            const take = c === 0 || (c === 1 && st.x !== 0) || (c === 2 && st.y !== 0) || (c === 3 && st.b === 1);
            if (take && c === 1) st.x--;
            if (take && c === 2) st.y--;
            if (take) next = a & 63;
            break;
          }
          case 1: {
            const timed = (a >> 4) & 1, want = (a >> 3) & 1;
            if (timed) post = 0;                       // the delay field is the time limit
            if (inbit === want) { if (timed) st.b = 1; }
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
            const msb = (a >> 3) & 1, od = (a >> 4) & 1, pair = (a >> 5) & 1, rep = a >> 7;
            const bit = msb ? (st.osr >> 7) & 1 : st.osr & 1;
            st.osr = msb ? (st.osr << 1) & 255 : st.osr >> 1;
            if (st.ocnt) st.ocnt--;
            st.par ^= bit;
            if (od) { st.out &= ~(1 << pin); if (bit) st.oe &= ~(1 << pin); else st.oe |= 1 << pin; }
            else { drive(pin, bit); if (pair) drive((pin + 1) & 7, bit ^ 1); }
            hold = rep && st.ocnt !== 0;
            break;
          }
          case 4: {
            const msb = (a >> 3) & 1, rep = (a >> 5) & 1, ib = inbit ^ ((a >> 4) & 1);
            st.isr = msb ? ((st.isr << 1) | ib) & 255 : (st.isr >> 1) | (ib << 7);
            st.b = ib; st.par ^= ib;
            st.icnt = (st.icnt + 1) & 7;
            hold = rep && st.icnt !== 0;
            break;
          }
          case 5: if (a >> 7) st.y = a & 127; else st.x = a & 127; break;
          case 6: {
            const reg = (a >> 1) & 3;
            if (a & 1) { rx.push(st.isr); rec.pushed = st.isr; st.isr = 0; st.icnt = 0; st.par = 0; }
            else if (txq.length) {
              const v = txq.shift(); rec.pulled = v; st.par = 0;
              if (reg === 1) st.x = v; else if (reg === 2) st.y = v; else { st.osr = v; st.ocnt = 8; }
            } else stall = true;
            break;
          }
          default: {
            post = 0;
            switch (sub) {
              case 0: st.osr = a; st.ocnt = 8; break;
              case 1: st.x = a; break;
              case 2: st.y = a; break;
              case 3: {                                // mov dst, src
                const s = (a >> 4) & 7, v = s === 5 ? 0 : s === 4 ? seen & 255 : [st.osr, st.x, st.y, st.isr][s];
                if (s > 5 || (a & 0x8C)) { stall = true; halted = true; break; }   // reserved fields
                const dd = a & 3;
                if (dd === 0) { st.osr = v; st.ocnt = 8; } else if (dd === 1) st.x = v; else if (dd === 2) st.y = v; else st.isr = v;
                break;
              }
              case 4: { const msb = (a >> 3) & 1, bt = msb ? (st.osr >> 7) & 1 : st.osr & 1;          // out b
                st.b = bt; st.par ^= bt; st.osr = msb ? (st.osr << 1) & 255 : st.osr >> 1; if (st.ocnt) st.ocnt--; break; }
              case 5: st.b = st.par; st.par = 0; break;                                                   // mov b, par
              case 7: st.ocnt = a & 15; break;
              case 8: st.rpc = (pc + 1) % MEM; next = a & 63; break;                                      // call
              case 11: next = st.rpc; break;                                                              // ret
              case 12: st.b = st.isr === st.y ? 1 : 0; break;                                             // cmp isr, y
              case 9: rx.push(st.b); rec.pushed = st.b; break;
              case 10: st.sen = (a >> 4) & 1; st.spin = a & 7; st.sod = (a >> 3) & 1; break;
              default: stall = true; halted = true;     // reserved: 6, 13-15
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
          icnt: st.icnt, ocnt: st.ocnt, par: st.par, rpc: st.rpc });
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

  // I2C target that accepts writes and reads (moved here from test/common.js so the page can use it).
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

  // ---------- the translators (copies of firmware/*.asm; a test keeps them equal) ----------
  const PROGRAMS_V1 = {
    spi_to_uart: `; SPI to UART translator: read bytes from an SPI device and send each one out as UART, with no host
; in the loop. After start the host does nothing. This chip is the SPI controller (mode 0, highest
; bit first, one byte per select) and the UART sender (8N1, lowest bit first).
; One SPI bit = 8 ticks, one UART bit = 20 ticks.
; .div 1: SPI 7.5 MHz, UART 3,000,000 baud.  .div 26: SPI 288 kHz, UART 115,385 baud.
.div 1
.pin sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
.pin tx 4

        set sck, 0
        set mosi, 0
        set cs, 1
        set tx, 1               ; UART line idles high
next:   set cs, 0               ; select the SPI device
        ld x, 7
bit:    set mosi, 0     [1]     ; clock low; nothing to tell the device
        set sck, 1      [1]     ; rising edge
        in miso, msb    [1]     ; one bit from the device into isr
        set sck, 0              ; falling edge: the device shows its next bit
        jmp x--, bit
        set cs, 1               ; one byte received
        mov osr, isr            ; the translation: received byte -> send register
        set tx, 0       [19]    ; UART start bit
        out tx, lsb, rep [19]   ; 8 data bits
        set tx, 1       [19]    ; stop bit
        jmp next
`,
  };

  // ---------- v1 scenarios: what the host sends, who is on the other end, and what counts as working ----------
  // Each has the shape sim.html's labs use: build(values, prog) -> { world, host, lat, ticks }, check(r, prog, run) -> [ok, message].
  const parseHex = s => s.trim().split(/[\s,]+/).filter(Boolean).map(p => { if (!/^(0x)?[0-9a-f]{1,2}$/i.test(p)) throw `"${p}" is not a hex byte`; return parseInt(p.replace(/^0x/i, ''), 16); });
  const hx = n => '0x' + hex2(n);
  const V1 = {
    spi_to_uart: {
      controls: [{ id: 'bytes', label: 'Bytes the SPI device sends (hex)', value: '48 69 21', type: 'text' }],
      build(v, p) {
        const bytes = parseHex(v.bytes);
        if (!bytes.length || bytes.length > 8) throw 'enter 1 to 8 bytes';
        const pins = { sck: p.pins.sck ?? 0, mosi: p.pins.mosi ?? 1, miso: p.pins.miso ?? 2, cs: p.pins.cs ?? 3 };
        return { world: spiWorld(pins, bytes), host: [], bytes, lat: chipLat(p.div), ticks: bytes.length * 270 + 30 };
      },
      check(r, p, run) {
        const tx = p.pins.tx ?? 4, n = run.bytes.length, ch = b => b >= 32 && b < 127 ? ` '${String.fromCharCode(b)}'` : '';
        const frames = decodeUart(r.trace, tx, p.div, CLK_HZ / p.div / 20).slice(0, n);
        const got = run.world.model.events.filter(e => e.kind === 'byte').slice(0, n);
        const movs = r.trace.filter(x => x.kind === 'exec' && p.words[x.pc] >> 13 === 7 && ((p.words[x.pc] >> 8) & 15) === 3).slice(0, n);
        // the story, in order: the byte arrives on SPI, moves inside the chip, leaves on UART
        run.events = [
          ...got.map((e, i) => ({ t: e.t, label: `SPI in ${hx(run.bytes[i])}`, kind: 'byte' })),
          ...movs.map(x => ({ t: x.t, label: `mov ${hx(x.osr)}`, kind: 'cond' })),
          ...frames.map(f => ({ t: f.start, label: `UART out ${hx(f.byte)}${ch(f.byte)}`, kind: 'ack' })),
        ].sort((a, b) => a.t - b.t);
        run.marks = frames.flatMap(f => f.ticks.map((t, k) => ({ t, row: tx, label: k === 0 ? 'S' : k === 9 ? 'P' : String(f.bits[k]) })));
        const ok = frames.length === n && frames.every((f, i) => f.byte === run.bytes[i] && f.startOk && f.stopOk) && r.rx.length === 0 && !conflict(r);
        return [ok, `No host in the loop. The SPI device sent ${run.bytes.map(hx).join(' ')}; the UART receiver got ${frames.map(f => hx(f.byte) + ch(f.byte)).join(' ') || 'nothing'}.`];
      },
    },
  };

  const api = { CLK_HZ, MEM, NAMES, chipLat, assemble, disasm, simulate, decodeUart, uartTxWorld, uartRxWorld, spiWorld, i2cWorld,
    i2cTarget, i2cRules, PROGRAMS, PROGRAMS_V1, V1, hex2 };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.polyglot_core = api;
})(this);
