# The engine, explained from the ground up

A walk through everything built so far, slow enough that you can redo it on paper: run a program by hand, encode instructions by hand, count every flip-flop, and then design and cost your own instruction set.

Every number here was measured in this repo on 2026-11-20 (tests, assembler output, yosys synthesis). Where something is an estimate, it says so.

**How to read it**

| If you want to... | Read |
| --- | --- |
| Understand the idea in 10 minutes | Parts 1 and 2 |
| Encode and run a program by hand | Parts 3 and 4 |
| Know exactly what every wire and flip-flop does | Part 5 |
| Design your own instruction set and cost it | Parts 6 and 7 |
| Look up a word | Glossary at the end |

---

## Part 1. The idea

### 1.1 A protocol is just pins changing over time

UART, SPI and I2C look different, but each one is only this: some pins go high and low with exact timing, and some pins are read at exact moments.

UART sending the byte `0x41` (the letter `A`, binary `0100 0001`) on one wire, lowest bit first:

```
idle  start  b0  b1  b2  b3  b4  b5  b6  b7  stop  idle
‾‾‾‾‾|_____|‾‾‾|___|___|___|___|___|‾‾‾|___|‾‾‾‾‾‾‾‾‾‾‾‾
       0     1   0   0   0   0   0   1   0    1
      |<-->| one bit = 8.68 µs at 115,200 bits per second
```

SPI is the same idea with a clock wire next to the data wire. I2C is the same idea with two wires that can only be pulled low, never pushed high.

So instead of building three protocol circuits, we build **one tiny machine whose whole job is "set a pin, wait exactly N ticks, read a pin"**, and give it a different short program for each protocol.

### 1.2 Three ways to build it, and why we chose the third

| Option | How | Problem |
| --- | --- | --- |
| Fixed hardware per protocol | A UART circuit, an SPI circuit, an I2C circuit | Three designs, three sets of bugs, and nothing new can be added after the chip is made |
| A normal small processor | Software toggles the pins | Timing jitters: every instruction takes a different time, interrupts get in the way |
| **A timing engine** (ours) | Every instruction takes an exact, known number of ticks | Has to be designed carefully, which is what this document is about |

The Raspberry Pi RP2040 chip has the same kind of block (called PIO). Ours is smaller and simpler, and every part of it is ours.

### 1.3 The whole machine in one picture

```
              host (later: the "host link")
        bytes in │            ▲ bytes out
                 ▼            │
           ┌─────────────────────────────────────────────┐
  program  │  program memory: 64 words × 16 bits          │
  loading ─►  (src/te16_imem.v)                           │
           │        │ word at address pc                  │
           │        ▼                                     │
           │  decode ──► do one thing per tick            │
           │             registers: pc, dly, x, y,        │
           │             osr (send), isr (receive), b     │
           │                │                ▲            │
           └────────────────┼────────────────┼────────────┘
                            ▼                │
                     pin_out, pin_oe      pin_in
                            │                ▲
                            ▼         ┌──────┴──────┐
                         8 chip pins ─► pin cleaning │ (src/pin_sync.v)
                                      └─────────────┘
```

---

## Part 2. Time

Get this part right and everything else is easy.

### 2.1 Clock, divider, tick

- The chip clock runs at **50 MHz**: one clock every **20 ns**.
- A counter called the **divider** counts clocks. Every `div` clocks it produces one **tick**.
- The engine does **at most one thing per tick**, and nothing at all between ticks.

```
clock   ┌┐┌┐┌┐┌┐┌┐┌┐┌┐┌┐┌┐┌┐┌┐┌┐   (div = 4 shown)
tick    ┌─┐     ┌─┐     ┌─┐         one tick every 4 clocks
engine   ^ acts  ^ acts  ^ acts
```

`div = 0` behaves like `div = 1` (a tick every clock). The largest is 65,535.

**Formula:** `tick length = div × 20 ns`.

### 2.2 Delay: how one instruction lasts a long time

Every instruction carries a **delay** from 0 to 31. After it runs, the engine sits still for that many extra ticks.

**Formula:** `ticks an instruction takes = 1 + delay` (plus any time it spends stalled, see 2.3).

So `set tx, 0 [13]` sets the pin low, then holds for 13 more ticks: **14 ticks total**.

### 2.3 Stall: waiting for something outside

Two instructions can wait for the outside world:

- `wait` waits until a pin reaches a level.
- `pull` waits until the host has a byte.

