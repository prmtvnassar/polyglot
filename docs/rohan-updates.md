# Rohan's updates

A running log of what I did, added and changed. Newest first.

## 2026-11-20

- Went through UART send and receive in `lab.html`; timing makes sense (R-02, UART part).
- Found a small speedup for UART send: back-to-back bytes take 143 ticks instead of 140. Shortening the stop bit to `[10]` fixes it. Goes into my own `firmware/uart_tx.asm` (R-03).
- Repo cleanup: merged `docs/submission.md` into `Roadmap.md`; merged `context/decisions.md` and `context/notes.md` into `context/context.md`; deleted `docs/SETUP.md` and `isa-trial-0/.gitignore`.
- Trimmed `isa-trial-0/`: deleted old test scripts and the broken Verilog copy in `lab/`, and the `core.html` build scripts. Moved `viz/core.html` up to `isa-trial-0/core.html`.
