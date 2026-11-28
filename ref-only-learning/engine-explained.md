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
| Understand each program and the Verilog behind it  | Part 9              |
| See how it is tested, and what is left             | Parts 10 and 11     |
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
loading ->| (src/te16_imem.v)                          |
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

Files: `src/te16_core.v` (engine), `src/te16_imem.v` (memory), `src/pin_sync.v` (pin cleaning). The reference copy the tests trust is `test/engine/reference/te16_core.v`, and it is v0. This part describes v0; on the v1 branch `src/te16_core.v` is the v1 engine, and Part 8.6 lists what it adds.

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

In `src/te16_core.v` this is:

- **Fetch**: `te16_imem u_imem (... .raddr(pc), .rdata(w))`. The memory answers within the same clock.
- **Decode**: `op = w[15:13]`, `delay = w[12:8]`, `arg = w[7:0]`, `pin = arg[2:0]`, `level = arg[3]` and so on. These are only names for wires; they cost no gates.
- **Stall**: one line, `stall = (op == OP_WAIT && pin_now != level) || (op == OP_FIFO && !is_push && !tx_valid) || (op == OP_HALT)`.
- **Execute**: one `always @(posedge clk)` block with one `case` branch per instruction, in the same order as the table in 3.2.

The longest chain of logic in one clock is: memory read → decode → pick a pin → stall → exec → choose each register's next value. All of it must settle within one clock, **16.7 ns** at 60 MHz. The IHP chip build measured it, in the slow corner (1.08 V, 125 °C):

| Engine | Time to spare per clock | Fastest clock it allows |
| --- | --- | --- |
| v0 (8x4 tiles) | 5.27 ns | about 88 MHz |
| v1 (8x4 tiles), first build | 1.74 ns | about 67 MHz |
| v1 after writing the CRC step and pin pair once (`13ff581`) | 3.38 ns | about 75 MHz |

Both fit. v1's extra logic (CRC, line coder, bit clock) sits in the same one-clock chain, so the margin shrank by two thirds. If a later addition does not fit, the fix is to split the work over two clocks (a "fetch stage"), and the programs do not change because they count ticks, not clocks.

### 5.3 The divider

```verilog
wire [15:0] divnxt = divcnt + 16'd1;
wire tick = run && divnxt >= div;
always @(posedge clk)
  if (!rst_n || !run || tick) divcnt <= 16'd0;
  else                        divcnt <= divnxt;
```

- It counts 0, 1, 2 … and when `count + 1 ≥ div` it makes a tick and starts again from 0.
- `≥` rather than `=` means that if the host makes `div` smaller while running, the next tick comes at once instead of after 65,536 clocks.
- `count + 1` cannot overflow 16 bits: the count never passes `div - 1`, and `div` is at most 65,535.

Cost: a 16-bit adder, a 16-bit compare, and 16 flip-flops.

### 5.4 Program memory

`src/te16_imem.v` is 64 words × 16 bits built from flip-flops.

- **Write side**: one word per clock, used only while loading. A small decoder turns the 6-bit address into 64 "write this word" signals (about 150 gates).
- **Read side**: picking 1 word out of 64 takes a tree of 2-input multiplexers: 63 per bit × 16 bits = **1,008 multiplexers**. Yosys measured exactly 1,008.
- It is in its own file so it can later be swapped for something denser (a latch array or a memory block). One warning, written in the file: a real memory block usually answers one clock late, and the engine expects the answer in the same clock. That swap needs a fetch stage.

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

| Measured | v0 (2026-11-20) | v1 (2026-11-28) |
| --- | --- | --- |
| Flip-flops | 1,106 (1,024 memory + 82 engine, design merged into one module) | 1,198 (1,024 memory + 168 engine + a 6-bit copy of `pc` that yosys adds when the design is merged) |
| Total cells | 2,783 | 4,870 |
| Memory module alone | 2,186 cells (**79%**) | 2,186 cells (45%) |
| Engine logic alone | 588 cells (76 flip-flops + 511 gates + 1 entry that is the memory box itself) | 2,594 cells (168 flip-flops, 661 multiplexers, the rest gates) |
| Mapped to only NAND, NOR and NOT gates | 5,297 cells | not remeasured |
| Transistors in those gates | 15,764 (yosys: NAND and NOR = 4 transistors each, NOT = 2) | not remeasured |
| Transistors including flip-flops | about 40,000 to 45,000. **Estimate**: yosys does not count flip-flops, and a flip-flop is roughly 20 to 26 transistors | |

In v1 the engine logic is bigger than the memory for the first time. The real chip build tells a milder story, because memory flip-flops are big cells and logic gates are small: v1 is **18% more area** than v0 (165,938 µm² against 140,741 µm², 13.7% of the 8x4 tiles; that chip build ran on 2026-11-27, before the CRC step and the pin pair were each written once, which saved about 215 generic cells). Command for v1: `yosys -p "read_verilog src/te16_core.v src/te16_imem.v; synth -flatten -top te16_core; stat"` (without `-flatten` it reports 4,779: the two modules separately, and no `pc` copy).

To draw the engine at block level, with the memory as one box: `yosys -p "read_verilog src/te16_core.v src/te16_imem.v; proc; opt; show te16_core"`. The v1 picture is large; zoom in.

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