While waiting, the instruction **repeats every tick and changes nothing**. When the condition is true it runs for real, and only then does its delay start.

### 2.4 Turning a protocol speed into numbers

You pick `div` and the number of ticks per bit so that `div × ticks per bit = clocks per bit`.

| Protocol | Clocks per bit | Our choice | Exact? |
| --- | --- | --- | --- |
| UART 115,200 | 50,000,000 / 115,200 = 434.03 | div 31 × 14 ticks = 434 | 0.007% off. UART tolerates about 2% |
| I2C 100 kHz | 500 (one full clock period) | div 50 (1 µs ticks), 5 ticks low + 5 high | exact |
| SPI | free choice | div 2 (40 ns ticks), 8 ticks per bit = 3.125 MHz | exact |

**On paper:** to hit a speed, factor the clocks per bit into `div × ticks`, keeping ticks small enough that the delay field (0 to 31) can express them. Then check how much time the loop's other instructions eat (Part 4 shows this).

### 2.5 Exercise

UART at 9,600 bits per second. Clocks per bit = 50,000,000 / 9,600 = 5,208.3.
Try 14 ticks per bit: div = 5,208 / 14 = 372. 372 × 14 = 5,208. Error 0.006%. The same program as 115,200 works, with only `.div` changed.

---

## Part 3. The instruction word

### 3.1 Sixteen bits, three fields

```
 15 14 13 │ 12 11 10  9  8 │  7  6  5  4  3  2  1  0
  which   │     delay      │        details
  (op)    │    0 to 31     │  (meaning depends on op)
```

Why these sizes:

- **3 bits of op** gives 8 instruction kinds. We use 7 and keep the 8th free.
- **5 bits of delay** gives 0 to 31. UART needs 13 and UART receive needs 19, so 4 bits (0 to 15) would not be enough.
- **8 bits of details** is what is left. It holds a pin number (3 bits, 8 pins), a jump address (6 bits, 64 words), or a value (7 bits, 0 to 127).

A rule that makes the hardware cheap: **in the details field, the pin number is always bits 2-0, and bit 3 is always the "which way" bit** (level for `wait`, bit order for `in` and `out`). The decoder never has to ask which instruction it is before picking the pin.

### 3.2 The seven instructions, with the hardware each one needs

| op | Written as | Details bits | What it does | Hardware it needs |
| --- | --- | --- | --- | --- |
| 0 | `jmp label` / `jmp x--, label` / `jmp y--, label` / `jmp b, label` | 7-6 condition (00 always, 01 `x--`, 10 `y--`, 11 `b`), 5-0 address | Go to address. `x--`: only if x ≠ 0, and then x = x − 1 | Load pc from details; "is x zero" test; x and y decrementers |
| 1 | `wait 0, pin` / `wait 1, pin` | 3 level, 2-0 pin | Stall until the pin reads that level | Pin multiplexer (pick 1 of 8 pins) and a compare |
| 2 | `set pin, 0` / `1` / `z` | 4-3 mode (00 low, 01 high, 10 let go), 2-0 pin | Drive the pin low or high, or stop driving it | Write one bit of `pin_out` and one bit of `pin_oe` |
| 3 | `out pin, lsb` / `msb` / `msb, od` | 4 od, 3 msb, 2-0 pin | Put the next bit of `osr` on the pin and shift `osr` | Shifter for `osr`; "od" turns a 1 into "let go" |
| 4 | `in pin, lsb` / `msb` | 3 msb, 2-0 pin | Shift the pin into `isr`, and copy it into `b` | Shifter for `isr` |
| 5 | `ld x, n` / `ld y, n` | 7 which counter, 6-0 value | Load a counter with 0 to 127 | Load path into x and y |
| 6 | `pull` / `push` | 0: 0 pull, 1 push | `pull`: host byte into `osr` (stalls if none). `push`: `isr` to the host, then clear `isr` | Two strobes to the host side |
| 7 | (none) | | Stops the engine forever. Kept free | Nothing; it is just "always stall" |

All other bits must be 0. They are the free room for our own twist.

### 3.3 Encoding by hand

Take `set tx, 0 [13]` with `tx` on pin 0:

```
op = 2 (set)         -> 010
delay = 13           -> 01101
details: mode 00 (low) in bits 4-3, pin 000 in bits 2-0
                     -> 000 00 000
word = 010 01101 00000000 = 0x4D00
```

