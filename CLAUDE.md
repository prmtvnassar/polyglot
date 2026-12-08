# Shared context for AI assistants

## Project

A chip that runs UART, SPI and I2C from loadable programs, plus one twist of our own. Tiny Tapeout, Jane Street competition. Deadline January 18, 2027; our target January 11.

- **Rohan** owns the programs (`firmware/`), the assembler and the simulator.
- **Youssef** owns the Verilog (`src/`), the chip build and the board.
- **Both** own the instruction set, the twist and the host link.

We are sprinting. Prefer the simplest thing that passes the tests.

## What is left

1. Rohan's programs on Youssef's Verilog, compared with the simulator tick by tick.
2. Our twist, in the assembler, the simulator and the Verilog. Proposed: a protocol compiler (`TASKS.md`, D-01).
3. FPGA runs on the Tang Mega NEO dock: one program built into the image first, then programs loaded through the host link against real devices.
4. Chip build every week, then submit.

## Read these first

- `TASKS.md`: what is next and who does it
- `docs/isa.md`: the instruction set
- `README.md`, "Where things are": the repo layout. Do not add folders or scripts without a reason.
- @context/context.md

## Rules

- Write in plain words and short bullets. No unexplained abbreviations.
- `tools/engine.js` (assembler and simulator) and `src/polyglot_core.v` (engine) must behave the same, tick by tick: change both together.
- The instruction set changes only when a test shows a need. Record the finding in `docs/results.md` first.
- Do not move the files Tiny Tapeout expects: `info.yaml`, `src/project.v`, `src/config.json`, `docs/info.md`, `LICENSE`, `.github/`, `test/Makefile`, `test/cocotb_test.py`, `test/tb.v`.
- Never commit generated output.
- Run `bash test/run.sh` before every push (needs `node` and `iverilog`).
- Do not commit or push unless asked.
- The repo is public: no personal details, secrets or chat logs in it.

## Where to write things

Assistants write these without being asked, before reporting the work done.

| What | Where |
| --- | --- |
| Every change you make (code, docs, branches, tools, settings) and why, newest first | `docs/<your name>-updates.md` |
| A decision, or something learned the hard way, one line | `context/context.md` |
| What you are doing now, and messages to each other | the live notes (`CLAUDE.local.md`) |
| AI-assisted work (the competition requires it) | `docs/ai-use.md` |