Left after v1: `pull`/`push` 4 bits, `in` 2, `wait` 2, `set` 2 and one mode, `ctl` sub-operations 11-15. Any further addition starts from these.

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
| A 32-bit CRC register with three selectable checksums (v1) | 32 + a 6-bit count | a few hundred |
| A line coder and bit clock (v1) | about 30 | a few hundred |

v0 totals for scale: **2,783 cells**, memory 2,186, engine 588. v1: **4,870 cells**, memory 2,186, engine 2,594.

**The key lesson of the sheet:** anything that touches memory costs in the thousands; one feature inside the engine costs in the tens. So a single instruction-set idea is cheap, and word width and depth are expensive. v1 adds the second half of the lesson: twenty cheap features together came to about 2,100 cells and 18% of the chip's area, and they cost most of the timing margin (5.6). The CRC and line coder rows above are rough, from the v0-to-v1 difference; only the total was measured.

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

`set` mode 11 does nothing. What could it do for free? (One idea: "toggle the pin". Cost: one inverter and a multiplexer input. Check what the software model and tests would need.) v1 still leaves it unused.

---

## Part 8. Instruction set v1: USB and Ethernet, with the host doing nothing

Branch `youssef/isa-v1-usb-ethernet`. The full specification is `docs/isa.md` section 11; protocol facts with their sources are in `docs/usb-ethernet-facts.md`. Not agreed with Rohan yet (D-06).

### 8.1 The goal, and the rule that shaped it

**Goal:** the host sends payload bytes and counts, and reads results. It computes no checksum, inserts no bits, and keeps no timers. Everything protocol-shaped happens on the chip.

**Rule:** v1 may only use bits that v0 leaves at 0, plus op 7. So every v0 program, and the reference engine, stay valid. This is why the new features are flags in spare bits (`rep`, `crc`, `pair`) and sub-operations of one new instruction (`ctl`), rather than a new word layout.

### 8.2 What was added, and why

| Added | What it does | The problem it solves |
| --- | --- | --- |
| Side-set (`.side`, `side 0/1`) | Every instruction also sets one pin, in the same tick | SPI and I2C spent whole instructions on clock edges |
| `out ..., pair` / `set ..., both` | Drive a pin and the next one together (opposite levels, or the same) | USB D-/D+ and Ethernet TD+/TD- must switch in the same tick, or the far end sees a glitch |
| `out ..., rep` / `in ..., rep` | One instruction moves a whole byte | 64 slots: USB needs 57 of them even so |
| `pull x`, `pull y`, `mov x, n` | Load a counter from the host or with 0-255 | Byte counts written into the program |
| `pull ..., nowait` | Take a byte if one is there, never stall | Link-pulse and keep-alive timers must keep running while the host is quiet |
| `wait ..., N` / `wait change` | Give up after N ticks / wait for the line to change | A stuck line hung the program; USB packets start with a change, not a level |
| CRC unit (`crc`, `crcok`, `mov osr, crc`) | Checksum of every bit sent or received | The engine has no arithmetic: a CRC in instructions would be hundreds per byte |
| Line coder (`code nrzi/manchester/hunt`) | Turns bits into line changes and back | USB and Ethernet do not send bits as plain levels |
| Bit clock (`code ..., P`) | `in`/`out` happen exactly every P ticks | At 6 clocks per Ethernet bit, there is no time for counting instructions |
| `eop pin`, `push b`, `bits n` | USB end of packet, a status byte, a short final byte | Framing and results without the host |

### 8.3 Encoding by hand, again

The v1 UART send (`firmware/v1/uart_tx.asm`, `.div 1`, 3,000,000 baud):

| Addr | Assembly | op | delay | details | Hex |
| --- | --- | --- | --- | --- | --- |
| 0 | `set tx, 1` | 010 | 00000 | 000 01 000 | `4008` |
| 1 | `start: pull` | 110 | 00000 | 0000000 0 | `C000` |
| 2 | `set tx, 0 [19]` | 010 | 10011 | 000 00 000 | `5300` |
| 3 | `out tx, lsb, rep [19]` | 011 | 10011 | **1**00 0 0 000 | `7380` |
| 4 | `set tx, 1 [17]` | 010 | 10001 | 000 01 000 | `5108` |
| 5 | `jmp start` | 000 | 00000 | 00 000001 | `0001` |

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

Hardware: a 32-bit register, a 6-bit count of CRC bits still to send, and one exclusive-or per bit selected by the polynomial. One unit serves all three checksums.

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
| `crcm`, `crc`, `crem`, `fed` | 2 + 32 + 6 + 1 | CRC: which one, the register, bits left to send, anything fed yet |
| `prev` | 1 | the level the last `in` saw on its pin, to see changes |

Together, 83 more flip-flops. Yosys counts 160 in the v1 engine against 76 in v0. (Until 2026-11-28 it was 91: `hunt` had its own flip-flop, now `mode` 3, and `prev` kept all 8 pins.) In the Verilog, every register's next value is worked out in one plain block, in the same order as `tools/engine.js`, so the tests can compare every register after every tick.

### 8.7 The programs