`out tx, lsb [12]`: op 3 = `011`, delay 12 = `01100`, details: od 0, msb 0, pin 0 = `00000000`. Word `0x6C00`.

`jmp x--, bit` where `bit` is address 4: op 0 = `000`, delay 0, details: condition 01 in bits 7-6, address 000100 in bits 5-0 = `01 000100`. Word `0x0044`.

### 3.4 A whole program, by hand and checked against the assembler

`firmware/uart_tx.asm`:

| Addr | Assembly | op | delay | details | Hex | Ticks |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | `set tx, 1` | 010 | 00000 | 000 01 000 | `4008` | 1 |
| 1 | `start: pull` | 110 | 00000 | 0000000 0 | `C000` | 1 + stall |
| 2 | `ld x, 7` | 101 | 00000 | 0 0000111 | `A007` | 1 |
| 3 | `set tx, 0 [13]` | 010 | 01101 | 000 00 000 | `4D00` | 14 |
| 4 | `bit: out tx, lsb [12]` | 011 | 01100 | 000 0 0 000 | `6C00` | 13 |
| 5 | `jmp x--, bit` | 000 | 00000 | 01 000100 | `0044` | 1 |
| 6 | `set tx, 1 [13]` | 010 | 01101 | 000 01 000 | `4D08` | 14 |
| 7 | `jmp start` | 000 | 00000 | 00 000001 | `0001` | 1 |

These hex words are exactly what `tools/engine.js` produces. Try encoding `firmware/spi_master.asm` yourself, then check: its words are `4000 400B C000 4003 A007 6109 4108 810A 4000 0045 C001 400B 0002`.

---

## Part 4. Run it by hand

### 4.1 One tick at a time

Sending `0x41` with UART send, the host byte already waiting. "After tick" means the state once that tick's clock edge has passed.

| Tick | pc runs | What happens | tx pin after | x | osr | dly after |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 0 `set tx,1` | line goes high (idle) | 1 | 0 | 00 | 0 |
| 1 | 1 `pull` | byte arrives: osr = 0x41 | 1 | 0 | 41 | 0 |
| 2 | 2 `ld x,7` | x = 7 | 1 | 7 | 41 | 0 |
| 3 | 3 `set tx,0 [13]` | start bit begins | 0 | 7 | 41 | 13 |
| 4 to 16 | (holding) | dly counts 13 down to 0 | 0 | 7 | 41 | 12 … 0 |
| 17 | 4 `out tx,lsb [12]` | bit 0 = osr[0] = 1, osr shifts right | 1 | 7 | 20 | 12 |
| 18 to 29 | (holding) | | 1 | 7 | 20 | 11 … 0 |
| 30 | 5 `jmp x--,bit` | x ≠ 0: x = 6, go to 4 | 1 | 6 | 20 | 0 |
| 31 | 4 `out` | bit 1 = 0 | 0 | 6 | 10 | 12 |

Check the start bit: low from tick 3 to tick 17 = **14 ticks**. Each data bit: 13 (out) + 1 (jmp) = **14 ticks**. The timing falls out of the program; there is no hidden timer.

### 4.2 Finding waste by counting

After the stop bit (`set tx,1 [13]`, 14 ticks) come `jmp start` (1), `pull` (1) and `ld x,7` (1) before the next start bit. So the stop bit really lasts 17 ticks, and back-to-back bytes take **143 ticks instead of 140**. Fix: `set tx,1 [10]`. Counting ticks per line on paper finds this kind of thing immediately.

### 4.3 Rules that are easy to get wrong, and the hardware reason for each

| Rule | Why the hardware does that |
| --- | --- |
| `ld x, 7` then `jmp x--` loops **8** times | The test is "x ≠ 0, then subtract". The pass where x = 0 falls through, so 7 → 0 gives 7 jumps plus the first pass |
| A counter only goes down when the jump is taken | The decrement sits inside the "jump taken" branch |
| The delay starts after the instruction finishes | `dly` is loaded in the same tick the instruction runs, and the hold comes after |
| A delay on `jmp` applies whether or not it jumps | `dly <= delay` happens for every instruction that runs |
| `wait` looks for a level, not a change | It compares the pin to one bit. To catch a falling edge, `wait 1` then `wait 0` |
| Pins are seen late | Pin cleaning adds 2 clocks, and the engine only looks once per tick |
| `pull` overwrites `osr` | There is one send register, no queue inside the engine |
| `push` never waits | It is a one-clock pulse to the host. If nobody takes it, it is gone |
| `jmp b` only tests for 1 | Only 4 conditions fit in 2 bits. "b is 0" did not make the cut |
| The program counter wraps 63 → 0 | pc is 6 bits, and 63 + 1 overflows to 0 |

