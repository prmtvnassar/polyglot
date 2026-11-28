# Stage 1: the engine we are building

One small engine runs a short program. The program switches pins on and off and reads them, with exact timing. Load a different program and the same hardware speaks a different protocol.

This page is the contract between the two of us:

- **Rohan** writes the programs (assembly) for UART send, UART receive, SPI and I2C.
- **Youssef** writes the Verilog that runs them.

The starting point is the trial engine (reference Verilog in `test/engine/reference/te16_core.v`, assembler and simulator in `tools/engine.js`). Sections 1 to 7 describe it exactly as it is, and it is fully tested (section 8). Your own versions and your own twist go on top of it (sections 9 and 10).

## 1. What the engine has

| Part | Size | Job |
| --- | --- | --- |
| Program memory | 64 instructions, 16 bits each | Holds the program |
| Program counter | 6 bits | Which instruction is next |
| Delay counter | 5 bits | Counts down the hold time after an instruction |
| `x`, `y` | 8 bits each | Loop counters |
| Send register | 8 bits | The byte being sent, one bit at a time |
| Receive register | 8 bits | The byte being received, one bit at a time |
| `b` | 1 bit | The last bit that was read from a pin |
| Pins | 8 | Each has a value and a "drive or let go" switch |
| Divider | 16 bits | Sets how long one tick is |

## 2. How time works

- The chip clock is 60 MHz, so one clock is 16.7 nanoseconds.
- The divider counts clocks. Every `div` clocks it makes one **tick**.
- The engine does one thing per tick.
- Every instruction takes **1 tick plus its delay** (delay is 0 to 31).
- Some instructions **stall**: they repeat every tick until what they are waiting for happens. Nothing changes during a stall.

Worked example, UART at 115,200 bits per second:

- One bit lasts 60,000,000 / 115,200 ≈ 521 clocks.
- 14 × 37 = 518 is close (0.55% fast; UART tolerates a few percent). So set the divider to 37, and make every bit last 14 ticks.
- `set tx, 0 [13]` drives the line low and holds it: 1 + 13 = 14 ticks. That is one bit.

## 3. The instruction word

Every instruction is one 16-bit number.

```
bits 15-13   bits 12-8   bits 7-0
which        delay       details
instruction  0 to 31     (depends on the instruction)
```

In the details field, the pin number is always bits 2-0, and bit 3 is always the "which way" bit.

## 4. The seven instructions

| Number | Written as | What it does |
| --- | --- | --- |
| 0 | `jmp label` | Go to `label` |
| 0 | `jmp x--, label` | If `x` is not 0: subtract 1 and go to `label`. Same for `y--` |
| 0 | `jmp b, label` | Go to `label` if the last bit read was 1 |
| 1 | `wait 0, pin` or `wait 1, pin` | Stall until the pin reads that level |
| 2 | `set pin, 0` / `set pin, 1` / `set pin, z` | Drive low, drive high, or let go |
| 3 | `out pin, lsb` or `out pin, msb` | Put the next bit of the send register on the pin |
| 3 | `out pin, msb, od` | Same, but a 0 pulls the line low and a 1 lets go (for I2C) |
| 4 | `in pin, lsb` or `in pin, msb` | Read the pin into the receive register, and copy it to `b` |
| 5 | `ld x, n` or `ld y, n` | Load a counter with a number from 0 to 127 |
| 6 | `pull` | Take the next byte from the host into the send register. Stalls if there is none |
| 6 | `push` | Give the receive register to the host, then clear it |
| 7 | (not used) | Stops the engine. Kept free for later |

Add `[n]` at the end of any line to hold for `n` extra ticks.

`lsb` means lowest bit first (UART). `msb` means highest bit first (SPI, I2C).

Two lines at the top of a program are settings, not instructions:

- `.div 37` sets the divider.
- `.pin tx 0` gives pin 0 the name `tx`.

### Exact bits (for the Verilog)

| Instruction | Bits 7-0 |
| --- | --- |
| `jmp` | 7-6: condition (00 always, 01 `x--`, 10 `y--`, 11 `b`). 5-0: address |
| `wait` | 3: level. 2-0: pin |
| `set` | 4-3: mode (00 low, 01 high, 10 let go). 2-0: pin |
| `out` | 4: `od`. 3: 1 = `msb`. 2-0: pin |
| `in` | 3: 1 = `msb`. 2-0: pin |
| `ld` | 7: 0 = `x`, 1 = `y`. 6-0: value |
| `pull` / `push` | 0: 0 = `pull`, 1 = `push` |

