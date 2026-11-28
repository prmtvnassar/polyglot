# Shared context

What both assistants must know. One line each. Assistants add to this as they work; people can too.

## Decisions

Newest last. Date, what was decided, why.

- 2026-11-07: Dropped the borrowed Cramium engine. It failed chip-style synthesis unless changed, and carried four engines where we use one.
- 2026-11-15: The trial engine (TE-16) is version 0 of our instruction set, kept exactly as it is.
- 2026-11-15: Seven instructions are enough for UART, SPI and I2C. Shown by five reference programs that pass every byte value.
- 2026-11-15: Split: Rohan writes programs, Youssef writes Verilog. Each tests alone against the reference.
- 2026-11-15: The instruction set changes only from test findings. Freeze on December 13.
- 2026-11-15: Work happens on the `stage-1-revamp` branch.
- 2026-11-20: Branches: `stage-1-revamp` is the shared branch, and Youssef pushes there (his engine `src/te16_core.v`, `src/te16_imem.v`, `src/pin_sync.v` landed on 2026-11-20). Rohan works on `week1_tasks_rohan`, which split off `stage-1-revamp` at commit `784b0dc` and holds the folder restructure. Youssef's work up to `5ad2726` was merged into `week1_tasks_rohan` on 2026-11-20. `main` and `REF-01-uart-tx` are older.
- 2026-11-20: One shared context file (this one) instead of separate decisions and notes files. Each person keeps a work log in `docs/<name>-updates.md`.
- 2026-11-22: Repo layout fixed for good (Rohan). Map and rules in `README.md`, "Where things are". `isa-trial-0/` and `tools/soft_sim/` are gone; pages in `ref-only-learning/`, assembler and simulator in `tools/engine.js`, engine tests in `test/engine/`, Verilog testbenches in `test/testbenches/`, cocotb files stay at the top of `test/`. No build step for the pages. Generated output is never committed.
- 2026-11-22: Youssef's learning notes are in `ref-only-learning/` with the reference pages: `engine-explained.md` (the engine from first principles, and how to design and cost an instruction set on paper) and `github-teamwork.md` (team rules for branches, commits, pull requests). Branch `youssef-slop-box` was renamed `youssef/y-04-chip-pins`.
- 2026-11-22: Chip size is 8x4 tiles (32 tiles, about 1 mm²). The competition page's update of November 9 says to set `tiles: "8x4"`; Tiny Tapeout says tile sizes are final. Build actions follow the template's main branch, `@ttihp27a`.
- 2026-11-24: `youssef/y-09-fpga` holds the optimized core (`1c25e4c`, `90fcfe1`, `cd3dfe1`): same behaviour, 3.5% less logic area and 19 fewer flip-flops in the chip build, but about 79 MHz worst case instead of 87 MHz. Changes and reasons: `docs/results.md`, top section.
- 2026-11-25: Chip clock is 60 MHz (the demo board's clock; Tiny Tapeout confirmed it). `info.yaml` 60,000,000 Hz, `src/config.json` period 16.666 ns, `tools/engine.js` `CLK_HZ = 60e6`. Dividers: UART `.div 37` (14 ticks = 518 clocks, 115,830 baud, +0.55%), I2C `.div 60` (1 µs ticks), SPI `.div 2` (3.75 MHz). The FPGA board's crystal is 50 MHz, so `fpga/` keeps divider 31.
- 2026-11-26: Every branch is 8x4 from now on; that is the design direction. `youssef/y-09-fpga` carries all choices so far: the optimized core, 60 MHz, 8x4, `@ttihp27a` actions. Next: more engines and more protocols.
- 2026-11-26: Instruction set v1 on `youssef/isa-v1-usb-ethernet`, Verilog included (not agreed with Rohan yet): side-set, `pair`/`both`, `pull x|y [, nowait]`, timed and `change` waits, `rep`, and instruction 7 (`ctl`): CRC unit, line coder (NRZI, Manchester) with a bit clock, `eop`. The host does no protocol work. All in bits v0 left at 0. Programs in `firmware/v1/` (USB low speed host and Ethernet send added). `docs/isa.md` section 11.
- 2026-11-28: Branch `rtl-redone` (from `youssef/isa-v1-usb-ethernet`): `src/te16_core.v` rewritten to the minimum, memory inside, `te16_imem.v` gone, 3,621 yosys cells (was 4,867). Reserved encodings (`ctl` 11-15, `set` mode 3) have no meaning in the Verilog. Details: `docs/results.md`, top section.
- 2026-11-28: Of the HTML pages only `ref-only-learning/sim.html` is used and kept current (Youssef). `core.html` (the v0 engine at 50 MHz) and `choices.html` (the 15 November design record) are not maintained.

Open for the November 20 meeting: `TASKS.md`, D-01 to D-08 (the twist, the host link, one engine or two, memory size, JavaScript or Python tools, extra protocols, what to drop first, how to check in over the break).

## Tools

- The tests need `node`. The OSS CAD Suite does not include it; install it separately (`sudo apt install nodejs`).
- Files must have LF line endings (`.gitattributes` does this). Windows line endings break the assembler.
- cocotb 2.0.1 refuses Python 3.14. Install it with `COCOTB_IGNORE_PYTHON_REQUIRES=1`; the chip test then passes.
- Tools needed: `node`, `iverilog`, the OSS CAD Suite; optional `verilator` (lint) and `gtkwave` (waveforms).
- `tools/engine.js` is the one assembler and simulator. Edit it directly; the tests and `ref-only-learning/sim.html` load it.
- `bash test/engine/run.sh` tests the programs in `firmware/` with `tools/engine.js` and the reference Verilog. Set `ENGINE_V=src/te16_core.v` to test our own Verilog, `ENGINE_JS=` for a different simulator; `FIRMWARE=` points at a different program folder.
- Original five programs: commit `784b0dc` (`firmware/reference/`), and the examples built into `ref-only-learning/sim.html`.
- Changing what an instruction does in `tools/engine.js` makes the Verilog step of the tests fail until the Verilog does the same. That is expected.
- `ref-only-learning/core.html` cannot be rebuilt (its scripts are only in commit `784b0dc`). It shows the reference engine only.
- Tiny Tapeout's checks run `make` in `test/` and read `test/results.xml`, so the cocotb files must stay at the top of `test/`.
- FPGA: Gowin EDA 1.9.12.04 is on Youssef's laptop (`C:\Gowin\...\IDE\bin\gw_sh.exe`). `cd fpga/tang_mega_neo && gw_sh build.tcl` gives size and timing with no board. No pin file yet, so never load that bitstream. FPGA board tasks and results: `docs/results.md`.
- Correction 2026-11-22: the chip ID says Tang Mega 138K core (GW5AST-138C) on the NEO dock; build with `fpga/build.tcl`. NEO-dock pins (Sipeed `tang_mega_138K_pins.cst`, litex-boards): serial U15 out / V14 in, LEDs G11 and U12 on the core board (need `use_done_as_gpio`/`use_ready_as_gpio`). Never drive V13: the dock's clock chip uses it.
- COM6 (debugger channel B) gave 0 bytes even for a fixed pattern on U15 (2026-11-22). Sipeed's FAQ blames old debugger firmware; open.
- The Tang Mega NEO debug USB is the top-left USB-C with the USB-Switch on DBG; the bottom "CH569-USB3" port only powers it. Gowin's programmer crashes unless `PYTHONIOENCODING` is cleared for it.
- On the FPGA, program memory becomes a block RAM, so FPGA size does not predict chip size. Use the chip build.
- Small rewrites move yosys cell counts by up to 70 in either direction (a `case` vs a `?:` chain). Measure every rewrite; do not trust it on paper.

## The engine

- One engine runs one program at a time. UART cannot send and receive at once.
- I2C read uses 51 of the 64 instruction slots. A 32-slot memory would not fit it.
- Loops run one more time than the number loaded: `ld x, 7` gives 8 passes.
- `push` never waits. If the host is not ready, the byte is lost.
- v0 `wait` has no timeout; a stuck line hangs the program until reset. v1 `wait ..., N` gives up after N ticks.
- Reset does not clear program memory. The host must load all 64 slots.
- The engine expects cleaned inputs: `src/pin_sync.v`, two flip-flops per pin, outside the engine. The chip `rst_n` needs one too (`pin_sync #(.W(1))`). Wired in `src/project.v` since 2026-11-22 (Y-04).
- `src/project.v` has a temporary SPI loader (pins and commands at the top of the file). The real host link is still D-02; the loader exists so the chip build keeps every part of the engine (synthesis deletes logic no pin can reach).
- Any new file in `src/` must be added to `info.yaml` (`source_files`) and `test/Makefile` (`PROJECT_SOURCES`), or the chip build and the chip test ignore it.
- Chip-test bytes must not read the same backwards (`0x5A`, `0xA5`, `0xC3` do): a bit-order bug then passes.
- Yosys keeps a 6-bit copy of `pc` in the memory read port; on the FPGA that copy is what puts memory in block RAM. Writing memory as 64 separate words saves 65 cells and 6 flip-flops on the chip but drops the FPGA from 115 to 51 MHz.
- `x` and `y` are 8 bits again in v1 (`pull x`, `mov x` load a whole byte). The optimized core had cut them to 7.
- v1 on `rtl-redone` has 156 engine flip-flops. Its chip build meets 60 MHz with 2.00 ns to spare (about 68 MHz; `13ff581` had 3.38 ns, the first v1 1.74 ns, v0 5.27 ns) and uses 13.0% of 8x4. The slowest path is the memory read address to `crc`. Run the chip build after any logic added to the v1 engine.

## The programs

- The byte count of an I2C transfer is written in the program (`ld y`).
- After an I2C target refuses, the program starts a new transfer with the next host byte. The host must not send ahead.
- I2C clock low time must be at least 5 ticks at 100 kHz. An early draft of I2C read had 4 before the stop; the tests caught it.
- UART speed is set by the divider and ticks per bit, not by instruction count. Fastest send loop is 2 ticks per bit; the receive side's tolerance to clock error is the real limit (task R-06).
- `eth_tx.asm` has 5 ticks between two bits (6 per bit); the 256-byte boundary in its byte loop uses all 5. Any instruction added there breaks the Manchester timing.
- Reference UART send takes 143 ticks per byte back to back, not 140: `jmp`, `pull` and `ld` add 3 ticks after the 14-tick stop bit. A stop bit of `[10]` makes it exactly 14.

## The tests

- `test/engine/v1.test.js` also checks that `ref-only-learning/sim.html` shows `src/te16_core.v` exactly (its `<pre id="vsrc">`, HTML-escaped). After editing the engine, paste the file in there again.
- `test/engine/v1.test.js` checks `firmware/v1/` with the chip's pin delay (`chipLat`: 1 + ceil(2 / div) ticks). `tools/engine.js` `PROGRAMS_V1` must equal the .asm files (the page cannot read files); the test checks it.
- `test/engine/lockstep.js`: on the reference it clears the v1 bits and makes instruction 7 a halt; on any other engine it compares the v1 registers too (`-DV1`), runs the `firmware/v1` programs, and fuzzes all eight instructions with defined encodings only (no `ctl` 11-15, no `set` mode 3).
- `test/engine/v1_broken.js` (run by `run.sh` on `src/`): 35 broken copies of the v1 Verilog, each must be caught (a copy that does not compile is a setup error, not a catch). Add a lockstep case when one is missed (bit stuffing and a bad USB CRC needed their own cases).
- `v1_broken.js` finds each bug site by exact text in `src/te16_core.v`, comments and spacing included. After editing that file, a "SETUP ERROR: text not found" means a pattern needs updating, not a failing engine.
- The temporary loader moves a byte in about 185 clocks; Ethernet at `.div 1` needs one every 48. The chip test runs Ethernet at `.div 8`. A program must not need two host bytes at once (the loader holds one).
- The Verilog under test must be a module named `te16_core` with the reference's connections and registers named `pc`, `dly`, `x`, `y`, `osr`, `isr`, `b`, `mem`.
- `sim.html`'s built-in I2C target only accepts writes. Use the tests to check I2C read.
- The "broken copies" step in `lockstep.js` only runs on the reference Verilog; `v1_broken.js` does the same for `src/`.
- Verilator lint needs each file named after its module (`te16_core.v` holds `te16_core`).
- Program memory is inside `src/te16_core.v` again (branch `rtl-redone`), so `tb_control.v` reads `dut.mem` directly.
- `RANDOM_PROGRAMS=5000` takes about 1 minute and 200 MB.
- CI (`.github/workflows/test.yaml`, job `engine`) runs `test/engine/run.sh` on every push: first on `src/`, then on the reference. CI's Verilator comes from apt (older than WSL's 5.032), so a lint warning can appear there first.
- The cocotb test file is `test/cocotb_test.py`, named in `test/Makefile` (`COCOTB_TEST_MODULES`). A Python test file name cannot contain a dash.
- Two files are named `te16_core.v`: `test/engine/reference/te16_core.v` is the reference, `src/te16_core.v` is Youssef's engine. The tests use the reference unless `ENGINE_V=` is set.

## Not done

- Nothing has run on real hardware.
- No real host link or byte queues yet (one byte each way in the temporary loader).