---

## Part 5. The hardware, wire by wire

Files: `src/te16_core.v` (engine), `src/te16_imem.v` (memory), `src/pin_sync.v` (pin cleaning). The reference copy the tests trust is `test/engine/reference/te16_core.v`.

### 5.1 Every flip-flop, and why it exists

A flip-flop stores one bit and changes only on a clock edge. They are the only memory a digital chip has, so counting them is the first estimate of size.

| Register | Bits | Why that many |
| --- | --- | --- |
| `pc` (program counter) | 6 | 2⁶ = 64 words of memory |
| `dly` (delay counter) | 5 | delay field is 5 bits |
| `x`, `y` (loop counters) | 8 + 8 | holds 0 to 127 from `ld`. See 7.3: the top bit is never used |
| `osr` (send register) | 8 | one byte |
| `isr` (receive register) | 8 | one byte |
| `b` (last bit read) | 1 | for `jmp b` |
| `pin_out` | 8 | value for each pin |
| `pin_oe` | 8 | drive or let go, per pin |
| `divcnt` (divider) | 16 | counts up to 65,535 clocks |
| **Engine total** | **76** | measured by yosys: 60 + 16 |
| Program memory | 64 × 16 = **1,024** | |
| **Total** | **1,100** (1,106 when yosys merges the design into one module: it adds a 6-bit copy of `pc` at the memory) | |

Memory is **93%** of the flip-flops.

### 5.2 What happens inside one clock

Each clock, the engine does all of this at once. Nothing is spread over several clocks.

```
 pc ──► memory read (pick 1 of 64 words) ──► w (16 bits)
                                              │
            ┌─────────────────────────────────┤ split into fields (just wires, free)
            ▼                ▼                ▼
          op (3)          delay (5)       details (8)
            │                                 │ pin = details[2:0]
            │                     pin_in ──► pick 1 of 8 ──► pin_now
            ▼                                 │
     stall? = (wait and pin_now ≠ level) or (pull and no host byte) or (op 7)
            │
     exec = tick and dly = 0 and not stall      (and not in reset)
            │
            ▼
     on the clock edge, if exec:
        pc ← pc + 1 (or the jump address)
        dly ← delay
        and one of: set a pin / shift osr / shift isr / load x or y / pull / push
     else if tick and dly ≠ 0:
        dly ← dly − 1
```

In `src/te16_core.v` this is:

- **Fetch**: `te16_imem u_imem (... .raddr(pc), .rdata(w))`. The memory answers within the same clock.
- **Decode**: `op = w[15:13]`, `delay = w[12:8]`, `arg = w[7:0]`, `pin = arg[2:0]`, `level = arg[3]` and so on. These are only names for wires; they cost no gates.
- **Stall**: one line, `stall = (op == OP_WAIT && pin_now != level) || (op == OP_FIFO && !is_push && !tx_valid) || (op == OP_HALT)`.
- **Execute**: one `always @(posedge clk)` block with one `case` branch per instruction, in the same order as the table in 3.2.

The longest chain of logic in one clock is: memory read → decode → pick a pin → stall → exec → choose each register's next value. All of it must settle within **20 ns**. Nobody has measured whether it does. The first real chip build will tell us. If it does not fit, the fix is to split the work over two clocks (a "fetch stage"), and the programs do not change because they count ticks, not clocks.

### 5.3 The divider

```verilog
wire tick = run && ({1'b0, divcnt} + 17'd1 >= {1'b0, div});
always @(posedge clk)
  if (!rst_n || !run || tick) divcnt <= 0; else divcnt <= divcnt + 1;
```

- It counts 0, 1, 2 … and when `count + 1 ≥ div` it makes a tick and starts again from 0.
- `≥` rather than `=` means that if the host makes `div` smaller while running, the next tick comes at once instead of after 65,536 clocks.
- One extra bit (17 instead of 16) makes clear that `count + 1` cannot overflow.

Cost: a 16-bit adder, a 17-bit compare, and 16 flip-flops.

### 5.4 Program memory

