# Day-one programmable-engine checks

These are executable smoke checks of Cramium PIO commit
`8a08e7e14c064331d7bffa5dfe61d1072ab606fe`. They do not use the dedicated UART
transmitter, board pins, or a hardcoded waveform source. Every program and
configuration value reaches the real engine through its APB interface.

## Run the unmodified RTL

From the repository root in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/test_engine_day_one.ps1
```

Or under WSL/Linux with Verilator, GNU make and a C++ compiler:

```bash
bash tools/test_engine_day_one.sh
```

The default input is the isolated [source import](../../third_party/cramium_pio/).
Set `PIO_SOURCE_ROOT` to test the original checkout with the same manifest.
`PIO_TEST_OUTPUT` and `PIO_TEST_BUILD` can override evidence/build directories.
The original run used system Verilator 5.032; the exact version is saved with
each run. Build warnings remain in `build.log`, including `UNOPTFLAT`.

The same checks also pass through the real external-reset wrapper. Run this
mode with `tools/test_engine_day_one.ps1 -Wrapper` in PowerShell, or with
`PIO_TEST_WRAPPER=1 bash tools/test_engine_day_one.sh` in WSL. It begins with
an explicit external reset assertion, then allows eight clocks after release;
it assumes no useful pre-reset power-up state. Its evidence is in `wrapper/`.

## Replay the synthesis frontend in a four-state simulator

Under WSL/Linux with the OSS CAD Suite installed at `~/oss-cad-suite`:

```bash
bash tools/synth_engine_day_one.sh --generic-core
bash tools/test_engine_day_one_four_state.sh
```

The second script sources the suite environment and uses Icarus plus Yosys's
simulation library for internal `$bwmux` cells. It simulates the generic Verilog
export from Slang/Yosys, without replacing the pin, WAIT, or instruction logic.
This is independent-simulator, four-state evidence for the exported design;
the original interface-heavy RTL is still tested directly in Verilator.

To replay a separately generated FPGA-normalized export:

```bash
PIO_GENERIC_NETLIST=/absolute/path/to/generic_core_fpga.v \
PIO_FOUR_STATE_LABEL=normalized_four_state \
bash tools/test_engine_day_one_four_state.sh
```

After successful Gowin mapping, replay the actual mapped integration top:

```bash
PIO_TEST_WRAPPER=1 PIO_GOWIN_CELLS=1 \
PIO_GENERIC_NETLIST="$PWD/test/output/pio_day_one/builder/synth.v" \
PIO_FOUR_STATE_LABEL=gowin_mapped_four_state \
bash tools/test_engine_day_one_four_state.sh
```

The mapped netlist in this replay came from the separate
`bash tools/synth_engine_day_one.sh --fpga-normalized` experiment, which
changes internal FPGA startup values and exceeds the interface-only gate.
Running the synthesis script without an argument instead attempts the original,
unmodified gate and records its result separately.

This loads the suite's Gowin `cells_sim.v` as well as `simlib.v`; the runner
records both library hashes and the exact netlist hash. An actual primitive
netlist is required; a file containing unmapped generic cells does not establish
Gowin synthesis. Independently audit the produced JSON with
`python3 test/engine_day_one/review_synthesis.py`.

Each replay also compares every external sample with the original RTL trace,
starting one nanosecond after the first rising edge **under asserted reset**.
This bounded comparison includes initial reset, program load, timing, WAIT,
host control, mid-run reset and restart. It establishes neither power-up
behavior before reset nor formal equivalence for untested instructions.

## What the assertions require

| Check | Independent expectation |
| --- | --- |
| APB setup/access | Drive on falling edges, capture ready/error/data on accepting rising edge; timeout after 20 access clocks |
| Configuration identity | `0x00200404` at byte offset `0x44` |
| Configuration/programming | Ordinary configuration readback and all 32 instruction slots, including 16-bit instruction truncation |
| Baseline program | `SET PINS,1 [3]` / `SET PINS,0 [3]`: 16 periods of four high/four low system clocks at divider one |
| Reload | Same engine, `SET [1]` / `SET [5]`: 16 periods of two high/six low clocks |
| Disable | PC and output stop for 20 clocks; native OE retains its prior value |
| Open drain | Engine release/low crossed with independent peer release/low; pulled-up bus resolves correctly; actively driving high fails |
| WAIT | Peer holds the actual observed SCL low for at least 20 clocks; a separate marker stays low until release and advances within 16 clocks |
| Host during WAIT | Status reads and disable finish; forced `SET PINDIRS,0` releases while disabled |
| Reset | Assert during WAIT and low drive; output latches clear and every driver releases at the first rising reset clock; independent peer remains effective |
| Restart | Reload after reset and verify a further 16 baseline periods |
| Unknowns | External output/OE/IRQ values are known after reset; this check is meaningful in the four-state replay |

Only SM0 is enabled; all four machines remain instantiated. GPIO 0 is a
**virtual** SCL/open-drain wire and GPIO 1 is a separate push-pull completion
marker. Their numbers do not identify physical Tang Dock header pins.

Four negative tests demonstrate that the checker rejects a readback mismatch,
an unanswered APB transaction, an error response, and a deliberately wrong
instruction delay. These injections modify only testbench observations or a
program seed; no imported source is changed. Nonzero exits and the expected
diagnostics are required, so an unrelated crash cannot count as rejection.

## Observed results and interpretation

The first completed RTL and generic four-state runs both passed **4,453
assertion evaluations and 208 APB transactions**. All transfers used one access
clock. The 16-period checks matched the expected four/four and two/six clocks.

The WAIT completion marker appeared five system clocks after the external
peer released SCL. Its trace shows two input synchronization stages, registered
instruction fetch, the machine's pin-state update, and the outer GPIO output
register. It does not mean every instruction takes five clocks: steady-state
`SET [3]` actions still last exactly four clocks each.

The FPGA-normalized generic export also passed the same positive and negative
checks. Both four-state exports match **2,092 external clock samples** from
the first settled reset edge through the final restart. An independent generated
Verilog comparison permits only the 16 expected SFR initializer changes (40
bits), with no reset/update/ISA logic differences. External reset before use is
mandatory; pre-reset startup states intentionally differ.

The real external-reset wrapper passed in both RTL and normalized generic
forms. The final mapped Gowin primitive netlist also passed the same 4,453
assertion evaluations, 208 transfers and four negative checker tests using
Icarus with the Gowin simulation library. Both wrapper replays match 2,091
external clock samples after the first explicit external reset assertion.
The preceding pre-reset sample is outside the contract. This is functional
simulation of the mapped circuit, without routed propagation delays.

Forced PINDIRS release appeared six clocks after the accepting APB edge,
including the imported control-pulse CDC and output pipeline. Native CTRL
disable **does not release OE**. Reset releases the core outputs on the first
rising clock while reset is asserted. These are distinct operations and must
not be reported as a two-clock safe-abort guarantee.

Evidence is generated under
[test/output/pio_day_one/verifier/](../output/pio_day_one/verifier/):

- `positive/run.log`, `events.log`, `metrics.json`, `cycles.csv`, `smoke.vcd`:
  direct-RTL checks, internal PC/tick/enable/delay/instruction observations.
- `negative_*/run.log`: expected failures for each checker injection.
- `four_state/`: independent simulation, its negative cases, and external
  cycle-by-cycle comparison against the RTL trace.
- `normalized_four_state/`: separate replay of the FPGA startup normalization.
- `wrapper/`, `wrapper_normalized_four_state/`: the same tests through the
  actual integration reset wrapper in RTL and normalized generic forms. Their
  comparison covers 2,091 clocks beginning with the first settled reset edge;
  the first pre-reset clock sample is excluded explicitly.
- `gowin_mapped_four_state/`: functional replay of the actual primitive netlist,
  including negative cases, model hashes and external trace comparison.
- `synthesis_crossreview.json`: independent actual-netlist cell-type/count,
  retained-machine and log inspection, separate from protocol/board claims.
- `import_crossreview.json`: byte-for-byte Git-object comparison of the 14
  compilation units, two includes and upstream license. Windows checkout CRLF
  normalization is intentionally separate from committed bytes.
- `summary.json`: consolidated results and independent normalization diff;
  regenerate after completed runs with
  `python3 test/engine_day_one/summarize_results.py` and save its JSON output.

The compact [2026-11-07 evidence snapshot](evidence/2026-11-07/README.md)
preserves the recorded run and reviews for sharing; the generated output
directory itself remains local and is regenerated by the scripts.

No physical FPGA run, UART frame, complete I2C transaction, analog rise-time
measurement, FIFO correctness proof, full RP2040 compatibility, routed timing,
ASIC area, or watchdog/abort override follows from this smoke test. The
`UNOPTFLAT` path involves output shifting; these SET/WAIT smoke programs do not
exercise that whole datapath. Protocol tests must cover it next.
