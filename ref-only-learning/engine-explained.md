# The engine, explained

This explains the engine in `src/polyglot_core.v` as it is now, with the six instructions added on December 16. The simulator `tools/engine.js` does the same thing tick by tick, and the tests check that.

To learn it, read Parts 1 to 4. To rebuild it yourself, follow Part 5, then test with Part 9. The older, longer version of this page (v0, the November v1, USB, Ethernet and the design exercises) is in git: `git show 30d593e:ref-only-learning/engine-explained.md`.

## Part 1. The idea

UART, SPI, I2C, 1-Wire and the LED strip are all the same thing underneath: pins go high and low with exact timing, and pins are read at exact moments.

So we build one small engine that only does "set a pin, wait exactly N ticks, read a pin", and give it a short program for each protocol. Every instruction takes a known number of ticks, so the timing comes from the program and nothing else. The Raspberry Pi RP2040's PIO is the same kind of block; ours is smaller.

```
             host (for now: the temporary SPI loader in src/project.v)
       bytes in |                    ^ bytes out
                v                    |
     +---------------------------------------------------+
     | program memory: 64 words x 16 bits                |
     |        | word at address pc                       |
     |        v                                          |
     | decode -> one instruction per tick                |
     | registers: pc, rpc, dly, wc, x, y, osr, isr,      |
     |            ocnt, icnt, b, par, side-set settings  |
     +-------------|---------------------------^---------+
                   v                           |
            pin_out, pin_oe                 pin_in
                   |                           |
                   v                    +------+-------+
              8 chip pins ------------->| pin cleaning | src/pin_sync.v
                                        +--------------+
```

## Part 2. Time

### 2.1 Clock, divider, tick

- The chip clock is **60 MHz**: one clock every 16.7 ns. The Tang FPGA board runs at 50 MHz.
- The **divider** makes one **tick** every `div` clocks. `div = 0` acts like 1. The largest is 65,535.
- The engine does at most one thing per tick.
- `tick length = div / 60 MHz`.

### 2.2 Delay

Every instruction carries a delay `[n]`. After it runs, the engine holds still for n more ticks: nothing changes, not even a pin.

`ticks an instruction takes = 1 + n + ticks spent stalled`

- n is 0 to 31. A program that uses side-set (2.5) has 0 to 15, because bit 12 holds the side value instead.
- `ctl` instructions (op 7) have no delay: their delay bits hold the sub-operation. They always take 1 tick.

### 2.3 Stall

Some instructions wait for the outside world. While waiting, they are tried again every tick and change nothing, except the side-set pin. Their delay starts only when they finish.

- `wait 0|1, pin`: until the pin reads that level.
- `wait 1, pin, N`: the same, but gives up after N tries. `b` says whether the level came. Its delay bits hold N − 1, so it has no `[n]`.
- `pull`: until the host has a byte.

### 2.4 Pins are seen late

Every input pin goes through two flip-flops (5.6), so the engine sees a change 2 clocks later. Counting the tick that samples it, that is **3 ticks late at `div = 1`** and 2 at `div = 2`. At `div = 3` or more it is 1 tick for a change right after a tick (always so for pins the engine drives itself), or 2 if the change comes late in a tick. `chipLat` in `tools/engine.js` gives only the late case; `verification/verify.sh` runs the protocol programs at both.

### 2.5 Side-set

`.side sck 0` chooses one pin, usually a clock. The assembler puts a setup word (`ctl 10`) in slot 0, so every label moves up by one. From then on every instruction must end in `side 0` or `side 1`, and that pin takes that level on every tick the instruction is tried, including stalled tries. On delay ticks it keeps its level. The clock edge costs no instruction of its own.

With `od` (`.side scl 0 od`), `side 0` pulls low and `side 1` lets go, for I2C.

### 2.6 From a protocol speed to numbers

Pick `div` and ticks per bit so that `div × ticks per bit = clocks per bit`.