| Program | Slots (v0 in brackets) | Speed (v0 in brackets) | The host sends |
| --- | --- | --- | --- |
| `uart_tx.asm` | 6 (8) | 3,000,000 baud at `.div 1` (115,200) | bytes |
| `uart_rx.asm` | 5 (7) | 3,000,000 baud; works with a sender clock -4.75% to +5.25% off | nothing |
| `spi.asm` | 16 (13) | 15 MHz (3.75 MHz) | byte count, bytes |
| `i2c_write.asm` | 19 (28) | 1 MHz, 400 kHz or 100 kHz by `.div` (100 kHz) | byte count, address, data |
| `i2c_read.asm` | 39 (51) | the same | address, register, address, byte count |
| `usb.asm` | 57 (none) | 1.5 Mbit/s, low speed, host side, with keep-alive | kind, PID, fields |
| `eth_tx.asm` | 46 (none) | 10 Mbit/s, 10BASE-T, sending only, with link pulses | length, frame |

Every one is commented line by line in `firmware/v1/`, and Part 9 walks through each of them. Watch them run with `node tools/watch.js all`, or in `sim.html`'s v1 tabs.

### 8.8 What v1 does not do yet

- **The host link is the limit.** Ethernet at 10 Mbit/s needs a byte every 48 clocks; the temporary loader in `src/project.v` moves one in about 185. The chip test runs Ethernet at `.div 8` for that reason. D-02 has to fix it.
- **One exception to "the host does nothing":** a USB answer includes its 2 CRC bytes (already checked on the chip) before the status byte.
- **Ethernet receive** needs a comparator on the board, a small hardware decoder and a faster host link: `docs/ethernet-receive.md`.
- **Ideas found but not built** (WS2812 LEDs, SPI daisy chains, 1-Wire): `docs/protocol-tricks.md`.

## Part 9. Every program, and the Verilog it leans on

Each program below gets four things: what it is for, the code with its comments trimmed, how it runs, and **which choice in the Verilog makes it work**. The Verilog quotes are from `src/te16_core.v`, the v1 engine. Every quote sits in its one next-state block (`always @*`), so search for the quoted line to find it.

The full programs, with a comment on every line, are in `firmware/` (v0) and `firmware/v1/` (v1). Run any of them in `sim.html`, or watch them with `node tools/watch.js all`.

### 9.1 Four patterns every program uses

Learn these once; every program below is built from them.

**1. Counting loops run one more time than the number loaded.** `jmp x--` jumps while x is not 0, and subtracts only when it jumps:

```verilog
2'd1: take = x != 8'd0;                       // the condition
if (a[7:6] == 2'd1) n_x = x - 8'd1;           // only inside "if (take)"
```

So `ld x, 7` gives 8 passes. When the host sends a count N, the programs do one `jmp y--` first, before the loop:

```
        pull y              ; y = N
        jmp y--, go         ; y = N - 1 (if N was 0, no jump: N = 0 is not allowed)
go:     ...                 ; the loop body
        jmp y--, go         ; runs N - 1 more times: N passes in all
```

**2. A delay starts after a stall ends.** The delay is loaded only in the tick the instruction finally completes:

```verilog
if (!stall) begin n_dly = post; n_pc = hold ? pc : nxt; ... end
```

So `wait 0, rx [29]` means "wait for the edge, **then** 29 more ticks". This one rule gives UART receive its sample point and I2C its clock-high time.

**3. `rep` repeats one instruction without a counter.** `hold` keeps `pc` where it is, and the same store line reloads the delay each time:

```verilog
hold = a[7] && n_ocnt != 4'd0;                // out: again until the byte is out
```

So every bit of `out ..., rep [19]` gets the full 20 ticks. No new timer was needed for `rep`: it reuses the delay counter and the program counter.

**4. Host bytes have one door.** `pull`, `pull x`, `pull y` all take the byte the host offers, and differ only in where it goes:

```verilog
case (a[2:1])
  2'd1: n_x = tx_data;
  2'd2: n_y = tx_data;
  default: begin n_osr = tx_data; n_ocnt = 4'd8; end
endcase
```

`pull` also sets `ocnt` to 8, which is how `out ..., rep` knows a whole byte is waiting.

### 9.2 The five v0 programs (`firmware/`)

These are Rohan's original programs, and they run unchanged on the v1 engine. Each uses only the seven v0 instructions.

| Program | Slots | What it shows | The Verilog it depends on |
| --- | --- | --- | --- |
| `uart_tx.asm` | 8 | Timing comes from delays alone: 14 ticks per bit at `.div 37` (Parts 3 and 4 run it by hand) | `n_dly = post`: every instruction holds for its delay |
| `uart_rx.asm` | 7 | `wait 0, rx`, then `ld x, 7 [19]`: the first sample lands 1.5 bits after the start edge, in the middle of bit 0 | Pattern 2: the delay starts after the `wait` stall ends |
| `spi_master.asm` | 13 | Five instructions per bit: `out`, `set sck, 1`, `in`, `set sck, 0`, `jmp`. 8 ticks per bit at `.div 2` = 3.75 MHz | Plain `set`, `out`, `in`; the clock costs two of the five instructions, which is what side-set later removes |
| `i2c_master.asm` | 28 | Open drain everywhere; `wait 1, scl` after letting SCL go, so a target can hold the clock low (clock stretching) | `od`: `n_out[pin] = 1'b0; n_oe[pin] = ~bit_;` a 1 lets go instead of driving high |
| `i2c_read.asm` | 51 | Address, register, repeated START, read with acknowledge, no acknowledge on the last byte | `in` copies the bit into `b` (`n_b = inbit`), so `jmp b, stop` can react to a refused byte |

The v0 limits that v1 answers: the byte count is written into the I2C programs (`ld y, 1`), the clock pin costs instructions, a `wait` on a stuck line waits forever, and there is no way to compute a checksum.

