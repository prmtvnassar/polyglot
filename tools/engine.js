// TE-16 teaching engine: assembler, cycle model, and independent protocol models.
// The same file runs in the browser (ref-only-learning/sim.html loads it directly) and in node (test/engine/).
(function (root) {
  'use strict';
  const CLK_HZ = 60e6;
  const MEM = 64;
  const OP = { jmp: 0, wait: 1, set: 2, out: 3, in: 4, ld: 5, fifo: 6 };
  const COND = { '': 0, 'x--': 1, 'y--': 2, b: 3 };
  const NAMES = ['jmp', 'wait', 'set', 'out', 'in', 'ld', 'fifo', 'resv'];

  // ---------- assembler: two passes, like DDCA 6.5.4 ----------
  function assemble(src) {
    const labels = {}, pins = {}, items = [], errors = [];
    let div = 1;
    const lines = src.split('\n');
    lines.forEach((raw, i) => {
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
        if (p[0] === '.div' && /^\d+$/.test(p[1]) && +p[1] >= 1 && +p[1] <= 65535) div = +p[1];
        else if (p[0] === '.pin' && /^[A-Za-z_]\w*$/.test(p[1] || '') && /^[0-7]$/.test(p[2] || '')) pins[p[1].toLowerCase()] = +p[2];
        else errors.push(`line ${i + 1}: bad directive "${line}" (use .div N or .pin name 0-7)`);
        return;
      }
      let delay = 0;
      m = line.match(/\[\s*(\d+)\s*\]\s*$/);
      if (m) { delay = +m[1]; line = line.slice(0, m.index).trim(); }
      const sp = line.search(/\s/);
      const mnem = (sp < 0 ? line : line.slice(0, sp)).toLowerCase();
      const args = sp < 0 ? [] : line.slice(sp).split(',').map(s => s.trim().toLowerCase()).filter(Boolean);
      items.push({ line: i, mnem, args, delay });
    });
    if (items.length > MEM) errors.push(`program has ${items.length} instructions; memory holds ${MEM}`);

    const words = [];
    const pinOf = (s, it) => {
      if (s in pins) return pins[s];
      if (/^[0-7]$/.test(s)) return +s;
      throw `unknown pin "${s}" (declare it with .pin ${s} N)`;
    };
    const dir = s => { if (s === 'lsb') return 0; if (s === 'msb') return 1; throw `expected lsb or msb, got "${s}"`; };
    const want = (it, n) => { if (it.args.length !== n) throw `${it.mnem} takes ${n} operand${n === 1 ? '' : 's'}`; };
    for (const it of items) {
      try {
        if (it.delay > 31) throw `delay [${it.delay}] too large; the field holds 0-31`;
        let op, a;
        switch (it.mnem) {
          case 'jmp': {
            let cond = '', target;
            if (it.args.length === 1) target = it.args[0];
            else { want(it, 2); cond = it.args[0]; target = it.args[1]; }
            if (!(cond in COND)) throw `unknown condition "${cond}" (use x--, y-- or b)`;
            if (!(target in labels)) throw `unknown label "${target}"`;
            op = OP.jmp; a = (COND[cond] << 6) | labels[target]; break;
          }
          case 'wait': {
            want(it, 2);
            if (!/^[01]$/.test(it.args[0])) throw 'wait level must be 0 or 1';
            op = OP.wait; a = (+it.args[0] << 3) | pinOf(it.args[1]); break;
          }
          case 'set': {
            want(it, 2);
            const mode = { '0': 0, '1': 1, z: 2 }[it.args[1]];
            if (mode === undefined) throw 'set value must be 0, 1 or z';
            op = OP.set; a = (mode << 3) | pinOf(it.args[0]); break;
          }
          case 'out': {
            if (it.args.length !== 2 && it.args.length !== 3) throw 'out takes pin, lsb|msb [, od]';
            const od = it.args[2] === undefined ? 0 : (it.args[2] === 'od' ? 1 : (() => { throw 'third operand must be od'; })());
            op = OP.out; a = (od << 4) | (dir(it.args[1]) << 3) | pinOf(it.args[0]); break;
          }
          case 'in': {
            want(it, 2);
            op = OP.in; a = (dir(it.args[1]) << 3) | pinOf(it.args[0]); break;
          }
          case 'ld': {
            want(it, 2);
            const reg = { x: 0, y: 1 }[it.args[0]];
            if (reg === undefined) throw 'ld register must be x or y';
            if (!/^\d+$/.test(it.args[1]) || +it.args[1] > 127) throw 'ld value must be 0-127';
            op = OP.ld; a = (reg << 7) | +it.args[1]; break;
          }
          case 'pull': want(it, 0); op = OP.fifo; a = 0; break;
          case 'push': want(it, 0); op = OP.fifo; a = 1; break;
          default: throw `unknown instruction "${it.mnem}"`;
        }
        words.push((op << 13) | (it.delay << 8) | a);
      } catch (e) {
        errors.push(`line ${it.line + 1}: ${e}`);
        words.push(0);
      }
    }
    const lineOfAddr = items.map(it => it.line);
    return { words, errors, labels, pins, div, lineOfAddr, count: items.length };
  }

  function disasm(w, pinNames) {
    const op = w >> 13, d = (w >> 8) & 31, a = w & 255;
    const pn = p => (pinNames && pinNames[p]) || String(p);
    const dl = d ? ` [${d}]` : '';
    switch (op) {
      case 0: return `jmp ${['', 'x--, ', 'y--, ', 'b, '][a >> 6]}${a & 63}${dl}`;
      case 1: return `wait ${(a >> 3) & 1}, ${pn(a & 7)}${dl}`;
      case 2: return `set ${pn(a & 7)}, ${['0', '1', 'z', '?'][(a >> 3) & 3]}${dl}`;
      case 3: return `out ${pn(a & 7)}, ${(a >> 3) & 1 ? 'msb' : 'lsb'}${(a >> 4) & 1 ? ', od' : ''}${dl}`;
      case 4: return `in ${pn(a & 7)}, ${(a >> 3) & 1 ? 'msb' : 'lsb'}${dl}`;
      case 5: return `ld ${a >> 7 ? 'y' : 'x'}, ${a & 127}${dl}`;
      case 6: return (a & 1 ? 'push' : 'pull') + dl;
      default: return 'reserved';
    }
  }

  // ---------- cycle model ----------
  // One loop iteration = one tick (clk / div). Every executed instruction takes
  // 1 + delay ticks. WAIT and PULL stall (repeat the same tick) until ready.
  // Inputs read at tick t see the bus as resolved at tick t-1 (a registered input).
  function simulate(prog, world, hostBytes, maxTicks) {
    const mem = new Array(MEM).fill(0);
    prog.words.forEach((w, i) => { mem[i] = w; });
    const st = { pc: 0, dly: 0, x: 0, y: 0, osr: 0, isr: 0, b: 0, out: 0, oe: 0, last: 0 };
    const txq = hostBytes.slice(), rx = [];
    let bus = 0xff;                       // everything pulled up before tick 0
    const trace = [];
    let idle = 0, halted = false;
    for (let t = 0; t < maxTicks; t++) {
      const seen = bus;
      const rec = { t, seen, txValid: txq.length > 0 };
      if (st.dly > 0) { st.dly--; rec.kind = 'delay'; rec.pc = st.last; }
      else {
        const pc = st.pc, w = mem[pc], op = w >> 13, d = (w >> 8) & 31, a = w & 255;
        const pin = a & 7, inbit = (seen >> pin) & 1;
        let next = (pc + 1) % MEM, stall = false;
        switch (op) {
          case 0: {
            const c = a >> 6;
            let take = c === 0 || (c === 1 && st.x !== 0) || (c === 2 && st.y !== 0) || (c === 3 && st.b === 1);
            if (take && c === 1) st.x--;
            if (take && c === 2) st.y--;
            if (take) next = a & 63;
            break;
          }
          case 1: if (inbit !== ((a >> 3) & 1)) stall = true; break;
          case 2: {
            const mode = (a >> 3) & 3;
            if (mode === 2) st.oe &= ~(1 << pin);
            else if (mode < 2) { st.oe |= 1 << pin; st.out = (st.out & ~(1 << pin)) | (mode << pin); }
            break;
          }
          case 3: {
            const msb = (a >> 3) & 1, od = (a >> 4) & 1;
            const bit = msb ? (st.osr >> 7) & 1 : st.osr & 1;
            st.osr = msb ? (st.osr << 1) & 255 : st.osr >> 1;
            if (od) { st.out &= ~(1 << pin); if (bit) st.oe &= ~(1 << pin); else st.oe |= 1 << pin; }
            else { st.oe |= 1 << pin; st.out = (st.out & ~(1 << pin)) | (bit << pin); }
            break;
          }
          case 4: {
            st.isr = (a >> 3) & 1 ? ((st.isr << 1) | inbit) & 255 : (st.isr >> 1) | (inbit << 7);
            st.b = inbit; break;
          }
          case 5: if (a >> 7) st.y = a & 127; else st.x = a & 127; break;
          case 6:
            if (a & 1) { rx.push(st.isr); rec.pushed = st.isr; st.isr = 0; }
            else if (txq.length) { st.osr = txq.shift(); rec.pulled = st.osr; }
            else stall = true;
            break;
          default: stall = true; halted = true;
        }
        rec.pc = pc;
        if (stall) rec.kind = 'stall';
        else { rec.kind = 'exec'; st.dly = d; st.pc = next; st.last = pc; }
      }
      // resolve the bus: the engine's drive plus whatever the outside world drives
      const ext = world.drive(t);
      let v = 0;
      rec.who = [];
      for (let p = 0; p < 8; p++) {
        const eng = (st.oe >> p) & 1 ? ((st.out >> p) & 1) : null;
        const e = ext[p];                 // undefined, 'low', 0 or 1
        let val, who;
        if (eng !== null && e !== undefined) {
          val = (eng === 0 || e === 'low' || e === 0) ? 0 : 1;
          who = (eng === 0 && (e === 'low' || e === 0)) ? 'both' : (eng === 0 ? 'engine' : (val === 0 ? 'conflict' : 'engine'));
        } else if (eng !== null) { val = eng; who = 'engine'; }
        else if (e !== undefined) { val = e === 'low' ? 0 : e; who = 'world'; }
        else { val = 1; who = 'pullup'; }
        v |= val << p;
        rec.who.push(who);
      }
      bus = v;
      world.observe(t, bus);
      Object.assign(rec, { bus, x: st.x, y: st.y, osr: st.osr, isr: st.isr, b: st.b, out: st.out, oe: st.oe, nextPc: st.pc, dly: st.dly });
      trace.push(rec);
      if (halted) { rec.halt = true; break; }
      idle = (rec.kind === 'stall' && txq.length === 0 && world.quiet(t)) ? idle + 1 : 0;
      if (idle > 24) break;
    }
    return { trace, rx, halted };
  }

  // ---------- independent protocol models (written from the protocol rules, not from the programs) ----------
  const bitOf = (bus, p) => (bus >> p) & 1;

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
  function spiWorld(pins, responses) {
    const m = { cs: 1, sck: 0, byteIdx: 0, cur: 0, outIdx: 0, rxBits: 0, rxCount: 0, received: [], events: [] };
    return {
      model: m,
      drive() { const e = []; if (m.cs === 0) e[pins.miso] = (m.cur >> (7 - Math.min(m.outIdx, 7))) & 1; return e; },
      observe(t, bus) {
        const cs = bitOf(bus, pins.cs), sck = bitOf(bus, pins.sck);
        if (m.cs === 1 && cs === 0) {
          m.cur = responses.length ? responses[m.byteIdx % responses.length] : 0xff;
          m.byteIdx++; m.outIdx = 0; m.rxBits = 0; m.rxCount = 0;
          m.events.push({ t, label: 'CS low' });
        }
        if (cs === 0 && m.sck === 0 && sck === 1) {
          m.rxBits = ((m.rxBits << 1) | bitOf(bus, pins.mosi)) & 255;
          m.events.push({ t, label: String(bitOf(bus, pins.mosi)), kind: 'bit' });
          if (++m.rxCount === 8) { m.received.push(m.rxBits); m.events.push({ t, label: 'got 0x' + hex2(m.rxBits), kind: 'byte' }); m.rxCount = 0; }
        }
        if (cs === 0 && m.sck === 1 && sck === 0) m.outIdx++;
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

  const api = { CLK_HZ, MEM, NAMES, assemble, disasm, simulate, decodeUart, uartTxWorld, uartRxWorld, spiWorld, i2cWorld, PROGRAMS, hex2 };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.TE16 = api;
})(this);