| Example | Clocks per bit | Choice | Result |
| --- | --- | --- | --- |
| `spi_to_uart` UART, `.div 1` | 20 | 1 × 20 ticks | 3,000,000 baud, exact |
| `spi_to_uart` UART, `.div 26` | 60,000,000 / 115,200 = 520.8 | 26 × 20 = 520 | 115,385 baud, 0.16% fast |
| Same program on the 50 MHz Tang board | 434.0 | 22 × 20 = 440 | 113,636 baud, 1.4% slow |

UART tolerates about 2%. Keep ticks per bit small enough for the delay field.

## Part 3. The instruction word

### 3.1 Three fields

```
 15 14 13 | 12 11 10  9  8 |  7  6  5  4  3  2  1  0
    op    |     delay      |        operand a
```

- **op** (3 bits): which of 8 instructions.
- **delay** (5 bits): 0 to 31. With side-set on, bit 12 is the side value and bits 11-8 the delay. In `ctl`, bit 12 is the side value and bits 11-8 the sub-operation.
- **operand** (8 bits): the pin is always bits 2-0, and bit 3 is always the "which way" bit (level, or bit order). So the pin decoder never needs to know the instruction.

### 3.2 The eight instructions

| op | Assembly | Operand bits | What it does |
| ---: | --- | --- | --- |
| 0 | `jmp label`, `jmp x--, label`, `jmp y--, label`, `jmp b, label` | 7-6 condition (0 always, 1 x, 2 y, 3 b), 5-0 address | `x--`: jump only if x ≠ 0, then x = x − 1. `b`: jump if b = 1 |
| 1 | `wait 0\|1, pin` and `wait 1, pin, N` | 4 timed, 3 level, 2-0 pin | Stall until the pin reads the level. Timed: give up after N tries; set `b` to 1 if the level came |
| 2 | `set pin, 0\|1\|z` and `..., both` | 5 both, 4 let go, 3 level, 2-0 pin | Drive the pin, or let it go. `both` does the same to the next pin |
| 3 | `out pin, lsb\|msb` with `od` or `pair`, and `rep` | 7 rep, 5 pair, 4 od, 3 msb, 2-0 pin | Put the next `osr` bit on the pin and shift `osr`. `od`: a 1 lets go. `pair`: the next pin gets the opposite. `rep`: repeat until the byte is out |
| 4 | `in pin, lsb\|msb` with `inv` and `rep` | 5 rep, 4 inv, 3 msb, 2-0 pin | Shift the pin (inverted with `inv`) into `isr`; copy it into `b`. `rep`: repeat to the byte boundary |
| 5 | `ld x\|y, 0-127` | 7 y, 6-0 value | Load a counter |
| 6 | `pull`, `pull x`, `pull y`, `push` | 2-1 target (0 osr, 1 x, 2 y), 0 push | `pull`: stall for a host byte. `push`: `isr` to the host (never waits), then clear `isr` |
| 7 | `ctl` (table below) | sub-operation in bits 11-8 | One tick, no delay |

| ctl sub | Assembly | What it does |
| ---: | --- | --- |
| 0, 1, 2 | `mov osr\|x\|y, 0-255` | Load the operand. Into `osr`, also sets 8 bits to send |
| 3 | `mov dst, src` | Copy `src` (bits 6-4: 0 osr, 1 x, 2 y, 3 isr, 4 `pins`, 5 `zero`) to `dst` (bits 1-0: osr, x, y, isr). Into `osr`, sets 8 bits to send |
| 4 | `out b, lsb\|msb` | Shift one `osr` bit into `b`, no pin. Same count and parity as `out` |
| 5 | `mov b, par` | `b` = parity of the bits shifted since the last `pull`, `push` or `mov b, par`; then clear it |
| 7 | `bits n` | Set the number of bits left to send to n (0-8) |
| 8 | `call label` | Save the next address in `rpc`, jump. One level only: a second call overwrites it |
| 9 | `push b` | Send `b` to the host as a byte (0 or 1) |
| 10 | (from `.side`) | Side-set: bit 4 on, bit 3 open drain, bits 2-0 pin |
| 11 | `ret` | Jump to `rpc` |
| 12 | `cmp isr, y` | `b` = 1 if `isr` equals `y` |