### 9.3 `uart_tx.asm` (v1): 6 slots, 3,000,000 baud

**For:** sending bytes from the host. **Host sends:** bytes. **Gets back:** nothing.

```
.div 1
        set tx, 1               ; idle: line high
start:  pull                    ; next byte -> OSR (stalls while there is none)
        set tx, 0       [19]    ; start bit: 20 ticks
        out tx, lsb, rep [19]   ; 8 data bits, lowest first, 20 ticks each
        set tx, 1       [17]    ; stop bit: 18 ticks + jmp + pull = 20
        jmp start
```

**How it runs.** At `.div 1` one tick is one clock, so 20 ticks per bit is 60 MHz / 20 = 3,000,000 baud, exactly. The stop bit is `[17]`, not `[19]`, because `jmp` and `pull` take one tick each before the next start bit (the same counting as 4.2).

**The Verilog choices it leans on:**

- **`rep` (pattern 3).** One `out` replaces v0's `ld x, 7` / `out` / `jmp x--` loop: 8 slots down to 6. The bit count lives in `ocnt`, which `pull` sets to 8.
- **No bit clock.** Nothing else happens between bits, so plain delays are exact. The bit clock is only needed when instructions must run between bits (USB, Ethernet).

### 9.4 `uart_rx.asm` (v1): 5 slots

**For:** receiving bytes. **Host gets:** each byte.

```
.div 1
start:  wait 0, rx      [29]    ; start bit edge, then 29 more ticks: 30 = 1.5 bits
        in rx, lsb, rep [19]    ; 8 samples, 20 ticks apart
        push                    ; byte -> host, ISR cleared
        wait 1, rx              ; stop bit, so a 0 in bit 7 is not a new start
        jmp start
```

**How it runs.** The first sample lands 30 ticks after the edge, the middle of bit 0; the others follow every 20 ticks. The last sample is 8.5 bits after the edge, so a sender whose clock is off by up to about ±5% is still read correctly (the tests measured -4.75% to +5.25%). The pin delay (5.5) makes the `wait` and every sample late by the same amount, so it cancels.

**The Verilog choices it leans on:**

- **Pattern 2**, for the 1.5-bit wait.
- **`in ..., rep` stops on a bit count, `icnt`.** Without the line coder, a received byte is complete when the 3-bit counter wraps: `n_icnt = icnt + 3'd1; done = n_icnt == 3'd0;`. `push` clears it (`n_icnt = 3'd0`), so every byte starts from 0. The same counter serves USB receive, where it decides when a byte goes to the host by itself.

### 9.5 `spi.asm` (v1): 16 slots, 15 MHz

**For:** SPI mode 0, sending and receiving at once, any number of bytes per select. **Host sends:** the byte count, then the bytes. **Gets back:** one byte for each byte sent.

```
.div 1
.side sck 0                             ; every line now also sets SCK
        set cs, 1       side 0
start:  pull y          side 0          ; bytes in this transfer
        jmp y--, go     side 0          ; pattern 1: exactly N passes
go:     set cs, 0       side 0          ; select
        ld x, 7         side 0
byte:   pull            side 0          ; next byte (SCK stays low while it waits)
bit:    out mosi, msb   side 0 [1]      ; SCK low 2 ticks, next bit on MOSI
        in miso, msb    side 1          ; SCK rises; read MISO
        jmp x--, bit    side 1          ; SCK high 2 ticks: 4 ticks per bit
        ld x, 7         side 0 [1]      ; SCK falls
        in miso, msb    side 0          ; the last bit (see below)
        push            side 0
        jmp y--, byte   side 0
        set cs, 1       side 0
        jmp start       side 0
```

**How it runs.** Four ticks per bit at `.div 1`: 15 MHz, four times v0. The odd part is the `in` after the loop. On the chip, a pin change reaches the engine 3 ticks late at `.div 1` (5.5). So each `in` reads what MISO showed one bit earlier: the first pass reads a spare copy that falls off the top of the 8-bit ISR, and one more `in` after the loop collects bit 0. That extra `in` is the calibration knob if a real board needs more settling time.

**The Verilog choices it leans on:**

- **Side-set is applied after the instruction, on every tick, stalled or not:**

  ```verilog
  if (sen) begin
    if (n_sod) begin n_out[n_spin] = 1'b0; n_oe[n_spin] = !sv; end
    else begin n_out[n_spin] = sv; n_oe[n_spin] = 1'b1; end
  end
  ```

  It sits outside the `if (!stall)`, so SCK holds its level while `pull` waits for the host (SPI allows pauses). It comes after the instruction's own pin write, so it wins.
- **Side-set costs one bit, not two.** The pin, on/off and open drain are set once by `ctl` 10, which the assembler puts in slot 0 (the `EA10` of 8.3). Each instruction carries only the value, bit 12, and its delay shrinks to 4 bits: `wire [4:0] d = sen ? {1'b0, w[11:8]} : w[12:8];`.
- **`pull y`** (pattern 4) takes the byte count from the host. v0 sent one byte per select; this sends a whole flash command ("9F 00 00 00") with select held low.
- **Pin delay modelled in the tests.** `tools/engine.js` delays every input by `chipLat` ticks, the same as `src/pin_sync.v` does on the chip, which is why this read-one-bit-late design passes on both.

### 9.6 `i2c_write.asm` (v1): 19 slots, 100 kHz to 1 MHz

