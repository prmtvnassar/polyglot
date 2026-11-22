# Shared context

What both assistants must know. One line each. Assistants add to this as they work; people can too.

## Decisions

Newest last. Date, what was decided, why.

- 2026-11-07: Dropped the borrowed Cramium engine. It failed chip-style synthesis unless changed, and carried four engines where we use one.
- 2026-11-15: The trial engine (TE-16, first in `isa-trial-0/`, now in `tools/` and `firmware/`) is version 0 of our instruction set, kept exactly as it is.
- 2026-11-15: Seven instructions are enough for UART, SPI and I2C. Shown by five reference programs that pass every byte value.
- 2026-11-15: Split: Rohan writes programs, Youssef writes Verilog. Each tests alone against the reference.
- 2026-11-15: The instruction set changes only from test findings. Freeze on December 13.
- 2026-11-15: Work happens on the `stage-1-revamp` branch.
- 2026-11-20: Branches: `stage-1-revamp` is the shared branch, and Youssef pushes there (his engine `src/te16_core.v`, `src/te16_imem.v`, `src/pin_sync.v` landed on 2026-11-20). Rohan works on `week1_tasks_rohan`, which split off `stage-1-revamp` at commit `784b0dc` and holds the folder restructure. Youssef's work up to `5ad2726` was merged into `week1_tasks_rohan` on 2026-11-20. `main` and `REF-01-uart-tx` are older.
- 2026-11-20: Reference engine files live in `tools/`. All the JavaScript and HTML (simulator, its tests, browser pages) is in `tools/soft_sim/`. `lab.html` was renamed `sim.html`. `test/engine/` keeps only `run.sh` and the Verilog test wrappers (`tb_control.v`, `tb_lockstep.v`, `tb_pinsync.v`).
- 2026-11-20: One shared context file (this one) instead of separate decisions and notes files. Each person keeps a work log in `docs/<name>-updates.md`.
- 2026-11-22: Youssef's learning material lives in `docs/youssef-learning/`: `engine-explained.md` (the engine from first principles, and how to design and cost an instruction set on paper), `github-teamwork.md` (team rules for branches, commits, pull requests) and synthesis pictures in `images/`. Branch `youssef-slop-box` was renamed `youssef/y-04-chip-pins`.

Open for the November 20 meeting: `TASKS.md`, D-01 to D-08 (the twist, the host link, one engine or two, memory size, JavaScript or Python tools, extra protocols, what to drop first, how to check in over the break).

## Tools

- The tests need `node`. The OSS CAD Suite does not include it; install it separately (`sudo apt install nodejs`).
- Files must have LF line endings (`.gitattributes` does this). Windows line endings break the assembler.
- cocotb 2.0.1 refuses Python 3.14. Install it with `COCOTB_IGNORE_PYTHON_REQUIRES=1`; the chip test then passes.
- `tools/soft_sim/engine.js` is the one and only assembler and simulator (moved out of the old `isa-trial-0/lab/` on 2026-11-20). Edit it directly; the tests and `sim.html` use it.
- `bash test/engine/run.sh` tests the programs in `firmware/` with `tools/soft_sim/engine.js` and the reference Verilog. Set `ENGINE_V=` to test our own Verilog, `ENGINE_JS=` for a different simulator; `FIRMWARE=` points at a different program folder.
- `firmware/reference/` was removed on 2026-11-20. The five programs live directly in `firmware/` and are edited in place. Originals: commit `784b0dc`, and the examples built into `sim.html`.
- `sim.html` contains a copy of `tools/soft_sim/engine.js`. After changing it, rebuild: `node build.js` in `tools/soft_sim/`.
- Changing what an instruction does in `tools/soft_sim/engine.js` makes the Verilog step of the tests fail until the Verilog does the same. That is expected.
- `isa-trial-0/` was removed on 2026-11-20. Reference Verilog: `tools/te16_core.v`. Browser pages (`sim.html`, `core.html`, `choices.html`): `tools/soft_sim/`.
- `tools/soft_sim/core.html` can no longer be rebuilt: its build scripts were deleted on 2026-11-20. It shows the reference engine only.
- FPGA: Gowin EDA 1.9.12.04 is on Youssef's laptop (`C:\Gowin\...\IDE\bin\gw_sh.exe`). `cd fpga/tang_mega_138k && gw_sh build.tcl` gives size and timing with no board. No pin file yet, so never load that bitstream. FPGA board tasks and results: `docs/results.md`.
- On the FPGA, program memory becomes a block RAM, so FPGA size does not predict chip size. Use the chip build.
- `docs/SETUP.md` was deleted on 2026-11-20. Tools needed: `node`, `iverilog`, the OSS CAD Suite (optional `verilator` for lint).

