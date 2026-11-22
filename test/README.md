# Tests

| Where | What | Run |
| --- | --- | --- |
| `engine/` | Icarus + JavaScript engine tests: programs, Verilog against the simulator, control, pin cleaning | `bash test/engine/run.sh` |
| `engine/reference/` | The known-good engine Verilog the tests compare against | |
| `testbenches/` | The Verilog testbenches the engine tests use | |
| top of `test/` | cocotb chip test of `src/project.v` (`Makefile`, `cocotb_test.py`, `tb.v`). Tiny Tapeout's checks run it here | `cd test && make -B` |

Gate level, after a chip build: `make -B GATES=yes`. Waveform: `gtkwave tb.fst`.

See `docs/isa.md` section 8 for what the engine tests check and section 9 for testing your own files.