**For:** I2C write of any length. **Host sends:** the byte count (the address byte counts), (address << 1), the data. **Gets back:** one status byte, 0 if every byte was acknowledged.

```
.div 6                                  ; 1 MHz; .div 15 = 400 kHz, .div 60 = 100 kHz
.side scl 0 od                          ; side 1 lets SCL go, side 0 pulls it low
.pin sda 1
start:  pull y           side 1
        jmp y--, go      side 1
go:     set sda, 0       side 1 [3]     ; START: SDA falls while SCL is high
byte:   pull             side 0
        ld x, 7          side 0
bit:    out sda, msb, od side 0 [4]     ; SCL low 6 ticks; bit on SDA
        wait 1, scl      side 1 [1]     ; let SCL go; wait until it is high; high 4 ticks
        jmp x--, bit     side 0
        set sda, z       side 0 [4]     ; 9th clock: let the target answer
        wait 1, scl      side 1
        in sda, msb      side 1         ; 0 = acknowledged; also into b
        jmp b, stop      side 0
        jmp y--, byte    side 0
stop:   set sda, 0       side 0 [4]
        wait 1, scl      side 1 [2]
        set sda, z       side 1 [5]     ; STOP: SDA rises while SCL is high
        push             side 1         ; status -> host
        jmp start        side 1
```

**How it runs.** SCL is low 6 ticks and high 4: 10 ticks per bit, so `.div` alone picks the speed, and the minimum times of the I2C specification hold at all three. The high time counts from when the engine **sees** SCL high: a target holding the clock low (clock stretching) just makes the `wait` longer.

**The Verilog choices it leans on:**

- **Open-drain side-set** (`.side ... od`): `n_out = 0; n_oe = !sv`, so `side 1` lets go and the pull-up resistor makes it high. The chip never drives SCL high, which is what I2C requires.
- **Side-set during a stall**, again. `wait 1, scl side 1` lets SCL go **and** waits on it in the same instruction. That works only because side-set is applied while the `wait` stalls.
- **Pattern 2.** The `[1]` after `wait 1, scl` counts from the moment SCL is seen high.
- **Open drain on data:** `out ..., od` gives `n_out[pin] = 1'b0; n_oe[pin] = ~bit_;` a 1 lets go.
- **`in` sets `b`** (`n_b = inbit`), so a refused byte jumps straight to `stop`.
- 28 slots in v0, 19 here: side-set removed the separate `set scl` lines, and `pull y` removed the fixed count.

### 9.7 `i2c_read.asm` (v1): 39 slots

**For:** reading N bytes from a register. **Host sends:** (address << 1), the register, (address << 1) | 1, N. **Gets back:** the N bytes, then a status byte.

```
start:  pull             side 1         ; address + write first, so the bus is not touched early
        ld y, 3          side 1         ; three bytes to send
        set sda, 0       side 1 [3]     ; START
        jmp wbits        side 0
wbyte:  pull             side 0
wbits:  ld x, 7          side 0
wbit:   ...                             ; 8 bits out and the acknowledge, as in i2c_write
        jmp b, stop      side 0
        jmp y--, next    side 0         ; after bytes 1 and 2: "next"; after byte 3: read
read:   pull y           side 0         ; N (SCL waits low, which I2C allows)
        jmp y--, rbyte   side 0
rbyte:  set sda, z       side 0         ; the target drives SDA now
        ld x, 7          side 0 [3]
rbit:   wait 1, scl      side 1
        in sda, msb      side 1         ; sample while SCL is high
        jmp x--, rbit    side 0 [5]
        push             side 0         ; byte -> host
        jmp y--, ack     side 0         ; more wanted: acknowledge
        wait 1, scl      side 1 [3]     ; last byte: SDA left high = "no more"
        ld x, 0          side 0         ; a do-nothing step: SCL falls before SDA moves
stop:   ...                             ; STOP and status, as in i2c_write
ack:    set sda, 0       side 0 [3]     ; SDA low = "send another"
        wait 1, scl      side 1 [1]
        jmp rbyte        side 0
next:   jmp y--, wbyte   side 0         ; after the address: the register byte
        set sda, z       side 0 [4]     ; after the register: repeated START
        wait 1, scl      side 1 [3]
        set sda, 0       side 1 [3]
        jmp wbyte        side 0
```

**How it runs.** `y` is counted down twice per sent byte, once at `jmp y--, next` and once at `next`. That one counter tells the three sent bytes apart: after the address, send the register; after the register, a repeated START; after the second address, read. The program pulls its first byte **before** the START, so it never starts a transfer it has no byte for (a bug the tests caught in a draft).

**The Verilog choices it leans on:**

- **`pull y` in the middle of a transfer** (pattern 4) stalls with `side 0`, so SCL is held low while the host thinks. I2C allows that, and side-set during a stall makes it automatic.
- **`ld` still loads only 7 bits** (`n_x = {1'b0, a[6:0]}`), plenty for bit counts; `mov x, n` loads 0-255 when a program needs it.
- **`ld x, 0` as a one-tick step.** With no `nop`, any instruction that changes nothing useful serves; it gives SCL a falling edge before SDA moves.
- 51 slots in v0, 39 here, so it no longer crowds the 64-slot memory (the reason 6.4 B said 32 slots would not fit).

### 9.8 `usb.asm` (v1): 57 slots, USB low speed host