`src/te16_imem.v` is 64 words × 16 bits built from flip-flops.

- **Write side**: one word per clock, used only while loading. A small decoder turns the 6-bit address into 64 "write this word" signals (about 150 gates).
- **Read side**: picking 1 word out of 64 takes a tree of 2-input multiplexers: 63 per bit × 16 bits = **1,008 multiplexers**. Yosys measured exactly 1,008.
- It is in its own file so it can later be swapped for something denser (a latch array or a memory block). One warning, written in the file: a real memory block usually answers one clock late, and the engine expects the answer in the same clock. That swap needs a fetch stage.

### 5.5 Pin cleaning (`src/pin_sync.v`)

A pin from the outside can change at any moment, including exactly when the clock edge arrives. A flip-flop caught at that moment can sit "in between" 0 and 1 for a short time. This is called **metastability**. If two parts of the engine read that pin while it is in between, one may see 0 and the other 1, and the engine does something no program can explain.

The fix is two flip-flops in a row on every input:

```
pin ──►[flip-flop 1]──► meta ──►[flip-flop 2]──► pin_clean ──► engine
           may be undecided     a whole clock to settle
```

Picture: `yosys -p "read_verilog src/pin_sync.v; synth -top pin_sync; show"`.

- Cost: 16 flip-flops for 8 pins. The same module with `W=1` cleans the chip's reset input.
- Price: a pin change reaches the engine **2 clocks (40 ns) later**. At normal dividers this is invisible. At `div = 1` it is 2 extra ticks, which the fast stress tests must allow for.
- Tested by `test/testbenches/tb_pinsync.v`: every pin arrives exactly 2 clocks late. A 1-flip-flop and a 3-flip-flop version both fail it.

### 5.6 What synthesis says

Synthesis (yosys) turns the Verilog into basic gates and flip-flops. Rerun it with the commands below; the output is not kept in the repo.

| Measured | Count |
| --- | --- |
| Flip-flops | 1,106 (1,024 memory + 82 engine, design merged into one module) |
| Logic cells | 1,677 (1,128 of them 2-input multiplexers) |
| Total cells | 2,783 |
| Memory module alone | 2,186 cells (**79%**) |
| Engine logic alone | 588 cells (76 flip-flops + 511 gates + 1 entry that is the memory box itself) |
| Mapped to only NAND, NOR and NOT gates | 5,297 cells |
| Transistors in those gates | 15,764 (yosys: NAND and NOR = 4 transistors each, NOT = 2) |
| Transistors including flip-flops | about 40,000 to 45,000. **Estimate**: yosys does not count flip-flops, and a flip-flop is roughly 20 to 26 transistors |

The engine at block level, with the memory as one box at the bottom right (open the file and zoom):

Picture: `yosys -p "read_verilog src/te16_core.v src/te16_imem.v; proc; opt; show te16_core"`.

These are generic gates, not Tiny Tapeout's real cell library. Real area and real timing come from the chip build (task Y-05).

---

## Part 6. Design your own instruction set on paper

### 6.1 The method

Do these in order. Each step is a sheet of paper.

1. **Draw the waveforms.** For each protocol, draw every pin over time, with the timing rules written on it (I2C: clock low at least 4.7 µs, data steady while the clock is high, and so on).
2. **List the primitive actions.** Circle each moment on the drawings where something happens. Give it a verb: "drive low", "release", "wait for high", "sample", "next bit". The set of verbs you end up with is your instruction list.
3. **Pick the time model.** Ours: one instruction per tick, plus a delay field. Alternatives: a separate timer instruction, or delays measured in clocks. Write down why.
4. **Budget the bits.** Fill a grid like the one in 6.2. Every field has a reason ("6 address bits because 64 words").
5. **Encode every instruction** in the grid. Put shared fields (like the pin number) in the same place every time.
6. **Hand-assemble every program.** Address, assembly, binary, hex, ticks per line, as in 3.4.
7. **Count.** Instructions per program (does it fit?), ticks per bit (fast enough?), ticks lost per byte (as in 4.2).
8. **Cost it** with the cost sheet in 6.3.
9. **Change one thing and recount.** Keep a table of what each change saved and what it cost.

### 6.2 The bit-budget grid (copy this)

