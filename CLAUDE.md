# Shared context for AI assistants

This file is loaded at the start of every Claude Code session in this repo. It is committed, so both of us get the same context. Keep it short.

## Project

A chip that runs UART, SPI and I2C from loadable programs, plus one twist of our own. Tiny Tapeout, Jane Street competition. Deadline January 18, 2027; our target January 11.

- **Rohan** owns the programs (`firmware/`), the assembler and the simulator.
- **Youssef** owns the Verilog (`src/`), the chip build and the board.
- **Both** own the instruction set, the twist and the host link.

## The plan, in order

1. **Instruction set.** Start from the tested trial engine. Done; see `docs/isa.md`.
2. **Rohan writes the programs** in assembly (`firmware/*.asm`): UART send, UART receive, SPI, I2C write, I2C read.
3. **Youssef writes the engine** in Verilog (`src/*.v`).
4. **Each tests alone** against the reference, so neither waits on the other.
5. **Simulate together:** Rohan's programs on Youssef's Verilog, compared with the simulator tick by tick.
6. **Our twist:** one feature of our own, added to the assembler, the simulator and the Verilog.
7. **FPGA runs** on the Tang Mega 138K: first one program built into the image, then programs loaded through the host link against real devices.
8. **Chip build** every week, then submit.

We are sprinting. Prefer the simplest thing that passes the tests.

## Read these first

- `TASKS.md`: what is done, what is next, who does it
- `docs/isa.md`: the instruction set and everything around it
- @context/context.md

## The reference pages

Open these in a browser. They are the best explanation of the trial engine.

| Page | What it is |
| --- | --- |
| `tools/soft_sim/sim.html` | Edit and run programs, see the waveforms. Nothing to install |
| `tools/soft_sim/core.html` | The Verilog engine one clock at a time. Section 6 lists what must be built around the engine |
| `tools/soft_sim/choices.html` | Every design choice, bit by bit, and the decisions still open. Source for our twist |

## How to work here

- Write in plain words and short bullets. No unexplained abbreviations.
- `tools/te16_core.v` is the tested reference Verilog, and `tools/soft_sim/` holds the browser pages. Do not edit them by hand (`sim.html` is rebuilt with `node build.js` in `tools/soft_sim/`).
- `tools/soft_sim/engine.js` is the assembler and simulator. Edit it directly; tests and `sim.html` use it.
- `firmware/` started as the five tested programs (commit `784b0dc` has the originals). Edit them in place; the tests check every change.
- Our own work goes in `firmware/`, `src/` and `tools/`.
- The instruction set only changes when a test shows a need. Record the finding in `docs/results.md` first.
- Run `bash test/engine/run.sh` before every push. It needs `node` and `iverilog`.
- Log AI-assisted work in `docs/ai-use.md`. The competition requires it.
- Do not commit or push unless asked.

## Keeping this shared memory current

- Assistants: add to `context/context.md` as you work, without being asked. A decision we made goes under Decisions; something learned the hard way goes in the matching section. One line each.
- Each person logs their own work in `docs/<name>-updates.md`.
- Do not put personal details, secrets or chat logs here. The repo becomes public before submission.
- Personal preferences stay in your own local memory, not here.