## The engine

- One engine runs one program at a time. UART cannot send and receive at once.
- I2C read uses 51 of the 64 instruction slots. A 32-slot memory would not fit it.
- Loops run one more time than the number loaded: `ld x, 7` gives 8 passes.
- `push` never waits. If the host is not ready, the byte is lost.
- `wait` has no timeout. A stuck line hangs the program until reset.
- Reset does not clear program memory. The host must load all 64 slots.
- The engine expects cleaned inputs: `src/pin_sync.v`, two flip-flops per pin, outside the engine. The chip `rst_n` needs one too (`pin_sync #(.W(1))`). Wired in `src/project.v` since 2026-11-22 (Y-04).
- `src/project.v` has a temporary SPI loader (pins and commands at the top of the file). The real host link is still D-02; the loader exists so the chip build keeps every part of the engine (synthesis deletes logic no pin can reach).
- Any new file in `src/` must be added to `info.yaml` (`source_files`) and `test/Makefile` (`PROJECT_SOURCES`), or the chip build and the chip test ignore it.
- Chip-test bytes must not read the same backwards (`0x5A`, `0xA5`, `0xC3` do): a bit-order bug then passes.

## The programs

- The byte count of an I2C transfer is written in the program (`ld y`).
- After an I2C target refuses, the program starts a new transfer with the next host byte. The host must not send ahead.
- I2C clock low time must be at least 5 ticks at 100 kHz. An early draft of I2C read had 4 before the stop; the tests caught it.
- UART speed is set by the divider and ticks per bit, not by instruction count. Fastest send loop is 2 ticks per bit; the receive side's tolerance to clock error is the real limit (task R-06).
- Reference UART send takes 143 ticks per byte back to back, not 140: `jmp`, `pull` and `ld` add 3 ticks after the 14-tick stop bit. A stop bit of `[10]` makes it exactly 14.

## The tests

- The Verilog under test must be a module named `te16_core` with the reference's connections and registers named `pc`, `dly`, `x`, `y`, `osr`, `isr`, `b`, `mem`.
- `sim.html`'s built-in I2C target only accepts writes. Use the tests to check I2C read.
- The "broken copies" step only runs on the reference Verilog.
- Verilator lint needs each file named after its module (`te16_core.v` holds `te16_core`).
- With memory in its own module, `dut.mem` no longer exists, so `src/te16_core.v` keeps an iverilog-only copy for `tb_control.v`.
- `RANDOM_PROGRAMS=5000` takes about 1 minute and 200 MB.
- CI (`.github/workflows/test.yaml`, job `engine`) runs `test/engine/run.sh` on every push: first on `src/`, then on the reference. CI's Verilator comes from apt (older than WSL's 5.032), so a lint warning can appear there first.
- Two files are named `te16_core.v`: `tools/te16_core.v` is the reference, `src/te16_core.v` is Youssef's engine. The tests use the reference unless `ENGINE_V=` is set.

## Not done

- Nothing has run on real hardware.
- No real host link or byte queues yet (one byte each way in the temporary loader).