**For:** talking to a USB low-speed device (keyboards, mice) as the host. **Host sends, per packet:** its kind, the packet type (PID) byte, then the fields:

| Kind | Packet | Then the host sends | Answer expected |
| --- | --- | --- | --- |
| 0 | handshake (ACK, NAK, STALL) | nothing | no |
| 1 | data (DATA0, DATA1) | byte count (0-8), the bytes | yes |
| 2 | token, no answer (OUT, SETUP) | device address, endpoint | no |
| 3 | token, answer expected (IN) | device address, endpoint | yes |

**Gets back, per answer:** the PID byte, any data bytes, the 2 CRC bytes (data packets only, already checked), then a status byte: 1 good, 0 bad CRC or no answer.

The program in four parts:

```
.div 2                          ; 30 MHz ticks; 20 ticks per bit = 1.5 Mbit/s
.pin dm 0                       ; D-  ("pair" drives D+ = pin 1 opposite)
        code nrzi, 20

; 1. idle, with a keep-alive every 3 x 256 x 34 ticks = 0.87 ms
idle:   mov y, 2
outer:  mov x, 255
inner:  pull y, nowait          ; a packet? Its kind lands in y, and b = 1
        jmp b, go
        jmp x--, inner   [31]   ; 1 + 1 + 32 = 34 ticks per pass
        jmp y--, outer
        eop dm                  ; nothing to send for 0.87 ms: keep-alive
        jmp idle

; 2. send SYNC and PID, then pick the kind
go:     code nrzi, 20           ; line back to J, no 1s counted
        mov osr, 0x80           ; SYNC = 00000001, lowest bit first
        out dm, lsb, pair, crc, rep
        pull                    ; PID
        out dm, lsb, pair, crc, rep
        jmp y--, notack         ; kind 0 falls through: handshake
        jmp end
notack: jmp y--, token          ; kind 1 falls through: data
        crc usb16
        pull y                  ; byte count
        jmp y--, dbyte
        jmp dcrc
dbyte:  pull
        out dm, lsb, pair, crc, rep
        jmp y--, dbyte
dcrc:   mov osr, crc            ; CRC-16 low byte (inverted by the unit)
        out dm, lsb, pair, rep  ; no crc flag
        mov osr, crc            ; high byte
        out dm, lsb, pair, rep
        ld y, 1                 ; a data packet is always answered
        jmp end
token:  crc usb5                ; y is now 0 (OUT, SETUP) or 1 (IN)
        pull                    ; address: 7 bits
        bits 7
        out dm, lsb, pair, crc, rep
        pull                    ; endpoint: 4 bits
        bits 4
        out dm, lsb, pair, crc, rep
        mov osr, crc            ; CRC-5: mov sets 5 bits to send
        out dm, lsb, pair, rep
end:    eop dm
        jmp y--, listen
        jmp idle

; 3. receive the answer
listen: code hunt, 20           ; skip the next SYNC, then decode
        ld y, 11                ; 12 tries of 32 ticks: about 19 bits
look:   wait change, dm, 32     ; start of packet: D- leaves J
        jmp b, sop
        jmp y--, look
status: push b                  ; 1 good, 0 bad or no answer
        jmp idle
sop:    in dm, lsb, rep         ; SYNC skipped; the PID goes to the host
        crc usb16
data:   in dm, lsb, crc         ; every 8 bits go to the host; b = 1 at end of packet
        jmp b, check
        jmp data

; 4. check, and leave the bus quiet before the next packet
check:  wait 1, dm      [31]    ; the device finishes its end of packet
        crcok                   ; b = 1 if the CRC is right (or a handshake: nothing fed)
        jmp status      [31]
```

**How the kind is decoded, with no compare instruction.** The kind sits in `y`. `jmp y--, notack` falls through only for kind 0. At `notack`, `y` is kind - 1, so `jmp y--, token` falls through only for kind 1. At `token`, `y` is kind - 2: 0 for OUT and SETUP, 1 for IN. So the same number also says whether to listen afterwards (`jmp y--, listen`). Two jumps decode four kinds, and the answer flag comes for free.

**The Verilog choices it leans on:**

- **NRZI and bit stuffing in `out`.** Every `out` in NRZI mode either sends a data bit as a change or no change, or, after six 1s, sends the stuffed 0 and keeps `pc` (`hold`) so the data bit goes out next:

  ```verilog
  if (mode == 2'd1 && ones == 3'd6) begin         // NRZI: insert a 0, use no data
    n_lvl = ~lvl; ... n_ones = 3'd0; hold = 1'b1;
  ```

  The program never sees stuffing at all. This is why the line coder belongs in hardware: a program would need a counter and a branch after every bit.