Bits not listed must be 0.

## 5. Rules that are easy to get wrong

- **Loops run one more time than the number you load.** `ld x, 7` then `jmp x--, bit` runs the loop 8 times.
- **A counter only goes down when the jump is taken.** It stops at 0.
- **The delay starts after the instruction finishes.** `wait 1, scl [3]` waits until the line is high, then holds 3 more ticks.
- **A delay on `jmp` applies whether or not it jumps.**
- **`wait` looks for a level, not a change.** To catch a falling edge, use `wait 1` then `wait 0`.
- **Pins are seen slightly late.** A change on a pin is noticed on the next tick at the earliest.
- **`pull` overwrites.** Any bits left in the send register are lost.
- **`push` never waits.** If the host is not ready, the byte is lost.
- **`jmp b` only tests for 1.** Arrange the code so the 0 case falls through.
- **There is no timeout.** A `wait` on a stuck line waits until reset.
- **The program counter wraps from 63 to 0.** A program must end with a `jmp`.

## 6. What must exist around the engine

The engine alone is not a chip. These six things sit outside it. All are Verilog work except where noted.

| Thing | What to build | Why |
| --- | --- | --- |
| Pin cleaning | Two flip-flops in a row on each of the 8 input pins, before the engine sees them | A pin can change at the exact moment the clock rises. Without this, different parts of the engine can see different values |
| Pin drivers | Connect the engine's 8 values to `uio_out`, its 8 "drive" switches to `uio_oe`, and `uio_in` to the pin cleaning | Tiny Tapeout gives 8 two-way pins. Only these can both send and receive |
| Pull-up resistors | On the board, on the I2C lines (not Verilog) | On I2C nobody drives high. The resistor makes a released line read 1 |
| Byte queues | A small queue each way between host and engine. The host must grab a received byte on the same clock edge the engine hands it over | That same edge clears the receive register |
| Program loading | Stop the engine, write all 64 instructions, then start it | Reset does not clear program memory. On a real chip it starts with random contents |
| Host link | Some way for the host to load a program, set the divider, start and stop, and move bytes | **Not decided yet.** The engine's raw connections need 23 wires for loading alone, which the chip does not have |

One more thing to check, not build: the engine does everything for one instruction inside a single 16.7 nanosecond clock. Nobody has measured whether that fits. The first FPGA build will tell us.

## 7. Memory: what the 16 bits cost

- Width (16 bits) and depth (64 instructions) are two separate choices.
- 64 × 16 = 1,024 bits. Built from flip-flops that was about 3.2 tiles at the old, smaller tile size; we now have 32 larger tiles (8x4).
- Memory is most of the engine: 1,024 of its 1,106 flip-flops.
- Each extra bit of width costs 64 more flip-flops. Doubling the depth doubles the memory.
- The largest program (I2C read) uses 51 of the 64, so 64 is the smallest size that works. 32 would not.

For the sprint: keep 64 × 16 in flip-flops, inside `src/te16_core.v`.

## 8. The reference: what is tested and how

The reference is the known-good version. Do not edit it; copy from it.

| What | Where |
| --- | --- |
| Engine Verilog | `test/engine/reference/te16_core.v` |
| Assembler and software copy of the engine | `tools/engine.js` (edited directly) |
| Five programs | `firmware/` (the tested originals are in commit `784b0dc`) |
| Tests | `test/engine/` |
| Run and edit programs in a browser, nothing to install | `ref-only-learning/sim.html` |

| Program | Does | Instructions |
| --- | --- | --- |
| `uart_tx.asm` | UART send | 8 |
| `uart_rx.asm` | UART receive | 7 |
| `spi_master.asm` | SPI, send and receive together | 13 |
| `i2c_master.asm` | I2C write | 28 |
| `i2c_read.asm` | I2C read from a register | 51 |

The seven instructions cover all three protocols with no additions. Only one program is loaded at a time.

Run every test with one command (needs `node` and `iverilog`):

```
bash test/engine/run.sh
```

What it checks:

