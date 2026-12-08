# Tasks

**Goal:** a chip that runs any serial protocol from a loaded program, and a **protocol compiler**: describe a protocol, and the tool writes a correct program or says exactly why none exists. Deadline January 18, 2027. Our target January 11.

**Why the compiler.** The judges weigh flexibility most. Every entry we read has an assembler, and none has a compiler. The engine is the base; the compiler is what is ours.

| | Owns |
| --- | --- |
| Rohan (R) | The compiler, the programs (`firmware/`), the assembler and simulator (`tools/engine.js`), the host script |
| Youssef (Y) | The Verilog (`src/`), the chip build, the board |
| Both | The instruction set, the write-up, the demo |

**Rules**

- The instruction set only changes when a test shows a need. Write the finding in `docs/<name>-updates.md` first.
- Run `bash test/run.sh` before every push. GitHub CI also runs it, plus the chip build, precheck and gate-level test, on every push.
- Tick a box only when the test passes.

**Where we are (Nov 28).** On `pivoted-main`, not committed yet: USB and Ethernet are cut, the engine is renamed `polyglot_core`, and the tests are restructured. Every engine test, lint and the chip test pass locally; the chip build, precheck and gate-level test run on the next push (they passed on `a366702`, before the cut, with 2.00 ns to spare at 60 MHz and 13% of 8x4 used). Nothing has run on real hardware. The board's serial link has sent nothing since Nov 22.

## Critical path: prove translation by hand, then build the compiler

The order matters. Step 2 is the one not to skip: the moment a byte that came in on SPI goes out on UART, the architecture claim is proven, and everything after it is automation and polish.

| Step | Who | Task | By | Done |
| --- | --- | --- | --- | --- |
| 1 | Rohan | **`mov dest, src` in the simulator and the assembler** (`tools/engine.js`). Gates everything: nothing can be tested without it. Do it this week, so you are not blocked on Youssef (R-30) | Dec 3 | [x] Dec 5 |
| 1 | Youssef | `mov dest, src` in the Verilog, matching the simulator: `ctl` sub-operation 3, operand bits 6-4 source, 1-0 destination (0 `osr`, 1 `x`, 2 `y`, 3 `isr`, 4 `pins` as a source only); copies, source unchanged; into `osr` also sets `ocnt` to 8. `verilog.test.js` cases and broken copies cover it (Y-21) | Dec 6 | [x] |
| 2 | Rohan | Hand-write `firmware/spi_to_uart.asm`: read a byte as SPI controller, `mov osr, isr`, send it as UART. 17 of 64 slots (R-31) | Dec 5 | [x] Dec 5 |
| 3 | Rohan | Run it in `sim.html` and in `test/programs.test.js` against the SPI and UART models: does the byte go in on SPI and out on UART? Yes: all 256 byte values, no host; the tab has a Play button (R-32) | Dec 6 | [x] Dec 5 |
| 4 | Youssef | The same program against the Verilog: add it to `test/verilog.test.js` (Y-23) | Dec 8 | [ ] |
| 5 | Rohan | **Only then:** the compiler automates step 2 (R-21 onward) | from Dec 8 | [ ] |

## Rohan: `mov`, the translation program, the compiler

| ID | Task | By | Done |
| --- | --- | --- | --- |
| R-20 | Install Verilator, cocotb (`COCOTB_IGNORE_PYTHON_REQUIRES=1`), PyYAML; `bash test/run.sh` and the chip test pass locally | Dec 1 | [x] Dec 5 |
| R-30 | Critical path step 1: `mov dest, src` in `tools/engine.js` (assembler, disassembler, simulator); a `mov` into `osr` sets 8 bits to send. Encoding in `docs/isa.md` section 11 | Dec 3 | [x] Dec 5 |
| R-31 | Critical path step 2: `firmware/spi_to_uart.asm`, by hand | Dec 5 | [x] Dec 5 |
| R-32 | Critical path step 3: a `sim.html` tab (SPI → UART, with Play) and a `programs.test.js` case for it | Dec 6 | [x] Dec 5 |
| R-21 | The description model on paper, before any parser: what a protocol description holds, checked against all 7 protocols. In `docs/decisions.md` | Dec 8 | [ ] |
| R-22 | **Milestone 1:** `uart_tx.yaml` → `.asm` → the existing `uart_tx` test passes unchanged (143-tick gap included) | Dec 10 | [ ] |
| R-23 | Compile UART receive, SPI controller, LED strip (WS2812: `set 1`, `out` the bit, `set 0`; no new instruction needed); then `spi_to_uart` from two descriptions | Dec 15 | [ ] |
| R-24 | Checks that give the number and the fix: every `[n]` ≤ 31 (15 with side-set), program ≤ 64 slots, bit time within tolerance, enough ticks per bit, receiver sample wait fits | Dec 15 | [ ] |
| R-25 | Compile SPI target, 1-Wire; I2C controller with an inline assembly fragment for the acknowledge and clock stretching | Dec 24 | [ ] |
| R-26 | `--sweep`: which protocols each instruction-format choice reaches, with the flip-flop cost (each extra instruction bit is 64 flip-flops) | Dec 27 | [ ] |
| R-03 | UART stop bit `[10]`; change the test's 143-tick check to the UART rule (stop bit at least 14 ticks) | Dec 13 | [ ] |
| R-12 | Host script: **reset**, load all 64 slots, set the divider, run, send and read bytes. Reset before every program: stopping keeps `pc` and the pins (found Nov 28) | Dec 20 | [ ] |
| R-33 | Cut USB and Ethernet, rename to `polyglot_core`, restructure `test/` | Nov 28 | [x] |