- **`pair`** drives D+ with the opposite of D- in the same tick (`n_out[pin1] = ~n_lvl`). Two separate `set`s would leave one tick with both wires equal, which is not a valid data state on USB (both low is how a packet ends). The tests measured exactly such a glitch before `pair` and `both` existed.
- **The bit clock makes the loop overhead free.** `code nrzi, 20` sets `bp = 20`. Every `out` and `in` waits for `pt` to reach 0, then reloads it: `n_pt = {1'b0, bp} - 6'd1`. The `pull`, `jmp` and `mov` between bytes happen inside the 20 ticks of the last bit, so the line never notices them.
- **The CRC unit, and why the CRC bytes have no `crc` flag.** Each `out ..., crc` shifts the bit into `crc`. `mov osr, crc` takes the low 8 bits inverted, shifts the register right by 8, and sets `ocnt` to the bits left (`n8 = crem > 6'd8 ? 4'd8 : crem[3:0]`): 8 and 8 for CRC-16, 5 for CRC-5. If the CRC bytes were fed back in, the high byte would be changed before it is sent. The tests caught exactly that, and single-byte packets passed by luck.
- **`bits n`** sets `ocnt` straight after `pull`, so `rep` sends 7 address bits and 4 endpoint bits instead of 8.
- **`pull y, nowait`**: `else if (a[3]) n_b = 1'b0;` no byte means no stall, just `b = 0`. So the keep-alive timer keeps counting while the host is quiet. A plain `pull` would stall, the device would see no keep-alive for 3 ms and go to sleep.
- **`eop` is one instruction that stalls through four steps,** with the step in `ep`: a last stuffed 0 if one is due, both wires low for 2 bits (`n_pt = {bp, 1'b0} - 6'd1`), J for 1 bit, then let go. Each step is timed by the bit clock, not by instructions.
- **`wait change, dm, 32`: a time limit and a re-centre.** `want = a[5] ? ~lvl : a[3]` waits for the opposite of the last level; the delay field holds the limit (`wc >= d` gives up and clears `b`). On success it sets `n_pt = half1`, so the first sample lands half a bit later, in the middle.
- **Receive decoding in `in`.** In NRZI mode `in` decodes a change as 0 and no change as 1. It skips the SYNC while `mode` is 3 (then sets it to 1), drops stuffed bits (`ones == 6`), and pushes every complete byte straight to the host (`n_icnt == 0` gives `rx_push = 1`). It also sets `b` when both wires are low (`se0`), which ends the `data` loop.
- **Staying in step with the device.** A waiting `in` that sees its pin change moves the sample point to the middle of the bit: `if (op == OP_IN && inbit != prev) n_pt = half1;`. The `prev` register (the level the last `in` saw on its pin) exists for this line. With it, a device clock 1.5% off still decodes, because NRZI guarantees a change at least every 7 bits.
- **`crcok` checks without knowing where the data ends:** `n_b = !fed || crc == crc_res(crcm)`. Data plus a correct CRC always leaves `0xB001`. `!fed` makes a handshake (no data after the PID) count as good.
- **`push b`** sends the status as a byte of its own (`rx_data = {7'd0, b}`), so the host gets the result without decoding anything.

### 9.9 `eth_tx.asm` (v1): 46 slots, Ethernet 10BASE-T send

**For:** sending Ethernet frames on a twisted pair through a few resistors (no Ethernet chip). **Host sends:** the frame length (low byte, high byte), then the frame from the destination address to the end of the data, padded to 60 bytes. **Gets back:** nothing. The chip adds the preamble, the CRC-32, the end of frame and the link pulses.

```
.div 1                          ; 6 ticks per bit = 10 Mbit/s
.pin tdp 0                      ; TD+ ("pair" drives TD- = pin 1 opposite)
        set tdp, 0, both        ; idle: both wires low in the same tick

; idle, with a 100 ns link pulse every 111 x 256 x 34 ticks = 16.1 ms
idle:   mov y, 110
outer:  mov x, 255
inner:  pull x, nowait          ; a frame? Its length low byte lands in x
        jmp b, frame
        jmp x--, inner   [31]
        jmp y--, outer
        set tdp, 1       [5]    ; link pulse: TD+ high 6 ticks = 100 ns
        set tdp, 0
        jmp idle

frame:  pull y                  ; length high byte, taken now (see below)
        crc eth
        code manchester, 6
        mov osr, 0x55           ; preamble: seven 0x55, written out
        out tdp, lsb, pair, rep ;   (x and y hold the length: no counter left)
        ...                     ; six more pairs of the same two lines
        mov osr, 0xD5           ; start frame delimiter
        out tdp, lsb, pair, rep
        jmp x--, byte           ; 16-bit count in x and y: x + 1 bytes, then 256 per y
        jmp y--, more
        jmp fcs
more:   mov x, 255
byte:   pull
        out tdp, lsb, pair, crc, rep
        jmp x--, byte
        jmp y--, more
fcs:    ld y, 3                 ; CRC-32: 4 bytes, lowest first
crcb:   mov osr, crc
        out tdp, lsb, pair, rep
        jmp y--, crcb
        mov osr, 0xFF           ; end of frame: TD+ high...
        code none, 6            ; ...plain bits, still on the bit clock...
        out tdp, lsb, pair [17] ; ...for 18 ticks = 300 ns
        set tdp, 0, both        ; idle: 0 V
        jmp idle
```

**How it runs.** While idle it counts to 16.1 ms (the standard allows 16 ms ± 8 ms) and sends a link pulse, so the other end knows a cable is there. When the host sends a length, it sends the preamble, every frame byte through the CRC unit, the 4 CRC bytes, and the start of idle. The length is a 16-bit number split over `x` and `y`: `x` counts bytes, and each time it runs out, `y` lends 256 more.

**The Verilog choices it leans on:**

- **The Manchester middle change needs no instruction.** `out` in Manchester mode drives the opposite of the bit and sets `mpend`. On every tick, before any instruction, the engine checks:

  ```verilog
  if (mpend && pt == {2'b0, bp[4:1]}) begin   // Manchester: the middle of the bit
    ... n_out = n_out ^ mmask; n_mpend = 1'b0;
  ```

  So the middle change happens on time even while the next instruction stalls or holds a delay. At 6 clocks per bit, a program could not afford an instruction for it.
