# Protocol Emulator ASIC

Entry for the [Jane Street protocol emulator ASIC competition](https://blog.janestreet.com/protocol-emulator-asic-competition/): a reprogrammable protocol engine (UART, SPI, I2C) for Tiny Tapeout on IHP SG13CMOS5L, 8x4 tiles.

**Hard deadline: Jan 18, 2027. Team target: Jan 11.** Submission needs a public repo, RTL, tests, a passing GDS/precheck, ISA and toolchain docs, a verification write-up and an AI-use note.

## Where things are

```
firmware/              the five original programs (.asm): UART send and receive, SPI, I2C write, I2C read
  v1/                  the same protocols for instruction set v1 (docs/isa.md section 11): faster, fewer slots
src/                   the chip Verilog (required by Tiny Tapeout)
  project.v            the chip top, module tt_um_prmtvnassar_protocol_emulator: engine on the pins, temporary loader
  polyglot_core.v      the engine, with its program memory (64 x 16 bits)
  pin_sync.v           input pin cleaning
tools/
  engine.js            assembler + simulator, the one copy (the tests and ref-only-learning/sim.html use it)
  lint.sh              checks the chip Verilog with Verilator
  watch.js             live monitor for firmware/v1: node tools/watch.js all (or a protocol name)
  render_gds.py        draws a chip build's layout (GDS) as a PNG in the IHP colours; pictures go in docs/images/
fpga/                  the Tang Mega board build (Gowin): build.tcl, board_top.v, board.cst. Its output (impl/) is never committed
  cmod_a7/             the Cmod A7-35T build (openXC7): cmod_top.v, pin file, Makefile; make sim / make program
ref-only-learning/     reference pages, for learning only: open in a browser, nothing to install or build
  sim.html             edit and run programs, see the waveforms
  core.html            the original engine one clock at a time (not maintained)
  choices.html         every design choice as of 15 November (not maintained)
  engine-explained.md  the engine from first principles; designing an instruction set on paper
  github-teamwork.md   team rules for branches, commits, pull requests
test/
  Makefile, cocotb_test.py, tb.v, requirements.txt
                       cocotb chip test through the pins: cd test && make (must stay here for Tiny Tapeout)
  run.sh               every engine test, one command: bash test/run.sh
  programs.test.js     every program against independent models of the other device
  verilog.test.js      src/polyglot_core.v against the simulator, tick by tick; broken copies it must catch
  common.js            what the two share
  testbenches/         the Verilog testbenches the tests use
docs/                  isa.md (the engine spec: start here), info.md (Tiny Tapeout datasheet), area.md, results.md (every measured number), protocol-tricks.md (research), ai-use.md, rohan-updates.md, youssef-updates.md
context/context.md     shared notes for both AI assistants
TASKS.md, Roadmap.md   the task list; competition rules and limits
```

**Where new things go**

- A program: `firmware/`.
- Chip Verilog: `src/`, and list it in `info.yaml`.
- FPGA board files: `fpga/`.
- A Verilog testbench: `test/testbenches/`. An engine test script: `test/`, run from `test/run.sh`.
- Anything a script generates (traces, `.vvp` files, `run/` folders, logs) is never committed.
- Do not move `info.yaml`, `src/project.v`, `src/config.json`, `docs/info.md`, `LICENSE`, `.github/`, or the cocotb files at the top of `test/`. Tiny Tapeout's checks expect them there.

- Log AI-assisted work in `docs/ai-use.md`; the submission must describe it.

## Local-only files

`sandbox/`, `.claude/`, `.obsidian/` and personal note files are git-ignored. Do not force-add them.
