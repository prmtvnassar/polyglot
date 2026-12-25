# Protocol Emulator ASIC

Entry for the [Jane Street protocol emulator ASIC competition](https://blog.janestreet.com/protocol-emulator-asic-competition/):

We are building an engine that translates protocols entirely on the core. The second prong of our project is a custom compiler! Stay tuned 

## Where things are

```
firmware/              the translators (.asm): one protocol in, another out, no host in between
  spi_to_uart.asm      an SPI device's bytes out as UART
src/                   the chip Verilog (required by Tiny Tapeout)
  project.v            the chip top, module tt_um_prmtvnassar_protocol_emulator: engine on the pins, temporary loader
  polyglot_core.v      the engine, with its program memory (64 x 16 bits)
  pin_sync.v           input pin cleaning
tools/
  engine.js            assembler + simulator, the one copy (the tests and ref-only-learning/sim.html use it)
  lint.sh              checks the chip Verilog with Verilator
  watch.js             live monitor for firmware/: node tools/watch.js all (or a program name)
  render_gds.py        draws a chip build's layout (GDS) as a PNG in the IHP colours; pictures go in docs/images/
fpga/                  the Tang Mega board build (Gowin): build.tcl, board_top.v, board.cst. Its output (impl/) is never committed
ref-only-learning/     reference pages, for learning only: open in a browser, nothing to install or build
  sim.html             edit and run programs, see the waveforms
  core.html            the original engine one clock at a time (not maintained)
  choices.html         every design choice as of 15 November (not maintained)
  engine-explained.md  the current engine: how it works, how to rebuild and test it
  github-teamwork.md   team rules for branches, commits, pull requests
test/
  Makefile, cocotb_test.py, tb.v, requirements.txt
                       cocotb chip test through the pins: cd test && make (must stay here for Tiny Tapeout)
  run.sh               every engine test, one command: bash test/run.sh
  programs.test.js     every translator against independent models of the devices on both ends
  verilog.test.js      src/polyglot_core.v against the simulator, tick by tick; broken copies it must catch
  common.js            what the two share
  testbenches/         the Verilog testbenches the tests use
verification/          the verification loop (start with verification/README.md): bash verification/verify.sh quick|full|deep
  verify.sh            every method as a stage: lint, lockstep on two simulators, coverage, live rules, formal proofs,
                       equivalence, mutants, protocol programs, chip test
  formal/              the rules (engine_props.vh), the proof jobs, and isa_spec.v: docs/isa.md as a model
  regressions/         saved failing cases, replayed in every run
  findings.md, waivers.md   what the loop found; which holes are accepted, and why
  protocols/, run.js   100 protocol programs and their device models (node verification/run.js)
.claude/agents/        the loop's three agents: verifier, verify-spec-reader, verify-attacker
.claude/skills/verify/ the /verify command for Claude Code
docs/                  isa.md (the engine spec: start here), verification.md (the current verification report, written by
                       verify.sh), info.md (Tiny Tapeout datasheet), area.md, ai-use.md
TASKS.md               the task list
competition-rules.md   competition rules, judging, what to hand in, chip limits
```

**Where new things go**

- A translator: `firmware/`, named `<in>_to_<out>.asm`.
- Chip Verilog: `src/`, and list it in `info.yaml`.
- FPGA board files: `fpga/`.
- A Verilog testbench: `test/testbenches/`. An engine test script: `test/`, run from `test/run.sh`.
- Anything a script generates (traces, `.vvp` files, `run/` folders, logs) is never committed.
- Do not move `info.yaml`, `src/project.v`, `src/config.json`, `docs/info.md`, `LICENSE`, `.github/`, or the cocotb files at the top of `test/`. Tiny Tapeout's checks expect them there.

- Log AI-assisted work in `docs/ai-use.md`; the submission must describe it.

## Local-only files

`sandbox/`, `.claude/` (except `agents/` and `skills/`), `.obsidian/` and personal note files are git-ignored. Do not force-add them.