```
         15 14 13 12 11 10  9  8  7  6  5  4  3  2  1  0
jmp    [ op     | delay        | cond| address          ]
wait   [ op     | delay        | -  -  -  - |lvl| pin   ]
set    [ op     | delay        | -  -  -|mode |   pin   ]
out    [ op     | delay        | -  -  -|od|msb|  pin   ]
in     [ op     | delay        | -  -  -  - |msb|  pin  ]
ld     [ op     | delay        |x/y| value 0..127       ]
pull   [ op     | delay        | -  -  -  -  -  -  - |p ]
(7)    [ op     | free: 13 bits                         ]
                                  "-" = free bit today
```

Count the dashes. That is your free room. Today: 13 bits in op 7, 7 in `pull`/`push`, 4 in `wait`, 4 in `in`, 3 plus one unused mode in `set`, 3 in `out`.

### 6.3 The cost sheet (rules of thumb, from our measurements)

| You add or remove | Flip-flops | Other cells (about) |
| --- | --- | --- |
| 1 bit of instruction width | 64 (one per word) | 63 multiplexers in the read tree, plus decode |
| Double the memory depth | 1,024 more | about 1,024 more multiplexers |
| An 8-bit register | 8 | 8 to 20 for its next-value choice |
| An N-bit down counter (like `dly`) | N | about 2N |
| An N-bit compare with a constant (zero test) | 0 | about N |
| An N-bit adder (like the divider) | 0 | about 2N to 3N |
| Pick 1 of 8 pins | 0 | 7 multiplexers |
| A new instruction in free bits | usually 0 | 5 to 30, depending on what it touches |

Today's totals for scale: **2,783 cells**, memory 2,186, engine 588.

**The key lesson of the sheet:** anything that touches memory costs in the thousands; anything inside the engine costs in the tens. So instruction-set ideas are cheap, and word width and depth are expensive.

### 6.4 Worked trade-offs with real numbers

**A. Word width 16 → 15 bits.**
Saves 64 flip-flops + 63 multiplexers ≈ **127 cells, 4.6%**. To pay for it, take one bit away from the delay field: delay 0 to 15. UART send still works (needs 13). UART receive needs `[19]` to wait 1.5 bits; with a maximum of 15 it needs one extra instruction (`[15]` then `[3]`), which costs one memory word but no time. I2C fits. Verdict: possible, about 4% smaller, all programs need reassembling.

**B. Memory depth 64 → 32.**
Saves about 512 flip-flops + 512 multiplexers ≈ **1,000 cells, 37%**. But I2C read is 51 instructions and no longer fits. Verdict: only if I2C read can be split or shortened by about 20 instructions.

**C. Side-set: a clock pin that changes as part of any instruction** (listed in `docs/isa.md` section 10).
Takes 2 of the 5 delay bits. The SPI bit loop drops from 5 instructions to about 3, so the fastest SPI goes from 10 MHz to about 16 MHz at `div = 1`. Costs a few gates in the engine but changes every program's timing. Verdict: worth it only if SPI speed matters for the demo.

**D. Load a counter from a host byte** (Y-03 shortlist).
Uses free bits of `pull`. Costs a multiplexer on the x and y load path: about 16 cells, 0.6%. Removes the fixed byte count from the I2C programs. Verdict: cheap, fixes a real limit.

### 6.5 Cost the speed, too

Fastest bit for a loop = (number of instructions in the loop) × (one tick at `div = 1`, 20 ns), if every instruction has delay 0.

| Loop | Instructions per bit | Fastest bit | Fastest speed |
| --- | --- | --- | --- |
| UART send (`out`, `jmp`) | 2 | 40 ns | 25 Mbit/s (far above any UART) |
| SPI (`out`, `set`, `in`, `set`, `jmp`) | 5 | 100 ns | 10 MHz |
| SPI with side-set (C above) | about 3 | 60 ns | about 16 MHz |

The real ceiling may be lower if one clock cannot fit the logic (5.2). And the other side of the wire has its own limits (UART receive tolerates about 2 to 5% clock error).

---

## Part 7. Small optimizations you can find yourself

Each one is real and checkable with the tests. None is done; they are exercises.

### 7.1 Method for finding them

1. Pick a register. Write down every value it can actually hold.
2. If a bit can never be 1, that flip-flop is wasted.
3. If two registers are never used at the same time, they could share.
4. If a field is wider than any program needs, that is free room or savings.

### 7.2 Exercise: the divider is wider than needed