**Reserved:** ctl 6 and 13-15, `mov` sources 6-7, `set` with both bits 4 and 3 set. The simulator stops on a reserved word; the Verilog does something harmless but meaningless (ctl 6 and 13-15 just go to the next slot). The assembler never makes them, and the random tests do not generate them. Do not use them.

### 3.3 Encoding by hand

`set tx, 0 [19]` with `tx` on pin 4:

```
op 2 (set)              010
delay 19                10011
operand: let go 0, level 0, pin 100   000 0 0 100
word = 010 10011 00000100 = 0x5304
```

`out tx, lsb, rep [19]`: op 3, delay 19, operand rep 1, msb 0, pin 4 = `1000 0100`. Word `0x7384`.

`jmp x--, bit` with `bit` at slot 6: op 0, delay 0, operand `01 000110`. Word `0x0046`.

`mov osr, isr`: op 7, side 0, sub 3, operand source 3 in bits 6-4, destination 0 = `0011 0000`. Word `0xE330`.

More, from the assembler: `out b, msb` = `E408`, `mov b, par` = `E500`, `ret` = `EB00`, `cmp isr, y` = `EC00`, `mov osr, zero` = `E350`, `mov x, pins` = `E341`, `in 2, msb, inv` = `801A`, `wait 1, 2, 4` = `231A`.

## Part 4. Rules that are easy to get wrong

| Rule | Why |
| --- | --- |
| `ld x, 7` then `jmp x--` loops **8** times | The test is "x ≠ 0, then subtract"; the pass at 0 falls through |
| A counter goes down only when the jump is taken | The decrement is inside "jump taken" |
| The delay comes after the instruction | `dly` loads on the tick it runs; `pc` already points at the next word |
| A delay on `jmp` applies whether it jumps or not | Every finished instruction loads its delay |
| `out ..., rep [n]` gives every bit the full delay | It holds `pc` and reloads the delay until 1 bit is left |
| `in ..., rep` stops at the byte boundary, not after 8 bits | It repeats while the received-bit count is not 7 |
| `wait` looks for a level, not an edge | To catch a falling edge: `wait 1` then `wait 0` |
| Pins are seen 3 ticks late at `div = 1` | Pin cleaning (2.4) |
| `pull` overwrites `osr`; `push` never waits | One register each way; a push while the host buffer is full is lost |
| `jmp b` only jumps on 1 | Only 4 conditions fit in 2 bits. Invert with `in ..., inv` |
| `call` is one level | One `rpc` register |
| `out b` and `cmp` write no pin | They are `ctl` sub-operations; only side-set can change a pin on them |
| Stopping the engine keeps `pc` and pins | Only reset goes back to slot 0. Reset does not clear program memory |
| `pc` wraps 63 → 0 | It is 6 bits |

## Part 5. Build the engine

Start with a blank file and the ports of [polyglot_core.v](../src/polyglot_core.v). Keep the name `polyglot_core` so the testbenches can use it.

### 5.1 Registers

| Register | Bits | Holds |
| --- | ---: | --- |
| `mem` | 64 × 16 | The program |
| `divcnt` | 16 | Clocks left until the next tick |
| `pc`, `rpc` | 6, 6 | Current address; return address for `call` |
| `dly`, `wc` | 5, 5 | Delay ticks left; tries a timed `wait` has made |
| `x`, `y` | 8, 8 | Counters, also byte registers |
| `osr`, `isr` | 8, 8 | Send and receive shift registers |
| `ocnt`, `icnt` | 4, 3 | Bits left to send (0-8); bits received, wrapping every 8 |
| `b`, `par` | 1, 1 | Branch flag; parity of the bits shifted |
| `sen`, `sod`, `spin` | 1, 1, 3 | Side-set on, open drain, pin |
| `pin_out`, `pin_oe` | 8, 8 | Level and drive for each pin |

