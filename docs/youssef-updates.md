# Youssef's updates

A running log of what I did, added and changed. Newest first.

## 2026-11-20

- Branch `youssef-slop-box` (off `week1_tasks_rohan` at `7b4e6eb`): learning material and synthesis pictures. Nothing here changes the engine or the tests.
- `docs/engine-explained.md`: the whole engine from first principles: time, the instruction word, hand-encoding and a tick-by-tick run of UART send, every flip-flop, synthesis numbers, and a paper method plus cost sheet for designing our own instruction set.
- `docs/github-teamwork.md`: rules for branches, commits, pull requests, reviews and communication, with examples from this repo.
- `docs/images/te16-src-*`: yosys synthesis of our engine: block-level picture of the engine, gate-level picture of pin cleaning, and the cell-count reports (1,106 flip-flops, 2,783 cells, memory 79% of the cells).
- Earlier today: our engine in `src/te16_core.v` and `src/te16_imem.v` (Y-01), pin cleaning in `src/pin_sync.v` with its test (Y-02), twist shortlist (Y-03). All tests pass on both engines.