The divider is 16 bits (up to 65,535). The slowest speed we care about is UART 9,600: 5,208 clocks per bit, `div = 372` at 14 ticks per bit. 372 needs only 9 bits. Even 300 bits per second (`div` about 11,905) needs 14 bits.
Saving: 2 to 7 flip-flops plus the same number of adder and compare bits. Small, but it is exactly the kind of granular saving you can prove on paper.

### 7.3 Exercise: x and y never use their top bit

`ld` loads only 0 to 127 (7 bits). `jmp x--` only subtracts when x is not 0, so x never wraps to 255. Reset sets 0. So bit 7 of x and of y is always 0. Making them 7 bits saves **2 flip-flops** and a little logic, and every test should still pass. Before you do it, check: does any planned twist load x from a full host byte (0 to 255)? Shortlist item D does. Then you need all 8 bits. This is why small savings are checked against plans, not only against today's code.

### 7.4 Exercise: find the unused `set` mode

`set` mode 11 does nothing. What could it do for free? (One idea: "toggle the pin". Cost: one inverter and a multiplexer input. Check what the software model and tests would need.)

---

## Part 8. How we know it works

| Test | What it proves |
| --- | --- |
| Programs (`test/engine/programs.test.js`) | Every byte value goes through every program, judged by separate models of the other device (42,662 checks). Needs only `node` |
| Lockstep (`test/engine/lockstep.js`) | The Verilog and the software model run the same program with the same pin inputs, and every register is compared after every tick. 400 random programs by default, 5,000 checked |
| Broken copies | 32 copies of the reference Verilog, each with one bug. All caught, so the tests can fail. For our engine a separate check made 19 broken copies; all caught |
| Control (`test/testbenches/tb_control.v`) | Reset, stop and start, loading, the divider from 0 to 65,535 |
| Pin cleaning (`test/testbenches/tb_pinsync.v`) | Every pin arrives exactly 2 clocks late |
| Lint (`verilator -Wall`) | No warnings |

One command runs them all: `bash test/engine/run.sh`, and `ENGINE_V="src/te16_core.v src/te16_imem.v"` points it at our engine.

## Part 9. What is done and what is not

| Done | Not yet |
| --- | --- |
| Instruction set written down (`docs/isa.md`) | Engine connected to the chip pins (`src/project.v`, task Y-04) |
| Our engine (`src/`), tick-for-tick equal to the reference | Host link: how the host loads programs and moves bytes (D-02, Y-08) |
| Pin cleaning, tested | Byte queues between host and engine (Y-07) |
| All tests pass on both engines | First chip build: real area and whether one clock is fast enough (Y-05) |
| Synthesis numbers and pictures (yosys, rerun as above) | Anything on real hardware |
| | The twist (D-01) |

---

## Glossary

| Word | Meaning |
| --- | --- |
| Assembler | Program that turns lines like `set tx, 0 [13]` into 16-bit numbers. Ours is `tools/engine.js` |
| Cell | One basic gate or flip-flop after synthesis |
| CMOS | The kind of transistor circuit chips are made of. A NAND gate is 4 transistors |
| Combinational | Logic with no memory: the output follows the inputs within the same clock |
| Delay field | Bits 12-8 of an instruction: extra ticks to hold after it runs |
| Divider | Counter that turns 50 MHz clocks into slower ticks |
| Flip-flop | Stores one bit; changes only on a clock edge |
| Host | Whatever feeds the engine bytes and programs (later: a microcontroller on the board) |
| I2C | Two-wire bus; wires are only ever pulled low, and resistors pull them high |
| `isr` / `osr` | Receive / send shift registers, one byte each |
| Lint | A tool that reads code and warns about likely mistakes without running it |
| Lockstep | Running two versions side by side and comparing them every step |
| Metastability | A flip-flop caught exactly at a change, undecided for a moment |
| Multiplexer | A switch that picks one of several inputs. A 2-input one is 1 cell |
| Open drain (`od`) | Output that can pull low or let go, never drive high |
| Opcode (op) | Bits 15-13: which instruction |
| Program counter (pc) | Address of the next instruction |
| RTL | Register-transfer level: Verilog that describes registers and the logic between them |
| SPI | Clocked bus with separate data in and data out wires |
| Stall | An instruction that repeats every tick until its condition holds |
| Synthesis | Turning Verilog into gates and flip-flops (we use yosys) |
| Tick | One step of the engine: every `div` clocks |
| UART | Serial line with no clock; both sides agree on the speed in advance |
