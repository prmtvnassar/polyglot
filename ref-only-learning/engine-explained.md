# The engine, explained from the ground up

A walk through everything built so far, slow enough that you can redo it on paper: run a program by hand, encode instructions by hand, count every flip-flop, and then design and cost your own instruction set.

Every number here was measured in this repo (tests, assembler output, yosys synthesis, the IHP chip build), first on 2026-11-20 and again on 2026-11-27 for instruction set v1. Where something is an estimate, it says so.

**Two versions of the instruction set.** Parts 1 to 7 teach **v0**, the seven-instruction trial engine: small enough to run by hand, and still the base of everything. **v1** (branch `youssef/isa-v1-usb-ethernet`, `docs/isa.md` section 11) keeps every v0 word as it is and adds side-set, a CRC unit, a line coder and a bit clock, so the chip also speaks USB and Ethernet while the host only sends data. Part 8 explains v1 the same slow way. A v0 program runs unchanged on the v1 engine.

**How to read it**

| If you want to...                                  | Read                |
| -------------------------------------------------- | ------------------- |
| Understand the idea in 10 minutes                  | Parts 1 and 2       |
| Encode and run a program by hand                   | Parts 3 and 4       |
| Know exactly what every wire and flip-flop does    | Part 5              |
| Design your own instruction set and cost it        | Parts 6 and 7       |
| See how v1 adds USB and Ethernet, and what it cost | Part 8              |
| Look up a piece of Verilog or assembly syntax      | Part 9              |
| Understand every line of the Verilog               | Part 10             |
| Understand every line of every program             | Part 11             |
| See how it is tested, and what is left             | Parts 12 and 13     |
| Look up a word                                     | Glossary at the end |

---

## Part 1. The idea

### 1.1 A protocol is just pins changing over time

UART, SPI and I2C look different, but each one is only this: some pins go high and low with exact timing, and some pins are read at exact moments.

UART sending the byte `0x41` (the letter `A`, binary `0100 0001`) on one wire, lowest bit first:

```
      idle start   b0    b1    b2    b3    b4    b5    b6    b7   stop  idle
     ______      ______                              ______      ____________
tx         |_____|     |_____________________________|     |_____|
       1     0     1     0     0     0     0     0     1     0     1     1
           |<--->| one bit = 8.68 us at 115,200 bits per second
```

SPI is the same idea with a clock wire next to the data wire. I2C is the same idea with two wires that can only be pulled low, never pushed high.

So instead of building three protocol circuits, we build **one tiny machine whose whole job is "set a pin, wait exactly N ticks, read a pin"**, and give it a different short program for each protocol.

USB and Ethernet are the same idea plus three chores no short program can do on its own: a checksum over every bit (CRC), a rule for how bits become line changes (line coding), and exact bit timing at 1.5 and 10 million bits per second. v1 adds a small hardware block for each chore (Part 8). The programs still decide everything else.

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
          bytes in |              ^ bytes out
                   v              |
          +--------------------------------------------+
program   | program memory: 64 words x 16 bits         |
loading ->| (inside src/te16_core.v)                    |
          |        | word at address pc                |
          |        v                                   |
          | decode --> do one thing per tick           |
          |            registers: pc, dly, x, y,       |
          |            osr (send), isr (receive), b    |
          | v1 only:   CRC unit, line coder,           |
          |            bit clock, side-set pin         |
          |               |                ^           |
          +---------------|----------------|-----------+
                          v                |
                   pin_out, pin_oe      pin_in
                          |                ^
                          v         +------+-------+
                     8 chip pins -->| pin cleaning | (src/pin_sync.v)
                                    +--------------+
```

---

## Part 2. Time

Get this part right and everything else is easy.

### 2.1 Clock, divider, tick

- The chip clock runs at **60 MHz**: one clock every **16.7 ns** (the demo board's clock, `info.yaml`). The FPGA board keeps 50 MHz.
- A counter called the **divider** counts clocks. Every `div` clocks it produces one **tick**.
- The engine does **at most one thing per tick**, and nothing at all between ticks.

```
clock     _   _   _   _   _   _   _   _   _   _   _   _
        _| |_| |_| |_| |_| |_| |_| |_| |_| |_| |_| |_| |_
tick      ___             ___             ___
        _|   |___________|   |___________|   |__________
engine       ^ acts          ^ acts          ^ acts
```

Shown with `div = 4`: one tick every 4 clocks, and the engine acts on the clock edge that ends the tick.

`div = 0` behaves like `div = 1` (a tick every clock). The largest is 65,535.

**Formula:** `tick length = div × 16.7 ns` (`div / 60 MHz`).

### 2.2 Delay: how one instruction lasts a long time

Every instruction carries a **delay** from 0 to 31. After it runs, the engine sits still for that many extra ticks.

**Formula:** `ticks an instruction takes = 1 + delay` (plus any time it spends stalled, see 2.3).

So `set tx, 0 [13]` sets the pin low, then holds for 13 more ticks: **14 ticks total**.

In v1, a program that uses side-set (`.side`, Part 8) gives bit 12 to the side pin, so its delays go from 0 to 15. A program without `.side` keeps 0 to 31.

### 2.3 Stall: waiting for something outside

Two instructions can wait for the outside world:

- `wait` waits until a pin reaches a level.
- `pull` waits until the host has a byte.

While waiting, the instruction **repeats every tick and changes nothing**. When the condition is true it runs for real, and only then does its delay start.

v1 adds three more ways to wait, and one way not to:

- `wait 1, pin, N` gives up after N ticks and sets `b` to say whether the level came. A stuck line no longer hangs the program.
- With the bit clock on (`code ..., P`), `in` and `out` wait for the next bit boundary, P ticks after the last one.
- `eop` waits through the parts of a USB end of packet.
- `pull ..., nowait` never waits: `b` = 1 if a byte came. Programs use it to keep a timer running while the host is quiet.

### 2.4 Turning a protocol speed into numbers

You pick `div` and the number of ticks per bit so that `div × ticks per bit = clocks per bit`.

| Protocol                      | Clocks per bit                | Our choice                                      | Exact?                                            |
| ----------------------------- | ----------------------------- | ----------------------------------------------- | ------------------------------------------------- |
| UART 115,200 (v0)             | 60,000,000 / 115,200 = 520.83 | div 37 × 14 ticks = 518                         | 115,830 baud, 0.55% fast. UART tolerates about 2% |
| I2C 100 kHz                   | 600 (one full clock period)   | div 60 (1 µs ticks), 5 ticks low + 5 high       | exact                                             |
| SPI (v0)                      | free choice                   | div 2 (33 ns ticks), 8 ticks per bit = 3.75 MHz | exact                                             |
| UART 3,000,000 (v1)           | 20                            | div 1 × 20 ticks                                | exact                                             |
| SPI (v1, side-set)            | free choice                   | div 1 × 4 ticks = 15 MHz                        | exact                                             |
| USB low speed 1.5 Mbit/s (v1) | 40                            | div 2 × bit clock of 20 ticks                   | exact. USB allows 1.5%                            |
| Ethernet 10 Mbit/s (v1)       | 6                             | div 1 × bit clock of 6 ticks                    | exact. Each half bit is 3 clocks, 50 ns           |

60 MHz divides evenly into USB's and Ethernet's bit times; 50 MHz would not have fit Ethernet (5 clocks per bit, no whole half bit).

**On paper:** to hit a speed, factor the clocks per bit into `div × ticks`, keeping ticks small enough that the delay field (0 to 31) can express them. Then check how much time the loop's other instructions eat (Part 4 shows this).

### 2.5 Exercise

UART at 9,600 bits per second. Clocks per bit = 60,000,000 / 9,600 = 6,250.
Try 14 ticks per bit: div = 6,250 / 14 = 446.4, so 446. 446 × 14 = 6,244. Error 0.1%. The same program as 115,200 works, with only `.div` changed.

Can you find an exact one? (6,250 = 250 × 25: 25 ticks per bit at div 250. The delays would need changing, and 25 still fits in 0 to 31.)

---

## Part 3. The instruction word

### 3.1 Sixteen bits, three fields

```
 15 14 13 | 12 11 10  9  8 |  7  6  5  4  3  2  1  0
  which   |     delay      |        details
  (op)    |    0 to 31     |  (meaning depends on op)
```

Why these sizes:

- **3 bits of op** gives 8 instruction kinds. v0 uses 7 and keeps the 8th free; v1 makes the 8th `ctl`, the door to the new hardware.
- **5 bits of delay** gives 0 to 31. UART needs 13 and UART receive needs 19, so 4 bits (0 to 15) would not be enough.
- **8 bits of details** is what is left. It holds a pin number (3 bits, 8 pins), a jump address (6 bits, 64 words), or a value (7 bits, 0 to 127).

A rule that makes the hardware cheap: **in the details field, the pin number is always bits 2-0, and bit 3 is always the "which way" bit** (level for `wait`, bit order for `in` and `out`). The decoder never has to ask which instruction it is before picking the pin.

### 3.2 The seven instructions, with the hardware each one needs

| op  | Written as                                                         | Details bits                                                       | What it does                                                                               | Hardware it needs                                            |
| --- | ------------------------------------------------------------------ | ------------------------------------------------------------------ | ------------------------------------------------------------------------------------------ | ------------------------------------------------------------ |
| 0   | `jmp label` / `jmp x--, label` / `jmp y--, label` / `jmp b, label` | 7-6 condition (00 always, 01 `x--`, 10 `y--`, 11 `b`), 5-0 address | Go to address. `x--`: only if x ≠ 0, and then x = x − 1                                    | Load pc from details; "is x zero" test; x and y decrementers |
| 1   | `wait 0, pin` / `wait 1, pin`                                      | 3 level, 2-0 pin                                                   | Stall until the pin reads that level                                                       | Pin multiplexer (pick 1 of 8 pins) and a compare             |
| 2   | `set pin, 0` / `1` / `z`                                           | 4-3 mode (00 low, 01 high, 10 let go), 2-0 pin                     | Drive the pin low or high, or stop driving it                                              | Write one bit of `pin_out` and one bit of `pin_oe`           |
| 3   | `out pin, lsb` / `msb` / `msb, od`                                 | 4 od, 3 msb, 2-0 pin                                               | Put the next bit of `osr` on the pin and shift `osr`                                       | Shifter for `osr`; "od" turns a 1 into "let go"              |
| 4   | `in pin, lsb` / `msb`                                              | 3 msb, 2-0 pin                                                     | Shift the pin into `isr`, and copy it into `b`                                             | Shifter for `isr`                                            |
| 5   | `ld x, n` / `ld y, n`                                              | 7 which counter, 6-0 value                                         | Load a counter with 0 to 127                                                               | Load path into x and y                                       |
| 6   | `pull` / `push`                                                    | 0: 0 pull, 1 push                                                  | `pull`: host byte into `osr` (stalls if none). `push`: `isr` to the host, then clear `isr` | Two strobes to the host side                                 |
| 7   | (none)                                                             |                                                                    | Stops the engine forever. Kept free                                                        | Nothing; it is just "always stall"                           |

All other bits must be 0 in v0. They were the free room for our own twist, and v1 is built entirely in them plus op 7 (Part 8). That is why every v0 word means the same thing on the v1 engine.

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

`firmware/uart_tx.asm` (v0, `.div 37`):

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
| v1: `wait change` waits for the opposite of the **last level read or sent**, not of the pin's level now | The engine keeps one bit, `lvl`, for the line coder anyway; comparing with it is one gate |
| v1: with the bit clock on, a slow loop body costs nothing, until it is longer than P ticks | `in`/`out` wait for the bit boundary. Past P ticks the bit comes late and the timing breaks |
| v1: the CRC bytes are sent **without** the `crc` flag | Feeding the CRC its own bytes changes it while it is being sent. The tests caught exactly this |

---

## Part 5. The hardware, wire by wire

Files: `src/te16_core.v` (the engine, with its program memory) and `src/pin_sync.v` (pin cleaning). The reference copy the tests trust is `test/engine/reference/te16_core.v`, and it is v0. This part describes v0 and quotes the reference; `src/te16_core.v` is the v1 engine, built the same way, and Part 8.6 lists what it adds.

### 5.1 Every flip-flop, and why it exists

A flip-flop stores one bit and changes only on a clock edge. They are the only memory a digital chip has, so counting them is the first estimate of size.

| Register                 | Bits                                                                                                       | Why that many                                                |
| ------------------------ | ---------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| `pc` (program counter)   | 6                                                                                                          | 2⁶ = 64 words of memory                                      |
| `dly` (delay counter)    | 5                                                                                                          | delay field is 5 bits                                        |
| `x`, `y` (loop counters) | 8 + 8                                                                                                      | holds 0 to 127 from `ld`. See 7.3: the top bit is never used |
| `osr` (send register)    | 8                                                                                                          | one byte                                                     |
| `isr` (receive register) | 8                                                                                                          | one byte                                                     |
| `b` (last bit read)      | 1                                                                                                          | for `jmp b`                                                  |
| `pin_out`                | 8                                                                                                          | value for each pin                                           |
| `pin_oe`                 | 8                                                                                                          | drive or let go, per pin                                     |
| `divcnt` (divider)       | 16                                                                                                         | counts up to 65,535 clocks                                   |
| **Engine total**         | **76**                                                                                                     | measured by yosys: 60 + 16                                   |
| Program memory           | 64 × 16 = **1,024**                                                                                        |                                                              |
| **Total**                | **1,100** (1,106 when yosys merges the design into one module: it adds a 6-bit copy of `pc` at the memory) |                                                              |

Memory is **93%** of the flip-flops.

### 5.2 What happens inside one clock

Each clock, the engine does all of this at once. Nothing is spread over several clocks.

```
 pc --> memory read (pick 1 of 64 words) --> w (16 bits)
                                              |
            +---------------------------------+  split into fields (just wires, free)
            v                v                v
          op (3)          delay (5)       details (8)
            |                                 |  pin = details[2:0]
            |                    pin_in --> pick 1 of 8 --> pin_now
            v                                 |
     stall? = (wait and pin_now != level) or (pull and no host byte) or (op 7)
            |
     exec = tick and dly = 0 and not stall      (and not in reset)
            |
            v
     on the clock edge, if exec:
        pc  <- pc + 1 (or the jump address)
        dly <- delay
        and one of: set a pin / shift osr / shift isr / load x or y / pull / push
     else if tick and dly != 0:
        dly <- dly - 1
