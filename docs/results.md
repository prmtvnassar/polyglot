# Results

Every measured number: what was tested, how, the number, pass or fail. Newest last. A finding goes here before the instruction set changes.

## `mov dest, src`: the engine could not translate between protocols (2026-12-05, Rohan)

**Finding.** No instruction copies one register into another, so a byte received on one protocol cannot be sent on another without the host. `isr` (filled by `in` from a pin) has one way out: `push`, to the host. `osr` (emptied by `out` to a pin) has one way in from outside the program: `pull`, from the host. The host is the only bridge, so translation means a round trip chip, host, chip: slow, with unpredictable timing, and the host does the work. Shown by trying to write `firmware/v1/spi_to_uart.asm`: there is no instruction for the step between the SPI read and the UART send.

**Change.** `mov dest, src` copies `osr`, `isr`, `x` or `y` into any of them, in one tick. Encoding: `ctl` (op 7) sub-operation 3; operand bits 2-0 the source, bits 5-3 the destination (0 `osr`, 1 `isr`, 2 `x`, 3 `y`; 4-7 and bits 7-6 reserved). The source is left as it is. A `mov` into `osr` also sets 8 bits to send, as `pull` does, so `out ..., rep` sends the whole byte. In `tools/engine.js` first (R-30); the Verilog follows (Y-21).

| What | How | Number | Pass |
| --- | --- | --- | --- |
| `spi_to_uart.asm`: bytes from an SPI device go out as UART with no host in the loop | `test/programs.test.js`, the SPI device and UART receiver models, chip pin delay, `.div 1` and `.div 26` | all 256 byte values, 17 of 64 slots, nothing pushed to the host | Pass (simulator only) |
| The same program on the Verilog | `test/verilog.test.js` | skipped until the Verilog has `mov` (Y-21, Y-23) | - |

## USB and Ethernet cut, engine renamed, tests restructured (2026-11-28, Rohan)

**Why the cut.** The checksum unit, the line coder (NRZI with bit stuffing, Manchester, SYNC hunting), the bit clock, `eop`, `wait change` and `pull ..., nowait` were used only by `usb.asm` and `eth_tx.asm`. They are hardware for two protocols, which the competition brief warns against; they took the timing margin from 5.27 to 2.00 ns at 60 MHz; another entry already has a checksum unit; and our next tool, a protocol compiler for UART, SPI and I2C, would not use them. Neither program ever ran on hardware. Commit `a366702` has everything that was cut.

**What stayed.** The seven original instructions, side-set, `rep`, `bits`, `pair`/`both`, timed `wait`, `pull x`/`pull y`, `push b`, `mov osr|x|y, n`. The UART, SPI and I2C programs in `firmware/v1/` use only these, so none of them changed.

| What | How | Before | After | Pass |
| --- | --- | --- | --- | --- |
| Engine size | yosys 0.71 `synth -flatten` of the engine alone, memory included | 4,274 cells, 1,186 flip-flops | 3,654 cells (-14.5%), 1,123 flip-flops | - |
| Engine flip-flops besides the 1,024 of memory | same | 162 | 99 | - |
| Whole chip top | same, top `tt_um_prmtvnassar_protocol_emulator` | 4,750 cells, 1,276 flip-flops | 4,086 cells, 1,213 flip-flops | - |
| Original programs | `test/programs.test.js` | 42,662 checks | 42,662 checks | Pass |
| v1 programs (UART, SPI, I2C) | same | 5,235 checks (with USB, Ethernet, checksums) | 4,873 checks: the same checks minus the cut programs | Pass |
| Verilog against the simulator | `test/verilog.test.js` | 16 program cases, 400 random programs | 12 program cases (8,030 ticks per divider), 400 random programs (280,000 ticks), every register every tick | Pass |
| The original instructions, unchanged | the old reference Verilog against the edited simulator, before the reference was retired | 32 of 32 broken copies, 259,675 random ticks | the same numbers | Pass |
| Broken copies | `test/verilog.test.js` | 35 on `src/` (v1 features only) + 32 on the reference only | 45 on `src/polyglot_core.v`: 31 original instructions, 14 v1 | Pass, 45 of 45 caught |
| Chip test | `cd test && make` (cocotb 2.0.1, Icarus 12) | 4 of 4 (with Ethernet) | 3 of 3: UART send, UART receive, SPI at 15 MHz | Pass |
| Lint | Verilator 5.054 `-Wall`, engine and chip top | clean | clean | Pass |
| Chip build, precheck, gate-level test | GitHub `gds` job | passed on `a366702` | not run yet: runs on the next push | - |

