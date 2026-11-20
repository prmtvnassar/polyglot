# Notes

Facts that are easy to trip over. One line each.

## Tools

- The tests need `node`. The OSS CAD Suite does not include it; install it separately.
- Files must have LF line endings (`.gitattributes` does this). Windows line endings break the assembler.
- cocotb 2.0.1 refuses Python 3.14. Install it with `COCOTB_IGNORE_PYTHON_REQUIRES=1`; the chip test then passes.
- `bash test/engine/run.sh` tests the reference. Set `FIRMWARE=`, `ENGINE_V=` or `ENGINE_JS=` to test our own files.
- `lab.html` and `core.html` contain a copy of `engine.js`. After changing `engine.js`, rebuild them: `node build.js` in `isa-trial-0/lab/`, and the three scripts in `isa-trial-0/viz/` (`dump_all.sh`, `run_all.sh`, `node build_viz.js`).

## The engine

- One engine runs one program at a time. UART cannot send and receive at once.
- I2C read uses 51 of the 64 instruction slots. A 32-slot memory would not fit it.
- Loops run one more time than the number loaded: `ld x, 7` gives 8 passes.
- `push` never waits. If the host is not ready, the byte is lost.
- `wait` has no timeout. A stuck line hangs the program until reset.
- Reset does not clear program memory. The host must load all 64 slots.
- The engine expects cleaned inputs: `src/pin_sync.v`, two flip-flops per pin, outside the engine. The chip `rst_n` needs one too (`pin_sync #(.W(1))`). Not wired to the pins yet (Y-04).

## The programs

- The byte count of an I2C transfer is written in the program (`ld y`).
- After an I2C target refuses, the program starts a new transfer with the next host byte. The host must not send ahead.
- I2C clock low time must be at least 5 ticks at 100 kHz. An early draft of I2C read had 4 before the stop; the tests caught it.

## The tests

- The Verilog under test must be a module named `te16_core` with the reference's connections and registers named `pc`, `dly`, `x`, `y`, `osr`, `isr`, `b`, `mem`.
- `lab.html`'s built-in I2C target only accepts writes. Use the tests to check I2C read.
- The "broken copies" step only runs on the reference Verilog.
- Verilator lint needs each file named after its module (`te16_core.v` holds `te16_core`).
- With memory in its own module, `dut.mem` no longer exists, so `src/te16_core.v` keeps an iverilog-only copy for `tb_control.v`.
- `RANDOM_PROGRAMS=5000` takes about 1 minute and 200 MB.

## Not done

- Nothing has run on real hardware.
- No host link, byte queues or pin wiring yet.
