# Instructions for Claude

Claude Code reads this file at the start of every session in this repo. It is committed, so both of us get the same instructions. Keep it short.

This is not the live notes. What each of us is doing right now is in our shared Dropbox folder, which `CLAUDE.local.md` loads.

## Project

A chip that runs UART, SPI and I2C from loadable programs, plus one twist of our own. Tiny Tapeout, Jane Street competition. Deadline January 18, 2027; our target January 11.

- **Rohan** owns the programs (`firmware/`), the assembler and the simulator.
- **Youssef** owns the Verilog (`src/`), the chip build and the board.
- **Both** own the instruction set, the twist and the host link.

## The plan, in order

1. **Instruction set.** Start from the tested trial engine. Done; see `docs/isa.md`.
2. **Rohan writes the programs** in assembly (`firmware/*.asm`): translators only, one protocol in and another out with no host in between. First: `spi_to_uart.asm`.
3. **Youssef writes the engine** in Verilog (`src/*.v`).
4. **Each tests alone** against the reference, so neither waits on the other. Done; the reference engine was retired on 2026-11-28.
5. **Simulate together:** Rohan's programs on Youssef's Verilog, compared with the simulator tick by tick.
6. **Our twist:** one feature of our own, added to the assembler, the simulator and the Verilog. Proposed: a protocol compiler (`TASKS.md`, D-01). USB and Ethernet were cut on 2026-11-28 to make room.
7. **FPGA runs** on the Tang Mega NEO (GW5AT-60 FPGA): first one program built into the image, then programs loaded through the host link against real devices.
8. **Chip build** every week, then submit.

We are sprinting. Prefer the simplest thing that passes the tests.

## Read these first

- `TASKS.md`: what is done, what is next, who does it
- `docs/isa.md`: the instruction set and everything around it

## The reference pages

Open these in a browser. They are the best explanation of the trial engine.

| Page | What it is |
| --- | --- |
| `ref-only-learning/sim.html` | Edit and run programs, see the waveforms. Nothing to install |
| `ref-only-learning/core.html` | The Verilog engine one clock at a time. Section 6 lists what must be built around the engine |
| `ref-only-learning/choices.html` | Every design choice, bit by bit, and the decisions still open. Source for our twist |

## How to work here

- Write in plain words and short bullets. No unexplained abbreviations.
- The repo layout and where new things go are in `README.md` ("Where things are"). Keep to it; do not add folders or scripts without a reason.
- `tools/engine.js` is the assembler and simulator, the one copy. Edit it directly; the tests and `ref-only-learning/sim.html` load it.
- `src/polyglot_core.v` is the engine. The tests compare it with `tools/engine.js` tick by tick; change both together.
- Never commit generated output: traces, `.vvp` files, `run/` folders, logs.
- Do not move the files Tiny Tapeout expects: `info.yaml`, `src/project.v`, `src/config.json`, `docs/info.md`, `LICENSE`, `.github/`, and `test/Makefile`, `test/cocotb_test.py`, `test/tb.v`. (`test.py` was renamed `cocotb_test.py` on 2026-11-22; the Makefile names it.)
- `firmware/` holds translators only (since 2026-12-08). Commit `26792ed` has the single-protocol programs it used to hold.
- Our own work goes in `firmware/`, `src/` and `tools/`.
- The instruction set only changes when a test shows a need. Record the finding in `docs/<name>-updates.md` first.
- Run `bash test/run.sh` before every push. It needs `node` and `iverilog`.
- **Change protocol:** every change Youssef makes (code, docs, branches, tools, settings) gets an entry in `docs/youssef-updates.md` in the same session, newest first: what changed and why. Assistants write it without being asked, before reporting the work done. Rohan's changes go in `docs/rohan-updates.md` the same way.
- Log AI-assisted work in `docs/ai-use.md`. The competition requires it.
- Do not commit or push unless asked.

## Keeping notes

- Live notes and decisions: your own file in the Dropbox folder. Never edit the other person's.
- Finished work: each person logs their own in `docs/<name>-updates.md`.
- Do not put personal details, secrets or chat logs here. The repo becomes public before submission.
- Personal preferences stay in your own local memory, not here.