Engine total: 100 flip-flops, plus 1,024 for memory.

### 5.2 Memory and divider

- Write `mem[prog_addr]` on any clock with `prog_we`, in its own block, so loading works while stopped.
- Read `mem[pc]` with no clock in between. A registered read would add a clock and break the tick timing. Reading 1 of 64 words is a tree of 1,008 two-way multiplexers; memory is most of the chip.
- Divider:

```verilog
wire tick = run && divcnt[15:1] == 15'd0;          // count is 0 or 1
always @(posedge clk) divcnt <= (!run || tick) ? div : divcnt - 16'd1;
```

While stopped it keeps loading `div`, so the first tick after start comes exactly `div` clocks later.

### 5.3 Reset, stop, start

- Reset (synchronous, active low) clears `pc`, `rpc`, `dly`, `wc`, `x`, `y`, `osr`, `isr`, `b`, `par`, `sen`, `icnt`, `ocnt`, `pin_out` and `pin_oe`. It leaves `mem`, `sod` and `spin` (unused until side-set is on).
- Stop (`run = 0`) freezes everything. Start resumes from where it stopped.

**First check.** Load `4008 4200 0002` while stopped, run at `div = 1`. Tick 1 drives pin 0 high. Tick 2 drives it low, sets `pc = 2` and `dly = 2`. Ticks 3 and 4 count the delay down. Tick 5 runs `jmp 2`. An extra high tick means you registered the fetch or applied the delay too early.

### 5.4 One tick

On a tick with `dly ≠ 0`, subtract 1 and do nothing else. Otherwise try the instruction. Three wires decide what happens:

| Wire | True when | Effect |
| --- | --- | --- |
| `stall` | A `wait` has not finished, or `pull` has no byte | Keep `pc`, no delay. A timed wait counts `wc`; side-set still writes |
| `hold` | `out ..., rep` with 2 or more bits left, or `in ..., rep` with `icnt ≠ 7` | Do the shift and load the delay, but keep `pc` |
| `post` | Always | The delay to load: 0 for `ctl` and timed `wait`, else the delay field |

When not stalled: clear `wc`, load `dly = post`, and unless holding, set the next `pc`:

```verilog
pc <= RET ? rpc : (CALL || (JMP && take)) ? a[5:0] : pc + 6'd1;
```

Skeleton:

```verilog
always @(posedge clk)
  if (!rst_n) begin
    // clear (5.3)
  end else if (tick) begin
    if (dly != 0) dly <= dly - 5'd1;
    else begin
      // case (op): register updates (5.5)
      // pin writes (5.6)
      if (!stall) begin wc <= 0; dly <= post; if (!hold) pc <= /* above */; end
    end
  end
```

### 5.5 What each instruction changes

| op | On the tick it runs |
| ---: | --- |
| 0 `jmp` | If taken and the condition is x or y, decrement it |
| 1 `wait` | Timed only: on finish `b` = level matched; on a miss `wc` + 1 |
| 2 `set` | Pins only |
| 3 `out` | Take `osr[7]` (msb) or `osr[0]` (lsb), shift, fill with 0. `par` ^= bit. `ocnt` − 1 if not 0 |
| 4 `in` | Bit = pin XOR `inv`. msb: shift `isr` left, bit in at 0. lsb: shift right, bit in at 7. `b` = bit, `par` ^= bit, `icnt` + 1 |
| 5 `ld` | x or y = `a[6:0]` |
| 6 `pull` | With a host byte: pulse `tx_pop`, load osr (`ocnt` = 8), x or y; `par` = 0 |
| 6 `push` | Pulse `rx_push` with the old `isr`; clear `isr`, `icnt`, `par` |
| 7 `ctl` | Table in 3.2 |