| Test | What it proves |
| --- | --- |
| Programs | Every byte value, 0 to 255, goes through every program and arrives correctly at a separate model of the other device. UART send: every bit is exactly 14 ticks. UART receive: works when the sender's clock is 5% fast or slow. SPI: data is steady around every clock edge. I2C: all 128 addresses, a target that holds the clock low for 0 to 20 ticks, a target that refuses at each possible point, and the 100 kHz timing rules |
| Verilog against the software copy | Both run the same program with the same pin inputs. Every register is compared after every tick. Covers the five programs and 400 random programs (5,000 were run once: 3.2 million ticks, no difference) |
| Broken copies | 32 copies of the Verilog, each with one deliberate bug. The tests catch all 32, which shows the tests can fail |
| Control | Reset, stop and start, loading, and the divider at 0 to 5 and at its largest value, 65,535 |
| Lint | No warnings. Synthesis gives 1,106 flip-flops and no latches |

Known limits:

- The number of bytes in an I2C transfer is written into the program (`ld y`). A different count means a changed program.
- If an I2C target does not answer, the program stops that transfer and starts the next one with whatever byte the host sends next. The host must not send the next transfer's bytes early.
- `sim.html`'s built-in I2C target only accepts writes, so it cannot show `i2c_read.asm` working. The tests can.
- UART cannot send and receive at the same time with one engine.
- Nothing here has run on real hardware. Section 6 is not built.

## 9. Where your own work goes

| Yours | Folder | Start from |
| --- | --- | --- |
| Programs (Rohan) | `firmware/` | The five programs already there; edit them in place |
| Engine Verilog (Youssef) | `src/` | `test/engine/reference/te16_core.v` |
| Assembler and software copy, only if you change the instructions | `tools/engine.js` | Edit it in place |

The same tests run on your versions. Point them at your files:

```
bash test/engine/run.sh                                      # programs in firmware/
ENGINE_V=src/te16_core.v               bash test/engine/run.sh
ENGINE_JS=other/engine.js            bash test/engine/run.sh   # default is tools/engine.js
```

They can be combined. Programs always come from `firmware/` (or `FIRMWARE=` another folder); an engine not set uses the reference, so each of you can test alone before the other is finished.

Rules the tests rely on:

- **Programs** keep the five file names and pin numbers of the originals. `i2c_read.asm` keeps one `ld y, 1 ` line for the byte count.
- **Verilog** has a top module named `te16_core` with the same connections as the reference, and registers named `pc`, `dly`, `x`, `y`, `osr`, `isr`, `b` and `mem`. Splitting it into several files is fine.
- **Assembler and software copy** keep the same function names as `engine.js`.

Order of work:

| Step | Rohan | Youssef |
| --- | --- | --- |
| 1 | Make the five programs in `firmware/` your own, keeping `bash test/engine/run.sh` passing | Write your own engine in `src/`, until `ENGINE_V=...` passes |
| 2 | Pick the twist together (section 10) | Pick the twist together |
| 3 | Add the twist to the assembler and software copy; write a program that uses it | Add the twist to the Verilog; build section 6 |
| 4 | Run all tests with all three settings | Run all tests with all three settings |
| 5 | Tang board, together | Tang board, together |

Fastest way to see real pins move on the board: build one program into the FPGA image first, then add the host link.

## 10. Your own twist

`ref-only-learning/choices.html` lists every open design choice in detail. This is the short version: what room is left, and what each twist costs.

### Room left in the instruction word

These bits mean nothing today. Using them breaks no existing program.

| Where | Free |
| --- | --- |
| Instruction 7 | All of it: 13 bits |
| `pull` / `push` | 7 bits |
| `wait` | 4 bits |
| `in` | 4 bits |
| `set` | 3 bits, and one unused mode |
| `out` | 3 bits |

### Twists that fit in the free room

The five reference programs keep passing unchanged. These are the safe ones.

| Twist | What it gives | Where it goes |
| --- | --- | --- |
| Load a counter from a host byte | The host says how many bytes to send or read. Removes the fixed byte count | Spare bits of `pull` |
| Test a pin without shifting | Check a UART stop bit, or a busy line, without disturbing the byte being received | Spare bit of `in` |
| Ask "is there a host byte waiting?" | A program can do something else instead of stalling | Spare bits of `pull` |
| Timeout on a stall | A stuck bus raises a fault the host can see, instead of waiting forever | No new instruction. A counter and a fault flag |
| "Never drive high" setting per pin | A program bug cannot short an I2C bus. Easy to prove | No new instruction. 8 flip-flops |
| `push` waits when the host is not ready | No lost bytes | No new instruction. One extra input to the engine |
| Status the host can read | Running, waiting on a pin, waiting on the host, stopped, fault | No new instruction |
| Capture: record when pins change | A bus sniffer. Uses a lot of memory | Instruction 7 |

### Twists that change the word layout

