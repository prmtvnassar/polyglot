# Protocol Emulator ASIC

Entry for the [Jane Street protocol emulator ASIC competition](https://blog.janestreet.com/protocol-emulator-asic-competition/): a reprogrammable protocol engine (UART, SPI, I2C) for Tiny Tapeout on IHP SG13CMOS5L, 6x4 tiles.

**Hard deadline: Jan 18, 2027. Team target: Jan 11.** Submission needs a public repo, RTL, tests, a passing GDS/precheck, ISA and toolchain docs, a verification write-up and an AI-use note.

## Where things are

| Path | What |
| --- | --- |
| `docs/SETUP.md` | Environment setup and the CI jobs |
| `TASKS.md` | The task list |
| `Roadmap.md` | Competition rules, judging, and the chip's hard limits |
| `src/` | RTL (top module `tt_um_prmtvnassar_protocol_emulator` in `project.v`) |
| `test/` | cocotb test for the chip top; `test/engine/` holds the engine tests (`bash test/engine/run.sh`) |
| `firmware/` | Assembly programs for the engine. `firmware/reference/` holds the five tested ones |
| `tools/` | Lint script |
| `isa-trial-0/` | Reference engine: Verilog, assembler, simulator, and browser pages to run programs |
| `docs/` | `isa.md` (the engine spec: start here for the design), `info.md`, `area.md`, `submission.md`, `ai-use.md` |

## Working together

- One task = one branch (`ID-short-name`, e.g. `ISA-03-encoding`) = one PR into `main`. Small PRs, reviewed by the other person before merge.
- Commit messages start with the task ID: `ISA-03: encode delay and side-set fields`.
- Never merge a PR that breaks the tests or the chip build.
- Verilog rules: drive every declared output (synthesis deletes the rest), reset everything with `rst_n`, no accidental latches.
- Log AI-assisted work in `docs/ai-use.md`; the submission must describe it.

## Local-only files

`sandbox/`, `.claude/`, `.obsidian/` and personal note files are git-ignored. Do not force-add them.