## Youssef: engine, chip, board

| ID | Task | By | Done |
| --- | --- | --- | --- |
| Y-20 | Review the Nov 28 cut in `src/polyglot_core.v` (done by Rohan as R-33; all tests pass) | Dec 1 | [ ] |
| Y-21 | Critical path step 1: `mov dest, src` in the Verilog; `verilog.test.js` cases and broken copies cover it. Done Dec 6 on `youssef/y-21-mov`; the simulator part (R-30) is in too, for Rohan to review | Dec 6 | [x] |
| Y-22 | Chip build after the cut and after Y-21: timing margin and area in `docs/area.md` (the cut should win back margin; measure it). Harden done Dec 6: +2.98 ns, 144,978 µm²; precheck and gate-level test from CI | Dec 8 | [ ] |
| Y-23 | Critical path step 4: `spi_to_uart.asm` against the Verilog: remove it from `NOT_IN_VERILOG_YET` in `test/verilog.test.js` | Dec 8 | [ ] |
| Y-09 | Board: serial out through a 3.3 V USB-serial adapter on dock pins (skip the onboard debugger); time 10 blinks of the READY LED to find the board clock (0.67 s each at 50 MHz, 1.24 s at 27 MHz) | Dec 6 | [ ] |
| Y-10 | Tests: load, run, reset, load another, run; reset in the middle of a transfer | Dec 13 | [ ] |
| Y-15 | Second engine (UART send and receive at once), only if D-03 allows | after Dec 13 | [ ] |

## Together

| ID | Task | Who | By | Done |
| --- | --- | --- | --- | --- |
| B-05 | **Freeze the instruction set**, `mov` included. `docs/isa.md` up to date | Both | Dec 13 | [ ] |
| B-12 | Translation on the board: `spi_to_uart.asm` with a real SPI device, bytes in a laptop terminal; then UART in → LED strip out | Both | Dec 27 | [ ] |
| B-04 | Board: programs loaded through the loader against real devices (UART, LED strip, SPI device, I2C memory) | Both | Dec 27 | [ ] |
| B-08 | Write-ups: how it works, the compiler, how it was tested, measured limits, decisions (including the cut), AI use. Start Dec 14, full draft Jan 4 | Both | Jan 4 | [ ] |
| B-09 | `info.yaml`: add Rohan as author, real pin names; `docs/info.md` | Both | Jan 6 | [ ] |
| B-07 | Short demo video (optional in the rules) | Both | Jan 8 | [ ] |
| B-10 | Build from a clean copy; every check green | Both | Jan 9 | [ ] |
| B-11 | **Submit** and save the confirmation | Both | Jan 11 | [ ] |

**Parts to order this week:** 3.3 V USB-serial adapter, an SPI device (a flash chip answers a read-ID), WS2812 LED strip, USB logic analyzer, 4.7 kΩ resistors, an I2C memory chip, a DS18B20 (1-Wire) sensor.

## If time is left

- R-06, R-07, R-08: UART, SPI and I2C stress tests.
- B-06: prove a safety rule (an I2C pin never drives high).
- UART receive reports a bad stop bit with `push b`.
- `ref-only-learning/engine-explained.md` Part 10: walk through the cut `src/polyglot_core.v` line by line (it still describes the file before the cut).

## Small fixes (10 minutes each)

- `docs/area.md`: the `13ff581` row is dated 2026-11-29.
- `docs/isa.md`, `README.md`, `CLAUDE.md`, the FPGA path and the plan in `CLAUDE.md`: done Nov 28.