Host pulses come straight from `tick && dly == 0` and the decoded word: `tx_pop` only when `tx_valid`; `rx_push` for `push` and `push b`; `rx_data` is `{7'b0, b}` for `push b`, else `isr`.

### 5.6 Pin writes, in priority order

1. **`set`**: level → drive the pin at that level. `z` → stop driving, keep the stored level. `both`: the same on the next pin (7 wraps to 0).
2. **`out`**: drive the bit. `od`: a 0 drives low, a 1 lets go. `pair`: the next pin gets the opposite bit, driven.
3. **Side-set last**, so it wins on a shared pin. Enabled by the old `sen`. It writes on every try of an instruction, stalled or not, but not on delay ticks. With `od`: `side 0` drives low, `side 1` lets go.

**Check by hand.** With `osr = 0x81`, `ocnt = 8`, `par = 0`, the word `7384` drives pin 4 high, shifts `osr` to `0x40`, sets `par = 1`, leaves 7 bits and keeps `pc`. `dly` = 19. After 19 delay ticks it runs again and drives 0. On the 8th run `pc` moves on; the last bit still gets its full delay.

### 5.7 Pin cleaning (`src/pin_sync.v`)

An input can change right at a clock edge and leave a flip-flop undecided for a moment (metastability). If two parts of the engine read it then, they can disagree. Two flip-flops in a row give it a whole clock to settle. The cost is 2 clocks of delay (2.4). `test/testbenches/tb_pinsync.v` checks exactly 2; a 1- or 3-flip-flop version fails.

### 5.8 Size and speed

| Measured | Value | When |
| --- | --- | --- |
| Generic cells (Yosys 0.52) | 3,241 | Current RTL, with the six additions |
| Flip-flops | 1,130: 1,024 memory, 100 engine, a 6-bit copy of `pc` Yosys adds at the memory | Current RTL |
| Time to spare per clock, slowest corner | 4.58 ns at 60 MHz | GitHub chip build of `30d593e`, with the six additions |
| Area | 12.4% of the 8x4 tiles | Same build |

The slowest path is the memory read: `pc` → 64-way read → decode → next register values. If an addition breaks timing, the fix is a fetch stage (read memory a clock early). Programs do not change, because they count ticks, not clocks.

## Part 6. The chip around the engine (`src/project.v`)

- **Engine pins:** `uio[7:0]`, straight from `pin_out` and `pin_oe`; inputs through pin cleaning.
- **Temporary loader** (until the host link, D-02): SPI mode 0 on `ui[0]` SCK, `ui[1]` COPI, `ui[2]` CS (active low). The chip samples SCK with its own clock, so SCK must be at most clock / 10 (6 MHz).
- **Outputs:** `uo[0]` CIPO, `uo[1]` host byte waiting, `uo[2]` engine byte waiting, `uo[3]` run.

One transfer per row, CS low, CS high between rows:

| Bytes (hex) | Does |
| --- | --- |
| `01 hi lo hi lo ...` | Program words from slot 0. Send all 64 in one transfer: CS high resets the address. Stop the engine first |
| `02 hi lo` | Divider. `02 00 1A` = 26 |
| `03 01` / `03 00` | Start / stop |
| `04 xx` | A byte for `pull`. Wait until `uo[1]` is low |
| `05 00` | When `uo[2]` is high, read the pushed byte on `uo[0]`. Clears `uo[2]` |

Reset with CS high, release reset, load, set the divider, start.

## Part 7. Walk through `spi_to_uart`

[spi_to_uart.asm](../firmware/spi_to_uart.asm) reads one byte per SPI select and sends it as UART 8N1. Pins: 0 SCK, 1 MOSI, 2 MISO, 3 CS, 4 TX. No host after start.