Every program must be assembled again, and some must be rewritten. Do these only with a measured reason.

| Twist | What it gives | What it costs |
| --- | --- | --- |
| Set a clock pin as a side effect of any instruction | SPI bit loop drops from 5 instructions to about 3, so SPI runs faster | Takes 2 of the 5 delay bits. Every program's timing must be redone |
| More jump conditions | Jump on a pin, or on a comparison | Takes a bit from the jump address, which leaves 32 instructions. I2C read needs 51, so it no longer fits |
| Wider instruction word | Room for everything | 64 more flip-flops per extra bit |
| More or fewer instructions in memory | 128 fits several programs at once | Memory is already most of the area |

### Twists outside the engine

No change to programs or instructions.

| Twist | What it gives |
| --- | --- |
| A second engine | UART send and receive at the same time, or two protocols at once |
| Denser memory | Smaller chip area for the same program size |
| Glitch filter on input pins | Ignores short spikes, which fast I2C requires |
| Start address set by the host | Several small programs loaded at once, switched with one command |

### How to add a twist

1. Add the new behaviour to the assembler and the software copy in `tools/engine.js`. `ref-only-learning/sim.html` loads it directly, so it picks up the change on reload.
2. Add the same behaviour to your Verilog in `src/`.
3. Write a program in `firmware/` that uses it.
4. Run the tests with all three settings.

The random-program test fills the unused bits with random values, except the bits instruction set v1 uses (section 11): those are cleared until the Verilog has v1, then the mask in `test/engine/lockstep.js` comes out.

## 11. Instruction set v1 (proposal, branch `youssef/isa-v1-usb-ethernet`)

