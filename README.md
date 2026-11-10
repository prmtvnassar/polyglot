# Protocol Emulator ASIC

Entry for the [Jane Street protocol emulator ASIC competition](https://blog.janestreet.com/protocol-emulator-asic-competition/): a reprogrammable protocol engine (UART, SPI, I2C, plus a timestamped-capture feature) for Tiny Tapeout on IHP SG13CMOS5L, 6x4 tiles (8x4 if the template lands and we need it).

**Hard deadline: Jan 18, 2027. Team target: Jan 11.** Submission needs a public repo, RTL, tests, a passing GDS/precheck, ISA and toolchain docs, a verification write-up and an AI-use note.

## Where things are

| Path | What |
| --- | --- |
| `docs/SETUP.md` | **New teammate? Start here.** Step-by-step environment setup and the CI rules |
| `docs/from-scratch-guide.md` | Spec-to-silicon process, how to design our own engine, reading plan. Tutorials: `docs/tutorial-yaml.md`, `docs/tutorial-make.md` |
| `TASKS.md` | The working task list. Pick a task, put your name in the Owner column, tick it when done |
| `Roadmap.md` | Strategy: constraints, novelty angles, organiser FAQ, schedule |
| `src/` | RTL (top module `tt_um_prmtvnassar_protocol_emulator` in `project.v`) |
| `test/` | cocotb tests and protocol slave models |
| `firmware/` | Assembly programs for the engine |
| `tools/` | Assembler and waveform decoder |
| `formal/` | SymbiYosys properties |
| `docs/` | `info.md`, `isa.md`, `architecture.md`, `verification.md`, `area.md`, `design-rationale.md` |

Most files are empty placeholders for now. `TASKS.md` says who fills what.

The experimental programmable-engine baseline is separate from the chip's
current top-level design. Its [day-one results](docs/engine-day-one-results.md)
and [test instructions](test/engine_day_one/README.md) explain what was verified
and how to reproduce it. It has not yet been tested on the physical board.

The first implemented reference is the UART transmitter. Read the
[design walkthrough](docs/uart-tx-walkthrough.md) for the gate-level reasoning,
or follow the [Tang Mega 138K Dock guide](fpga/tang_mega_138k/README.md) to test it.

## Working together

- One task = one branch (`ID-short-name`, e.g. `ISA-03-encoding`) = one PR into `main`. Small PRs, reviewed by the other person before merge.
- Commit messages start with the task ID: `ISA-03: encode delay and side-set fields`.
- Never merge a PR that breaks the cocotb suite or the GDS action. Keep `main` hardenable.
- Rules for RTL: every declared output must be driven (synthesis deletes the rest), reset everything with `rst_n`, no latches by accident, no large flop arrays without checking `docs/area.md`.
- Record decisions in `docs/design-rationale.md` as you make them. They are the raw material for the write-up.
- AI tools are allowed by the rules. Keep a short note in `docs/ai-use.md` of what was AI-assisted, since the submission must describe it.

## Local-only files

`sandbox/`, `.claude/`, `.obsidian/` and personal note files are git-ignored. Do not force-add them.