```

In the reference (`test/engine/reference/te16_core.v`) this is:

- **Fetch**: `wire [15:0] w = mem[pc];`. The memory answers within the same clock.
- **Decode**: `op = w[15:13]`, `d = w[12:8]`, `a = w[7:0]`, `pin = a[2:0]` and so on. These are only names for wires; they cost no gates.
- **Stall**: one wire, `stall = (op == 3'd1 && inbit != a[3]) || (op == 3'd6 && !a[0] && !tx_valid) || (op == 3'd7)`.
- **Execute**: one `always @(posedge clk)` block with one `case` branch per instruction, in the same order as the table in 3.2.

Our v1 engine, `src/te16_core.v`, has the same shape: wires that decide what this tick does (`stall`, `hold`, the pin values), then one clocked block with one `case` branch per instruction.

The longest chain of logic in one clock is: memory read → decode → pick a pin → stall → exec → choose each register's next value. All of it must settle within one clock, **16.7 ns** at 60 MHz. The IHP chip build measured it, in the slow corner (1.08 V, 125 °C):

| Engine | Time to spare per clock | Fastest clock it allows |
| --- | --- | --- |
| v0 (8x4 tiles) | 5.27 ns | about 88 MHz |
| v1 (8x4 tiles), first build | 1.74 ns | about 67 MHz |
| v1 after writing the CRC step and pin pair once (`13ff581`) | 3.38 ns | about 75 MHz |
| v1 rewritten to the minimum (branch `rtl-redone`) | 2.00 ns | about 68 MHz |

All fit. v1's extra logic (CRC, line coder, bit clock) sits in the same one-clock chain, so the margin shrank. The rewrite made the logic 4% smaller but its slowest path 1.4 ns longer: fewer cells is not the same as a shorter path, and only the chip build shows the second. That path runs from the memory's read address (yosys's copy of `pc`) through the 64-way read, the decode and the CRC step into `crc[1]`. About 6 of its 14 ns are buffers that spread the read address to the memory's selectors, so the read path, not the instruction logic, is where time goes. If a later addition does not fit, the fix is to split the work over two clocks (a "fetch stage"), and the programs do not change because they count ticks, not clocks.

### 5.3 The divider

```verilog
wire tick = run && divcnt[15:1] == 15'd0;
always @(posedge clk) divcnt <= (!run || tick) ? div : divcnt - 16'd1;
```

- It loads `div` and counts down. When the count is 1 it makes a tick and loads `div` again, so a tick comes every `div` clocks.
- `divcnt[15:1] == 0` means "1 or 0", which is how `div = 0` acts like 1: every clock is a tick.
- While stopped (`run = 0`) it keeps loading `div`, so the first tick after a start comes exactly `div` clocks later.
- A smaller `div` written while running takes effect when the current count runs out.

Cost: a 16-bit subtractor, a 15-bit zero test and 16 flip-flops. The reference counts up and compares with `>=`: a 16-bit compare instead of the zero test, about 120 cells more in our engine.

### 5.4 Program memory

Program memory is `reg [15:0] mem [0:63]` inside `src/te16_core.v`: 64 words × 16 bits built from flip-flops.

- **Write side**: one word per clock, used only while loading. A small decoder turns the 6-bit address into 64 "write this word" signals (about 150 gates).
- **Read side**: picking 1 word out of 64 takes a tree of 2-input multiplexers: 63 per bit × 16 bits = **1,008 multiplexers**. Yosys measured exactly 1,008.
- Something denser (a latch array or a memory block) would save area, but a real memory block usually answers one clock late, and the engine expects the answer in the same clock. That swap needs a fetch stage.

### 5.5 Pin cleaning (`src/pin_sync.v`)

A pin from the outside can change at any moment, including exactly when the clock edge arrives. A flip-flop caught at that moment can sit "in between" 0 and 1 for a short time. This is called **metastability**. If two parts of the engine read that pin while it is in between, one may see 0 and the other 1, and the engine does something no program can explain.

The fix is two flip-flops in a row on every input:

```
pin -->[flip-flop 1]--> meta -->[flip-flop 2]--> pin_clean --> engine
          may be undecided       a whole clock to settle
```

To draw it as a picture yourself: `yosys -p "read_verilog src/pin_sync.v; synth -top pin_sync; show"` (needs Graphviz).

- Cost: 16 flip-flops for 8 pins. The same module with `W=1` cleans the chip's reset input.
- Price: a pin change reaches the engine **2 clocks (33 ns) later**. At normal dividers this is invisible. At `div = 1`, counting the tick the engine samples on, the engine sees a pin 3 ticks after it changes (`chipLat` = 1 + ceil(2 / div) in `tools/engine.js`). The v1 tests simulate it, and it is why v1's 15 MHz SPI reads each input bit one bit late on purpose.
- Tested by `test/testbenches/tb_pinsync.v`: every pin arrives exactly 2 clocks late. A 1-flip-flop and a 3-flip-flop version both fail it.

### 5.6 What synthesis says

Synthesis (yosys) turns the Verilog into basic gates and flip-flops. Rerun it with the commands below; the output is not kept in the repo.

| Measured | v0 (2026-11-20) | v1, branch `rtl-redone` (2026-11-28) |
| --- | --- | --- |
| Flip-flops | 1,106 (1,024 memory + 82 engine, design merged into one module) | 1,186 (1,024 memory + 156 engine + a 6-bit copy of `pc` that yosys adds at the memory read) |
| Total cells | 2,783 | 3,621 |
| Memory module alone | 2,186 cells (**79%**) | 2,186 cells (60%) |
| Engine logic alone | 588 cells (76 flip-flops + 511 gates + 1 entry that is the memory box itself) | about 1,435 cells (the total less the memory) |
| Mapped to only NAND, NOR and NOT gates | 5,297 cells | not remeasured |
| Transistors in those gates | 15,764 (yosys: NAND and NOR = 4 transistors each, NOT = 2) | not remeasured |
| Transistors including flip-flops | about 40,000 to 45,000. **Estimate**: yosys does not count flip-flops, and a flip-flop is roughly 20 to 26 transistors | |

The first v1 Verilog had more engine logic than memory (2,594 cells); written to the minimum it has 1,435, against 588 for v0. The real chip build tells a milder story, because memory flip-flops are big cells and logic gates are small: v1 is **11% more area** than v0 (156,706 µm² against 140,741 µm², 13.0% of the 8x4 tiles). Command for v1: `yosys -p "read_verilog src/te16_core.v; synth -flatten -top te16_core; stat"`.

To draw the engine at block level, with the memory as one box: `yosys -p "read_verilog src/te16_core.v; proc; opt; show te16_core"`. The memory shows as its read and write cells. The v1 picture is large; zoom in.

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
jmp    [   op   |    delay     | cond|     address     ]
wait   [   op   |    delay     | -| -| -| -| l|  pin   ]
set    [   op   |    delay     | -| -| -| mode|  pin   ]
out    [   op   |    delay     | -| -| -| o| m|  pin   ]
in     [   op   |    delay     | -| -| -| -| m|  pin   ]
ld     [   op   |    delay     | r|    value 0-127     ]
pull   [   op   |    delay     | -| -| -| -| -| -| -| p]
(7)    [   op   |            free: 13 bits             ]
```

`-` = free bit. One-letter fields: `l` level, `o` open drain, `m` highest bit first, `r` x or y, `p` push.

Count the dashes. That is your free room. In v0: 13 bits in op 7, 7 in `pull`/`push`, 4 in `wait`, 4 in `in`, 3 plus one unused mode in `set`, 3 in `out`.

v1 spent most of it. The same grid after v1 (bit 12 is the side-set value only in programs that use `.side`):

```
        15 14 13 12 11 10  9  8  7  6  5  4  3  2  1  0
out    [   op   |    delay     | R| C| P| o| m|  pin   ]
in     [   op   |    delay     | -| -| R| C| m|  pin   ]
wait   [   op   |  delay/N-1   | -| -| H| N| l|  pin   ]
set    [   op   |    delay     | -| -| B| mode|  pin   ]
pull   [   op   |    delay     | -| -| -| -| W| x/y | p]
ctl    [   op   | S|   subop   |     operand 0-255     ]
```

New one-letter fields: `R` rep, `C` crc, `P` pair, `H` change, `N` time limit, `B` both, `W` nowait, `S` side-set value. In `pull`, `x/y` picks where the byte goes (osr, x or y).

Left after v1: `pull`/`push` 4 bits, `in` 2, `wait` 2, `set` 2 and one mode, `ctl` sub-operations 11-15. Any further addition starts from these. Our Verilog gives the free `set` mode and `ctl` 11-15 no meaning at all, which costs nothing.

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
| A 32-bit CRC register with three selectable checksums (v1) | 32 + a 3-bit count | a few hundred |
| A line coder and bit clock (v1) | about 30 | a few hundred |

v0 totals for scale: **2,783 cells**, memory 2,186, engine 588. v1: **3,621 cells**, memory 2,186, engine 1,435 (4,870 and 2,594 before the rewrite on `rtl-redone`).

**The key lesson of the sheet:** anything that touches memory costs in the thousands; one feature inside the engine costs in the tens. So a single instruction-set idea is cheap, and word width and depth are expensive. v1 adds the second half of the lesson: twenty cheap features together came to about 850 cells (2,000 as first written) and 11% of the chip's area, and they cost most of the timing margin (5.2). The CRC and line coder rows above are rough, from the v0-to-v1 difference; only the total was measured.

### 6.4 Worked trade-offs with real numbers

**A. Word width 16 → 15 bits.**

Saves 64 flip-flops + 63 multiplexers ≈ **127 cells, 4.6%**. To pay for it, take one bit away from the delay field: delay 0 to 15. UART send still works (needs 13). UART receive needs `[19]` to wait 1.5 bits; with a maximum of 15 it needs one extra instruction (`[15]` then `[3]`), which costs one memory word but no time. I2C fits. Verdict: possible, about 4% smaller, all programs need reassembling.

**B. Memory depth 64 → 32.**

Saves about 512 flip-flops + 512 multiplexers ≈ **1,000 cells, 37%**. But I2C read is 51 instructions and no longer fits. Verdict: only if I2C read can be split or shortened by about 20 instructions.

**C. Side-set: a clock pin that changes as part of any instruction** (listed in `docs/isa.md` section 10).

Takes 2 of the 5 delay bits. The SPI bit loop drops from 5 instructions to about 3, so the fastest SPI goes from 12 MHz to about 20 MHz at `div = 1`. Costs a few gates in the engine but changes every program's timing. Verdict: worth it only if SPI speed matters for the demo.

**What v1 did:** side-set takes only **1** delay bit (bit 12, the value), because the pin and on/off live in a set-up instruction the assembler puts in slot 0. Delays keep 0 to 15. The SPI bit loop is 3 instructions and 4 ticks per bit: 15 MHz at 60 MHz, from 3.75 MHz in v0.

**D. Load a counter from a host byte** (Y-03 shortlist).

Uses free bits of `pull`. Costs a multiplexer on the x and y load path: about 16 cells, 0.6%. Removes the fixed byte count from the I2C programs. Verdict: cheap, fixes a real limit.

**What v1 did:** exactly this, as `pull x` and `pull y`. SPI and I2C now take the byte count from the host.

### 6.5 Cost the speed, too

Fastest bit for a loop = (number of instructions in the loop) × (one tick at `div = 1`, 16.7 ns), if every instruction has delay 0.

| Loop | Instructions per bit | Fastest bit | Fastest speed |
| --- | --- | --- | --- |
| UART send (`out`, `jmp`) | 2 | 33 ns | 30 Mbit/s (far above any UART) |
| UART send with `rep` (v1) | 1 instruction per byte; its delay applies to each bit | 16.7 ns | 60 Mbit/s: the line, not the loop, is the limit |
| SPI (`out`, `set`, `in`, `set`, `jmp`) | 5 | 83 ns | 12 MHz |
| SPI with side-set (v1) | 3, held to 4 ticks | 67 ns | 15 MHz |

With v1's bit clock the formula stops mattering for USB and Ethernet: the bit time is P ticks whatever the loop does, as long as the loop fits inside it.

The ceiling is also set by the other side of the wire (UART receive tolerates about 2 to 5% clock error) and by the pin delay (5.5).

---

## Part 7. Small optimizations you can find yourself

Each one is real and checkable with the tests. None is done; they are exercises.

### 7.1 Method for finding them

1. Pick a register. Write down every value it can actually hold.
2. If a bit can never be 1, that flip-flop is wasted.
3. If two registers are never used at the same time, they could share.
4. If a field is wider than any program needs, that is free room or savings.

### 7.2 Exercise: the divider is wider than needed

The divider is 16 bits (up to 65,535). The slowest speed we care about is UART 9,600: 6,250 clocks per bit, `div = 446` at 14 ticks per bit. 446 needs only 9 bits. Even 300 bits per second (`div` about 14,286) needs 14 bits.

Saving: 2 to 7 flip-flops plus the same number of adder and compare bits. Small, but it is exactly the kind of granular saving you can prove on paper.

### 7.3 Exercise: x and y never use their top bit

`ld` loads only 0 to 127 (7 bits). `jmp x--` only subtracts when x is not 0, so x never wraps to 255. Reset sets 0. So bit 7 of x and of y is always 0. Making them 7 bits saves **2 flip-flops** and a little logic, and every test should still pass. Before you do it, check: does any planned twist load x from a full host byte (0 to 255)? Shortlist item D does. Then you need all 8 bits. This is why small savings are checked against plans, not only against today's code.

This really happened: the optimized core (`youssef/y-09-fpga`) cut x and y to 7 bits, and v1 had to put the 8th bit back, because `pull x` and `mov x, n` load a whole byte (Ethernet loops 255 bytes per pass).

### 7.4 Exercise: find the unused `set` mode

`set` mode 11 does nothing. What could it do for free? (One idea: "toggle the pin". Cost: one inverter and a multiplexer input. Check what the software model and tests would need.) v1 still leaves it unused, and our Verilog gives it no meaning (it lets the pin go, which is what the cheapest decode does).

---

## Part 8. Instruction set v1: USB and Ethernet, with the host doing nothing

Branch `youssef/isa-v1-usb-ethernet`. The full specification is `docs/isa.md` section 11; protocol facts with their sources are in `docs/usb-ethernet-facts.md`. Not agreed with Rohan yet (D-06).

### 8.1 The goal, and the rule that shaped it

**Goal:** the host sends payload bytes and counts, and reads results. It computes no checksum, inserts no bits, and keeps no timers. Everything protocol-shaped happens on the chip.

**Rule:** v1 may only use bits that v0 leaves at 0, plus op 7. So every v0 program, and the reference engine, stay valid. This is why the new features are flags in spare bits (`rep`, `crc`, `pair`) and sub-operations of one new instruction (`ctl`), rather than a new word layout.

### 8.2 What was added, and why

| Added                                     | What it does                                                         | The problem it solves                                                                     |
| ----------------------------------------- | -------------------------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| Side-set (`.side`, `side 0/1`)            | Every instruction also sets one pin, in the same tick                | SPI and I2C spent whole instructions on clock edges                                       |
| `out ..., pair` / `set ..., both`         | Drive a pin and the next one together (opposite levels, or the same) | USB D-/D+ and Ethernet TD+/TD- must switch in the same tick, or the far end sees a glitch |
| `out ..., rep` / `in ..., rep`            | One instruction moves a whole byte                                   | 64 slots: USB needs 53 of them even so                                                    |
| `pull x`, `pull y`, `mov x, n`            | Load a counter from the host or with 0-255                           | Byte counts written into the program                                                      |
| `pull ..., nowait`                        | Take a byte if one is there, never stall                             | Link-pulse and keep-alive timers must keep running while the host is quiet                |
| `wait ..., N` / `wait change`             | Give up after N ticks / wait for the line to change                  | A stuck line hung the program; USB packets start with a change, not a level               |
| CRC unit (`crc`, `crcok`, `mov osr, crc`) | Checksum of every bit sent or received                               | The engine has no arithmetic: a CRC in instructions would be hundreds per byte            |
| Line coder (`code nrzi/manchester/hunt`)  | Turns bits into line changes and back                                | USB and Ethernet do not send bits as plain levels                                         |
| Bit clock (`code ..., P`)                 | `in`/`out` happen exactly every P ticks                              | At 6 clocks per Ethernet bit, there is no time for counting instructions                  |
| `eop pin`, `push b`, `bits n`             | USB end of packet, a status byte, a short final byte                 | Framing and results without the host                                                      |

### 8.3 Encoding by hand, again

The v1 UART send (`firmware/v1/uart_tx.asm`, `.div 1`, 3,000,000 baud):

| Addr | Assembly                | op  | delay | details         | Hex    |
| ---- | ----------------------- | --- | ----- | --------------- | ------ |
| 0    | `set tx, 1`             | 010 | 00000 | 000 01 000      | `4008` |
| 1    | `start: pull`           | 110 | 00000 | 0000000 0       | `C000` |
| 2    | `set tx, 0 [19]`        | 010 | 10011 | 000 00 000      | `5300` |
| 3    | `out tx, lsb, rep [19]` | 011 | 10011 | **1**00 0 0 000 | `7380` |
| 4    | `set tx, 1 [17]`        | 010 | 10001 | 000 01 000      | `5108` |
| 5    | `jmp start`             | 000 | 00000 | 00 000001       | `0001` |

Compare with 3.4. Six words instead of eight: `ld x, 7` and the loop `jmp` are gone, because bit 7 of `out` (`rep`) repeats it until the byte is out. Its delay applies to every bit: 20 ticks each.

Side-set, from `firmware/v1/spi.asm` (`.side sck 0`):

- Slot 0 is `EA10`, put there by the assembler: op 111 (`ctl`), bit 12 = 0, sub-operation 1010 (10, side set-up), operand `0001 0000` = on, not open drain, pin 0.
- `in miso, msb side 1` is `900A`: op 100, then **bit 12 = 1** (the clock goes high in this same tick), delay 0000, details `0000 1010` (msb, pin 2).

### 8.4 The CRC unit

A CRC (cyclic redundancy check) is a checksum built from shifts and exclusive-ors, one bit at a time, which is exactly what fits next to a shift register. Each bit that goes out or comes in with the `crc` flag does this, in the same tick:

```
fb  = crc[0] XOR bit
crc = (crc >> 1) XOR (fb ? polynomial : 0)
```

| `crc ...` | Used for | Polynomial (reversed form) | Starts at | Correct packet leaves |
| --- | --- | --- | --- | --- |
| `usb5` | USB token packets | `0x14` | `0x1F` | `0x06` |
| `usb16` | USB data packets | `0xA001` | `0xFFFF` | `0xB001` |
| `eth` | Ethernet frames | `0xEDB88320` | `0xFFFFFFFF` | `0xDEBB20E3` |

The values are the RevEng CRC catalogue's; the tests check the unit against its published check values.

- **Sending:** after the data, `mov osr, crc` loads the next 8 CRC bits, inverted (both standards send the CRC inverted), and the program sends them with plain `out ..., rep`, **without** the `crc` flag.
- **Receiving:** feed the data **and** its CRC through the unit. If nothing was damaged, the register always ends at the same constant (the last column). `crcok` compares with it and sets `b`. The receiver never has to know where the data ends and the CRC begins.

Hardware: a 32-bit register, a 3-bit count of CRC bytes still to send, and one exclusive-or per bit selected by the polynomial. One unit serves all three checksums.

### 8.5 The line coder and the bit clock

**NRZI (USB).** A 0 is sent as a change of the line, a 1 as no change. After six 1s in a row, the sender inserts a 0 (bit stuffing) so the line keeps changing and the receiver keeps in step. The receiver drops that inserted 0.

```
bits   1   0   0   1   1   1   1   1   1  [0]  1
      ____    ____________________________
line      |___|                           |_______
```

`[0]` is the stuffed bit: after six 1s the line must change.

The engine counts 1s in `ones` (3 bits); when it reaches 6, the next `out` sends the stuffed 0 and keeps its own bit for the next bit time. Receiving, `code hunt` first skips the USB start pattern (SYNC), then every 8 good bits go to the host by themselves, and `b` = 1 when both wires go low (the end of packet, called SE0).

**Manchester (Ethernet).** Every bit has a change in its middle: a 1 is low then high, a 0 high then low, each half 50 ns. The engine drives the opposite of the bit first and flips the pin half a bit clock later, without an instruction.

```
bits    1     0     1     1     0
         ______      ___   ______
TD+   ___|     |_____|  |__|     |__
         ^     ^     ^     ^     ^
```

`^` marks the change in the middle of each bit, the one that carries the data. A change between two bits only sets up the next one.

**The bit clock.** `code mode, P` sets P ticks per bit. A 6-bit counter `pt` counts down; an `in` or `out` waits for it to reach 0, then reloads it with P - 1. So the program's own instructions between two bits are free, as long as they take under P ticks. When a waiting `in` sees its pin change, it reloads `pt` with P/2 - 1: the next sample lands in the middle of the bit. That is how a USB receiver stays in step with a device whose clock is up to 1.5% off.

### 8.6 What v1 added to the hardware

The v0 registers (5.1), plus:

| Register | Bits | For |
| --- | --- | --- |
| `wc` | 5 | ticks a timed `wait` has waited |
| `sen`, `sod`, `spin` | 1 + 1 + 3 | side-set: on, open drain, which pin |
| `mode`, `bp`, `lvl` | 2 + 5 + 1 | line coder mode (3 = NRZI still skipping a SYNC), bit clock period, last line level |
| `ones`, `icnt`, `ocnt`, `pt`, `ep` | 3 + 3 + 4 + 6 + 2 | 1s in a row, bits received, bits left to send, bit clock count, end-of-packet step |
| `mpend`, `mpair`, `mpin` | 1 + 1 + 3 | Manchester's second half: pending, on a pair, which pin |
| `crcm`, `crc`, `crem`, `fed` | 2 + 32 + 3 + 1 | CRC: which one, the register, bytes left to send, anything fed yet |
| `prev` | 1 | the level the last `in` saw on its pin, to see changes |

Together, 80 more flip-flops. Yosys counts 156 in the v1 engine against 76 in v0. (Earlier versions had more: `hunt` had its own flip-flop, now `mode` 3; `prev` kept all 8 pins; `crem` counted bits, not bytes.) In the Verilog, wires before one clocked block decide what each tick does. The result equals `tools/engine.js` after every tick, which the tests check register by register.

### 8.7 The programs

| Program         | Slots (v0 in brackets) | Speed (v0 in brackets)                                         | The host sends                         |
| --------------- | ---------------------- | -------------------------------------------------------------- | -------------------------------------- |
| `uart_tx.asm`   | 6 (8)                  | 3,000,000 baud at `.div 1` (115,200)                           | bytes                                  |
| `uart_rx.asm`   | 5 (7)                  | 3,000,000 baud; works with a sender clock -4.75% to +5.25% off | nothing                                |
| `spi.asm`       | 15 (13)                | 15 MHz (3.75 MHz)                                              | byte count, bytes                      |
| `i2c_write.asm` | 19 (28)                | 1 MHz, 400 kHz or 100 kHz by `.div` (100 kHz)                  | byte count, address, data              |
| `i2c_read.asm`  | 39 (51)                | the same                                                       | address, register, address, byte count |
| `usb.asm`       | 53 (none)              | 1.5 Mbit/s, low speed, host side, with keep-alive              | kind, PID, fields                      |
| `eth_tx.asm`    | 42 (none)              | 10 Mbit/s, 10BASE-T, sending only, with link pulses            | length, frame                          |

Each file starts with what the host sends and the speed, and comments the lines whose reason the code cannot show. Part 11 walks through each of them, line by line. Watch them run with `node tools/watch.js all`, or in `sim.html`'s v1 tabs.

### 8.8 What v1 does not do yet

- **The host link is the limit.** Ethernet at 10 Mbit/s needs a byte every 48 clocks; the temporary loader in `src/project.v` moves one in about 185. The chip test runs Ethernet at `.div 8` for that reason. D-02 has to fix it.
- **One exception to "the host does nothing":** a USB answer includes its 2 CRC bytes (already checked on the chip) before the status byte.
- **Ethernet receive** needs a comparator on the board, a small hardware decoder and a faster host link: `docs/ethernet-receive.md`.
- **Ideas found but not built** (WS2812 LEDs, SPI daisy chains, 1-Wire): `docs/protocol-tricks.md`.

## Part 9. Syntax reminder

Everything Parts 10 and 11 use, in one place. Every example is a real line from `src/te16_core.v` or `firmware/v1/`.

### 9.1 Verilog

**Comments and file settings**

- `// text` is a comment, to the end of the line.
- `` `default_nettype none `` (line 2) makes a name that was never declared an error. Without it, a typo quietly becomes a new 1-bit wire. `` `default_nettype wire `` (line 195) puts the normal rule back for the files read after this one.

**A module and its ports**

- `module te16_core ( ... ); ... endmodule` is one block of hardware with a name. The list in brackets is its ports: the wires that cross its edge.
- `input wire [15:0] div` is a 16-bit input. `[15:0]` is the width: bits numbered 15 (left, most significant) down to 0. No width means 1 bit.
- `output reg [7:0] pin_out` is an output held in flip-flops, because the clocked block assigns it. `output wire tx_pop` is an output made by logic, given its value by an `assign`.
- Several names can share one declaration: `input wire clk, rst_n, run`.

**Storage and connections**

- `reg [5:0] pc;` is a 6-bit variable. Assigned inside `always @(posedge clk)`, it becomes 6 flip-flops.
- `reg [15:0] mem [0:63];` is an array: 64 entries, numbered 0 to 63, of 16 bits each.
- `wire [7:0] a = w[7:0];` is a named connection. It always equals its right-hand side: no memory, no clock. It is worked out again whenever anything on the right changes.
- `assign rx_data = ...;` is the same thing for an output declared `wire`.
- `integer i;` is a number used only to write a loop. It becomes no hardware.

**Numbers**

- `8'd5` is 8 bits wide, decimal 5. `4'hF` is 4 bits, hexadecimal F (15). `1'b0` is 1 bit, binary 0. `32'hEDB88320` is a 32-bit hex number.
- A number with no width, like `0`, is 32 bits. Assigned to something wider (line 100), it is filled out with 0s.

**Picking bits and building values**

- `w[12]` is one bit. `w[15:13]` is bits 15 to 13: a 3-bit value.
- `pin_in[pin]` is the bit chosen by a signal. In hardware that is a multiplexer: it picks 1 of 8 inputs.
- `mem[pc]` is the word chosen by `pc`: a 64-way multiplexer for each of the 16 bits.
- `{a, b}` joins: `a`'s bits on the left, `b`'s on the right. `{1'b0, w[11:8]}` is 5 bits: a 0, then bits 11 to 8.
- `{16{x}}` is 16 copies of `x` side by side.

**Operators** (1 means true, 0 false)

- `!x` is logical NOT: 1 if `x` is 0 (whatever its width), else 0. `~x` is bitwise NOT: every bit flipped.
- `a && b` and `a || b` are logical AND and OR, with a 1-bit answer.
- `a & b`, `a | b`, `a ^ b` are AND, OR and exclusive-OR, bit by bit.
- `a ~^ b` is exclusive-NOR: 1 where the two bits are equal.
- `a == b` and `a != b` compare, with a 1-bit answer.
- `a + b` and `a - b` add and subtract. The answer keeps only as many bits as it is given, so it wraps: `3'd7 + 3'd1` is `3'd0`, and `6'd0 - 6'd1` is `6'd63`.
- `crc >> 8` shifts right by 8 places; 0s come in on the left.
- `c ? a : b` means "if `c` then `a`, else `b`": a 2-way multiplexer. A chain reads left to right: `p ? x : q ? y : z` is "if p then x, else if q then y, else z".

**The clocked block**

- `always @(posedge clk) ...` means: do this at every rising edge of `clk`. Everything it assigns is stored in flip-flops.
- `x <= value;` (a nonblocking assignment) works out every right-hand side in the block from the values as they were **before** the edge, and then all registers change together. So in `lvl <= oval;` the `oval` is computed from the old `lvl`, and the order of two lines that set different registers does not matter.
- If one register is assigned twice at the same edge, the **last** assignment that runs wins. The engine uses this on purpose: line 104 counts `pt` down, and later lines may set `pt` to something else.
- A register that no line assigns at an edge keeps its value.
- `if (c) ... else ...` chooses. `begin ... end` groups several lines into one, like `{ }` in C.
- `case (op) 3'd0: ...; 3'd1: ...; default: ...; endcase` runs the branch whose value equals `op`. `default` covers every other value, and `default: ;` means "do nothing".
- `for (i = 0; i < 8; i = i + 1) ...` is not a loop in time. Synthesis copies its body 8 times, once for each value of `i`, which builds 8 pieces of hardware side by side, all working in the same clock. `i[2:0]` is the low 3 bits of `i`, to compare with a 3-bit pin number.

### 9.2 The assembly language

A line has up to five parts, in this order; only the instruction is required:

```
label:  instruction operands, flags   side 0  [n]   ; comment
```

- `; text` is a comment, to the end of the line.
- `start:` is a label. It names the address of the instruction that follows, on the same line or the next. Jumps go to labels.
- Numbers are decimal (`255`) or hexadecimal (`0x55`). Upper and lower case both work everywhere.
- `[n]`, the delay: after the instruction runs, wait n more ticks with nothing changing. Every instruction takes 1 tick, plus n, plus any ticks it spends stalled. n is 0 to 31, or 0 to 15 in a program with `.side`.
- `side 0` or `side 1`: only in a program with `.side`, and then on every instruction (9.3).

**Directives** (lines starting with `.`; they make no instruction, except `.side`)

- `.div 6`: clocks per tick, 1 to 65,535. At 60 MHz, `.div 6` makes a tick 0.1 µs.
- `.pin sda 1`: names pin 1 `sda`.
- `.side scl 0 od`: names pin 0 `scl` and makes it the side-set pin; `od` makes it open drain. It must come before the first instruction.

**Instructions** (`|` separates the choices)

- `jmp label`, `jmp x--, label`, `jmp y--, label`, `jmp b, label`.
- `wait 0|1, pin` or `wait change, pin`. With a time limit: `wait 1, scl, N` gives up after N ticks (1 to 32, or 1 to 16 with `.side`). A wait with a limit takes no `[n]`: the limit is stored in the delay field.
- `set pin, 0|1|z`, and `set pin, 0|1|z, both` for the pin and the next one together.
- `out pin, lsb|msb`, then any of: `od` or `pair` (not both), `crc`, `rep`.
- `in pin, lsb|msb`, then any of: `crc`, `rep`.
- `ld x|y, 0-127`.
- `pull`, `pull x`, `pull y`, each with `, nowait` if wanted. `push`, and `push b`.
- `mov osr|x|y, 0-255`, and `mov osr, crc`.
- `crc off|usb5|usb16|eth`, and `crcok`.
- `code none|nrzi|manchester|hunt, P` and an optional `, level`: P is ticks per bit (0 = no bit clock); level is the line's starting level (1 if left out).
- `bits n` (0 to 8), and `eop pin`.
- `mov`, `push b`, `crc`, `crcok`, `code`, `bits` and `eop` are all `ctl` (opcode 7). They take no `[n]`, because their delay bits hold the sub-operation, and they take 1 tick (`eop` stalls through its steps).

### 9.3 `side` and `[n]`, step by step

**The problem.** SPI and I2C have a clock wire, and every bit needs that clock to go low and high again. In v0 the clock cost two whole `set` instructions per bit, so SPI's bit loop was five instructions: `out`, `set sck, 1`, `in`, `set sck, 0`, `jmp`.

**The idea.** Choose one pin, the clock, once at the top of the program. Then every instruction carries one extra bit: the level that pin has while this instruction runs. `side 1` at the end of a line says "and the clock pin is 1 during this instruction". The clock then costs no instructions at all.

**Turning it on.**

```
.side sck 0          ; pin 0 is the side-set pin, named sck, driven (no od)
```

The assembler turns this line into a real instruction, `ctl 10`, and puts it in slot 0: word `EA10` in `spi.asm`, which means on, not open drain, pin 0. Every label moves up by one slot. When the program starts, slot 0 runs once and switches side-set on (it sets `sen`, `sod` and `spin` in the Verilog). From then on every instruction must end with `side 0` or `side 1`; the assembler refuses a line without one.

**What the engine does with it.** On every tick that an instruction is tried, whether it completes or stalls, the side-set pin is set to that instruction's side bit. This happens after the instruction's own pin writes, so it wins over them. On delay ticks (`[n]`) nothing changes at all, so the pin keeps the level set on the instruction's first tick. One SPI bit (`spi.asm` slots 7 to 9, `.div 1`, so one tick is one clock):

| Tick | Slot | Instruction | What the engine does | SCK after the tick |
| --- | --- | --- | --- | --- |
| 0 | 7 | `out mosi, msb side 0 [1]` | puts the next bit on MOSI; SCK = 0 | 0 |
| 1 | 7 | (the `out`'s delay) | nothing | 0 |
| 2 | 8 | `in miso, msb side 1` | reads MISO into ISR; SCK = 1, a rising edge: the peripheral samples MOSI | 1 |
| 3 | 9 | `jmp x--, bit side 1` | back to `bit` while x is not 0; SCK = 1 | 1 |
| 4 | 7 | `out mosi, msb side 0 [1]` | the next bit; SCK = 0, a falling edge: the peripheral puts out its next bit | 0 |

SCK is low for 2 ticks and high for 2: 4 ticks per bit, so 60 MHz / 4 = 15 MHz.

**A stalled instruction still sets the pin.** `pull side 0` in `spi.asm` waits for the host with SCK held low. In `i2c_write.asm`, `wait 1, scl side 1` lets SCL go **and** waits until it really is high, in one instruction. On its first tick, side-set lets SCL go; on each following stalled tick it keeps letting it go while the `wait` watches the line. A target that holds SCL low (clock stretching) only makes this `wait` last longer.

**Open drain (`od`).** I2C lines may only be pulled low or let go, never driven high. With `.side scl 0 od`, `side 0` pulls SCL low and `side 1` lets it go; the pull-up resistor on the board makes it high. The chip never drives SCL high.

**What it costs in the word.** Bit 12 used to be the top bit of the 5-bit delay. In a program with `.side` it holds the side value, so the delay has 4 bits: `[0]` to `[15]`. Programs without `.side` (UART, USB, Ethernet) keep `[0]` to `[31]`.

```
                          15 14 13 | 12 | 11 10  9  8 | 7 6 5 4 3 2 1 0
                          op       | sv | delay       | operand
in miso, msb side 1       1  0  0  | 1  | 0  0  0  0  | 0 0 0 0 1 0 1 0   = 0x900A
out mosi, msb side 0 [1]  0  1  1  | 0  | 0  0  0  1  | 0 0 0 0 1 0 0 1   = 0x6109
```

In `900A`: op 4 (`in`), side value 1, delay 0, operand bit 3 = 1 (`msb`), pin 2 (`miso`). In `6109`: op 3 (`out`), side value 0, delay 1, operand bit 3 = 1 (`msb`), pin 1 (`mosi`).

**Reading `side` and `[n]` together.** `set sda, 0 side 1 [3]` in `i2c_write.asm` means: on this tick, drive SDA low and let SCL go (side 1); then hold everything for 3 more ticks. That is 4 ticks with SCL high and SDA low: the START condition. The side value lasts through the delay, because nothing changes on delay ticks.

---

## Part 10. `src/te16_core.v`, line by line

The file has two halves. **Lines 1 to 96** declare registers and **wires**: logic that is worked out all the time from the registers and inputs as they are now. **Lines 98 to 193** are **one clocked block**: at each rising edge it stores new register values, using those wires. Every line number below is the file's. The syntax is in 9.1.

### 10.1 Lines 1-16: the module and its connections

```verilog
// TE-16 engine, instruction set v1 (docs/isa.md sections 4 and 11). One instruction per tick.
`default_nettype none
module te16_core (
    input  wire        clk, rst_n, run,
    input  wire [15:0] div,               // one tick every div clocks (0 acts as 1)
    input  wire        prog_we,
    input  wire [5:0]  prog_addr,
    input  wire [15:0] prog_data,
    input  wire [7:0]  pin_in,
    output reg  [7:0]  pin_out, pin_oe,
    input  wire        tx_valid,
    input  wire [7:0]  tx_data,
    output wire        tx_pop,
    output wire        rx_push,
    output wire [7:0]  rx_data
);
```

- **1** A comment: what the file is.
- **2** `` `default_nettype none ``: a misspelled name becomes an error (9.1).
- **3** The module is called `te16_core`. `src/project.v` and the testbenches connect to it by this name and by the port names below.
- **4** `clk` is the 60 MHz clock; flip-flops change only on its rising edge. `rst_n` is reset, active when 0 (the `_n` says "active low"); it acts only at a clock edge. `run` = 1 lets the engine run; 0 freezes it, so the host can load a program safely.
- **5** `div`: how many clocks make one tick (2.1). 16 bits, so up to 65,535.
- **6-8** The program write port: on a clock with `prog_we` = 1, the word `prog_data` goes into slot `prog_addr` (0 to 63).
- **9** `pin_in`: the 8 pin levels, already cleaned by `src/pin_sync.v` (5.5), so 2 clocks late.
- **10** `pin_out` and `pin_oe`: for each pin, the level to drive and whether to drive it (1 = drive, 0 = let go). `reg`, because the clocked block stores them.
- **11-12** The host offers a byte: `tx_valid` = 1 means `tx_data` holds one.
- **13** `tx_pop` is 1 during the clock whose rising edge takes that byte (a `pull`). The host link then drops it.
- **14-15** `rx_push` is 1 during the clock in which the engine hands `rx_data` to the host. The engine never waits for the host here.
- **16** End of the port list.

### 10.2 Lines 17-27: every register

```verilog
  reg [15:0] mem [0:63];
  reg [15:0] divcnt;
  reg [5:0]  pc, pt;                       // pt: ticks to the next bit-clock edge
  reg [4:0]  dly, wc, bp;                  // wc: ticks a timed wait has waited; bp: bit period
  reg [7:0]  x, y, osr, isr;
  reg [3:0]  ocnt;                         // bits left to send
  reg [2:0]  icnt, ones, crem, spin, mpin; // crem: CRC bytes left to send
  reg [1:0]  mode, ep, crcm;               // mode: 0 plain, 1 NRZI, 2 Manchester, 3 NRZI hunting SYNC
  reg [31:0] crc;
  reg        b, lvl, prev, fed, sen, sod, mpend, mpair;
  integer    i;
```

- **17** `mem`: the program, 64 words × 16 bits = 1,024 flip-flops. Reset does not clear it, so the host must load all 64 slots.
- **18** `divcnt`: the divider's count (10.4).
- **19** `pc`: 6 bits, because 2⁶ = 64 slots. `pt`: the bit clock, ticks until the next bit boundary. 6 bits, because `eop` needs up to 2 × 31 − 1 = 61.
- **20** `dly`: delay ticks still to wait (0 to 31). `wc`: ticks a timed `wait` has waited so far. `bp`: the bit period in ticks, 0 to 31 (0 = no bit clock).
- **21** `x`, `y`: the loop counters, 8 bits so `pull x` and `mov x` can load 0 to 255. `osr`: the byte being sent. `isr`: the byte being received.
- **22** `ocnt`: bits of `osr` still to send, 0 to 8 (8 needs 4 bits).
- **23** `icnt`: bits received into this byte, 0 to 7. `ones`: 1s in a row, 0 to 6, for USB's inserted 0s. `crem`: CRC bytes still to send, 0 to 4. `spin`: the side-set pin. `mpin`: the pin of the Manchester change still due.
- **24** `mode`: the line coder: 0 plain, 1 NRZI, 2 Manchester, 3 NRZI still skipping a USB SYNC. `ep`: which step of `eop`, 0 to 2. `crcm`: which CRC, 0 off, 1 CRC-5, 2 CRC-16, 3 CRC-32.
- **25** `crc`: the CRC register. CRC-5 and CRC-16 use only its low 5 or 16 bits.
- **26** The 1-bit registers. `b`: the flag `jmp b` tests. `lvl`: the line's level (the last one sent in NRZI, the last one read by `in`, or the one `code` sets). `prev`: what the last `in` saw on its pin, updated even while it waits. `fed`: something went into the CRC since `crc` started it. `sen`, `sod`: side-set on, and open drain. `mpend`: a Manchester middle change is still due. `mpair`: it is on a pin pair.
- **27** `i`: the loop variable of lines 106 and 183. It makes no hardware.

### 10.3 Line 29: loading the program

```verilog
  always @(posedge clk) if (prog_we) mem[prog_addr] <= prog_data;
```

At each rising edge, if `prog_we` is 1, slot `prog_addr` gets `prog_data`. It is its own small clocked block, apart from the engine, so it works whether or not the engine runs; the host stops the engine first (`run` = 0) so that it does not run a half-loaded program.

### 10.4 Lines 31-32: the divider

```verilog
  wire tick = run && divcnt[15:1] == 15'd0;
  always @(posedge clk) divcnt <= (!run || tick) ? div : divcnt - 16'd1;
```

- **31** `tick` is 1 when the engine is running and `divcnt` is 0 or 1. `divcnt[15:1] == 15'd0` checks that every bit except bit 0 is 0, which is the same as "0 or 1". Accepting 0 as well is what makes `div` = 0 act like 1.
- **32** At every edge: if stopped, or if this clock is a tick, load `div`; otherwise count down by 1.

With `div` = 3, `divcnt` goes 3, 2, 1 (tick), 3, 2, 1 (tick)…: one tick every 3 clocks. With `div` = 1 it stays 1, and every clock is a tick. With `div` = 0 it stays 0: also every clock. While `run` = 0 it keeps loading `div`, so the first tick after a start comes exactly `div` clocks later.

### 10.5 Lines 34-43: fetch and decode

```verilog
  wire [15:0] w    = mem[pc];
  wire [2:0]  op   = w[15:13];
  wire [3:0]  sub  = w[11:8];
  wire [7:0]  a    = w[7:0];
  wire        sv   = w[12];                // side-set value
  wire [4:0]  d    = sen ? {1'b0, w[11:8]} : w[12:8];
  wire [2:0]  pin  = a[2:0], pin1 = pin + 3'd1;
  wire        inb  = pin_in[pin];
  wire JMP = op == 3'd0, WAIT = op == 3'd1, SET = op == 3'd2, OUT = op == 3'd3,
       IN  = op == 3'd4, FIFO = op == 3'd6, CTL = op == 3'd7, EOP = CTL && sub == 4'd8;
```

- **34** `w`, the instruction word: the slot `pc` points at. There is no clock in this read, so `w` changes as soon as `pc` does and an instruction is fetched and run in the same clock.
- **35** `op`: bits 15-13, which of the 8 instructions.
- **36** `sub`: bits 11-8, the sub-operation of `ctl` (opcode 7).
- **37** `a`: bits 7-0, the operand. Its meaning depends on `op`; each instruction's bit map is in the comment above its logic.
- **38** `sv`: bit 12, the side-set value of this instruction (9.3). It only matters when side-set is on.
- **39** `d`: the delay. With side-set on (`sen`), bit 12 is the side value, so the delay is bits 11-8, padded to 5 bits with a 0 in front. Otherwise it is bits 12-8.
- **40** `pin`: bits 2-0, the pin number almost every instruction names. `pin1`: the next pin, `pin + 1`. It is 3 bits, so 7 + 1 wraps to 0.
- **41** `inb`: the level on that pin right now (an 8-way multiplexer).
- **42-43** One wire per instruction: `JMP` is 1 when `op` is 0, and so on. `ld` (op 5) needs no name: only the `case` on line 115 uses it. `EOP` is the `ctl` sub-operation 8.

### 10.6 Lines 45-49: helpers every instruction uses

```verilog
  wire       ex    = tick && dly == 5'd0;
  wire       gate  = (OUT || IN) && bp != 5'd0 && pt != 6'd0;  // out/in wait for the bit clock
  wire       nrzi  = mode[0];
  wire [5:0] bpm1  = {1'b0, bp} - 6'd1;
  wire [5:0] half1 = {2'b0, bp[4:1] - {3'd0, bp[4:1] != 4'd0}};
```

- **45** `ex`: this tick will try the instruction, because no delay is left.
- **46** `gate`: an `out` or `in` with the bit clock on (`bp` is not 0) whose bit boundary has not come yet (`pt` is not 0). It must wait.
- **47** `nrzi`: the line coder decodes NRZI: modes 1 and 3, both with bit 0 set.
- **48** `bpm1`: `bp - 1`, as 6 bits. An `in` or `out` loads it into `pt`, so the next bit is due `bp` ticks later: `pt` holds `bp - 1` on the next tick, then counts down one per tick, and is 0 on the `bp`-th tick.
- **49** `half1`: half a bit minus one, but never below 0. `bp[4:1]` is `bp` with its lowest bit dropped, which is `bp / 2` rounded down. `{3'd0, bp[4:1] != 4'd0}` is a 4-bit 1 when that half is not 0, else a 4-bit 0, so 1 is only subtracted when there is something to subtract from. `{2'b0, ...}` pads the result to 6 bits. Loaded into `pt`, it puts the next sample in the middle of the next bit.

### 10.7 Lines 51-52: `jmp`

```verilog
  // jmp [7:6] 0 always, 1 x--, 2 y--, 3 b  [5:0] address
  wire take = a[7] ? (a[6] ? b : y != 8'd0) : (!a[6] || x != 8'd0);
```

`take` is 1 when the jump goes. Bits 7-6 of the operand are the condition, and the expression is a two-level choice:

- `a[7]` = 0, `a[6]` = 0 (always): `!a[6] || ...` is 1.
- `a[7]` = 0, `a[6]` = 1 (`x--`): `x != 8'd0`.
- `a[7]` = 1, `a[6]` = 0 (`y--`): `y != 8'd0`.
- `a[7]` = 1, `a[6]` = 1 (`b`): `b`.

The decrement itself is on lines 116-119.

### 10.8 Lines 53-55: `wait`

```verilog
  // wait [5] change [4] timed [3] level [2:0] pin
  wire wok  = inb == (a[5] ? ~lvl : a[3]);
  wire wend = wok || (a[4] && wc == d);
```

- **54** `wok`: the pin has the level the `wait` wants. With bit 5 (`change`) the wanted level is the opposite of `lvl`, the last level seen or sent; otherwise it is bit 3, the level written in the program.
- **55** `wend`: the `wait` is over, either because the level came, or because it is a timed wait (bit 4) and `wc` has reached `d`. For a timed wait the assembler stores N − 1 in the delay field, and `wc` starts at 0, so it tries N times: `wc` = 0, 1, …, N − 1.

### 10.9 Lines 56-61: `out`

```verilog
  // out [7] rep [6] crc [5] pair [4] open drain [3] msb [2:0] pin
  wire stuff = nrzi && ones == 3'd6;       // NRZI: a 0 is owed after six 1s
  wire obit  = a[3] ? osr[7] : osr[0];
  wire ob    = obit && !stuff;
  wire od    = a[4] && mode == 2'd0;
  wire oval  = nrzi ? lvl ~^ ob : mode[1] ? ~obit : obit && !a[4];
```

- **57** `stuff`: NRZI mode, and six 1s in a row have just been sent, so a 0 is owed first (USB bit stuffing, 8.5).
- **58** `obit`: the next bit of `osr`: bit 7 for `msb` (bit 3 of the operand), bit 0 for `lsb`.
- **59** `ob`: the bit really sent: 0 when stuffing, else `obit`.
- **60** `od`: open drain, which only counts in plain mode (mode 0). NRZI and Manchester ignore it.
- **61** `oval`: the level the pin gets. In NRZI, `lvl ~^ ob`: the same level for a 1 (no change), the opposite for a 0 (a change). In Manchester (mode 2, so `mode[1]` is 1), `~obit`: the first half of a bit is the opposite of the bit. In plain mode, `obit`, except that open drain always writes 0, because there the bit goes into the drive enable (line 79) instead.

### 10.10 Lines 62-68: `in`, and the first step of `eop`

```verilog
  // in [5] rep [4] crc [3] msb [2:0] pin
  wire       se0   = nrzi && !inb && !pin_in[pin1];
  wire       ibit  = nrzi ? inb == lvl : inb;
  wire       idata = !nrzi || !(se0 || mode[1] || ones == 3'd6);
  wire       ifull = idata && icnt == 3'd7;
  wire [7:0] isr_sh = a[3] ? {isr[6:0], ibit} : {ibit, isr[7:1]};
  wire       estuf = ep == 2'd0 && stuff;
```

- **63** `se0`: in NRZI, both USB wires (the pin and the next one) are low. That is how a USB packet ends.
- **64** `ibit`: the received bit. In NRZI, 1 if the line still has the last level (no change) and 0 if it changed; otherwise just the pin.
- **65** `idata`: this sample is a data bit. Always true in plain mode. In NRZI it is not during SE0, not while still skipping the SYNC (`mode[1]` is 1 only in mode 3 here), and not when it is the inserted 0 after six 1s.
- **66** `ifull`: this data bit completes a byte, because 7 bits are already in.
- **67** `isr_sh`: `isr` with the new bit shifted in. `msb`: shift left, the bit enters at bit 0. `lsb`: shift right, the bit enters at bit 7, so after 8 bits the first one received is in bit 0.
- **68** `estuf`: `eop` is on its first step and a stuffed 0 is still owed (10.13).

### 10.11 Lines 70-73: stall, hold, and the delay to load

```verilog
  wire stall = gate || (WAIT && !wend) || (FIFO && !a[0] && !a[3] && !tx_valid)
            || (EOP && !(pt == 6'd0 && ep[1]));
  wire hold  = OUT ? stuff || (a[7] && ocnt[3:1] != 3'd0) : IN && a[5] && !(se0 || ifull);
  wire [4:0] post = (CTL || (WAIT && a[4])) ? 5'd0 : d;
```

- **70-71** `stall`: the instruction cannot finish this tick and is tried again on the next. That is the case for a gated `in`/`out`; a `wait` that has not ended; a plain `pull` (not `push`, which is bit 0, and not `nowait`, which is bit 3) with no host byte; and an `eop` that is not yet at its last step on a bit boundary.
- **72** `hold`: the instruction finished but runs again, so `pc` stays. For `out`: a stuffed 0 was sent, so the real bit still has to go; or it is `rep` (bit 7) and at least one bit is left after this one. `ocnt[3:1] != 0` means `ocnt` is 2 or more before this bit. For `in`: `rep` (bit 5), and the byte is not complete and the packet has not ended.
- **73** `post`: the delay to load when the instruction finishes. 0 for `ctl`, whose delay bits hold the sub-operation, and for a timed `wait`, whose delay bits hold its limit; `d` for everything else.

### 10.12 Lines 75-86: what goes on the pins

```verilog
  // pin writes: pin, pin+1 (pair, both, eop), then the side-set pin
  wire epin = EOP && pt == 6'd0;
  wire wa   = SET || (OUT && !gate) || epin;
  wire wb   = (SET && a[5]) || (OUT && !gate && a[5] && !od) || epin;
  wire ea   = SET ? !a[4] : OUT ? !(od && obit) : !ep[1];
  wire eb   = SET ? !a[4] : OUT || !ep[1];
  wire va   = SET ? a[3] : OUT ? oval : estuf ? ~lvl : ep[0];
  wire vb   = SET ? a[3] : OUT ? ~oval : estuf && lvl;
  wire keep = !OUT && !ea;                 // letting go leaves pin_out alone
  wire       sset = CTL && sub == 4'd10;
  wire [2:0] sp   = sset ? a[2:0] : spin;
  wire       so   = sset ? a[3] : sod;
```

Each instruction writes at most two pins: pin A (`pin`) and pin B (`pin1`, the next one). These lines work out whether to write each, and with what. Lines 183-187 then do the writing.

- **76** `epin`: an `eop` writes both pins this tick, because it is at a bit boundary.
- **77** `wa`: write pin A. Every `set`; an `out` that is not waiting for the bit clock; an `eop` at a boundary.
- **78** `wb`: write pin B. A `set ..., both` (bit 5); an `out ..., pair` (bit 5) that is not open drain; every `eop` step.
- **79** `ea`: pin A's drive enable. `set`: drive, unless the mode is `z` (bit 4 = 1). `out`: drive, except an open-drain 1, which lets go. `eop`: drive, except on its last step (`ep[1]`), which lets go.
- **80** `eb`: pin B's enable. `set`: as pin A. `out`: always drive. `eop`: as pin A.
- **81** `va`: pin A's level. `set`: bit 3 (mode 0 gives 0, mode 1 gives 1). `out`: `oval`. `eop`: a stuffed 0 gives `~lvl`; otherwise `ep[0]`, which is 0 on step 0 (SE0) and 1 on step 1 (J).
- **82** `vb`: pin B's level. `set`: the same as pin A (`both` sets both the same way). `out`: the opposite, `~oval`. `eop`: `lvl` for the stuffed 0 (the opposite of pin A's `~lvl`), 0 on the SE0 and J steps.
- **83** `keep`: letting a pin go with `set ..., z` or `eop` leaves `pin_out` as it was and only clears the enable. An open-drain `out` always writes its 0.
- **84** `sset`: this instruction is the side-set set-up, `ctl` 10.
- **85-86** `sp` and `so`: the side-set pin and open drain to use this tick. They are the new ones if this instruction sets them, else the stored `spin` and `sod`.

### 10.13 Lines 88-92: the CRC unit

```verilog
  // CRC: reflected, shifts right. 1 CRC-5/USB, 2 CRC-16/USB, 3 CRC-32
  wire        cfeed = crcm != 2'd0 && !gate && (OUT ? !stuff && a[6] : IN && idata && a[4]);
  wire [31:0] poly  = crcm[1] ? (crcm[0] ? 32'hEDB88320 : 32'h0000A001) : 32'h00000014;
  wire [15:0] res   = crcm[1] ? (crcm[0] ? 16'h20E3 : 16'hB001) : 16'h0006;
  wire        crcok = !fed || (crc[15:0] == res && (!crcm[1] || !crcm[0] || crc[31:16] == 16'hDEBB));
```

- **89** `cfeed`: one bit goes into the CRC this tick. The CRC must be on (`crcm` not 0) and the instruction not waiting for the bit clock; then either an `out ..., crc` (bit 6) that is not sending a stuffed 0, or an `in ..., crc` (bit 4) on a data bit.
- **90** `poly`: the polynomial of the chosen CRC, written bit-reversed because the bits go lowest first (8.4). `crcm` 3 gives CRC-32's, 2 gives CRC-16's, 1 gives CRC-5's. With `crcm` 0 nothing is fed, so its value does not matter.
- **91** `res`: the low 16 bits of what the register holds after a correct message followed by its own CRC.
- **92** `crcok`: the check `crcok` copies into `b`. Nothing was fed (a USB handshake has no data), or the register holds that residue. The register never holds more bits than its CRC is wide, so only CRC-32 needs its top half compared. `!crcm[1] || !crcm[0]` is true for every mode except 3.

### 10.14 Lines 94-96: the host signals

```verilog
  assign tx_pop  = ex && FIFO && !a[0] && tx_valid;
  assign rx_push = ex && ((FIFO && a[0]) || (CTL && sub == 4'd9) || (IN && !gate && nrzi && ifull));
  assign rx_data = CTL ? {7'd0, b} : IN ? isr_sh : isr;
```

These are wires, not registers, so they are 1 during the clock whose rising edge does the work, which is when the host link looks at them.

- **94** `tx_pop`: a `pull` (not a `push`) is tried and a byte is there.
- **95** `rx_push`: a `push`; or `push b` (`ctl` 9); or an NRZI `in` that completes a byte, which goes to the host without a `push` because a USB packet does not pause between bytes.
- **96** `rx_data`: the byte pushed. `push b`: 0 or 1, the flag padded with seven 0s. NRZI `in`: the byte with this bit already in (`isr_sh`). `push`: `isr`.

### 10.15 Lines 98-103: the clocked block starts

```verilog
  always @(posedge clk)
    if (!rst_n) begin
      {pc, dly, wc, x, y, osr, isr, b, sen, mode, bp, pt, lvl, ones} <= 0;
      {icnt, ocnt, ep, mpend, crcm, crc, crem, fed} <= 0;
      pin_out <= 8'd0; pin_oe <= 8'd0; prev <= 1'b1;
    end else if (tick) begin
```

- **98** Everything from here to line 193 happens at each rising edge.
- **99-102** Reset. The list in braces joins all those registers into one long value, and `<= 0` sets every bit of it to 0 (the 32-bit `0` is filled out to the full width, 9.1). Line 102 lets go of every pin and sets `prev` to 1, so an idle line, which is high, does not look like a change. `mem`, `spin`, `sod`, `mpin` and `mpair` are not reset: the memory is loaded by the host, and the other four are always written in the same tick as the flag that makes them matter (`sen` or `mpend`).
- **103** Not in reset: do anything only on a tick. Between ticks every register keeps its value.

### 10.16 Lines 104-109: on every tick, whatever the instruction

```verilog
      if (pt != 6'd0) pt <= pt - 6'd1;
      if (mpend && pt == {2'b0, bp[4:1]}) begin   // Manchester: change in the middle of the bit
        for (i = 0; i < 8; i = i + 1)
          if (mpin == i[2:0] || (mpair && mpin + 3'd1 == i[2:0])) pin_out[i] <= ~pin_out[i];
        mpend <= 1'b0;
      end
```

- **104** The bit clock counts down by one and stops at 0. Later lines may set `pt` instead; the last assignment wins (9.1).
- **105** A Manchester middle change is due, and `pt` has reached half a bit (`bp[4:1]`, padded to 6 bits).
- **106-107** For each of the 8 pins: if it is the pin the last `out` used, or the next one when that was a pair, flip its level. This happens before the instruction's own pin writes (lines 183-187), so an instruction that writes the same pin in the same tick wins.
- **108** The change is done.
- **109** End of the Manchester part.

### 10.17 Lines 110-115: a delay, or an instruction

```verilog
      if (dly != 5'd0) dly <= dly - 5'd1;
      else begin
        if (IN) prev <= inb;
        if (gate) begin
          if (IN && inb != prev) pt <= half1;        // an edge re-centres the sampling
        end else case (op)
```

- **110** A delay is still running: count it down, and do nothing else this tick. Pins keep their levels.
- **111** Otherwise this tick tries the instruction at `pc`.
- **112** An `in` remembers what it sees on every try, including the ticks it spends waiting. Line 114 needs that.
- **113-114** Waiting for the bit clock, the only thing that can happen is re-centring: an `in` that sees its pin change moves its next sample to half a bit later, into the middle of the next bit. That keeps a receiver in step with a sender whose clock is slightly off.
- **115** Not waiting for the bit clock: do the instruction's own work, chosen by `op`. This also runs on a tick where the instruction stalls (line 70), so each branch is written to change only what waiting needs: a timed `wait` counts its ticks, `eop` steps on, a waiting `pull` changes nothing.

### 10.18 Lines 116-119: `jmp`

```verilog
          3'd0: if (take) begin
            if (a[7:6] == 2'd1) x <= x - 8'd1;
            if (a[7:6] == 2'd2) y <= y - 8'd1;
          end
```

If the jump goes, the `x--` form (condition 1) takes 1 from `x` and the `y--` form (condition 2) takes 1 from `y`. A counter only goes down when the jump goes, so it stops at 0, which is why `ld x, 7` gives 8 passes. The new `pc` is set on line 190.

### 10.19 Lines 120-123: `wait`

```verilog
          3'd1: begin
            if (a[4]) begin if (wend) b <= wok; else wc <= wc + 5'd1; end
            if (wok && a[5] && bp != 5'd0) pt <= half1;
          end
```

- **121** A timed wait (bit 4): if it is over, `b` says how (1 = the level came, 0 = it gave up); if not, count one more tick in `wc`.
- **122** A `change` wait (bit 5) that succeeds with the bit clock on sets `pt` to half a bit, so the next `in` samples in the middle of the next bit. USB uses this for the start of a packet.

### 10.20 Lines 124-132: `out`

```verilog
          3'd3: begin
            if (nrzi) begin lvl <= oval; ones <= ob ? ones + 3'd1 : 3'd0; end
            if (!stuff) begin
              osr <= a[3] ? {osr[6:0], 1'b0} : {1'b0, osr[7:1]};
              if (ocnt != 4'd0) ocnt <= ocnt - 4'd1;
            end
            if (mode == 2'd2) begin mpend <= 1'b1; mpin <= pin; mpair <= a[5]; end
            if (bp != 5'd0) pt <= bpm1;
          end
```

- **125** NRZI: remember the level just sent in `lvl`, and count 1s: one more for a 1, back to 0 for a 0 (a stuffed 0 included).
- **126-129** Unless this was a stuffed 0, use up the bit: shift `osr` (`msb`: left, a 0 enters at the bottom; `lsb`: right, a 0 enters at the top), and take 1 from `ocnt`, stopping at 0.
- **130** Manchester: note that the middle change is still due, on which pin, and whether on a pair. Line 105 does it later.
- **131** Bit clock on: the next bit is due `bp` ticks from now (10.6).
- **132** End of `out`. Its pins are written on lines 183-187.

### 10.21 Lines 133-140: `in`

```verilog
          3'd4: begin
            lvl <= inb;
            b   <= nrzi ? se0 : inb;
            if (idata) begin isr <= nrzi && ifull ? 8'd0 : isr_sh; icnt <= icnt + 3'd1; end
            if (nrzi && !se0) ones <= idata && ibit ? ones + 3'd1 : 3'd0;
            if (mode == 2'd3 && !se0 && ibit) mode <= 2'd1;
            if (bp != 5'd0) pt <= bpm1;
          end
```

- **134** Remember the level read, for NRZI decoding and for `wait change`.
- **135** `b`: in NRZI it says whether the packet has ended (SE0); otherwise it is the bit itself, so `jmp b` can test it.
- **136** A data bit: shift it into `isr` and count it in `icnt`, which wraps from 7 to 0. When NRZI completes a byte, `isr` is cleared instead, because the finished byte went to the host in this same tick (lines 95-96).
- **137** NRZI, not the end of the packet: count 1s. A data 1 adds one; anything else (a data 0, the dropped stuffed 0, a SYNC bit) starts again from 0.
- **138** Still skipping the SYNC, and this bit is a 1 (no change): that is the SYNC's last bit, so the real data starts next. Mode 3 becomes mode 1.
- **139** Bit clock on: the next bit is due `bp` ticks from now.

### 10.22 Line 142: `ld`

```verilog
          // ld [7] x or y [6:0] value
          3'd5: if (a[7]) y <= {1'b0, a[6:0]}; else x <= {1'b0, a[6:0]};
```

Bit 7 picks the counter, bits 6-0 are the value (0 to 127), padded to 8 bits with a 0 in front.

### 10.23 Lines 143-152: `pull` and `push`

```verilog
          // pull/push [3] nowait [2:1] 0 osr, 1 x, 2 y [0] push
          3'd6: if (a[0]) begin isr <= 8'd0; icnt <= 3'd0; end
          else begin
            if (a[3]) b <= tx_valid;
            if (tx_valid) case (a[2:1])
              2'd1: x <= tx_data;
              2'd2: y <= tx_data;
              default: begin osr <= tx_data; ocnt <= 4'd8; end
            endcase
          end
```

- **144** `push` (bit 0 = 1): the byte went to the host on line 95; clear `isr` and `icnt` so the next byte starts empty.
- **146** `nowait` (bit 3): `b` says whether a byte came. Without `nowait`, a missing byte makes the instruction stall (line 70); this branch still runs on that tick but changes nothing, because both `if`s are false.
- **147-150** A byte is there: bits 2-1 say where it goes. 1: `x`. 2: `y`. Anything else: `osr`, with `ocnt` = 8 so an `out ..., rep` knows a whole byte is waiting.

### 10.24 Lines 153-181: `ctl`, and the end of the instruction `case`

```verilog
          // ctl [11:8] sub-operation [7:0] operand
          3'd7: case (sub)
            4'd0: begin osr <= a; ocnt <= 4'd8; end
            4'd1: x <= a;
            4'd2: y <= a;
            4'd3: begin
              crcm <= a[1:0]; fed <= 1'b0;
              crc  <= {{16{a[1] & a[0]}}, {11{a[1]}}, {5{a[1] | a[0]}}};
              crem <= {a[1] & a[0], a[1] & !a[0], !a[1] & a[0]};
            end
            4'd4: b <= crcok;
            4'd5: begin
              osr <= ~crc[7:0]; crc <= crc >> 8;
              ocnt <= crem == 3'd0 ? 4'd0 : crcm == 2'd1 ? 4'd5 : 4'd8;
              if (crem != 3'd0) crem <= crem - 3'd1;
            end
            4'd6: begin mode <= a[1:0]; lvl <= a[2]; bp <= a[7:3]; ones <= 3'd0; icnt <= 3'd0; end
            4'd7: ocnt <= a[3:0];
            4'd8: if (pt == 6'd0) begin                // eop: owed 0, SE0 for 2 bits, J, let go
              if (estuf) begin lvl <= ~lvl; ones <= 3'd0; pt <= bpm1; end
              else if (ep == 2'd0) begin ep <= 2'd1; pt <= {bpm1[4:0], 1'b1}; end   // 2 bits
              else if (ep == 2'd1) begin ep <= 2'd2; pt <= bpm1; end
              else begin ep <= 2'd0; lvl <= 1'b1; end
            end
            4'd10: begin sen <= a[4]; sod <= a[3]; spin <= a[2:0]; end
            default: ;
          endcase
          default: ;                                   // set: pins only
        endcase
```

One branch per sub-operation (bits 11-8):

- **155** 0, `mov osr, n`: a constant byte to send, 8 bits of it.
- **156-157** 1 and 2, `mov x, n` and `mov y, n`: load a counter with 0 to 255.
- **158-162** 3, `crc usb5|usb16|eth|off`: which CRC (`crcm`), nothing fed yet (`fed`), the start value, and how many bytes `mov osr, crc` will send (`crem`). The start value is all 1s as wide as the CRC, built from copies: the top 16 bits are 1 only for CRC-32 (`a[1] & a[0]`, mode 3); the next 11 for CRC-16 and CRC-32 (`a[1]`, modes 2 and 3); the bottom 5 for any CRC (`a[1] | a[0]`, modes 1 to 3). `crem` is 3 bits made from three terms: 4 for CRC-32, 2 for CRC-16, 1 for CRC-5, 0 for off.
- **163** 4, `crcok`: `b` = the check of line 92.
- **164-168** 5, `mov osr, crc`: `osr` = the low 8 CRC bits, inverted (both standards send the CRC inverted), and the register moves down 8 bits for the next call. `ocnt` = how many bits to send: 0 when nothing is left, 5 for CRC-5, else 8. One byte fewer left.
- **169** 6, `code`: the line coder's mode (bits 1-0), the line's starting level (bit 2), the bit period (bits 7-3), and no 1s or received bits counted yet.
- **170** 7, `bits n`: send only n bits of `osr` with the next `out ..., rep` (USB's 7-bit address and 4-bit endpoint).
- **171-176** 8, `eop pin`: a USB end of packet, in steps, each one waiting for the bit clock (`pt` = 0) and then stalling (line 71) until the last. A stuffed 0 still owed: send it, wait a bit. Step 0: both wires low (SE0) for 2 bits: `{bpm1[4:0], 1'b1}` is (bp − 1) × 2 + 1 = 2 × bp − 1, computed without a second subtractor. Step 1: J (D- high, D+ low) for 1 bit. Step 2: done, the line is at J; the pins are let go by lines 79-80. The pin levels for each step come from lines 81-82.
- **177** 10, the side-set set-up that `.side` puts in slot 0: on (bit 4), open drain (bit 3), which pin (bits 2-0).
- **178** Every other sub-operation changes no register here: 9 (`push b`) works only through lines 95-96, and 11-15 are reserved.
- **179** Closes the `case (sub)` of line 154.
- **180** `set` (op 2) is the only `op` left: it writes no register here, only pins (lines 183-187).
- **181** Closes the `case (op)` of line 115.

### 10.25 Line 182: one CRC step

```verilog
        if (cfeed) begin crc <= (crc >> 1) ^ (crc[0] ^ (OUT ? obit : ibit) ? poly : 32'd0); fed <= 1'b1; end
```

The register shifts right by one. If the bit that falls out (`crc[0]`) differs from the bit coming in (`obit` for `out`, `ibit` for `in`), the polynomial is XORed in. This is one step of the bit-by-bit CRC of 8.4, done in the same tick as the bit goes on or comes off the wire. `fed` notes that something went in.

### 10.26 Lines 183-187: writing the pins

```verilog
        for (i = 0; i < 8; i = i + 1) begin
          if (wa && pin  == i[2:0]) begin pin_oe[i] <= ea; if (!keep) pin_out[i] <= va; end
          if (wb && pin1 == i[2:0]) begin pin_oe[i] <= eb; if (!keep) pin_out[i] <= vb; end
          if (sen && sp  == i[2:0]) begin pin_oe[i] <= !(so && sv); pin_out[i] <= sv && !so; end
        end
```

For each of the 8 pins, up to three writes, in this order, so the later one wins:

- **184** Pin A: if this pin is the instruction's pin, set its drive enable to `ea` and, unless letting go (`keep`), its level to `va`.
- **185** Pin B: the same for the next pin, with `eb` and `vb`.
- **186** The side-set pin: with side-set on, every tick the instruction is tried. Open drain (`so` = 1): level 0, and drive only for `side 0` (`!(so && sv)`). Not open drain: drive, with level `sv`.

This block is outside the `if (!stall)` below, so it also runs while an instruction stalls. That is how side-set holds the clock pin while `pull` or `wait` waits (9.3).

### 10.27 Lines 188-195: finishing the instruction

```verilog
        if (!stall) begin
          dly <= post; wc <= 5'd0;
          if (!hold) pc <= JMP && take ? a[5:0] : pc + 6'd1;
        end
      end
    end
endmodule
`default_nettype wire
```

- **188-189** Only when the instruction did not stall: load its delay and clear the timed-wait count, ready for the next `wait`.
- **190** Move `pc`, unless `hold` keeps it: to the jump address if a `jmp` was taken, else to the next slot. `pc` is 6 bits, so 63 + 1 wraps to 0.
- **191-193** These `end`s close the `if (!stall)`, the `else` of line 111 and the `if (tick)` of line 103.
- **194** End of the module.
- **195** `` `default_nettype wire ``: the default comes back for the next file (9.1).

---

## Part 11. Every program, line by line

Each program below gets its full source, then a table with one row for every instruction: its slot in memory (the value of `pc` when it runs), the 16-bit word the assembler makes, what it does, and how many ticks it takes. After that: how it runs, and which lines of the Verilog (Part 10) make it work. Run any of them in `sim.html`, or watch them with `node tools/watch.js all`.

### 11.1 Four patterns every program uses

**1. Counting loops run one more time than the number loaded.** `jmp x--` jumps while `x` is not 0, and subtracts only when it jumps (10.7, 10.18). So `ld x, 7` gives 8 passes. When the host sends a count N, the programs first do one `jmp y--` that goes to the very next line, only to take 1 off:

```
        pull y              ; y = N
        jmp y--, go         ; y = N - 1 (N = 0 is not allowed)
go:     ...                 ; the loop body
        jmp y--, go         ; runs N - 1 more times: N passes in all
```

The other way round, used by `usb.asm` and `eth_tx.asm`: test at the top and jump back to the test. That runs exactly N times, N = 0 included, with no extra `jmp` first:

```
next:   jmp y--, body       ; y = N: N passes, then fall through
        ...                 ; after the loop
body:   ...                 ; the loop body, where no fall-through reaches it
        jmp next
```

**2. A delay starts after a stall ends.** The delay is loaded only on the tick the instruction finally completes (10.27). So `wait 0, rx [29]` means "wait for the edge, **then** 29 more ticks". This one rule gives UART receive its sample point and I2C its clock-high time.

**3. `rep` repeats one instruction without a counter.** `hold` keeps `pc` where it is, and the delay is loaded again each time (10.11). So every bit of `out ..., rep [19]` gets the full 20 ticks. `pull` and `mov osr` set `ocnt` to 8, so `rep` knows how many bits there are.

**4. Host bytes have one door.** `pull`, `pull x` and `pull y` all take the byte the host offers and differ only in where it goes (10.23). With `nowait`, a missing byte does not stall: `b` = 0 says so.

### 11.2 The five v0 programs (`firmware/`)

These are Rohan's original programs, and they run unchanged on the v1 engine. Each uses only the seven v0 instructions.

| Program | Slots | What it shows | The Verilog it depends on |
| --- | --- | --- | --- |
| `uart_tx.asm` | 8 | Timing comes from delays alone: 14 ticks per bit at `.div 37` (Parts 3 and 4 run it by hand) | `dly <= post`: every instruction holds for its delay (10.27) |
| `uart_rx.asm` | 7 | `wait 0, rx`, then `ld x, 7 [19]`: the first sample lands 1.5 bits after the start edge, in the middle of bit 0 | Pattern 2: the delay starts after the `wait` stall ends |
| `spi_master.asm` | 13 | Five instructions per bit: `out`, `set sck, 1`, `in`, `set sck, 0`, `jmp`. 8 ticks per bit at `.div 2` = 3.75 MHz | Plain `set`, `out`, `in`; the clock costs two of the five instructions, which is what side-set later removes |
| `i2c_master.asm` | 28 | Open drain everywhere; `wait 1, scl` after letting SCL go, so a target can hold the clock low (clock stretching) | `od`: the pin's value is 0 and its drive is `!(od && obit)`, so a 1 lets go instead of driving high (10.9, 10.12) |
| `i2c_read.asm` | 51 | Address, register, repeated START, read with acknowledge, no acknowledge on the last byte | `in` copies the bit into `b` (10.21), so `jmp b, stop` can react to a refused byte |

The v0 limits that v1 answers: the byte count is written into the I2C programs (`ld y, 1`), the clock pin costs instructions, a `wait` on a stuck line waits forever, and there is no way to compute a checksum.

### 11.3 `uart_tx.asm`: UART send, 6 slots, 3,000,000 baud

**For:** sending bytes from the host on one wire with no clock. **Host sends:** bytes. **Gets back:** nothing.

A UART line idles high. Each byte is a **start bit** (low), 8 **data bits**, lowest first, and a **stop bit** (high). The receiver times everything from the start bit's falling edge, so every bit must last exactly the same time: here 20 ticks.

```
; UART send, 8N1, lowest bit first. Host sends: bytes.
; One bit = 20 ticks: baud = 60 MHz / div / 20 (.div 1: 3,000,000; .div 26: 115,385).
.div 1
.pin tx 0

        set tx, 1               ; idle high
start:  pull
        set tx, 0       [19]    ; start bit
        out tx, lsb, rep [19]   ; 8 data bits
        set tx, 1       [17]    ; stop bit: 18 + jmp + pull = 20 ticks
        jmp start
```

| Slot | Word | Instruction | What it does | Ticks |
| --- | --- | --- | --- | --- |
| 0 | `4008` | `set tx, 1` | Drive tx high: an idle UART line. Runs once at start; the loop never comes back here | 1 |
| 1 | `C000` | `start: pull` | Take the host's next byte into OSR (and `ocnt` = 8). With no byte it stalls, and the line stays high | 1, plus the wait |
| 2 | `5300` | `set tx, 0 [19]` | Start bit: drive tx low, hold 19 more ticks | 20 |
| 3 | `7380` | `out tx, lsb, rep [19]` | Put OSR bit 0 on tx and shift OSR right; `rep` runs it again until all 8 bits are out, 20 ticks each | 8 × 20 = 160 |
| 4 | `5108` | `set tx, 1 [17]` | Stop bit: drive tx high | 18 |
| 5 | `0001` | `jmp start` | Back to `pull`. tx stays high | 1 |

**How it runs.** At `.div 1` a tick is one clock, so 20 ticks per bit is 60 MHz / 20 = 3,000,000 baud, exactly. The stop bit is 18 + 1 (`jmp`) + 1 (`pull`) = 20 ticks when the next byte is already waiting, so back to back a byte is exactly 10 bits = 200 ticks. If the host is late, `pull` stalls with the line high: a longer stop bit, which UART allows. `.div 26` gives 115,385 baud (0.16% off 115,200).

**The Verilog it leans on:** `rep` (`hold`, 10.11) and the bit count `ocnt` that `pull` sets to 8 (10.23); the delay loaded on every repeat (10.27). No bit clock is needed: nothing else happens between bits, so plain delays are exact.

### 11.4 `uart_rx.asm`: UART receive, 5 slots

**For:** receiving bytes sent by another device's UART. **Host gets:** each byte.

```
; UART receive, 8N1, lowest bit first. Host gets: bytes.
; One bit = 20 ticks: baud = 60 MHz / div / 20. Sender clock may be about 5% off.
.div 1
.pin rx 0

start:  wait 0, rx      [29]    ; start bit, then 1.5 bits to the middle of bit 0
        in rx, lsb, rep [19]    ; 8 samples, one bit apart
        push
        wait 1, rx              ; line high again (stop bit), so a low line is not taken for a start
        jmp start
```

| Slot | Word | Instruction | What it does | Ticks |
| --- | --- | --- | --- | --- |
| 0 | `3D00` | `start: wait 0, rx [29]` | Stall while the line is high. On the first tick that sees it low (the start bit's falling edge), finish, then hold 29 ticks | 1 + 29 after the edge |
| 1 | `9320` | `in rx, lsb, rep [19]` | Sample rx into the top of ISR (ISR shifts right); `rep` repeats until 8 bits are in, 20 ticks apart | 8 × 20 = 160 |
| 2 | `C001` | `push` | Give ISR to the host, then clear it | 1 |
| 3 | `2008` | `wait 1, rx` | Wait until the line is high. Normally it already is, because this is the middle of the stop bit | 1, or until high |
| 4 | `0000` | `jmp start` | Look for the next start bit | 1 |

**How it runs.** The first sample comes 30 ticks after the tick that saw the edge: 1.5 bits, the middle of data bit 0. The others follow every 20 ticks, at 2.5, 3.5 … 8.5 bits, each in the middle of its bit. Shifting right means the first bit received ends up in bit 0, which is what lowest-first needs. `push` comes 9.5 bits after the edge, inside the stop bit. The `wait 1, rx` matters when the line is still low there (the far side sent no proper stop bit, or holds the line low): without it, `wait 0` would take that low for a new start bit.

The far side's clock is never exactly ours, and the error adds up: the last sample is 8.5 bits after the edge, and must stay inside its bit. The tests measured the limits: the sender may be 4.75% slow or 5.25% fast. The pin reaches the engine a few clocks late (5.5), but the `wait` and the samples are late by the same amount, so it cancels.

**The Verilog it leans on:** pattern 2, for the 1.5-bit wait (10.27); `in ..., rep` stopping when `icnt` completes a byte (`ifull`, 10.10); `push` clearing `isr` and `icnt` (10.23).

### 11.5 `spi.asm`: SPI, 15 slots, 15 MHz

**For:** SPI mode 0, sending and receiving at once, with select held low for a whole multi-byte transfer. **Host sends:** the byte count (1-255), then the bytes. **Gets back:** one byte for each byte sent.

SPI has four wires: SCK (the clock, from us), MOSI (our data out), MISO (the peripheral's data out) and CS (select, active low). In mode 0 the clock idles low, both sides read the data on the rising edge, and change it after the falling edge.

```
; SPI controller, mode 0, highest bit first. Host sends: byte count (1-255), then the bytes.
; Host gets: one byte per byte sent. One bit = 4 ticks: SCK = 60 MHz / div / 4.
; MISO reaches the engine 3 clocks late, so each in reads the bit before and the in after the
; loop reads bit 0. More settling time: add a tick there and to the clock's high half.
.div 1
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3

start:  set cs, 1       side 0          ; deselect
        pull y          side 0
        jmp y--, go     side 0          ; count - 1
go:     set cs, 0       side 0
        ld x, 7         side 0
byte:   pull            side 0
bit:    out mosi, msb   side 0 [1]
        in miso, msb    side 1
        jmp x--, bit    side 1
        ld x, 7         side 0 [1]
        in miso, msb    side 0          ; bit 0
        push            side 0
        jmp y--, byte   side 0
        jmp start       side 0
```

| Slot | Word | Instruction | What it does | Ticks |
| --- | --- | --- | --- | --- |
| 0 | `EA10` | (from `.side sck 0`) | `ctl 10`: side-set on, pin 0, driven. Runs once | 1 |
| 1 | `400B` | `start: set cs, 1 side 0` | Deselect (CS high), SCK low. The idle state, and also the end of every transfer | 1 |
| 2 | `C004` | `pull y side 0` | Byte count from the host into y. Stalls with SCK low | 1, plus the wait |
| 3 | `0084` | `jmp y--, go side 0` | Pattern 1: y = N − 1. It jumps to the next line anyway | 1 |
| 4 | `4003` | `go: set cs, 0 side 0` | Select. A mode-0 peripheral puts its first bit on MISO now | 1 |
| 5 | `A007` | `ld x, 7 side 0` | 8 bits per byte | 1 |
| 6 | `C000` | `byte: pull side 0` | Next byte to send into OSR. Stalls with SCK low (SPI allows pauses) | 1, plus the wait |
| 7 | `6109` | `bit: out mosi, msb side 0 [1]` | SCK low; OSR bit 7 onto MOSI; OSR shifts left | 2 |
| 8 | `900A` | `in miso, msb side 1` | SCK rises: the peripheral reads MOSI. We read MISO into ISR bit 0 (ISR shifts left) | 1 |
| 9 | `1047` | `jmp x--, bit side 1` | SCK stays high; 8 passes | 1 |
| 10 | `A107` | `ld x, 7 side 0 [1]` | SCK falls after the 8th bit. x = 7 for the next byte; 2 ticks while MISO's last bit arrives | 2 |
| 11 | `800A` | `in miso, msb side 0` | Read bit 0 (see below) | 1 |
| 12 | `C001` | `push side 0` | The received byte to the host | 1 |
| 13 | `0086` | `jmp y--, byte side 0` | More bytes in this transfer: back to `byte` (x is already 7) | 1 |
| 14 | `0001` | `jmp start side 0` | Transfer done: back to `start`, which deselects | 1 |

**How it runs.** One bit is slots 7, 8, 9: SCK low 2 ticks, high 2 ticks (the tick table in 9.3), so 15 MHz at `.div 1`. The odd part is reading. On the chip a pin change reaches the engine 3 ticks late at `.div 1` (5.5), so each `in` at slot 8 reads what MISO showed one bit earlier. The first pass reads a spare copy of bit 7, which falls off the top of the 8-bit ISR after 8 more shifts; the `in` at slot 11 collects bit 0. That extra `in` is the knob for a real board: if MISO needs longer to settle, add a tick before it and to the clock's high half.

**The Verilog it leans on:** side-set written last and also while stalled (10.26, 9.3); the 4-bit delay with side-set on (10.5, line 39); `pull y` (10.23).

### 11.6 `i2c_write.asm`: I2C write, 19 slots, 1 MHz to 100 kHz

**For:** an I2C write of any length. **Host sends:** the byte count (the address byte counts), (address << 1), the data bytes. **Gets back:** one status byte, 0 if every byte was acknowledged.

I2C has two wires, SCL (clock) and SDA (data), both open drain: a device pulls a line low or lets go, and a pull-up resistor makes it high. SDA may change only while SCL is low, except for two markers: **START** (SDA falls while SCL is high) and **STOP** (SDA rises while SCL is high). After every 8 bits the receiver pulls SDA low on a 9th clock: the **acknowledge**. A busy target may hold SCL low (clock stretching), so after letting SCL go the controller waits until it really is high.

```
; I2C controller write: START, the bytes, STOP. Host sends: byte count (1-255, the address byte
; counts), (address << 1), the data. Host gets: one status byte, 0 = every byte acknowledged.
; SCL low 6 + high 4 ticks: .div 6 = 1 MHz, .div 15 = 400 kHz, .div 60 = 100 kHz.
.div 6
.side scl 0 od
.pin sda 1

start:  pull y           side 1
        jmp y--, go      side 1         ; count - 1
go:     set sda, 0       side 1 [3]     ; START
byte:   pull             side 0
        ld x, 7          side 0
bit:    out sda, msb, od side 0 [4]
        wait 1, scl      side 1 [1]     ; the target may hold SCL low
        jmp x--, bit     side 0
        set sda, z       side 0 [4]     ; 9th clock: the target answers
        wait 1, scl      side 1
        in sda, msb      side 1         ; b = 1: refused
        jmp b, stop      side 0
        jmp y--, byte    side 0
stop:   set sda, 0       side 0 [4]
        wait 1, scl      side 1 [2]
        set sda, z       side 1 [5]     ; STOP
        push             side 1         ; status
        jmp start        side 1
```

| Slot | Word | Instruction | What it does | Ticks |
| --- | --- | --- | --- | --- |
| 0 | `EA18` | (from `.side scl 0 od`) | `ctl 10`: side-set on, pin 0, open drain | 1 |
| 1 | `D004` | `start: pull y side 1` | Byte count into y. SCL let go: the idle bus | 1, plus the wait |
| 2 | `1083` | `jmp y--, go side 1` | y = N − 1 (pattern 1) | 1 |
| 3 | `5301` | `go: set sda, 0 side 1 [3]` | START: SDA low while SCL is high | 4 |
| 4 | `C000` | `byte: pull side 0` | SCL low. The next byte into OSR | 1, plus the wait |
| 5 | `A007` | `ld x, 7 side 0` | 8 bits | 1 |
| 6 | `6419` | `bit: out sda, msb, od side 0 [4]` | SCL low. OSR bit 7 onto SDA, open drain (a 0 pulls low, a 1 lets go). SCL low lasts 1 (the line before) + 5 = 6 ticks | 5 |
| 7 | `3108` | `wait 1, scl side 1 [1]` | Let SCL go; stall until the engine sees it high; then 1 more tick | 2 after SCL is seen high |
| 8 | `0046` | `jmp x--, bit side 0` | SCL low: the next bit, 8 passes | 1 |
| 9 | `4411` | `set sda, z side 0 [4]` | 9th clock: let SDA go so the target can answer. SCL low 6 ticks | 5 |
| 10 | `3008` | `wait 1, scl side 1` | Let SCL go; wait until it is high | 1 after SCL is seen high |
| 11 | `9009` | `in sda, msb side 1` | Read SDA while SCL is high: 0 = acknowledged. Into ISR and b | 1 |
| 12 | `00CE` | `jmp b, stop side 0` | SCL low. Refused (b = 1): stop | 1 |
| 13 | `0084` | `jmp y--, byte side 0` | More bytes: back to `byte` | 1 |
| 14 | `4401` | `stop: set sda, 0 side 0 [4]` | SDA low while SCL is low, so the STOP can be a rise | 5 |
| 15 | `3208` | `wait 1, scl side 1 [2]` | Let SCL go, wait until high, 2 more ticks | 3 after SCL is seen high |
| 16 | `5511` | `set sda, z side 1 [5]` | STOP: SDA rises while SCL is high. The bus stays free 6 ticks | 6 |
| 17 | `D001` | `push side 1` | Status to the host: ISR holds one acknowledge bit per byte, so 0 means all acknowledged | 1 |
| 18 | `1001` | `jmp start side 1` | The next transfer | 1 |

**How it runs.** Each bit is SCL low 6 ticks and high 4. The high time counts from when the engine **sees** SCL high: at `.div 6` the pin reaches the engine 2 ticks late, and then `wait` plus `[1]` add 2 more ticks. A target that stretches the clock just makes the `wait` longer. 10 ticks per bit, so `.div` alone picks the speed: `.div 6` (0.1 µs ticks) gives 1 MHz, `.div 15` 400 kHz, `.div 60` 100 kHz, each meeting the I2C specification's minimum low and high times.

**The Verilog it leans on:** open-drain side-set (10.26: level 0, drive only for `side 0`); side-set during a stall, so `wait 1, scl side 1` lets go and waits in one instruction (9.3); pattern 2 for the high time; `out ..., od` (10.9, 10.12); `in` copying the bit into `b` (10.21).

### 11.7 `i2c_read.asm`: I2C read, 39 slots

**For:** reading N bytes from a register of an I2C device. **Host sends:** (address << 1), the register, (address << 1) | 1, N. **Gets back:** the N bytes, then a status byte (0 = all acknowledged). If the target refuses, only the status, which is not 0.

The transfer is: START, address + write, register number, then a **repeated START** (a START without a STOP before it, so no other controller can take the bus), address + read, and then the target sends N bytes. The controller acknowledges each byte it wants more after, and leaves the last one unacknowledged, which tells the target to stop.

```
; I2C controller read from a register: START, address + write, register, repeated START,
; address + read, N bytes, STOP. Host sends: (address << 1), register, (address << 1) | 1, N (1-255).
; Host gets: the N bytes, then a status byte (0 = all acknowledged). If the target refuses, only the
; status (not 0), and the host drops the rest of that transfer. Speeds as i2c_write.asm.
.div 6
.side scl 0 od
.pin sda 1

start:  pull             side 1         ; address + write
        ld y, 3          side 1         ; 3 bytes to send; y counts down twice per byte (next)
        set sda, 0       side 1 [3]     ; START
        jmp wbits        side 0

wbyte:  pull             side 0
wbits:  ld x, 7          side 0
wbit:   out sda, msb, od side 0 [4]
        wait 1, scl      side 1 [1]
        jmp x--, wbit    side 0
        set sda, z       side 0 [4]     ; 9th clock
        wait 1, scl      side 1
        in sda, msb      side 1         ; b = 1: refused
        jmp b, stop      side 0
        jmp y--, next    side 0         ; after byte 3, y is 0: read

read:   pull y           side 0         ; N
        jmp y--, rbyte   side 0         ; N - 1
rbyte:  set sda, z       side 0
        ld x, 7          side 0 [3]
rbit:   wait 1, scl      side 1
        in sda, msb      side 1
        jmp x--, rbit    side 0 [5]
        push             side 0
        jmp y--, ack     side 0
        wait 1, scl      side 1 [3]     ; last byte: SDA let go = no more
        ld x, 0          side 0         ; SCL falls before SDA moves

stop:   set sda, 0       side 0 [4]
        wait 1, scl      side 1 [2]
        set sda, z       side 1 [5]     ; STOP
        push             side 1         ; status
        jmp start        side 1

ack:    set sda, 0       side 0 [3]
        wait 1, scl      side 1 [1]
        jmp rbyte        side 0

next:   jmp y--, wbyte   side 0         ; after the address: send the register
        set sda, z       side 0 [4]     ; after the register: repeated START
        wait 1, scl      side 1 [3]
        set sda, 0       side 1 [3]
        jmp wbyte        side 0
```

| Slot | Word | Instruction | What it does | Ticks |
| --- | --- | --- | --- | --- |
| 0 | `EA18` | (from `.side scl 0 od`) | `ctl 10`: side-set on, pin 0, open drain | 1 |
| 1 | `D000` | `start: pull side 1` | Address + write into OSR, before touching the bus, so no transfer starts without a byte | 1, plus the wait |
| 2 | `B083` | `ld y, 3 side 1` | 3 bytes to send; y is counted down twice per byte (see `next`) | 1 |
| 3 | `5301` | `set sda, 0 side 1 [3]` | START | 4 |
| 4 | `0006` | `jmp wbits side 0` | SCL low; skip the `pull`, the first byte is already in OSR | 1 |
| 5 | `C000` | `wbyte: pull side 0` | The next byte to send | 1, plus the wait |
| 6 | `A007` | `wbits: ld x, 7 side 0` | 8 bits | 1 |
| 7 | `6419` | `wbit: out sda, msb, od side 0 [4]` | A bit onto SDA, SCL low (as `i2c_write`) | 5 |
| 8 | `3108` | `wait 1, scl side 1 [1]` | SCL high (as `i2c_write`) | 2 after seen high |
| 9 | `0047` | `jmp x--, wbit side 0` | 8 passes | 1 |
| 10 | `4411` | `set sda, z side 0 [4]` | 9th clock: let SDA go | 5 |
| 11 | `3008` | `wait 1, scl side 1` | SCL high | 1 after seen high |
| 12 | `9009` | `in sda, msb side 1` | The acknowledge, into ISR and b | 1 |
| 13 | `00DA` | `jmp b, stop side 0` | Refused: stop | 1 |
| 14 | `00A2` | `jmp y--, next side 0` | After bytes 1 and 2: to `next`. After byte 3 y is 0: fall through to `read` | 1 |
| 15 | `C004` | `read: pull y side 0` | N from the host. SCL stays low meanwhile, which I2C allows | 1, plus the wait |
| 16 | `0091` | `jmp y--, rbyte side 0` | y = N − 1 (pattern 1) | 1 |
| 17 | `4011` | `rbyte: set sda, z side 0` | Let SDA go: the target drives it now | 1 |
| 18 | `A307` | `ld x, 7 side 0 [3]` | 8 bits; SCL low 6 ticks in all before the first bit | 4 |
| 19 | `3008` | `rbit: wait 1, scl side 1` | Let SCL go; wait until high | 1 after seen high |
| 20 | `9009` | `in sda, msb side 1` | Read SDA while SCL is high, into ISR | 1 |
| 21 | `0553` | `jmp x--, rbit side 0 [5]` | SCL low 6 ticks; the target puts out its next bit. 8 passes | 6 |
| 22 | `C001` | `push side 0` | The byte to the host | 1 |
| 23 | `009F` | `jmp y--, ack side 0` | More wanted: acknowledge it | 1 |
| 24 | `3308` | `wait 1, scl side 1 [3]` | The last byte: 9th clock with SDA let go = "no more" | 4 after seen high |
| 25 | `A000` | `ld x, 0 side 0` | A step that changes nothing that matters: SCL falls before SDA moves at `stop` | 1 |
| 26 | `4401` | `stop: set sda, 0 side 0 [4]` | SDA low while SCL is low | 5 |
| 27 | `3208` | `wait 1, scl side 1 [2]` | SCL high | 3 after seen high |
| 28 | `5511` | `set sda, z side 1 [5]` | STOP | 6 |
| 29 | `D001` | `push side 1` | Status: after a read ISR is 0 (the last `push` cleared it); after a refusal it holds the 1 | 1 |
| 30 | `1001` | `jmp start side 1` | The next transfer | 1 |
| 31 | `4301` | `ack: set sda, 0 side 0 [3]` | Acknowledge: pull SDA low = "send another" | 4 |
| 32 | `3108` | `wait 1, scl side 1 [1]` | The 9th clock | 2 after seen high |
| 33 | `0011` | `jmp rbyte side 0` | SCL low: the next byte | 1 |
| 34 | `0085` | `next: jmp y--, wbyte side 0` | After the address: send the register. After the register (y now 0): fall through | 1 |
| 35 | `4411` | `set sda, z side 0 [4]` | Repeated START: SDA high while SCL is low… | 5 |
| 36 | `3308` | `wait 1, scl side 1 [3]` | …SCL high for 6 ticks (setup time at least 4.7 µs at 100 kHz)… | 4 after seen high |
| 37 | `5301` | `set sda, 0 side 1 [3]` | …SDA falls while SCL is high: START again | 4 |
| 38 | `0005` | `jmp wbyte side 0` | Send address + read | 1 |

**How the one counter tells three bytes apart.** y starts at 3 and is counted down twice per sent byte, once at slot 14 and once at slot 34:

| After byte | Slot 14 (`jmp y--, next`) | Slot 34 (`jmp y--, wbyte`) | So |
| --- | --- | --- | --- |
| 1: address + write | y 3 → 2, to `next` | y 2 → 1, to `wbyte` | send the register |
| 2: register | y 1 → 0, to `next` | y is 0: falls through | repeated START, then address + read |
| 3: address + read | y is 0: falls through | (not reached) | read |

**The Verilog it leans on:** everything `i2c_write` does, plus `pull y` in the middle of a transfer, stalling with `side 0` so SCL is held low while the host thinks (10.23, 9.3); `ld` loading 7 bits (10.22); and `ld x, 0` as a one-tick step: with no `nop` instruction, any instruction that changes nothing useful serves. 51 slots in v0, 39 here.

### 11.8 `usb.asm`: USB low speed host, 53 slots

**For:** talking to a USB low-speed device (a keyboard or a mouse) as the host. **Host sends, per packet:** its kind, the packet type (PID) byte, then the fields:

| Kind | Packet | Then the host sends | Answer expected |
| --- | --- | --- | --- |
| 0 | handshake (ACK, NAK, STALL) | nothing | no |
| 1 | data (DATA0, DATA1) | byte count (0-8), the bytes | yes |
| 2 | token, no answer (OUT, SETUP) | device address, endpoint | no |
| 3 | token, answer expected (IN) | device address, endpoint | yes |

**Gets back, per answer:** the PID byte, any data bytes, the 2 CRC bytes (data packets only, already checked), then a status byte: 1 good, 0 bad CRC or no answer.

USB uses two wires, D+ and D-, always at opposite levels while a bit is sent. At low speed the idle state, called J, is D- high (the device's pull-up holds it there), and K is the opposite. Bits are sent as changes (NRZI): a 0 flips the line, a 1 keeps it, and after six 1s in a row a 0 is inserted so the line keeps changing. A packet is SYNC (00000001), a PID, the fields, a CRC, and an end of packet: both wires low (SE0) for 2 bits, then J. While idle, the host must send an end of packet at least every 1 ms (keep-alive), or the device goes to sleep after 3 ms.

```
; USB low speed (1.5 Mbit/s) host. Host sends, per packet: kind, PID, then the fields:
;   0 handshake          nothing more; no answer
;   1 data               byte count (0-8), the bytes; answered
;   2 token              address (0-127), endpoint (0-15); no answer
;   3 token (IN)         address, endpoint; answered
; Host gets, per answer: PID, data bytes and their 2 CRC bytes (checked here), then a status:
; 1 = good, 0 = CRC wrong or no answer within about 19 bits.
; .div 2: one bit = 20 ticks. While idle, an end of packet every 0.87 ms keeps the device awake.
.div 2
.pin dm 0                       ; D- ("pair" drives D+, pin 1, opposite)
.pin dp 1

idle:   code nrzi, 20           ; line at J, no 1s counted
        mov y, 2
outer:  mov x, 255
inner:  pull y, nowait          ; kind -> y
        jmp b, go
        jmp x--, inner   [31]
        jmp y--, outer
        eop dm                  ; keep-alive
        jmp idle

go:     mov osr, 0x80           ; SYNC
        out dm, lsb, pair, rep
        pull                    ; PID
        out dm, lsb, pair, rep
        jmp y--, notack
        jmp end                 ; kind 0
notack: jmp y--, token
        crc usb16               ; kind 1
        pull y                  ; byte count
dnext:  jmp y--, dbyte
        mov osr, crc            ; CRC-16 low byte
        out dm, lsb, pair, rep
        ld y, 1                 ; a data packet is answered
        jmp crc1
token:  crc usb5                ; kinds 2 and 3: y = 0 or 1
        pull                    ; address
        bits 7
        out dm, lsb, pair, crc, rep
        pull                    ; endpoint
        bits 4
        out dm, lsb, pair, crc, rep
crc1:   mov osr, crc            ; CRC-5, or CRC-16 high byte
        out dm, lsb, pair, rep
end:    eop dm
        jmp y--, listen
        jmp idle

dbyte:  pull
        out dm, lsb, pair, crc, rep
        jmp dnext

listen: code hunt, 20           ; skip the answer's SYNC
        ld y, 11                ; give up after 12 x 32 ticks
look:   wait change, dm, 32
        jmp b, sop
        jmp y--, look
status: push b
        jmp idle
sop:    in dm, lsb, rep         ; PID -> host
        crc usb16
data:   in dm, lsb, crc         ; every 8 bits -> host; b = 1 at end of packet
        jmp b, check
        jmp data
check:  wait 1, dm      [31]    ; the device's end of packet...
        crcok
        jmp status      [31]    ; ...and 2 bits of quiet before sending again
```

| Slot | Word | Instruction | What it does | Ticks |
| --- | --- | --- | --- | --- |
| 0 | `E6A5` | `idle: code nrzi, 20` | NRZI, a bit every 20 ticks, line level J, no 1s counted. Every path back to idle passes here, so each packet starts clean | 1 |
| 1 | `E202` | `mov y, 2` | Keep-alive timer, outer loop: 3 passes | 1 |
| 2 | `E1FF` | `outer: mov x, 255` | Inner loop: 256 passes | 1 |
| 3 | `C00C` | `inner: pull y, nowait` | A packet from the host? Its kind goes into y and b = 1. None: b = 0, no stall | 1 |
| 4 | `00C9` | `jmp b, go` | A packet: send it | 1 |
| 5 | `1F43` | `jmp x--, inner [31]` | One inner pass is 1 + 1 + 32 = 34 ticks | 32 |
| 6 | `0082` | `jmp y--, outer` | 3 × 256 × 34 = 26,112 ticks = 0.87 ms | 1 |
| 7 | `E800` | `eop dm` | Nothing to send for 0.87 ms: an end of packet keeps the device awake | about 3 bits |
| 8 | `0000` | `jmp idle` | Start the timer again | 1 |
| 9 | `E080` | `go: mov osr, 0x80` | SYNC: 0x80 sent lowest bit first is 00000001 | 1 |
| 10 | `60A0` | `out dm, lsb, pair, rep` | 8 bits, NRZI, on D- with D+ opposite, one per 20 ticks | 8 bits |
| 11 | `C000` | `pull` | The PID byte | 1 |
| 12 | `60A0` | `out dm, lsb, pair, rep` | Send it | 8 bits |
| 13 | `008F` | `jmp y--, notack` | Kind is not 0: y − 1, to `notack`. Kind 0 (handshake) falls through | 1 |
| 14 | `0020` | `jmp end` | Handshake: nothing more to send | 1 |
| 15 | `0097` | `notack: jmp y--, token` | Kind 2 or 3: y − 1 (now 0 or 1), to `token`. Kind 1 (data) falls through | 1 |
| 16 | `E302` | `crc usb16` | Start CRC-16: it covers the data, not the PID | 1 |
| 17 | `C004` | `pull y` | The byte count, 0 to 8 | 1 |
| 18 | `00A3` | `dnext: jmp y--, dbyte` | A byte left: y − 1, send it (slot 35). None: fall through to the CRC | 1 |
| 19 | `E500` | `mov osr, crc` | The CRC-16 low byte, inverted | 1 |
| 20 | `60A0` | `out dm, lsb, pair, rep` | Send it, without the `crc` flag | 8 bits |
| 21 | `A081` | `ld y, 1` | A data packet is always answered: y = 1 makes `end` listen | 1 |
| 22 | `001E` | `jmp crc1` | The high byte goes out through the same two lines as CRC-5 | 1 |
| 23 | `E301` | `token: crc usb5` | Start CRC-5 | 1 |
| 24 | `C000` | `pull` | The device address | 1 |
| 25 | `E707` | `bits 7` | Send only 7 bits of it | 1 |
| 26 | `60E0` | `out dm, lsb, pair, crc, rep` | 7 address bits, also into the CRC | 7 bits |
| 27 | `C000` | `pull` | The endpoint | 1 |
| 28 | `E704` | `bits 4` | 4 bits | 1 |
| 29 | `60E0` | `out dm, lsb, pair, crc, rep` | 4 endpoint bits, into the CRC | 4 bits |
| 30 | `E500` | `crc1: mov osr, crc` | The last CRC part: CRC-5 (5 bits) or CRC-16's high byte (8 bits); `crem` decides | 1 |
| 31 | `60A0` | `out dm, lsb, pair, rep` | Send it | 5 or 8 bits |
| 32 | `E800` | `end: eop dm` | End of packet: an owed stuffed 0, SE0 for 2 bits, J for 1 bit, let go | about 3 bits |
| 33 | `00A6` | `jmp y--, listen` | y = 1: an answer is expected | 1 |
| 34 | `0000` | `jmp idle` | No answer: back to idle | 1 |
| 35 | `C000` | `dbyte: pull` | The next data byte | 1 |
| 36 | `60E0` | `out dm, lsb, pair, crc, rep` | Send it, into the CRC | 8 bits |
| 37 | `0012` | `jmp dnext` | Back to the test at the top | 1 |
| 38 | `E6A7` | `listen: code hunt, 20` | Receive: skip the next SYNC, then decode NRZI | 1 |
| 39 | `A08B` | `ld y, 11` | 12 tries | 1 |
| 40 | `3F30` | `look: wait change, dm, 32` | Wait up to 32 ticks for D- to leave J (the answer's SYNC begins). b = 1 if it did; the next sample is set half a bit later | up to 32 |
| 41 | `00ED` | `jmp b, sop` | The answer started | 1 |
| 42 | `00A8` | `jmp y--, look` | Try again: 12 × 32 ticks is about 19 bits | 1 |
| 43 | `E900` | `status: push b` | The status byte: b (1 good, 0 bad or no answer) | 1 |
| 44 | `0000` | `jmp idle` | Back to idle | 1 |
| 45 | `8020` | `sop: in dm, lsb, rep` | SYNC skipped bit by bit until its final 1, then 8 bits: the PID, which goes straight to the host | SYNC + 8 bits |
| 46 | `E302` | `crc usb16` | The CRC covers what follows the PID | 1 |
| 47 | `8010` | `data: in dm, lsb, crc` | One bit: decoded, an inserted 0 dropped, into the CRC; every 8 bits go to the host; b = 1 at SE0 | 1 bit |
| 48 | `00F2` | `jmp b, check` | End of packet | 1 |
| 49 | `002F` | `jmp data` | The next bit | 1 |
| 50 | `3F08` | `check: wait 1, dm [31]` | Wait for D- high again (the device's end of packet finishing), then 31 ticks | 32 + the wait |
| 51 | `E400` | `crcok` | b = 1 if the CRC is right, or if nothing came after the PID (a handshake) | 1 |
| 52 | `1F2B` | `jmp status [31]` | 32 more ticks of quiet: at least 2 bits before the next packet. Then the status | 32 |

**How it runs.** At `.div 2` a tick is 1/30 µs, so 20 ticks per bit is 1.5 Mbit/s, exactly low speed. Every `out` and `in` waits for the bit clock, so the `pull`, `jmp` and `mov` instructions between bytes happen inside the 20 ticks of a bit and the line never notices them.

**How the kind is decoded, with no compare instruction.** The kind is in y. `jmp y--, notack` falls through only for kind 0. At `notack` y is kind − 1, so `jmp y--, token` falls through only for kind 1. At `token` y is kind − 2: 0 for OUT and SETUP, 1 for IN. That same number later says whether to listen (`jmp y--, listen`). Two jumps decode four kinds, and the answer flag comes free.

**The Verilog it leans on:**

- **NRZI and stuffing in `out`** (10.9, 10.20): `lvl ~^ ob` turns bits into changes; after six 1s, `stuff` sends a 0 instead, leaves `osr` alone, and `hold` keeps `pc` so the real bit goes next. The program never sees stuffing.
- **`pair`** (10.12): D+ gets the opposite of D- in the same tick (`vb = ~oval`). Two separate `set`s would leave a tick with both wires equal, which USB reads as part of an end of packet.
- **The bit clock** (10.6, 10.20): every `out` and `in` waits for `pt` = 0 and reloads it with `bpm1`.
- **The CRC unit** (10.13, 10.24, 10.25): `crc usb16`/`usb5` start it after SYNC and PID; `mov osr, crc` hands out the inverted bytes, and `crem` says how many. The CRC bytes are sent **without** the `crc` flag: fed back in, they would change the high byte before it is sent. The tests caught exactly that.
- **`bits n`** (10.24) for the 7-bit address and the 4-bit endpoint.
- **`pull y, nowait`** (10.23): no stall, so the keep-alive timer keeps counting while the host is quiet.
- **`eop`** (10.24): one instruction that stalls through its steps, each timed by the bit clock.
- **`wait change, dm, 32`** (10.8, 10.19): a time limit and a re-centre on success.
- **NRZI receive in `in`** (10.10, 10.21): changes decoded, SYNC skipped in mode 3, inserted 0s dropped, whole bytes pushed (10.14), and `b` = 1 at SE0.
- **Re-centring on edges** (10.17, line 114): with it, a device clock 1.5% off still decodes, because NRZI guarantees a change at least every 7 bits.
- **`crcok`** (10.13): data plus a correct CRC always leaves the same constant, so the receiver never has to know where the data ends.

### 11.9 `eth_tx.asm`: Ethernet 10BASE-T send, 42 slots

**For:** sending Ethernet frames on a twisted pair through a few resistors, with no Ethernet chip. **Host sends:** the frame length (low byte, high byte), then the frame from the destination address to the end of the data, padded to 60 bytes. **Gets back:** nothing. The chip adds the preamble, the CRC-32, the end of frame and the link pulses.

10BASE-T sends 10 Mbit/s on one pair, TD+ and TD-, always at opposite levels while sending. Every bit has a change in its middle (Manchester code): a 1 is low then high, a 0 high then low, each half 50 ns. A frame is 7 bytes of 0x55 (the preamble), 0xD5 (the start of frame), the frame itself, and a CRC-32. After it the line goes high for about 3 bit times, then 0 V. While idle, a 100 ns link pulse every 16 ms ± 8 ms tells the other end a cable is there.

```
; Ethernet 10BASE-T send. Host sends: frame length, low byte then high byte (60-1514), then the
; frame (destination to the end of the data). The chip adds preamble, Manchester code, CRC-32,
; the end of frame and link pulses. .div 1: one bit = 6 ticks = 100 ns, 10 Mbit/s.
.div 1
.pin tdp 0                      ; TD+ ("pair" drives TD-, pin 1, opposite)
.pin tdm 1

rest:   set tdp, 0, both        ; idle: 0 V
idle:   mov y, 110              ; link pulse every 111 x 256 x 34 ticks = 16.1 ms
outer:  mov x, 255
inner:  pull x, nowait          ; length low byte -> x
        jmp b, frame
        jmp x--, inner   [31]
        jmp y--, outer
        set tdp, 1       [4]    ; link pulse: 5 + jmp = 6 ticks, 100 ns
        jmp rest

frame:  pull y                  ; length high byte now, so the host can queue byte 1
        crc eth
        code manchester, 6
        mov osr, 0x55           ; preamble: 7 x 0x55, unrolled (x and y hold the length)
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
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0xD5           ; start of frame
        out tdp, lsb, pair, rep
next:   jmp x--, byte           ; x bytes, then 256 per y
        jmp y--, more
        ld y, 3                 ; CRC-32, 4 bytes
crcb:   mov osr, crc
        out tdp, lsb, pair, rep
        jmp y--, crcb
        mov osr, 0xFF           ; start of idle: TD+ high
        code none, 6
        out tdp, lsb, pair [16] ; 17 + jmp = 18 ticks, 300 ns
        jmp rest
more:   mov x, 255
byte:   pull                    ; at most 5 instructions between bits
        out tdp, lsb, pair, crc, rep
        jmp next
```

| Slot | Word | Instruction | What it does | Ticks |
| --- | --- | --- | --- | --- |
| 0 | `4020` | `rest: set tdp, 0, both` | TD+ and TD- low in the same tick: 0 V, the idle line | 1 |
| 1 | `E26E` | `idle: mov y, 110` | Link-pulse timer, outer loop: 111 passes | 1 |
| 2 | `E1FF` | `outer: mov x, 255` | Inner loop: 256 passes | 1 |
| 3 | `C00A` | `inner: pull x, nowait` | A frame? Its length low byte goes into x, b = 1. None: b = 0 | 1 |
| 4 | `00C9` | `jmp b, frame` | Send the frame | 1 |
| 5 | `1F43` | `jmp x--, inner [31]` | One inner pass is 34 ticks | 32 |
| 6 | `0082` | `jmp y--, outer` | 111 × 256 × 34 ticks = 16.1 ms | 1 |
| 7 | `4408` | `set tdp, 1 [4]` | Link pulse: TD+ high | 5 |
| 8 | `0000` | `jmp rest` | TD+ still high for this tick (5 + 1 = 6 ticks = 100 ns), then `rest` brings it low | 1 |
| 9 | `C004` | `frame: pull y` | The length high byte, taken now so the host can load the first frame byte during the preamble (the host link holds one byte) | 1, plus the wait |
| 10 | `E303` | `crc eth` | Start CRC-32 | 1 |
| 11 | `E636` | `code manchester, 6` | Manchester, a bit every 6 ticks, the middle change 3 ticks in | 1 |
| 12-25 | `E055`, `60A0` | `mov osr, 0x55` and `out tdp, lsb, pair, rep`, 7 times | Preamble: 56 bits of 1010…, written out because x and y hold the length and no counter is left | 7 × 8 bits |
| 26 | `E0D5` | `mov osr, 0xD5` | Start of frame: 10101011, lowest first | 1 |
| 27 | `60A0` | `out tdp, lsb, pair, rep` | Send it | 8 bits |
| 28 | `0067` | `next: jmp x--, byte` | A byte left in this count: x − 1, send it (slot 39) | 1 |
| 29 | `00A6` | `jmp y--, more` | x ran out: 256 more if y is not 0 | 1 |
| 30 | `A083` | `ld y, 3` | The frame is out: CRC-32 next, 4 bytes | 1 |
| 31 | `E500` | `crcb: mov osr, crc` | The next CRC byte, inverted, lowest first | 1 |
| 32 | `60A0` | `out tdp, lsb, pair, rep` | Send it (no `crc` flag) | 8 bits |
| 33 | `009F` | `jmp y--, crcb` | 4 bytes | 1 |
| 34 | `E0FF` | `mov osr, 0xFF` | End of frame: TD+ high… | 1 |
| 35 | `E634` | `code none, 6` | …as a plain bit, but still on the bit clock, so it starts exactly when the last CRC bit ends | 1 |
| 36 | `7020` | `out tdp, lsb, pair [16]` | TD+ high, TD- low | 17 |
| 37 | `0000` | `jmp rest` | Still high for this tick: 17 + 1 = 18 ticks = 300 ns, then `rest` brings both low | 1 |
| 38 | `E1FF` | `more: mov x, 255` | The next 256 bytes (this one and 255 more) | 1 |
| 39 | `C000` | `byte: pull` | The next frame byte | 1 |
| 40 | `60E0` | `out tdp, lsb, pair, crc, rep` | 8 bits, Manchester, into the CRC | 8 bits |
| 41 | `001C` | `jmp next` | Back to the count test | 1 |

**How it runs.** At `.div 1` a bit is 6 ticks = 100 ns: 10 Mbit/s. The length is a 16-bit number split over x (low byte) and y (high byte): x counts bytes from the top test at `next`, and each time x runs out, y lends 256 more through `more`. Between two bits there are 5 spare ticks, because each `out` waits for the bit clock and then takes 1 tick. Between bytes, `jmp next`, `jmp x--` and `pull` use 3 of them; at a 256-byte boundary `jmp y--` and `mov x` join them, using all 5. No instruction can be added there.

**The Verilog it leans on:**

- **The Manchester middle change needs no instruction** (10.16): `out` sends the opposite of the bit and sets `mpend`; half a bit later, before any instruction runs, the engine flips the pins, even while the next instruction stalls or holds a delay.
- **The bit clock** (10.6, 10.20) makes the byte loop free, and `code none, 6` keeps it running into the end of the frame.
- **CRC-32 in the same unit as USB** (10.24): `crc eth` loads the start value and 4 bytes to send. The chip test checks the result against Python's own `zlib.crc32`.
- **`set ..., both` and `pair`** (10.12): both wires change in the same tick, so idle is a clean 0 V and TD- is always the exact opposite of TD+ while sending. One `rest` ends both the frame and a link pulse; the `jmp rest` before it holds the line for a tick, so both delays are one shorter.
- **`pull x, nowait`** (10.23): the link-pulse timer keeps running, and the length's low byte lands straight in x.
- **The host link is the limit, not the engine.** At `.div 1` a `pull` must find a byte every 48 clocks; the temporary loader needs about 185. The chip test runs this program at `.div 8`. A real host link (D-02) must keep up.

### 11.10 Which program uses which v1 choice

| v1 choice | Its Verilog | UART tx | UART rx | SPI | I2C write | I2C read | USB | Ethernet |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `rep` | `hold` keeps `pc` (10.11) | yes | yes | | | | yes | yes |
| side-set | the last pin write, every tick (10.26) | | | yes | yes (open drain) | yes (open drain) | | |
| `pull x/y` | `case (a[2:1])` in op 6 (10.23) | | | yes | yes | yes | yes | yes |
| `nowait` | `b <= tx_valid`, no stall (10.23) | | | | | | yes | yes |
| timed / `change` wait | `wc`, `wok` (10.8) | | | | | | yes | |
| `pair` / `both` | pin B, `wb` (10.12) | | | | | | yes | yes |
| CRC unit | `crc`, `poly`, `crcok` (10.13) | | | | | | CRC-5, CRC-16 | CRC-32 |
| NRZI / hunt | `ones`, `lvl`, `mode` 3 (10.9, 10.10) | | | | | | yes | |
| Manchester | `mpend`, flipped at half a bit (10.16) | | | | | | | yes |
| bit clock | `pt`, `bp`, `gate` (10.6) | | | | | | yes | yes |
| `eop`, `push b`, `bits` | `ctl` 8, 9, 7 (10.24) | | | | | | yes | |

Every column has at least one v1 choice in it, and every v1 choice is used by a program the tests run on the Verilog. A feature no program uses would be area spent for nothing.

---

## Part 12. How we know it works

| Test | What it proves |
| --- | --- |
| Programs (`test/engine/programs.test.js`) | Every byte value goes through every v0 program, judged by separate models of the other device (42,662 checks). Needs only `node` |
| v1 programs (`test/engine/v1.test.js`) | The same for `firmware/v1/`, with the chip's pin delay: USB packets, CRCs and keep-alive timing, Ethernet frames and link-pulse timing (5,234 checks) |
| Lockstep (`test/engine/lockstep.js`) | The Verilog and the software model run the same program with the same pin inputs, and every register is compared after every tick. 400 random programs by default, 5,000 checked. On the v1 engine it also compares the v1 registers, and the random programs use all eight instructions, with defined encodings only (5,000 checked: 3.5 million ticks) |
| Broken copies | 32 copies of the reference Verilog, each with one bug. All caught, so the tests can fail. `test/engine/v1_broken.js` does the same with 35 broken copies of the v1 engine; all caught |
| Control (`test/testbenches/tb_control.v`) | Reset, stop and start, loading, the divider from 0 to 65,535 |
| Pin cleaning (`test/testbenches/tb_pinsync.v`) | Every pin arrives exactly 2 clocks late |
| Lint (`verilator -Wall`) | No warnings |
| Chip test (`test/cocotb_test.py`) | The whole chip through its pins and loader: 4 tests, including an Ethernet frame whose CRC-32 must equal Python's own, and SPI at 15 MHz. Also run on the chip build's gate netlist (gate-level test) |

One command runs the engine tests: `bash test/engine/run.sh`, and `ENGINE_V=src/te16_core.v` points it at our engine. The chip test is `make` in `test/`.

## Part 13. What is done and what is not

| Done | Not yet |
| --- | --- |
| Instruction set v0 written down (`docs/isa.md`) | v1 agreed with Rohan (D-06) |
| Our engine (`src/`), tick-for-tick equal to the reference | Host link: how the host loads programs and moves bytes fast enough (D-02, Y-08) |
| Engine connected to the chip pins with a temporary loader (Y-04) | Byte queues between host and engine (Y-07) |
| Pin cleaning, tested | Ethernet receive |
| Chip builds on IHP at 8x4 and 60 MHz: v0 and v1 both pass every check | Anything on real hardware |
| Instruction set v1 with USB and Ethernet send, in the model, the Verilog and the chip build | The twist (D-01) |
| v1 engine and programs cut to the minimum (branch `rtl-redone`) | |

---

## Glossary

| Word | Meaning |
| --- | --- |
| Assembler | Program that turns lines like `set tx, 0 [13]` into 16-bit numbers. Ours is `tools/engine.js` |
| Bit clock | v1: a counter that makes `in` and `out` happen exactly every P ticks (`code ..., P`) |
| Bit stuffing | USB: after six 1s the sender adds a 0 so the line keeps changing; the receiver drops it |
| Cell | One basic gate or flip-flop after synthesis |
| CMOS | The kind of transistor circuit chips are made of. A NAND gate is 4 transistors |
| Combinational | Logic with no memory: the output follows the inputs within the same clock |
| CRC | Cyclic redundancy check: a checksum built from shifts and exclusive-ors, one bit at a time. v1 has a unit for USB's two and Ethernet's one |
| `ctl` | v1's op 7: a sub-operation in bits 11-8 and an operand in bits 7-0 |
| Delay field | Bits 12-8 of an instruction: extra ticks to hold after it runs |
| Divider | Counter that turns 60 MHz clocks into slower ticks |
| Flip-flop | Stores one bit; changes only on a clock edge |
| Host | Whatever feeds the engine bytes and programs (later: a microcontroller on the board) |
| I2C | Two-wire bus; wires are only ever pulled low, and resistors pull them high |
| `isr` / `osr` | Receive / send shift registers, one byte each |
| Line coder | v1: hardware that turns bits into line changes and back (NRZI, Manchester) |
| Link pulse | Ethernet: a 100 ns pulse every 16 ms ± 8 ms while idle, so the far end knows a cable is there |
| Lint | A tool that reads code and warns about likely mistakes without running it |
| Lockstep | Running two versions side by side and comparing them every step |
| Manchester code | Ethernet's line code: every bit has a change in its middle; a 1 is low then high |
| Metastability | A flip-flop caught exactly at a change, undecided for a moment |
| Multiplexer | A switch that picks one of several inputs. A 2-input one is 1 cell |
| NRZI | USB's line code: a 0 changes the line, a 1 leaves it |
| Open drain (`od`) | Output that can pull low or let go, never drive high |
| Opcode (op) | Bits 15-13: which instruction |
| Program counter (pc) | Address of the next instruction |
| RTL | Register-transfer level: Verilog that describes registers and the logic between them |
| SE0 | USB: both data wires low at once. Two bits of it end a packet |
| Side-set | v1: every instruction also sets one chosen pin (usually a clock) in the same tick |
| SPI | Clocked bus with separate data in and data out wires |
| Stall | An instruction that repeats every tick until its condition holds |
| Synthesis | Turning Verilog into gates and flip-flops (we use yosys) |
| Tick | One step of the engine: every `div` clocks |
| UART | Serial line with no clock; both sides agree on the speed in advance |