Not agreed with Rohan yet (D-06). Everything here lives in bits v0 leaves at 0, plus instruction 7 (v0's halt). A v0 program assembles to the same words and runs the same way on the v1 engine; the five original programs and the reference stay valid. Findings behind each addition: `docs/results.md`, "Instruction set v1". Sourced protocol facts: `docs/usb-ethernet-facts.md`.

**Goal: the host computer does no protocol work.** It sends payload bytes and counts and reads results. Checksums, line coding, inserted bits, framing, timing, link pulses and keep-alives all happen on the chip. The one exception: a USB answer includes its 2 CRC bytes (already checked) before the status byte.

### Additions to the seven instructions

| Written as | Bits | What it does | Why |
| --- | --- | --- | --- |
| `.side pin N [od]`, then `side 0`/`side 1` on every line | bit 12 (delays become 0-15) | Every instruction also sets that pin, in the same tick, also while it stalls; it wins over the instruction's own write. With `od`, `side 1` lets go. The assembler puts the set-up instruction (ctl 10) in slot 0 | The clock pin no longer costs instructions: SPI and I2C bit loops go from 5 instructions to 3 |
| `out pin, dir, pair` | `out` bit 5 | Also drives pin+1 with the opposite level | USB D-/D+ and Ethernet TD+/TD- must switch in the same tick |
| `out ..., crc` / `in ..., crc` | `out` bit 6 / `in` bit 4 | The bit also goes into the CRC unit | Checksums on the chip |
| `out ..., rep` | `out` bit 7 | Repeats until OSR is empty (`ocnt` = 0). `pull` and `mov osr` set 8 bits, `bits n` sets n, `mov osr, crc` sets what is left of the CRC | One instruction sends a byte: UART send 8 to 6 instructions, and USB fits in 64 |
| `in ..., rep` | `in` bit 5 | Repeats until a byte is complete (or, receiving NRZI, the end of packet) | The same, receiving |
| `set pin, v, both` | `set` bit 5 | Also sets pin+1 the same way, in the same tick | USB end of packet and Ethernet idle without a one-tick glitch (measured: a K bit 61 ticks long) |
| `wait lvl, pin, N` | `wait` bit 4; the delay field holds N - 1 | Gives up after N ticks (1-32, or 1-16 with side-set); b = 1 if the level came | A stuck line no longer hangs a program; USB answer timeout |
| `wait change, pin [, N]` | `wait` bit 5 | Waits for the opposite of the last level read or sent. With a bit clock, the next sample is set half a bit later | USB start of packet |
| `pull x`, `pull y` | `pull` bits 2-1 | Loads a counter (8 bits) from the host | Byte counts come from the host, not the program |
| `pull [x\|y], nowait` | `pull` bit 3 | Never stalls; b = 1 if a byte came (the register is untouched otherwise) | Keep-alive and link-pulse timers keep running while waiting for the host |

### Instruction 7: `ctl`

Bits 11-8 pick the sub-operation, bits 7-0 are its operand, bit 12 is the side-set value. No delay.

| Sub | Written as | What it does |
| --- | --- | --- |
| 0 | `mov osr, n` | OSR = n, 8 bits to send |
| 1, 2 | `mov x, n` / `mov y, n` | Load a counter with 0-255 |
| 3 | `crc usb5` / `usb16` / `eth` / `off` | Start the CRC unit: CRC-5/USB, CRC-16/USB, CRC-32 (RevEng catalogue parameters) |
| 4 | `crcok` | b = 1 if the CRC unit holds the value left after a correct message plus its CRC, or if nothing went in since `crc` |
| 5 | `mov osr, crc` | OSR = the next 8 CRC bits, inverted, lowest first; sets how many bits to send |
| 6 | `code mode, P [, level]` | Line coder: `none`, `nrzi`, `manchester`, `hunt`. P = ticks per bit (0 = no bit clock). Level: the starting line level (default 1) |
| 7 | `bits n` | Send only n bits from OSR (with `rep`) |
| 8 | `eop pin` | USB end of packet on pin and pin+1: waits for the bit clock, inserts a last 0 if one is due, SE0 for 2 bits, J for 1 bit, then lets go |
| 9 | `push b` | Pushes 0 or 1 (a status) to the host |
| 10 | (from `.side`) | Side-set: on, pin, open drain |
| 11-15 | | Reserved. The Verilog gives them no meaning (they run as a step that does nothing); the simulator stops on them. Do not use |

### The line coder and bit clock

- **Bit clock.** With P > 0, every `in` and `out` waits until P ticks have passed since the last one. Loop overhead between bits is free as long as it is under P ticks. A waiting `in` that sees its pin differ from what the last `in` saw re-centres: the sample comes half a bit later.
- **NRZI (USB).** `out`: a 0 flips the line, a 1 keeps it. After six 1s the next `out` sends an inserted 0 first and uses no data. `in`: 1 if the line did not change; inserted 0s are dropped; every 8 bits go straight to the host; b = 1 on SE0 (pin and pin+1 both low). `hunt` first skips a USB SYNC.
- **Manchester (Ethernet).** `out` sends the opposite of the bit first and changes the line half a bit clock later.

### The programs (`firmware/v1/`)

| Program | Slots (v0) | Speed (v0) | The host sends |
| --- | --- | --- | --- |
| `uart_tx.asm` | 6 (8) | 3,000,000 baud at `.div 1` (115,200) | bytes |
| `uart_rx.asm` | 5 (7) | 3,000,000 baud; sender clock -4.75% to +5.25% | nothing |
| `spi.asm` | 15 (13) | 15 MHz (3.75 MHz) | byte count, bytes |
| `i2c_write.asm` | 19 (28) | 1 MHz, 400 kHz or 100 kHz by `.div` (100 kHz) | byte count, address, data |
| `i2c_read.asm` | 39 (51) | the same | address, register, address, byte count |
| `usb.asm` | 53 (none) | 1.5 Mbit/s, low speed, host side | kind, PID, fields |
| `eth_tx.asm` | 42 (none) | 10 Mbit/s, 10BASE-T, sending only | length, frame |

**Pins are seen late on the chip.** `pin_sync.v` adds 2 clocks, so at `.div 1` the engine sees a pin 3 ticks after it changes. The v1 tests and pages simulate this (`chipLat` in `tools/engine.js`). It is why `spi.asm` reads each MISO bit one bit later.

**The host link is now the limit.** At 10 Mbit/s Ethernet needs a byte every 48 clocks; the temporary loader moves one in about 185. The chip test runs Ethernet at `.div 8` for that reason. D-02 must fix it.

Room left after v1: `pull`/`push` 4 bits, `in` 2, `wait` 2, `set` 2 and one mode, ctl sub-operations 11-15. The reserved `set` mode 3 and ctl 11-15 have no meaning in the Verilog; the random-program test leaves them out.

Tests: `test/engine/v1.test.js` (programs against independent models), `test/engine/lockstep.js` (the Verilog against the model, every register every tick, including random v1 programs), `test/engine/v1_broken.js` (31 broken copies of the v1 Verilog, each caught), and the chip test (`test/cocotb_test.py`: Ethernet with Python's own CRC-32, SPI at 15 MHz). To watch the programs run: `node tools/watch.js all`, or `ref-only-learning/sim.html`.
