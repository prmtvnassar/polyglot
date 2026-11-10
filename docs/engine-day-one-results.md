# Engine day-one results

Recorded on 2026-11-07. The two agents worked from Cramium PIO commit
`8a08e7e14c064331d7bffa5dfe61d1072ab606fe`: one prepared the build and one
independently checked behavior and challenged its evidence. This is a **PIO
engine smoke test**, not an implementation of UART or I2C.

**Adoption gate: FAIL under today's interface-only adaptation limit.** The
unmodified design fails Gowin mapping on a register startup/reset conflict.
The successful mapping described below changes internal startup values, so it
is a separate experiment outside that limit; it does not satisfy DAY-06.
Keep the original failure and the experimental result for team review. The
next bounded step is to try a frontend that maps the unchanged design, or
explicitly reconsider the reset-dependent startup adaptation before adoption.

| Acceptance item | Result | Evidence |
| --- | --- | --- |
| Source pin and tool/device identity | PASS | [Source manifest](../third_party/cramium_pio/source_manifest.json) and [tool identity](../test/engine_day_one/evidence/2026-11-07/builder/environment.txt); physical board revision unknown |
| Elaboration and synthesis frontend | PASS | [Lint log](../test/engine_day_one/evidence/2026-11-07/builder/lint.log), with warnings; Slang/Yosys exported the design |
| Unmodified Gowin synthesis | FAIL | [Mapper failure log](../test/engine_day_one/evidence/2026-11-07/builder/synthesis.unmodified.failed.log.gz), [independent reproduction](../test/engine_day_one/evidence/2026-11-07/builder/synthesis_unmodified.log.gz), and [exit code](../test/engine_day_one/evidence/2026-11-07/builder/synthesis_unmodified.exit_code): initial/reset value conflict |
| Startup-normalized Gowin experiment | PASS, outside gate | [Synthesis review](../test/engine_day_one/evidence/2026-11-07/verifier/synthesis_crossreview.json); external reset required |
| Program readback, toggle, delay and wrap | PASS | [Expected/actual events](../test/engine_day_one/evidence/2026-11-07/verifier/positive/events.log) and [cycle trace](../test/engine_day_one/evidence/2026-11-07/verifier/positive/cycles.csv) |
| Open drain, WAIT, host control and reset | PASS | Same events and trace; native disable retains output enable |
| Physical FPGA test | NOT RUN | Not required for today's gate; actual B/C revision unknown |

## What works in simulation

The [smoke test](../test/engine_day_one/pio_smoke_tb.sv) controls the real
engine through its APB interface, with a 50 MHz simulated clock. It keeps the
complete four-machine design and enables only machine 0.

| Check | Result |
| --- | --- |
| Read configuration and write/read all 32 instruction words | PASS; 208 control transactions in the complete test |
| Run a two-instruction pin program | PASS; 16 periods, each four clocks high and four low |
| Replace the program without changing hardware | PASS; 16 periods, two clocks high and six low |
| Open-drain bus model | PASS; all four combinations of our driver and an independent low-driving peer |
| Wait for a peer holding the line low | PASS; stays blocked for at least 20 clocks, then responds five clocks after release |
| Host access while waiting | PASS; control reads and disable complete while the program is stalled |
| Reset and restart | PASS; the core releases its outputs on the first asserted-reset clock and runs again after reload |
| Negative checks | PASS; the test detects injected readback, timeout, error-response and timing failures |

Native disable **retains the previous output-enable state**. A forced release
in this test took six clocks after the APB write was accepted. There is no
implemented 1 ms timeout or two-clock safe-abort guarantee yet.

The direct RTL passed 4,453 assertion evaluations under Verilator. The original
generic export and an FPGA-adjusted generic export passed the same checks in
four-state Icarus simulation. Each export matched the original RTL's external
signals for 2,092 sampled cycles, from the first settled clock under reset
through loading, waiting, resetting and restarting. This is a comparison for
these test cases, not formal equivalence or a proof of every instruction.

The complete integration wrapper and final Gowin-mapped netlist also passed
the positive and four negative checks. The mapped simulation matched the
wrapper's external signals over 2,091 sampled clocks after explicit reset.
The test used Gowin's simulation models; it did not exercise a physical board.

## Build and source identity

The [isolated source import](../third_party/cramium_pio/README.md) contains the
original files and notices. Its [manifest](../third_party/cramium_pio/source_manifest.json)
records 17 SHA-256 hashes; the verifier also compared the files with the pinned
Git objects. The physical board's B/C revision remains **unknown**.

The original full four-machine design elaborated with Verilator. Its unsuppressed
diagnostics included width/timescale warnings and an output-shift scheduling
warning. Yosys's generic check found no structural loops, but the smoke test's
SET/WAIT programs do not prove the shift/FIFO paths correct.

The first unmodified Gowin synthesis failed because some upstream register
startup values conflicted with their reset values in the FPGA mapper. The
[audited FPGA-only adjustment](../third_party/cramium_pio/fpga_adaptation.json)
changes the initial values of **40 bits across 16 configuration registers** to
their existing reset values; it does not change the imported RTL. External
reset before use is required. The independent four-state replay checked the
adjusted model after reset; no claim is made for pre-reset equivalence.

**Experimental full Gowin mapping after startup normalization: PASS.** The
initial mapping attempt exposed the startup
conflict. A later incomplete mapping was rejected because it still contained
generic cells despite a successful tool exit. The final mapped design passed
structural and loop checks with no generic cells. It contains **37,950 LUT
instances, 3,303 flip-flops, 1,982 ALU cells and 64 RAM16SDP4 cells**, plus 185
abstract input/output buffers. An independent review checked the mapped cell
types and counts. These are FPGA synthesis counts for the complete, unoptimized
four-machine design; they are not ASIC area, a pin assignment, or routed timing.

The separate [integration wrapper](../src/engine_day_one/pio_day_one_top.sv)
uses a single clock and synchronizes external reset release. It was tested in
RTL and in four-state replays of the adjusted generic and mapped designs.
Physical startup and mapped timing remain unverified.

## Reproduce

From PowerShell at the repository root, run the original RTL test:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/test_engine_day_one.ps1
```

The [test README](../test/engine_day_one/README.md) describes the four-state
replays and evidence. Under WSL Ubuntu, use the installed OSS CAD Suite for the
[synthesis script](../tools/synth_engine_day_one.sh). Its default attempts the
unchanged gate; `--fpga-normalized` explicitly reproduces the separate,
out-of-scope startup experiment. Build and test logs,
waveforms, and generated netlists are under `test/output/pio_day_one/`; that
directory is intentionally ignored by Git and is regenerated by the scripts.
A compact [evidence snapshot](../test/engine_day_one/evidence/2026-11-07/README.md)
keeps the actual logs, traces, exit codes and independent reviews alongside the
project so the team can inspect this run without regenerating it.

## What this does not establish

- No physical FPGA test or board-ready engine bitstream has been performed.
- No complete UART frame, I2C transaction, FIFO test, or host bridge exists yet.
- No FPGA place-and-route timing, 50 MHz timing closure, ASIC area, or ASIC
  timing is established by these checks.
- The ideal digital bus model cannot measure real pull-up rise times.

The next decision is whether an unchanged-source synthesis flow can pass, or
whether the team accepts the documented startup adaptation. UART test cases and
an independent I2C peer can be prepared while that decision is open. After the
gate is resolved, connect the engine to a real host and the Tang board. Keep the
engine hardware unchanged while switching protocol programs.