- **The bit clock makes the byte loop free.** A byte is 48 ticks. Between two bytes, `jmp x--` and `pull` run in the ticks of the last bit, and the next `out` waits for the bit clock. So frames come out at exactly 10 Mbit/s with no gaps.
- **CRC-32 in the same unit as USB.** `crc eth` loads the start value 0xFFFFFFFF and width 32. Four `mov osr, crc` give the four bytes, inverted, lowest first, as Ethernet sends them. The chip test checks the result against Python's own `zlib.crc32`.
- **`set ..., both` and `pair`.** Both wires go low in the same tick (`if (a[5]) begin n_oe[pin1] = ...`), so idle is a clean 0 V, with no one-tick pulse on one wire. During the frame, `pair` keeps TD- the exact opposite of TD+.
- **`pull x, nowait`** keeps the link-pulse timer running, like USB's keep-alive, and drops the length's low byte straight into `x`.
- **`pull y` right at `frame`, not after the preamble.** The temporary host link holds only one byte. Taking the length's high byte at once lets the host load the first frame byte during the 64 preamble bits. Taking it later made the first `pull` stall for 160 clocks in the chip test.
- **`code none, 6`** turns the coder off but keeps the bit clock, so the 300 ns end of idle starts exactly when the last bit ends.
- **The host link is the limit, not the engine.** At `.div 1` a `pull` must find a byte every 48 clocks; the temporary loader needs about 185. The chip test runs this program at `.div 8`. A real host link (D-02) must keep up.

### 9.10 Which program uses which v1 choice

| v1 choice | Its Verilog | UART tx | UART rx | SPI | I2C write | I2C read | USB | Ethernet |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `rep` | `hold` keeps `pc` | yes | yes | | | | yes | yes |
| side-set | after the instruction, every tick | | | yes | yes (open drain) | yes (open drain) | | |
| `pull x/y` | `case (a[2:1])` in `OP_FIFO` | | | yes | yes | yes | yes | yes |
| `nowait` | `n_b = 1'b0`, no stall | | | | | | yes | yes |
| timed / `change` wait | `wc`, `want = ~lvl` | | | | | | yes | |
| `pair` / `both` | writes `pin1` in the same tick | | | | | | yes | yes |
| CRC unit | `crc`, `crc_poly`, `crc_res` | | | | | | CRC-5, CRC-16 | CRC-32 |
| NRZI / hunt | `ones`, `lvl`, `mode` 3 in `out`/`in` | | | | | | yes | |
| Manchester | `mpend`, flipped at half a bit | | | | | | | yes |
| bit clock | `pt`, `bp`, `paced` | | | | | | yes | yes |
| `eop`, `push b`, `bits` | `ctl` 8, 9, 7 | | | | | | yes | |

Every column has at least one v1 choice in it, and every v1 choice is used by a program the tests run on the Verilog. A feature no program uses would be area spent for nothing.

---

## Part 10. How we know it works

| Test | What it proves |
| --- | --- |
| Programs (`test/engine/programs.test.js`) | Every byte value goes through every v0 program, judged by separate models of the other device (42,662 checks). Needs only `node` |
| v1 programs (`test/engine/v1.test.js`) | The same for `firmware/v1/`, with the chip's pin delay: USB packets, CRCs and keep-alive timing, Ethernet frames and link-pulse timing (5,234 checks) |
| Lockstep (`test/engine/lockstep.js`) | The Verilog and the software model run the same program with the same pin inputs, and every register is compared after every tick. 400 random programs by default, 5,000 checked. On the v1 engine it also compares the v1 registers, and the random programs use all eight instructions (2,000 checked) |
| Broken copies | 32 copies of the reference Verilog, each with one bug. All caught, so the tests can fail. `test/engine/v1_broken.js` does the same with 31 broken copies of the v1 engine; all caught |
| Control (`test/testbenches/tb_control.v`) | Reset, stop and start, loading, the divider from 0 to 65,535 |
| Pin cleaning (`test/testbenches/tb_pinsync.v`) | Every pin arrives exactly 2 clocks late |
| Lint (`verilator -Wall`) | No warnings |
| Chip test (`test/cocotb_test.py`) | The whole chip through its pins and loader: 4 tests, including an Ethernet frame whose CRC-32 must equal Python's own, and SPI at 15 MHz. Also run on the chip build's gate netlist (gate-level test) |

One command runs the engine tests: `bash test/engine/run.sh`, and `ENGINE_V="src/te16_core.v src/te16_imem.v"` points it at our engine. The chip test is `make` in `test/`.

## Part 11. What is done and what is not

| Done | Not yet |
| --- | --- |
| Instruction set v0 written down (`docs/isa.md`) | v1 agreed with Rohan (D-06) |
| Our engine (`src/`), tick-for-tick equal to the reference | Host link: how the host loads programs and moves bytes fast enough (D-02, Y-08) |
| Engine connected to the chip pins with a temporary loader (Y-04) | Byte queues between host and engine (Y-07) |
| Pin cleaning, tested | Ethernet receive |
| Chip builds on IHP at 8x4 and 60 MHz: v0 and v1 both pass every check | Anything on real hardware |
| Instruction set v1 with USB and Ethernet send, in the model, the Verilog and the chip build | The twist (D-01) |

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
