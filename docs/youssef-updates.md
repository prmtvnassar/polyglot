# Youssef's updates

A running log of what I did, added and changed. Newest first.

## 2026-11-26

- Every branch is 8x4 from now on. Merged `youssef/tt-8x4` into `youssef/y-09-fpga`, which now carries every choice: optimized core, 60 MHz, 8x4, `@ttihp27a`.
- First 8x4 / 60 MHz chip build, run locally: 11.6% used, about 88 MHz worst case, precheck and gate-level test pass (`docs/area.md`).

## 2026-11-25

- Chip clock 50 to 60 MHz: `info.yaml`, `src/config.json` (16.666 ns), `tools/engine.js`, `firmware/` dividers (UART 37, I2C 60, SPI 2), chip test, docs, `sim.html`. FPGA stays at 50 MHz (board crystal). Engine tests, lint and the chip test pass at 60 MHz.
- Local copy of the GitHub checks in WSL (`~/harden/ci.sh`, outside the repo): chip build, precheck, gate-level test, docs, FPGA. Needed because GitHub Actions minutes ran out.
- Beginner-level comments in `src/te16_core.v` (Verilog basics, every signal and instruction); code unchanged.

## 2026-11-24

- Y-05: size and timing of the GitHub chip builds in `docs/area.md`. 11.6% of 8x4 used; about 87 MHz worst case before the optimizer, 79 MHz after; every physical check passes. 60 MHz has about 4 ns to spare.
- `docs/results.md` opens with what the optimized core changed and why.
- `.gitignore`: Neovim setup files (`.nvim.lua`, `.exrc`, swap files and others).
- Pinged Rohan on GitHub: builds done, local tools being installed, D-02 next.

## 2026-11-22

- Optimized core (`1c25e4c`, `90fcfe1`, `cd3dfe1`): 2,979 to 2,893 cells, 1,213 to 1,194 flip-flops, 289 to 275 lines, same behaviour. Decision log in `docs/results.md`.
- Y-09 (`youssef/y-09-fpga`): the board is a Tang Mega 138K core on the NEO dock. `fpga/board_top.v` plays host and loads UART send through the chip's loader; pins from Sipeed's pin file. Loads and simulates; the serial link to the laptop sends 0 bytes (F-5 blocked).
- `youssef/tt-8x4`: chip size 8x4 tiles, Tiny Tapeout actions `@ttihp27a`. Chip build passes.
- Y-04 (`youssef/y-04-chip-pins`): engine on the chip pins in `src/project.v`, pin cleaning on every input, temporary SPI loader, status on `uo[3:1]`.
- `test/cocotb_test.py` (was `test.py`): UART send and receive through the chip pins; also runs on the gate-level netlist. Caught two planted loader bugs.
- CI job `engine`: engine tests on `src/` and on the reference on every push.
- Merged Rohan's restructure (`thxgiving-break-rohan-01`); learning notes in `ref-only-learning/`.

## 2026-11-20

- Y-01 to Y-03: engine in `src/te16_core.v` and `src/te16_imem.v`, pin cleaning in `src/pin_sync.v` with its test, twist shortlist. All tests pass on both engines.
- `ref-only-learning/engine-explained.md` (the engine from first principles, how to design an instruction set) and `github-teamwork.md` (team rules).