| Slot | Word | Assembly | Ticks | Note |
| ---: | --- | --- | ---: | --- |
| 0 | `4000` | `set sck, 0` | 1 | |
| 1 | `4001` | `set mosi, 0` | 1 | |
| 2 | `400B` | `set cs, 1` | 1 | |
| 3 | `400C` | `set tx, 1` | 1 | UART idles high |
| 4 | `4003` | `next: set cs, 0` | 1 | Select |
| 5 | `A007` | `ld x, 7` | 1 | 8 passes |
| 6 | `4101` | `bit: set mosi, 0 [1]` | 2 | |
| 7 | `4108` | `set sck, 1 [1]` | 2 | Rising edge |
| 8 | `810A` | `in miso, msb [1]` | 2 | One bit into `isr` |
| 9 | `4000` | `set sck, 0` | 1 | Device shows its next bit |
| 10 | `0046` | `jmp x--, bit` | 1 | |
| 11 | `400B` | `set cs, 1` | 1 | |
| 12 | `E330` | `mov osr, isr` | 1 | The translation; sets 8 bits to send |
| 13 | `5304` | `set tx, 0 [19]` | 20 | Start bit |
| 14 | `7384` | `out tx, lsb, rep [19]` | 160 | 8 data bits |
| 15 | `530C` | `set tx, 1 [19]` | 20 | Stop bit |
| 16 | `0004` | `jmp next` | 1 | |

- One SPI bit is 8 ticks, one UART bit 20. One byte is `2 + 8×8 + 2 + 20 + 160 + 20 + 1 = 269` ticks.
- At `.div 1`: SPI 7.5 MHz, UART 3,000,000 baud. At `.div 26`: SPI 288 kHz, UART 115,385 baud.
- Try `0x96`: SPI brings in `1 0 0 1 0 1 1 0` (highest first); UART sends `0 1 1 0 1 0 0 1` (lowest first). Same byte.

Check your hand encoding:

```bash
node -e "const fs=require('fs'),e=require('./tools/engine.js');const p=e.assemble(fs.readFileSync('firmware/spi_to_uart.asm','utf8').replace(/\r/g,''));if(p.errors.length)throw Error(p.errors.join(', '));console.log(p.words.map(w=>w.toString(16).padStart(4,'0')).join(' '))"
```

The `.replace(/\r/g,'')` is needed on a Windows checkout: the assembler rejects Windows line endings.

## Part 8. Syntax

### 8.1 Verilog, as used in the engine

- `` `default_nettype none ``: an undeclared name is an error, instead of a silent new wire.
- `input wire [15:0] div`: 16 bits, numbered 15 (left) down to 0. No width means 1 bit.
- `reg [5:0] pc;` assigned in `always @(posedge clk)` becomes 6 flip-flops. `reg [15:0] mem [0:63];` is 64 words of 16 bits.
- `wire t = ...;` and `assign` are connections: no memory, always equal to the right side.
- `8'd5` is 8-bit decimal 5; `4'hF` hex; `1'b0` binary. An unsized `0` is 32 bits.
- `w[12]` one bit; `w[15:13]` three bits; `pin_in[pin]` a multiplexer; `{a, b}` joins bits.
- `!x` logical NOT; `~x` bitwise NOT; `&&`, `||` logical; `&`, `|`, `^` bitwise; `c ? a : b` a 2-way multiplexer.
- Arithmetic wraps to the width: `6'd63 + 1` is 0.
- `x <= v;` (nonblocking): every right side uses the values from before the edge, then all registers change together. If one register is assigned twice at the same edge, the last one wins; side-set relies on this.
- `case (op) ... default: ; endcase` picks a branch; `default: ;` does nothing.
- `for (i = 0; i < 8; i = i + 1)` builds 8 copies of hardware side by side. It is not a loop in time.

### 8.2 Assembly

```
label:  instruction operands, flags   side 0  [n]   ; comment
```