**Rename.** The engine is `polyglot_core` everywhere: `src/polyglot_core.v`, module `polyglot_core`, the JavaScript global in `tools/engine.js`, the FPGA build name, and every document. Generated pictures in `docs/images/` keep their content and take the new name.

**Tests restructured.** One folder, one command (`bash test/run.sh`): `programs.test.js` (was `engine/programs.test.js` and `engine/v1.test.js`), `verilog.test.js` (was `engine/lockstep.js` and `engine/v1_broken.js`), `common.js`, `testbenches/`. The reference engine (`test/engine/reference/`) is retired: its job was to let each of us test alone, and that is over. Its 32 broken copies only ever tested the reference itself, so they were rewritten for `src/polyglot_core.v` (the reserved-halt and set-mode-3 cases no longer apply). The full run takes 30 seconds, was about 3 minutes on `src/` plus a second run on the reference.

## Branch `rtl-redone`: the v1 engine rewritten to the minimum (2026-11-28)

`src/polyglot_core.v` rewritten from scratch: 195 lines, was 626 plus `polyglot_core_imem.v` (23). Same instruction set for every defined encoding, same connections and register names; every program and every random program gives the same registers on every tick as `tools/engine.js`. Yosys generic cells (`synth -flatten`, memory included): 3,621, was 4,867 (-26%); flip-flops 1,186, was 1,190.

| Change | Why it is safe | Cells after |
| --- | --- | --- |
| One clocked block instead of a next-value copy (`n_x`) of every register; memory back inside the engine (no `polyglot_core_imem.v`, no simulation-only copy) | Same behaviour on every tick (lockstep) | 4,144 |
| Divider counts down from `div` (tick at 1 or 0) instead of up with a 16-bit `>=` | Same tick times for any fixed `div`, 0 still acts as 1. Only lowering `div` while running differs: the tick comes when the old count ends, not at once | 4,024 |
| Timed wait gives up at `wc == d`, not `wc >= d` | `wc` is 0 when every wait starts and only a timed wait counts it | |
| eop's 2-bit time `{bp - 1, 1}` instead of a second subtractor | Same number, 2 × bp - 1 | 4,006 |
| `mov osr, crc` counts CRC bytes left (3 bits), not bits (6) | Same bit counts: 5, 8 8, 8 8 8 8, then 0 | |
| Pins written by one loop over the 8 pins (one decode per pin) instead of four variable-index writes | Same pins on every tick | 3,699 |
| Reserved encodings get no meaning: `ctl` 11-15 no longer halt, `set` mode 3 lets go | `docs/isa.md` lists them as room left; no program uses them. The random-program test now generates only defined encodings for engines other than the reference | 3,621 |
| No reset on `spin`, `sod`, `mpin`, `mpair` | Each is written together with the flag that makes it matter (`sen`, `mpend`) | |

The `firmware/v1/` programs, the same way (same host bytes and line timing; `v1.test.js`, lockstep and the chip test pass):

