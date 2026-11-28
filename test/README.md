# Tests

| File | What it checks | Run |
| --- | --- | --- |
| `run.sh` | Everything below except the chip test, in order; then lint | `bash test/run.sh` |
| `programs.test.js` | Every program in `firmware/` and `firmware/v1/` against independent models of the other device, every byte value | `node test/programs.test.js` |
| `verilog.test.js` | `src/polyglot_core.v` against the simulator (`tools/engine.js`), every register after every tick; then 45 broken copies of the Verilog, each of which must be caught | `node test/verilog.test.js` |
| `testbenches/` | The Verilog testbenches: `tb_lockstep.v` (used by `verilog.test.js`), `tb_control.v` (reset, stop and start, loading, divider), `tb_pinsync.v` | through `run.sh` |
| `common.js` | What the two `.js` tests share | |
| `Makefile`, `cocotb_test.py`, `tb.v` | cocotb chip test of `src/project.v` through the pins. Tiny Tapeout's checks run it here, so these stay at the top of `test/` | `cd test && make -B` |

Gate level, after a chip build: `make -B GATES=yes`. Waveform: `gtkwave tb.fst`.

See `docs/isa.md` section 8 for what the tests check.
