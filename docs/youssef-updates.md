# Youssef's updates

A running log of what I did, added and changed. Newest first.

## 2026-11-22

- Branch `youssef/tt-8x4`: chip size 8x4 tiles (rules update of November 9); Tiny Tapeout actions moved to `@ttihp27a` like the template; the template's gate-level cell list in `test/Makefile`. YAML valid, lint OK, chip test 2 of 2.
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