| Program | Slots | What went |
| --- | --- | --- |
| `spi.asm` | 16 to 15 | The deselect at the end is the one at the top (`jmp start` lands on it). CS rises 1 tick later |
| `usb.asm` | 57 to 53 | One `code nrzi` at `idle` instead of two (every path to `go` passes `idle`); the data loop tests at the top (no `jmp dcrc` round it); CRC-5 and the CRC-16 high byte share one `mov osr, crc` + `out`; the `crc` flag on SYNC and PID (both before `crc usb16`/`usb5` restart the unit) |
| `eth_tx.asm` | 46 to 42 | Frame end and link pulse both jump to the one `set tdp, 0, both` (their delays one shorter, so still 300 ns and 100 ns); the byte loop tests at the top. At a 256-byte boundary it now uses all 5 ticks between two bits |
| all seven | | Header comments cut to the host bytes, the speed and the reasons code cannot show; protocol background is in `docs/usb-ethernet-facts.md` and `ref-only-learning/engine-explained.md` |

No gain found in `uart_tx` (the idle `set` is needed: without it the line floats until the first byte, and moving the loop's `jmp` lengthens a data bit), `uart_rx`, `i2c_write`, `i2c_read`. Sending the byte count minus 1 from the host would save one more slot in `spi`, `i2c_write` and `i2c_read`; not done, since it changes what the host sends.

Measured and dropped (no gain): case-style `jmp` condition (+74), splitting the `pc` update (+1), choosing `rx_data` by opcode bits (+7), a full 32-bit CRC compare (+11; the CRC register never holds more bits than its width, so the top half is only compared for CRC-32). Kept although small: side-set on the same tick as `ctl 10` uses the new pin (4 cells, matches the simulator).

## Current state of this branch: the optimized core

`src/` on `youssef/y-09-fpga` is the **optimized core**: commits `1c25e4c`, `90fcfe1` and `cd3dfe1` on top of the Y-04 engine. It does exactly what the Y-04 engine did: the same instruction set, pins and loader commands. Every test passes on it: engine tests on `src/` with 2,000 random programs, 32 of 32 broken copies caught on the reference, lint, the chip test, and the gate-level test of the chip build.

The chip build (GitHub `gds` job, IHP sg13cmos5l, run `694a7fd`) passed every Tiny Tapeout check on this core: 0 layout-rule, LVS and antenna errors. Numbers in `docs/area.md`.

What was changed, and why:

| Change | Why it is safe | Why do it |
| --- | --- | --- |
| `x` and `y` are 7 bits, not 8 (`1c25e4c`) | `ld` loads only 7 bits and the counters only count down, so bit 7 was always 0 | 2 flip-flops and their logic gone |
| The divider uses one shared adder (`1c25e4c`) | The count never passes 65,534 | Less logic in a block every program uses |
| `set` and `out` write the pins with one expression each (`1c25e4c`) | Same result for every instruction (tick-by-tick tests) | Less select logic |
| Comments and one-use wires trimmed (`90fcfe1`) | No logic change; the netlist is the same | Barebone files to build the next features on: 289 to 275 lines |
| The loader writes each program word on the clock its low byte arrives; `prog_we` and `prog_data` removed (`cd3dfe1`) | The word is complete at that clock, so the two registers only delayed it | 17 flip-flops that held nothing new |
| No reset on `shift`, `cmd`, `hi`, `tx_buf`; commands 01 and 02 share one path (`cd3dfe1`) | Each of these is always written before it is read | Fewer reset wires and less logic |

What the chip build says about it (before: `1a1d4be`; after: `694a7fd`):

- Logic area down 3.5% (140,425 to 135,472 µm²), flip-flops 1,213 to 1,194.
- Slowest path 1.1 ns longer: about 79 MHz worst case instead of about 87 MHz, and 288 more timing-repair buffers. Yosys did not show this. It still leaves about 4 ns to spare at 60 MHz.
- Settled on 2026-11-26: the speed loss came from the 6x4 layout. At 8x4 and 60 MHz the optimized core reaches about 88 MHz worst case, the same as before the optimizer.

Tried and dropped: the memory written as 64 separate words, and smaller rewrites that gave no gain after synthesis. See the Decision log below.

## Instruction set v1: the findings behind it

Branch `youssef/isa-v1-usb-ethernet`. Each finding comes from writing a program and running it against an independent model of the other device (`test/engine/v1.test.js`). The additions are in `docs/isa.md` section 11; sourced protocol facts in `docs/usb-ethernet-facts.md`.

| Finding | Evidence | Addition |
| --- | --- | --- |
| On the chip the engine sees a pin 3 ticks after it changes at `.div 1` (2 clocks of `pin_sync.v` + 1), not 1 as the cycle model assumed | `src/project.v` feeds the engine through `pin_sync`. With the delay modelled, SPI at 4 ticks per bit reads each MISO bit one bit late | No instruction: the cycle model takes the delay (`chipLat`), and `spi.asm` reads one bit late on purpose |
| USB and Ethernet need two wires to change in the same tick | With one `set` per pin, the USB device model saw a K bit last 61 ticks instead of 60, and Ethernet started with a 1-tick level on the pair | `out ..., pair` and `set ..., both` |
| The clock pin costs instructions in every bit | SPI bit loop 5 instructions, I2C 5 | Side-set: SPI loop 3 instructions at 15 MHz (was 3.75), I2C 3 at up to 1 MHz (was 100 kHz) |
| Byte counts were written into the programs | Known limit (I2C read had `ld y, 1`; SPI raised select after every byte) | `pull x` / `pull y` |
| A USB receiver must re-centre on edges, but some bits have none (device clock up to 1.5% off) | A wait with no limit would hang on a run of equal bits | `wait ..., N` with a limit; `b` says whether the level came |
| The host computed CRCs, line codes and inserted bits, and timed link pulses and keep-alives | v1 first draft: the host sent pre-coded line bits | CRC unit, line coder with a bit clock, `rep`, `eop`, `pull ..., nowait` (instruction 7, `ctl`) |
| Loop overhead changed the bit time at chunk boundaries | Every USB chunk needed hand-balanced delays | The bit clock: `in`/`out` wait for the next bit, so overhead under one bit is free |
| A program must not need two host bytes in a row before sending | Chip test: Ethernet stalled 136 clocks after the start delimiter, because the loader holds one byte | `eth_tx.asm` takes the length before the preamble |

## Measurements

| Date | What | How | Number | Pass |
| --- | --- | --- | --- | --- |
| 2026-11-22 | Whole chip top, generic gates | yosys `synth -flatten` | 2,960 cells: memory 2,186, engine 592, loader 165. Memory kept whole (1,024 flip-flops) | - |
| 2026-11-22 | CI on `youssef/y-04-chip-pins` | GitHub: lint, chip test, engine tests (`src/` and reference), datasheet | All green | Pass |
| 2026-11-22 | Timing on a GW5AST-138 FPGA at 50 MHz (wrong board assumed; kept for comparison) | Gowin 1.9.12.04, GW5AST-LV138PG484AC1/I0 | Fastest clock 83.7 MHz; 8.0 ns to spare out of 20 | Pass |
| 2026-11-22 | Slowest path on the FPGA | Same build | Memory output to `pc` and `osr`: 11.6 ns, 7 logic levels | - |
| 2026-11-22 | Size on the FPGA | Same build | 250 logic cells (245 LUT, 5 ALU), 189 flip-flops, 1 block RAM, 43 pins. Under 1% of the FPGA | - |
| 2026-11-22 | Timing on the Tang Mega NEO FPGA at 50 MHz | `fpga/tang_mega_neo/build.tcl`, GW5AT-LV60PG484AC1/I0 | Fastest clock 111.5 MHz, 6 logic levels; 250 logic cells, 189 flip-flops, 1 block RAM (under 1%) | Pass |
| 2026-11-22 | Board chip ID | `programmer_cli --scan` | GW5AST-138C (ID 0x0001081B): a Tang Mega 138K core board on the NEO dock | - |
| 2026-11-22 | Whole chip plus board host (`fpga/board_top.v`), `2e7d90c` source | Gowin 1.9.12.04, GW5AST-LV138PG484AC1/I0, 50 MHz | 114.9 MHz, 6 levels, 11.3 ns to spare; 315 LUT, 52 ALU, 242 flip-flops, 1 block RAM | Pass |
| 2026-11-22 | Same, `1c25e4c` / `90fcfe1` | Same | 100.7 MHz, 8 levels, 10.1 ns to spare (memory output to `pin_oe` enable); 333 LUT, 52 ALU, 240 flip-flops, 1 block RAM | Pass |
| 2026-11-22 | Same, `cd3dfe1` | Same | 90.3 MHz, 6 levels, 8.9 ns to spare (memory output to `pin_oe` enable); 307 LUT, 52 ALU, 223 flip-flops, 1 block RAM | Pass |
| 2026-11-22 | `board_top` simulation, each commit above | iverilog, decode the serial pin at 434 clocks per bit | 40 counting bytes from 00, 0 breaks | Pass |
| 2026-11-22 | Chip build (IHP hardening) of the whole chip, before and after the optimizer | GitHub `gds` job, LibreLane 3.1.0.dev4, IHP sg13cmos5l, 20 ns clock. Details in `docs/area.md` | 11.6% of 8x4 used; slowest path allows about 87 MHz (79 MHz after the optimizer); 0 layout-rule, LVS and antenna errors; gate-level test passes | Pass |
| 2026-11-26 | Chip build at 8x4 and 60 MHz, optimized core (`3529de4`) | Local copy of the GitHub jobs (`~/harden/ci.sh`): LibreLane 3.1.0.dev4, PDK `89d42ee6`, 16.666 ns. Details in `docs/area.md` | 11.6% used; 5.27 ns to spare (about 88 MHz); precheck passes; 0 layout-rule, LVS and antenna errors; gate-level test 2 of 2; docs check and Tiny Tapeout's iCE40 build pass | Pass |
| 2026-11-26 | Instruction set v1 programs (`firmware/v1/`) | `node test/engine/v1.test.js`: independent models, chip pin delay | UART 3,000,000 baud all 256 bytes, receive -4.75% to +5.25%; SPI 15 MHz 256 bytes in one select; I2C write and read at 1 MHz, 400 kHz, 100 kHz with UM10204 minimums; USB low speed 60 IN transactions (device clock -1.5% to +1.5%, answer after 2 to 6.5 bits); Ethernet frames 64 to 119 bytes, CRC-32 good, 50 ns halves; 5,238 checks | Pass |
| 2026-11-26 | Instruction set v1 in Verilog (`src/polyglot_core.v`) | `lockstep.js` against `tools/engine.js`: every register every tick; `v1_broken.js`; chip test (`make`) | 15 program cases x 5 dividers and 2,000 random programs (1.33 million ticks, all 8 instructions) match; 31 of 31 broken copies caught; chip test 4 of 4 (Ethernet frame with the chip's CRC-32 equal to Python's, SPI at 15 MHz); lint clean | Pass |
| 2026-11-26 | Chip build of instruction set v1 (not committed yet, on `4db7dd2`) | Local copy of the GitHub jobs (`~/harden/ci.sh`), 16.666 ns. Details in `docs/area.md` | 13.7% used (was 11.6%); 1.74 ns to spare (about 67 MHz, was 88); precheck passes; 0 layout-rule, LVS and antenna errors; gate-level test 4 of 4; docs check and iCE40 build pass | Pass |
| 2026-11-22 | Bytes on the laptop serial port (COM6) | Image loaded to FPGA memory only (no flash), read COM6 at 9,600 to 3,000,000 baud, with and without DTR/RTS; also a test image with a fixed 0x55 pattern on U15 | 0 bytes at every speed, also for the fixed pattern: the debugger's serial bridge passes nothing | Fail |

Notes:

- The FPGA put program memory in a block RAM, giving the RAM its own copy of the next `pc` as its address. So the FPGA size says nothing about the chip, where memory is 1,024 flip-flops. Use the chip build for size.
- The same trick shows a memory with a clocked read (latches, SRAM) can work without an extra fetch stage, if it is addressed with the next `pc`. Relevant to D-04.
- FPGA timing is a rough check only. The chip build (`gds` job) gives the real number.

## Decision log

Design changes that keep behaviour the same (no instruction set, port or loader-command change). Yosys numbers are for the whole chip top: `synth -flatten`, then `stat` for cells and flip-flops and `stat -tech cmos` for transistors. The transistor estimate counts gates only, not flip-flops. Lines are total / code (not blank, not comment-only) in `src/*.v`. Tests: engine tests on `src/` with 2000 random programs, engine tests on the reference (32 of 32 broken copies caught), `tools/lint.sh`, and the cocotb chip test (2 of 2). All four passed on every kept row.

| Date | Change | Why | Cells | Flip-flops | Transistors | Lines | FPGA Fmax | Kept |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-11-22 | Starting point `2e7d90c` | - | 2,979 | 1,213 | 17,916 | 289 / 217 | 114.9 MHz, 6 levels; 315 LUT, 242 FF | - |
| 2026-11-22 | `1c25e4c`: `x`, `y` are 7 bits; the divider shares one adder; `set`/`out` pin writes as one expression each | Bit 7 of `x`/`y` is always 0; the count never passes 65,534; less select logic | 2,979 -> 2,897 | 1,213 -> 1,211 | 17,916 -> 17,182 | 289 / 217 (same) | 100.7 MHz, 8 levels; 333 LUT, 240 FF | Yes: chip gain; FPGA still 2x over 50 MHz |
| 2026-11-22 | `90fcfe1`: comment and one-use-wire trim in `polyglot_core`, `polyglot_core_imem`, `pin_sync` | Barebone files to build on | 2,897 -> 2,898 (noise) | same | same | 289 / 217 -> 275 / 216 | same netlist as above | Yes |
| 2026-11-22 | `cd3dfe1`: loader writes the word on the clock its low byte arrives (no `prog_we`/`prog_data` registers); no reset on `shift`, `cmd`, `hi`, `tx_buf`; commands 01 and 02 share one path | 17 flip-flops held nothing new; those 4 registers are always written before they are read | 2,898 -> 2,893 | 1,211 -> 1,194 | 17,182 -> 17,240 (17 fewer flip-flops not counted) | 275 / 216 -> 275 / 215 | 90.3 MHz, 6 levels; 307 LUT, 223 FF | Yes |
| 2026-11-22 | Memory as 64 separate words with an 8 x 8 write select | Write decode 154 -> 99 cells, and no 6-flip-flop copy of `pc` (see note) | 2,979 -> 2,914 | -6 | 17,916 -> 17,498 | +8 | 114.9 -> 51.0 MHz, 10 levels (no block RAM) | No: FPGA timing |
| 2026-11-22 | Memory with the 8 x 8 write select, kept as one array | Same idea, FPGA-friendly | 2,979 -> 4,085 | -6 | +520 | +4 | - | No: yosys cannot treat it as a memory any more |
| 2026-11-22 | Memory as 64 words, one address compare per word | Simpler code | -9 | -6 | -66 | +5 | - | No: the 8 x 8 select is smaller |
| 2026-11-22 | One shared pin-write select for `set` and `out` (on top of `cd3dfe1`) | One decoder for both | 2,893 -> 2,886 | same | 17,240 -> 17,204 | +5 | - | No: gain is within synthesis noise and it adds lines |
| 2026-11-22 | `jmp` condition as one line of `?:` instead of a `case` | Shorter | +70 | same | +148 | -6 | - | No: bigger after synthesis |

Notes:

- Yosys folds `pc` into the memory read port and keeps a second 6-bit copy of it (`rdreg`). On the FPGA that copy is what lets the memory go into block RAM. On the chip it is 6 wasted flip-flops, and it goes away only if the memory is written as separate words, which costs the FPGA its timing (row above).
- Divider: the 16-bit compare must stay, because the host can change `div` while the engine runs. An equality compare or a down-counter would behave differently in that case.
- FPGA runs (round 1, by the FPGA runner agent, Gowin 1.9.12.04, GW5AST-138C, 50 MHz constraint, each commit built in its own worktree): all tests and the `board_top` simulation pass on every commit. Fmax fell from 114.9 to 90.3 MHz. Every worst path starts at the block-RAM read port, which exists only on the FPGA, so this does not predict the chip. Not checked on hardware yet: the board sends 0 bytes to the laptop even from a fixed test pattern, so the board-to-laptop serial link is at fault, not the engine.
- Timing: the slowest FPGA path (memory output to `pc`/`osr`, now to `pin_oe`) still meets 50 MHz with more than 1.8x headroom after these changes, so nothing was changed for timing alone.
- Rejected without trying: parameterising memory depth (the 6-bit `pc` and the `jmp` target fix it at 64, so a deeper memory is an instruction set change); removing the reset of `osr`, `isr`, `pin_out` or `div` (visible after reset, and the tests check it).

Proposals (team decision; nothing below is implemented):

- Program memory is 1,024 of the 1,194 flip-flops and most of the cells. Latches or one clock gate per word would remove the 1,024 write-enable selects on the chip (D-04). Needs the chip flow to accept hand-placed gating cells.
- If chip area gets tight, use the 64-separate-words memory on the chip only (65 cells, 6 flip-flops), with the array version kept for the FPGA build. Costs one `ifdef`.
- Twist D (load `x` from a full host byte) needs `x` back to 8 bits: +1 flip-flop and a few cells per counter.
- Several engines: each engine with its own memory adds about 2,700 cells (engine about 510, memory about 2,190), close to doubling the chip. Sharing one memory needs an instruction set change. This also changes the loader commands (engine select).
- Removing the iverilog-only `mem` view in `polyglot_core.v` needs `test/testbenches/tb_control.v` to read `dut.u_imem.mem[i]` instead of `dut.mem[i]` (shared test file).

## FPGA board tasks (Tang Mega NEO)

Board, USB cable and laptop only. Parts that unlock more: jumper wires, 4.7 kΩ resistors, a USB logic analyzer, an I2C memory chip, an SPI device.

| ID | Task | Needs | Status | Result |
| --- | --- | --- | --- | --- |
| F-1 | Build the chip design for the FPGA: size and timing | Nothing | Done | Meets 50 MHz (above) |
| F-2 | Which board? | Photo | Done | Tang Mega 138K core board (GW5AST-138C, chip ID 0x0001081B) on the Tang Mega NEO dock |
| F-3 | Board top and pin file: clock (check it is 50 MHz), reset button, LEDs, USB serial pins, from Sipeed's pin list | F-2 | Done | Clock V22, serial out U15 (in V14), LEDs G11 "DONE" and U12 "READY" (core board, low = on). Sources in `fpga/board.cst`. No reset button: power-on reset in `board_top` |
| F-4 | Board detected on USB by the Gowin programmer | Data cable in the top-left USB-C, USB-Switch on DBG | Done | Detected; debugger shows as "USB Serial Converter A/B", serial port COM6 |
| F-5 | First light: board top writes UART send into memory at start; bytes appear in a laptop terminal at 115200 | F-3, F-4 | Blocked | Loads and simulates; 0 bytes on COM6, even from a fixed test pattern. Next: look at the LEDs, then update the debugger firmware (Sipeed FAQ "UART of the onboard debugger cannot be used") |
| F-6 | UART receive: type on the laptop, the byte shows on the LEDs | F-5 | To do | |
| F-7 | Fastest UART the laptop still receives cleanly: 115200 to 921600 (data for R-06) | F-5 | To do | |
| F-8 | Loops inside the FPGA: SPI output to input; I2C with the FPGA's own pull-ups, expect the "no acknowledge" path | F-3 | To do | |
| F-9 | Watch `pc`, `dly` and the pins with Gowin's built-in logic analyzer | F-5 | To do | |
| F-10 | Laptop loads programs over USB serial, through the loader | F-5 | To do | Leads to B-04 |
| F-11 | Real SPI and I2C devices | Parts | To do | B-04 |