- Numbers are decimal or `0x` hex. Case does not matter.
- `.div n`: clocks per tick. `.pin name n`: names a pin. `.side name n [od]`: side-set pin, before the first instruction.
- All instructions are in 3.2. `ctl` forms take no `[n]`. A timed `wait` takes no `[n]` either: N (1-32, or 1-16 with side-set) goes in the delay bits.

## Part 9. Build and test

Run from the repository root in Bash (WSL on Windows: `cd /mnt/d/protocol-emulator-asic`). Needs Node.js and Icarus Verilog; Verilator for lint, Yosys for size, Python with venv for the chip test.

```bash
sudo apt install nodejs iverilog verilator yosys make python3-venv
```

**1. Everything for the engine** (before every push):

```bash
bash test/run.sh
ENGINE_V=sandbox/my_core.v bash test/run.sh    # your own rebuild
```

| Stage | Checks |
| --- | --- |
| 1 | `spi_to_uart` on the simulator against separate SPI-device and UART-receiver models, all 256 bytes, `.div 1` and `.div 26` |
| 2 | Verilog against the simulator, every register after every tick: `spi_to_uart` at 5 dividers, then 400 random programs. Then broken copies of the Verilog, each of which must be caught (skipped for your own file) |
| 3 | Reset, stop and start, loading, divider (`tb_control.v`) |
| 4 | Pin cleaning (`tb_pinsync.v`) |
| 5 | Lint, if Verilator is installed |

Look for `ALL ENGINE TESTS PASS`. On a mismatch, find the first differing trace line. A wrong `pc` points at stall, hold or jump. A right `pc` with a wrong pin points at shift direction, `pin_oe` or side-set priority.

**2. The 100 protocol programs:**

```bash
node verification/run.js --quick     # simulator against device models
node verification/verilog.js         # the same programs on the Verilog, tick by tick
```

**3. The whole chip through its loader** (cocotb; currently UART send, UART receive, SPI at 15 MHz):

```bash
python3 -m venv ~/.venvs/polyglot && source ~/.venvs/polyglot/bin/activate
python -m pip install -r test/requirements.txt
(cd test && make -B && python -m cocotb_tools.check_results results.xml)
```

**4. Size:**

```bash
yosys -p 'read_verilog src/polyglot_core.v; synth -flatten -top polyglot_core; stat'
```

## Part 10. Board and chip

- **FPGA:** [fpga/build.tcl](../fpga/build.tcl) builds for the GW5AST-138C (Tang Mega 138K with the NEO dock): `(cd fpga && gw_sh build.tcl)`. The wrapper [board_top.v](../fpga/board_top.v) runs at 50 MHz and brings out only engine pin 0, as the serial port; other engine inputs read back their own drive, or 1. `spi_to_uart` needs pins 0-4 with MISO coming in on pin 2, so the wrapper and pin file must change first.
- **Chip:** [info.yaml](../info.yaml) lists the sources; [src/config.json](../src/config.json) sets the 16.666 ns clock. On GitHub, run the `gds` workflow on a branch: layout for IHP SG13CMOS5L, precheck and gate-level simulation.

## Glossary

| Word | Meaning |
| --- | --- |
| Cell | One gate or flip-flop after synthesis |
| `ctl` | op 7: sub-operation in bits 11-8, operand in bits 7-0 |
| Divider | Turns 60 MHz clocks into ticks |
| Flip-flop | Stores one bit; changes only on a clock edge |
| Lockstep | Running the Verilog and the simulator side by side, comparing after every tick |
| Metastability | A flip-flop caught at a change, undecided for a moment |
| Multiplexer | A switch that picks one of several inputs |
| Open drain (`od`) | Can pull low or let go, never drive high |
| `osr` / `isr` | Send / receive shift registers |
| RTL | Verilog that describes registers and the logic between them |
| Side-set | Every instruction also sets one chosen pin in the same tick |
| Stall | An instruction tried again every tick until its condition holds |
| Synthesis | Turning Verilog into gates and flip-flops (Yosys) |
| Tick | One engine step: every `div` clocks |
