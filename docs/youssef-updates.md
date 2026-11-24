# Youssef's updates

A running log of what I did, added and changed. Newest first.

## 2026-11-22

- Design optimization round with an FPGA runner agent (`1c25e4c`, `90fcfe1`, `cd3dfe1`): whole chip 2,979 -> 2,893 cells, 1,213 -> 1,194 flip-flops, src/ 289 -> 275 lines, same behaviour. Tried and rejected changes, plus proposals, are in the Decision log in `docs/results.md`.
- Y-09 started (branch `youssef/y-09-fpga`): `fpga/tang_mega_neo/build.tcl` builds the chip design for the board's FPGA (Tang Mega NEO, GW5AT-60; first built for a 138K by mistake). It meets 50 MHz (fastest 111.5 MHz); 250 logic cells, 189 flip-flops, 1 block RAM. The board was not on USB, so nothing was loaded. Task list and results: `docs/results.md` (B-01).
- Y-04: the engine is on the chip pins in `src/project.v`: pin cleaning on `rst_n`, the host pins and the 8 engine pins; a temporary SPI loader on `ui[2:0]`/`uo[0]` (load, divider, run, a byte each way); status on `uo[3:1]`. `info.yaml` and `test/Makefile` list all four files.
- `test/cocotb_test.py` (was `test/test.py`) replaces the template test: UART send and UART receive through the loader, using only the chip pins, so it also runs on the gate-level netlist. Two planted loader bugs: both caught (the first only after the test bytes stopped being bit palindromes).
- Branch `youssef-slop-box` renamed `youssef/y-04-chip-pins`. Merged Rohan's restructure (`thxgiving-break-rohan-01`); learning notes moved to `ref-only-learning/`, generated synthesis pictures deleted (rerun with yosys).
- CI: new job `engine` runs `test/engine/run.sh` on `src/` and on the reference on every push.
- Generic synthesis of the whole chip top: about 2,960 cells (memory 2,186, engine 592, loader 165). Real numbers come from the first chip build (Y-05).

## 2026-11-20

- `docs/youssef-learning/engine-explained.md`: the whole engine from first principles: time, the instruction word, hand-encoding and a tick-by-tick run of UART send, every flip-flop, synthesis numbers, and a paper method plus cost sheet for designing our own instruction set.
- `docs/youssef-learning/github-teamwork.md`: rules for branches, commits, pull requests, reviews and communication, with examples from this repo.
- `docs/youssef-learning/images/te16-src-*`: yosys synthesis of our engine: block-level picture of the engine, gate-level picture of pin cleaning, and the cell-count reports (1,106 flip-flops, 2,783 cells, memory 79% of the cells).
- Earlier today: our engine in `src/te16_core.v` and `src/te16_imem.v` (Y-01), pin cleaning in `src/pin_sync.v` with its test (Y-02), twist shortlist (Y-03). All tests pass on both engines.

## 2026-11-22 (FPGA runner)

- `fpga/board.cst`, `board_top.v`, `build.tcl`: documented NEO-dock pins (serial U15, LEDs G11/U12), V13 removed. Builds and loads to FPGA memory; simulation passes; no bytes reach COM6 yet (F-5 blocked). Measured `2e7d90c`, `1c25e4c`, `90fcfe1`, `cd3dfe1` on the FPGA: all tests pass, 114.9 / 100.7 / 100.7 / 90.3 MHz.

## 2026-11-24

- Y-05: size and timing of the two GitHub chip builds in `docs/area.md`. 11.6% of 8x4 used, about 87 MHz worst case before the optimizer and 79 MHz after; all physical checks pass. Local LibreLane build being set up in WSL (`~/harden/harden.sh`, outside the repo) because GitHub Actions minutes ran out.
- `docs/results.md` now opens with what the optimized core on this branch changed and why, and what the chip build showed: less area, slightly slower, every check passes.
