# Rohan's updates

A running log of what I did, added and changed. Newest first.

## 2026-11-20

- Merged Youssef's `stage-1-revamp` work (up to `5ad2726`: his engine in `src/`, pin cleaning and its test, faster `lockstep.js`, `.gitattributes`) into `week1_tasks_rohan`. Resolved 4 conflicts; his notes moved into `context/context.md`. Program tests pass; Verilog steps not run yet (no `iverilog` here).
- Renamed `tools/lab/` to `tools/soft_sim/` and `lab.html` to `sim.html`. Moved `engine.js` and the test scripts (`common.js`, `lockstep.js`, `programs.test.js`) in there too, so all the JavaScript and HTML is in one place. `bash test/engine/run.sh` still runs everything.
- Moved the reference Verilog (`te16_core.v`) and the browser pages (`lab/`) out of `test/` into `tools/`, so `test/` holds only tests.
- Removed `isa-trial-0/`: reference Verilog moved to `test/engine/te16_core.v`; `lab.html`, `core.html`, `choices.html` and the lab build files moved to `test/lab/`. Tests and the lab build updated; program tests pass.
- Removed `firmware/reference/`: the five programs now live in `firmware/` and I edit them in place. Tests default to `firmware/`, and every doc that pointed at the old folder now points at the new one.
- Moved `engine.js` out of `isa-trial-0/lab/` into `tools/engine.js`. It is now the only copy: tests and `lab.html` both use it, and I edit it directly.
- Went through UART send and receive in `lab.html`; timing makes sense (R-02, UART part).
- Found a small speedup for UART send: back-to-back bytes take 143 ticks instead of 140. Shortening the stop bit to `[10]` fixes it. Goes into my own `firmware/uart_tx.asm` (R-03).
- Repo cleanup: merged `docs/submission.md` into `Roadmap.md`; merged `context/decisions.md` and `context/notes.md` into `context/context.md`; deleted `docs/SETUP.md` and `isa-trial-0/.gitignore`.
- Trimmed `isa-trial-0/`: deleted old test scripts and the broken Verilog copy in `lab/`, and the `core.html` build scripts. Moved `viz/core.html` up to `isa-trial-0/core.html`.
