# The engine, explained from the ground up

**To build the engine yourself**, start with [Part 10](#part-10-build-the-current-engine). It takes you from an empty module through memory, timing, instruction execution, pin drives and the chip loader. [Part 11](#part-11-follow-the-active-spi-to-uart-translator) gives you a program to trace by hand. [Part 12](#part-12-build-and-test-your-implementation) lets you compile your implementation and compare it with the software model. Part 13 covers the FPGA and chip builds.

**For the design background**, Parts 1–7 teach the original seven-instruction engine (v0). Part 8 records the November v1 changes and measurements. Part 9 explains the Verilog and assembly notation. Historical paths such as `firmware/v1/spi.asm` refer to the earlier single-protocol programs. Read one with `git show 26792ed:firmware/v1/spi.asm`. The older line-by-line lessons for those programs are available with `git show 9caf773:ref-only-learning/engine-explained.md` (Part 11 there).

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

v1 first also sent USB and Ethernet, with hardware for the chores a short program cannot do (a checksum over every bit, line coding, exact bit timing). Those blocks served only those two protocols and were cut on 2026-11-28 (Part 8).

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
loading ->| (inside src/polyglot_core.v)                    |
          |        | word at address pc                |
          |        v                                   |
          | decode --> do one thing per tick           |
          |            registers: pc, dly, x, y,       |
          |            osr (send), isr (receive), b    |
          | v1 only:   side-set pin, bit counters      |
          |            for whole-byte shifts           |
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

v1 adds one more way to wait:

- `wait 1, pin, N` gives up after N ticks and sets `b` to say whether the level came. A stuck line no longer hangs the program.

### 2.4 Turning a protocol speed into numbers

You pick `div` and the number of ticks per bit so that `div × ticks per bit = clocks per bit`.

| Protocol                      | Clocks per bit                | Our choice                                      | Exact?                                            |
| ----------------------------- | ----------------------------- | ----------------------------------------------- | ------------------------------------------------- |
| UART 115,200 (v0)             | 60,000,000 / 115,200 = 520.83 | div 37 × 14 ticks = 518                         | 115,830 baud, 0.55% fast. UART tolerates about 2% |
| I2C 100 kHz                   | 600 (one full clock period)   | div 60 (1 µs ticks), 5 ticks low + 5 high       | exact                                             |
| SPI (v0)                      | free choice                   | div 2 (33 ns ticks), 8 ticks per bit = 3.75 MHz | exact                                             |
| UART 3,000,000 (v1)           | 20                            | div 1 × 20 ticks                                | exact                                             |
| SPI (v1, side-set)            | free choice                   | div 1 × 4 ticks = 15 MHz                        | exact                                             |

60 MHz also divided evenly into USB's and Ethernet's bit times, while they were in v1; 50 MHz would not have fit Ethernet (5 clocks per bit, no whole half bit).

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

---

## Part 5. The hardware, wire by wire

Files: `src/polyglot_core.v` (the engine, with its program memory) and `src/pin_sync.v` (pin cleaning). This part describes v0 and quotes the original reference engine (retired on 2026-11-28; the git history has it). `src/polyglot_core.v` is the v1 engine, built the same way, and Part 8.6 lists what it adds.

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

In the original reference engine this is:

- **Fetch**: `wire [15:0] w = mem[pc];`. The memory answers within the same clock.
- **Decode**: `op = w[15:13]`, `d = w[12:8]`, `a = w[7:0]`, `pin = a[2:0]` and so on. These are only names for wires; they cost no gates.
- **Stall**: one wire, `stall = (op == 3'd1 && inbit != a[3]) || (op == 3'd6 && !a[0] && !tx_valid) || (op == 3'd7)`.
- **Execute**: one `always @(posedge clk)` block with one `case` branch per instruction, in the same order as the table in 3.2.

Our v1 engine, `src/polyglot_core.v`, has the same shape: wires that decide what this tick does (`stall`, `hold`, the pin values), then one clocked block with one `case` branch per instruction.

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

Program memory is `reg [15:0] mem [0:63]` inside `src/polyglot_core.v`: 64 words × 16 bits built from flip-flops.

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

The first v1 Verilog had more engine logic than memory (2,594 cells); written to the minimum it has 1,435, against 588 for v0. The real chip build tells a milder story, because memory flip-flops are big cells and logic gates are small: v1 is **11% more area** than v0 (156,706 µm² against 140,741 µm², 13.0% of the 8x4 tiles). Command for v1: `yosys -p "read_verilog src/polyglot_core.v; synth -flatten -top polyglot_core; stat"`.

To draw the engine at block level, with the memory as one box: `yosys -p "read_verilog src/polyglot_core.v; proc; opt; show polyglot_core"`. The memory shows as its read and write cells. The v1 picture is large; zoom in.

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

For a rebuild, fill in the grid from the current decoder. Bit 12 supplies the side-set value when side-set is enabled.

```
        15 14 13 12 11 10  9  8  7  6  5  4  3  2  1  0
out    [   op   |    delay     | R| -| P| o| m|  pin   ]
in     [   op   |    delay     | -| -| R| I| m|  pin   ]
wait   [   op   |  delay/N-1   | -| -| -| N| l|  pin   ]
set    [   op   |    delay     | -| -| B| mode|  pin   ]
pull   [   op   |    delay     | -| -| -| -| -| x/y | p]
ctl    [   op   | S|   subop   |     operand 0-255     ]
```

`R` repeats a shift, `I` inverts the sampled bit, `P` writes a complementary pin pair, `N` selects a timed wait, `B` writes both pins and `S` supplies the side-set value. In `pull`, the two bits marked `x/y` select OSR, X or Y. Part 10.3 lists the defined control sub-operations.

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

## Part 8. Instruction set v1: what it adds

The full specification is `docs/isa.md` section 11. v1 was first built so the chip could also send USB and Ethernet with the host doing no protocol work. On 2026-11-28 the parts only those two programs used (the CRC unit, the line coder, the bit clock, `eop`, `wait change`, `pull ..., nowait`) were cut, with the two programs (`docs/results.md`). This part describes the November version after that cut; commit `a366702` has the rest.

### 8.1 The rule that shaped it

**Rule:** v1 may only use bits that v0 leaves at 0, plus op 7. So every v0 program stays valid. This is why the new features are flags in spare bits (`rep`, `pair`) and sub-operations of one new instruction (`ctl`), rather than a new word layout.

### 8.2 What was added, and why

| Added                                     | What it does                                                         | The problem it solves                                                                     |
| ----------------------------------------- | -------------------------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| Side-set (`.side`, `side 0/1`)            | Every instruction also sets one pin, in the same tick                | SPI and I2C spent whole instructions on clock edges                                       |
| `out ..., pair` / `set ..., both`         | Drive a pin and the next one together (opposite levels, or the same) | A differential pair (RS-485) must switch in the same tick, or the far end sees a glitch   |
| `out ..., rep` / `in ..., rep`            | One instruction moves a whole byte                                   | 64 slots: UART send drops from 8 instructions to 6                                        |
| `pull x`, `pull y`, `mov x, n`            | Load a counter from the host or with 0-255                           | Byte counts written into the program                                                      |
| `wait ..., N`                             | Give up after N ticks; `b` says whether the level came               | A stuck line hung the program                                                             |
| `push b`, `bits n`                        | A status byte, a short final byte                                    | Results and odd-length frames without the host                                            |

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

### 8.6 What v1 added to the hardware

The v0 registers (5.1), plus:

| Register | Bits | For |
| --- | --- | --- |
| `wc` | 5 | ticks a timed `wait` has waited |
| `sen`, `sod`, `spin` | 1 + 1 + 3 | side-set: on, open drain, which pin |
| `icnt`, `ocnt` | 3 + 4 | bits received, bits left to send |

At that revision, 17 more flip-flops: 93 in the v1 engine against 76 in v0 (yosys also keeps a 6-bit copy of `pc`, 5.6). Before the USB and Ethernet cut there were 156. In the Verilog, wires before one clocked block decide what each tick does. The result equals `tools/engine.js` after every tick, which the tests check register by register.

### 8.7 The programs

| Program         | Slots (v0 in brackets) | Speed (v0 in brackets)                                         | The host sends                         |
| --------------- | ---------------------- | -------------------------------------------------------------- | -------------------------------------- |
| `uart_tx.asm`   | 6 (8)                  | 3,000,000 baud at `.div 1` (115,200)                           | bytes                                  |
| `uart_rx.asm`   | 5 (7)                  | 3,000,000 baud; works with a sender clock -4.75% to +5.25% off | nothing                                |
| `spi.asm`       | 15 (13)                | 15 MHz (3.75 MHz)                                              | byte count, bytes                      |
| `i2c_write.asm` | 19 (28)                | 1 MHz, 400 kHz or 100 kHz by `.div` (100 kHz)                  | byte count, address, data              |
| `i2c_read.asm`  | 39 (51)                | the same                                                       | address, register, address, byte count |

These are historical programs at commit `26792ed`. Part 11 walks through the translator in the current firmware directory.

### 8.8 What v1 does not do yet

- **The host link is the temporary loader:** one byte each way, about 185 clocks per byte (D-02).
- **USB and Ethernet** were built, then cut on 2026-11-28 (`docs/results.md`); commit `a366702` has them.
- Later verification programs include WS2812 and 1-Wire examples in `verification/protocols/`.

## Part 9. Syntax reminder

Read this alongside the RTL and the worked translator. The SPI and I2C side-set examples in 9.3 use the archived programs from Part 8.

### 9.1 Verilog

**Comments and file settings**

- `// text` is a comment, to the end of the line.
- `` `default_nettype none `` (line 2) makes a name that was never declared an error. Without it, a typo quietly becomes a new 1-bit wire. `` `default_nettype wire `` puts the normal rule back for the files read after this one.

**A module and its ports**

- `module polyglot_core ( ... ); ... endmodule` is one block of hardware with a name. The list in brackets is its ports: the wires that cross its edge.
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
- A number with no width, like `0`, is 32 bits. Assigned to something wider, it is filled out with 0s.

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
- `x <= value;` (a nonblocking assignment) works out every right-hand side in the block from the values as they were **before** the edge, and then all registers change together. So in `b <= par;` the bit comes from the old parity, and the order of two lines that set different registers does not matter.
- If one register is assigned twice at the same edge, the **last** assignment that runs wins. The engine uses this on purpose: the side-set write follows the ordinary pin write and takes priority on a shared pin.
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
- `wait 0|1, pin`. With a time limit: `wait 1, scl, N` gives up after N ticks (1 to 32, or 1 to 16 with `.side`). A wait with a limit takes no `[n]`: the limit is stored in the delay field.
- `set pin, 0|1|z`, and `set pin, 0|1|z, both` for the pin and the next one together.
- `out pin, lsb|msb`, then any of: `od` or `pair` (not both), `rep`.
- `in pin, lsb|msb`, optionally with `inv` and/or `rep`.
- `ld x|y, 0-127`.
- `pull`, `pull x`, `pull y`. `push`, and `push b`.
- `mov osr|x|y, 0-255`.
- `bits n` (0 to 8).
- Register copies use `mov dst, src`. Other control forms include `out b, lsb|msb`, `mov b, par`, `cmp isr, y`, `call label` and `ret`. Part 10 gives the encodings.
- These control forms, immediate moves, `push b` and `bits` all use `ctl` (opcode 7). They take no `[n]`, because their delay bits hold the sub-operation, and they take 1 tick.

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

## Part 10. Build the current engine

Start with a blank Verilog file and the port list in [polyglot_core.v](../src/polyglot_core.v). Use the module name `polyglot_core` so the existing testbenches can instantiate it. Work through the following pieces in order. Part 12 shows how to run your own file through the same checks as the repository copy.

### 10.1 Store a program and execute one word

The host supplies `prog_addr[5:0]`, `prog_data[15:0]` and `prog_we`. On each rising edge with `prog_we` high, write one word to `mem[prog_addr]`. Put this write in its own clocked block so loading works with the engine stopped. Reset preserves the program. Read `mem[pc]` continuously so its bits can determine the result at the next edge. Registering that read would add a clock between choosing an address and using its word.

Make the following registers. Widths are in bits. All register updates below use the values from before the rising edge.

| Register | Width | What to remember between edges |
| --- | ---: | --- |
| `mem` | 64 × 16 | Loaded instruction words |
| `divcnt` | 16 | Clocks remaining in the divider |
| `pc`, `rpc` | 6 each | Current instruction address and the single saved return address |
| `dly`, `wc` | 5 each | Extra ticks still to spend and unsuccessful timed-wait attempts |
| `x`, `y` | 8 each | Counters, also usable as byte registers |
| `osr`, `isr` | 8 each | Outgoing and incoming shift registers |
| `ocnt`, `icnt` | 4, 3 | Bits left to send (including 8) and bits received modulo 8 |
| `b`, `par` | 1 each | Branch flag and running XOR of bits shifted |
| `sen`, `sod`, `spin` | 1, 1, 3 | Enable, open-drain mode and pin for side-set |
| `pin_out`, `pin_oe` | 8 each | Output value and drive enable for each pin |

Start with `run=0`. On each stopped clock load `divcnt=div`. While running, assert `tick` when `divcnt` is 0 or 1. Reload on a tick and decrement on other clocks. With `div=3` the count just before consecutive running edges is 3, 2, 1, 3. Only the third edge executes a tick. Both 0 and 1 give one tick per clock.

In the main clocked block, synchronous active-low reset takes priority over a tick. Clear all execution registers and both pin registers except `sod` and `spin`. Their values are unused until side-set is configured because reset clears `sen`. The divider follows its own rule above. When stopped, the engine keeps its address, delays and pin drives. Starting resumes execution. Reset gets you back to slot 0.

**First checkpoint.** Load `4008 4200 0002` into slots 0–2. At divider 1 the first tick drives pin 0 high, the second drives it low and sets `pc=2, dly=2`. The next two ticks decrement `dly`. The fifth tick executes `jmp 2`. Seeing an extra high tick usually means you registered the instruction fetch or used the new delay on the issuing edge.

### 10.2 Decide what one tick does

Split the 16-bit word into `op=w[15:13]` and operand `a=w[7:0]`. Normally the delay `d` is `w[12:8]`. When `sen` is set, bit 12 drives the side pin and `d` uses bits 11–8. Control instructions always decode bits 11–8 as the sub-operation. The primary pin number is `a[2:0]`. The adjacent pin is that number plus one in three bits, so 7 wraps to 0.

On a tick with a nonzero `dly`, decrement it and finish the tick. Otherwise attempt the instruction. Work out three decisions from the old state:

| Decision | When true | What happens |
| --- | --- | --- |
| `stall` | A wait has yet to finish, or a pull sees no valid byte | Try this word again next tick. A timed wait can increment `wc` and side-set can write its pin. |
| `hold` | Repeating OUT has at least two bits left, or repeating IN starts with `icnt != 7` | Perform the shift, load its delay and keep `pc`. |
| `post` | Value to load into `dly` after a successful attempt | Zero for CTL and timed WAIT, otherwise `d`. |

On every successful attempt clear `wc` and load `dly=post`. If `hold` is false, RET takes `rpc`, CALL or a taken JMP takes `a[5:0]` and all other cases increment `pc` modulo 64. Thus a delay can be counting down while `pc` already names the following instruction.

Use this skeleton for the main block. Keep the memory write and divider in their own blocks so they can work while execution is paused.

```verilog
always @(posedge clk) begin
  if (!rst_n) begin
    // Clear execution state and release the pins (10.1).
  end else if (tick) begin
    if (dly != 0) dly <= dly - 5'd1;
    else begin
      // Apply this opcode's register updates (10.3), then pin writes (10.4).
      if (!stall) begin
        wc  <= 5'd0;
        dly <= post;
        if (!hold)
          pc <= RET ? rpc : (CALL || (JMP && take)) ? a[5:0] : pc + 6'd1;
      end
    end
  end
end
```

### 10.3 Implement the eight opcode branches

| op | Instruction | Work on the execution edge |
| ---: | --- | --- |
| 0 | `jmp` | `a[7:6]` selects always, X nonzero, Y nonzero or `b`. A taken counter jump also decrements that counter. At zero it falls through with the counter still zero. |
| 1 | `wait` | Compare `pin_in[pin]` with `a[3]`. A plain wait completes on a match and preserves `b`. With `a[4]=1`, finish on a match or when `wc==d`. On completion copy the match result to `b`. On a miss before the deadline increment `wc`. Encode a limit of N attempts as N−1. |
| 2 | `set` | `a[3]` is the output value, `a[4]` requests release, `a[5]` also writes the adjacent pin. See the pin rules below. |
| 3 | `out` | `a[3]=1` takes OSR bit 7 and shifts left. Otherwise take bit 0 and shift right. Fill the vacated bit with zero, XOR the outgoing bit into `par` and decrement `ocnt` if nonzero. Drive the selected pin. `a[7]` repeats, `a[4]` selects open drain and `a[5]` requests a complementary pair. |
| 4 | `in` | Sample `pin_in[pin] XOR a[4]`. In MSB-first mode (`a[3]=1`), shift ISR left and insert at bit 0. In LSB-first mode shift right and insert at bit 7. Copy the sample to `b`, XOR it into `par` and increment `icnt` modulo 8. `a[5]` repeats to the next byte boundary. |
| 5 | `ld` | Zero-extend `a[6:0]` into X or, when `a[7]=1`, Y. |
| 6 | `pull` / `push` | `a[0]=0` pulls. With `tx_valid` high, pulse `tx_pop`, clear parity and copy `tx_data` to OSR, X or Y (`a[2:1]` = 0, 1 or 2). Loading OSR sets `ocnt=8`. A push (`a[0]=1`) presents the old ISR on `rx_data`, pulses `rx_push` and clears ISR, `icnt` and parity. |
| 7 | `ctl` | Use the table below. Each defined form takes one tick. |

**Control operations.** The assembler emits these sub-operation numbers. Use defined encodings when testing a rebuild.

| Sub | Assembly or directive | Effect |
| ---: | --- | --- |
| 0, 1, 2 | `mov osr, n` / `mov x, n` / `mov y, n` | Load the full 8-bit operand. An OSR write sets `ocnt=8`. |
| 3 | `mov dst, src` | `a[6:4]` selects OSR, X, Y, ISR, all eight input pins or zero (0–5). `a[1:0]` selects OSR, X, Y or ISR (0–3). An OSR destination sets `ocnt=8`. An ISR destination preserves `icnt`. |
| 4 | `out b, lsb` or `out b, msb` | Same shift, count and parity update as OUT. Put the selected bit in `b`. Only side-set can write a pin on this instruction. |
| 5 | `mov b, par` | Copy the old parity to `b` and clear `par`. |
| 7 | `bits n` | Set `ocnt` from the low nibble (assembler accepts 0–8). OUT always issues one shift when reached, including at count zero. |
| 8, 11 | `call label` / `ret` | CALL saves `pc+1` in `rpc`. RET jumps to that saved address. A second call overwrites the first return address. |
| 9 | `push b` | Pulse `rx_push` with `rx_data={7'b0,b}`. Preserve ISR, counts and parity. |
| 10 | `.side` setup word | Store `a[4]` in `sen`, `a[3]` in `sod` and `a[2:0]` in `spin`. |
| 12 | `cmp isr, y` | Set `b` to 1 for equality or 0 for inequality. Preserve both bytes. |

Generate host pulses combinationally from `tick && dly==0` and the decoded instruction. Gate `tx_pop` with `tx_valid`. The receiving logic samples the pulse and the old data together on the same edge. The chip wrapper holds `run` low during startup.

### 10.4 Write the pins in priority order

Build one set of write enables per pin. For SET high/low, write the level and enable the driver. For SET Z, clear the enable and retain the stored output. SET with `both` applies the same operation to the adjacent pin. Normal OUT drives the selected bit. Paired OUT drives its inverse on the adjacent pin on the same edge. Open-drain OUT stores zero and enables the driver only for a zero bit. An external pull-up supplies high when released.

Apply side-set last so it wins if addresses coincide. Use the old `sen` to enable this write. On a setup word, use the newly selected pin and open-drain mode for any write already enabled by old `sen`. Consequently the first setup after reset enables side-set and the following instruction first drives the side pin. On an ordinary stalled attempt the side pin still updates. On a delay tick all pin registers hold.

**Check by hand.** With `osr=0x81`, `ocnt=8` and `par=0`, issuing `7384` drives pin 4 high, shifts OSR to `0x40`, sets parity to 1 and leaves seven bits. The address stays put and `dly` becomes 19. Nineteen ticks later `dly` is zero. The next edge drives the second bit low. On the eighth issue the address advances and the final bit still gets its full delay.

### 10.5 Connect the core to the outside

[pin_sync.v](../src/pin_sync.v) samples each asynchronous input into `meta`, then into `pin_clean` on the next rising edge. [project.v](../src/project.v) instantiates this twice for reset and host signals (widths 1 and 3) and once for the eight engine inputs. A consumer clocked on the same edge sees the previous second-stage value. At divider 1 a changed input can therefore take three sampling edges to affect an instruction.

Wire `pin_out` and `pin_oe` directly to `uio_out` and `uio_oe`. The loader listens on dedicated inputs 0, 1 and 2 (SCK, COPI and active-low CS). It compares synchronized SCK with its previous value to detect edges using the chip clock. It samples COPI on rising SCK, shifts most significant bit first, and presents the next CIPO bit on falling SCK. Keep host SCK at or below one tenth of the chip clock.

For a fresh start, reset the chip with CS high long enough for reset and the inputs to pass through the synchronizers. Release reset and leave the engine stopped while loading. Send each row below as a separate transfer with CS low, returning CS high between rows. Bytes are hex.

| Transfer | Result |
| --- | --- |
| `01 hi lo hi lo ...` | Write consecutive 16-bit words starting at slot 0. Send the whole image in one transfer because deselection resets the write address. A full image is 64 words. |
| `02 00 01` | Set one clock per tick. Use `02 00 1A` for divider 26. |
| `03 01` | Start. `03 00` pauses execution and preserves the program counter. |
| `04 xx` | Offer byte `xx` for a pull. Wait until `uo[1]` (TX full) is low before sending it. |
| `05 00` | When `uo[2]` (RX full) is high, read the pushed byte on `uo[0]` during the dummy byte. The dummy byte clears RX full. A push while full drops the new byte. |

`uo[3]` reports run. Host SPI uses dedicated inputs even when the loaded program itself speaks SPI on the bidirectional pins.

## Part 11. Follow the active SPI-to-UART translator

[spi_to_uart.asm](../firmware/spi_to_uart.asm) reads one byte per SPI chip-select and sends it as an 8N1 UART frame. Its pin numbers are SCK 0, MOSI 1, MISO 2, CS 3 and UART TX 4. Once loaded and started, it needs no host bytes. These are its words and execution times, including delay ticks.

| Slot | Word | Assembly | Ticks | What to observe |
| ---: | --- | --- | ---: | --- |
| 0 | `4000` | `set sck, 0` | 1 | SPI clock idles low. |
| 1 | `4001` | `set mosi, 0` | 1 | Send zeros to the SPI device. |
| 2 | `400B` | `set cs, 1` | 1 | Deselect device. |
| 3 | `400C` | `set tx, 1` | 1 | UART idles high. |
| 4 | `4003` | `next: set cs, 0` | 1 | Select device for one byte. |
| 5 | `A007` | `ld x, 7` | 1 | Eight passes through the bit loop. |
| 6 | `4101` | `bit: set mosi, 0 [1]` | 2 | Keep MOSI low. |
| 7 | `4108` | `set sck, 1 [1]` | 2 | Raise SCK. |
| 8 | `810A` | `in miso, msb [1]` | 2 | Sample MISO into ISR. |
| 9 | `4000` | `set sck, 0` | 1 | Falling edge lets the device prepare its next bit. |
| 10 | `0046` | `jmp x--, bit` | 1 | Jump to slot 6 seven times, then fall through. |
| 11 | `400B` | `set cs, 1` | 1 | End the transfer. |
| 12 | `E330` | `mov osr, isr` | 1 | Copy the assembled byte and set `ocnt=8`. |
| 13 | `5304` | `set tx, 0 [19]` | 20 | UART start bit. |
| 14 | `7384` | `out tx, lsb, rep [19]` | 160 | Eight data bits, 20 ticks each. |
| 15 | `530C` | `set tx, 1 [19]` | 20 | UART stop bit. |
| 16 | `0004` | `jmp next` | 1 | Begin the next SPI transfer. |

Try `0x96`. The SPI device presents `1 0 0 1 0 1 1 0`, most significant bit first. After eight visits to slot 8, ISR holds `0x96`. The UART data bits are `0 1 1 0 1 0 0 1` because slot 14 shifts from the other end. The receiver reconstructs the same byte.

One SPI bit costs `2+2+2+1+1 = 8` ticks. One UART bit costs 20 ticks. At 60 MHz and divider 1 this gives 7.5 MHz SPI and 3 Mbaud UART. At divider 26 divide both rates by 26. The whole loop costs `2 + 8×8 + 2 + 20 + 160 + 20 + 1 = 269` ticks from one start bit to the next.

To check your hand encoding, run this from the repository root:

```bash
node -e "const fs = require('fs'), e = require('./tools/engine.js'); const p = e.assemble(fs.readFileSync('firmware/spi_to_uart.asm', 'utf8')); if (p.errors.length) throw Error(p.errors.join(', ')); console.log(p.words.map(w => w.toString(16).padStart(4, '0')).join(' '))"
```

## Part 12. Build and test your implementation

Run the commands below in Bash from the repository root. On this Windows checkout, open WSL Ubuntu and `cd /mnt/d/protocol-emulator-asic`. You need Node.js and Icarus Verilog (`iverilog` and `vvp`). Install Verilator for lint, Yosys for synthesis, and Make and Python with venv support for the full chip test. The checked run used Node 24, Icarus 12 and Yosys 0.52.

On a fresh Ubuntu environment, install the tools and check that Bash can find them:

```bash
sudo apt update
sudo apt install nodejs iverilog verilator yosys make python3-venv
command -v node iverilog vvp verilator yosys make python3
```

**1. Run a small simulation first.** This bench loads words directly into the engine. It tests reset, pause/resume, pin drives and clock division. `CONTROL PASS` is its success message.

```bash
iverilog -g2012 -s tb_control -o /tmp/polyglot-control.vvp test/testbenches/tb_control.v src/polyglot_core.v
vvp -n /tmp/polyglot-control.vvp
```

For a rebuild, substitute your own file for `src/polyglot_core.v`. Follow the register names in Part 10 for signals the benches inspect directly, including `mem`. To try just the first checkpoint, copy the clock, reset and `write` task from `tb_control.v` to a scratch bench, write the three words from section 10.1 while stopped, set `run=1` and inspect the state at falling edges after each rising edge.

**2. Compare the completed engine tick by tick.**

```bash
bash test/run.sh
# For your own file, give its path relative to the repository root:
ENGINE_V=sandbox/my_core.v bash test/run.sh
```

The first stage runs the assembler and model on all 256 translator byte values at dividers 1 and 26. The second stage replays pin inputs on the RTL, checks the active translator at five divider settings, then runs random programs. Its trace includes the next PC, delay, registers, pin values, enables and host transfers. On a mismatch, find the named program, divider and first differing trace line. A wrong PC suggests checking stall, hold and jump priority. Correct PC with a wrong output bit suggests checking shift direction, `pin_oe` and side-set priority.

For the repository core the runner also expects to detect every deliberately broken copy. It skips that mutation check for a replacement file because the mutations edit exact source text. Look for `CONTROL PASS`, `PINSYNC PASS` and finally `ALL ENGINE TESTS PASS`. Additional protocol checks live in `verification/`:

```bash
node verification/run.js --quick
node verification/verilog.js
```

The first checks modeled devices and decoded waveforms. The second compares the repository RTL with the simulator for the first simulation of each protocol case, capped at 20,000 ticks per case.

**3. Test the full chip through its loader.** Use a Python environment in your home directory. The chip test compiles all three RTL files and drives the external pins. Its three cases exercise UART send, UART receive and 15 MHz SPI. The translator itself is checked in step 2.

```bash
python3 -m venv ~/.venvs/polyglot
source ~/.venvs/polyglot/bin/activate
python -m pip install -r test/requirements.txt
(cd test && make -B && python -m cocotb_tools.check_results results.xml)
```

Look for `TESTS=3 PASS=3 FAIL=0`. To inspect the waveform with GTKWave, run `gtkwave test/tb.fst` from the repository root.

**4. Synthesize the core.**

```bash
yosys -p 'read_verilog src/polyglot_core.v; synth -flatten -top polyglot_core; stat'
```

With Yosys 0.52 this build reports 3,241 generic cells. The flip-flop rows sum to 1,130, including the program memory. Tool versions and optimization passes can change the breakdown. Physical timing and area come from the chip flow in Part 13.

## Part 13. From the engine to a board or chip

The [Tang build script](../fpga/build.tcl) selects the GW5AST-138C for the Tang Mega 138K core with NEO dock. With Gowin's `gw_sh` on your path, run `(cd fpga && gw_sh build.tcl)`. Its bitstream is `fpga/impl/pnr/polyglot_core.fs`. The [board wrapper](../fpga/board_top.v) boots a UART counting demo at 50 MHz and routes engine pin 0 to the serial port. Part 11 needs pins 0–4 including an external MISO input on pin 2. Running that translator on this board requires different wrapper wiring and pin constraints.

For silicon, [info.yaml](../info.yaml) lists the top module and RTL sources, and [src/config.json](../src/config.json) sets a 16.666 ns clock period. On GitHub, select the `gds` Actions workflow, choose the desired branch and use **Run workflow** to build that revision. The [workflow](../.github/workflows/gds.yaml) runs the IHP SG13CMOS5L layout build, precheck and gate-level simulation. For project ownership and outstanding work see [TASKS.md](../TASKS.md).

## Glossary

| Word | Meaning |
| --- | --- |
| Assembler | Program that turns lines like `set tx, 0 [13]` into 16-bit numbers. Ours is `tools/engine.js` |
| Bit clock | Removed in November 2026. Early v1 had a counter that makes `in` and `out` happen exactly every P ticks (`code ..., P`) |
| Bit stuffing | USB: after six 1s the sender adds a 0 so the line keeps changing; the receiver drops it |
| Cell | One basic gate or flip-flop after synthesis |
| CMOS | The kind of transistor circuit chips are made of. A NAND gate is 4 transistors |
| Combinational | Logic with no memory: the output follows the inputs within the same clock |
| CRC | Cyclic redundancy check: a checksum built from shifts and exclusive-ors, one bit at a time. v1 had a unit for USB's two and Ethernet's one, cut on 2026-11-28 |
| `ctl` | v1's op 7: a sub-operation in bits 11-8 and an operand in bits 7-0 |
| Delay field | Bits 12-8 of an instruction: extra ticks to hold after it runs |
| Divider | Counter that turns 60 MHz clocks into slower ticks |
| Flip-flop | Stores one bit; changes only on a clock edge |
| Host | Whatever feeds the engine bytes and programs (later: a microcontroller on the board) |
| I2C | Two-wire bus; wires are only ever pulled low, and resistors pull them high |
| `isr` / `osr` | Receive / send shift registers, one byte each |
| Line coder | Hardware that turns bits into line changes and back (NRZI, Manchester). v1 had one, cut on 2026-11-28 |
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
