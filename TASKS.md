# Task list

Working document for splitting and grouping work. The technical scope follows [design-guide.tex](docs/design-guide.tex), revision 0.2. Its architecture choices are proposals until the relevant DEC tasks are reviewed. Dates below are the original targets; DEC-09 must reconcile them with actual progress and weekly availability.

**How to use it**
- Take a task: write your name in **Owner**, make a branch named after the ID. Tick **✓** when merged.
- **Needs** lists prerequisites for completing a task. Draft specifications, models and test plans can develop together before their implementation tasks start. Tasks with no dependency can start now.
- **h** is a rough estimate in hours. Anything over 4 h should be split before you start.
- **Gate** tasks (marked 🚪) are decisions. Nothing downstream of a gate starts until it is written down in `docs/design-rationale.md`.
- Owner suggestion, not a rule: **nassar** (learning, ~3 h/week) and **rohan** (FPGA) are equals. Extra members can take any open workstream.

**Constraints:** 24 digital pins (8 in, 8 out, 8 bidirectional with per-pin output enable), plus clock and reset; the currently specified 6x4 allocation; reprogramming after fabrication; and the Tiny Tapeout flow. Check electrical limits against the selected board and CMOS5L pad/library revision. The current 20 ns configuration is a 50 MHz target, not a measured maximum. Generic 66 MHz pad guidance and 320 DFFs/tile estimates are not CMOS5L sign-off limits. Reload and verify the image after reset or reselect.

## Current planning priorities

The task IDs, recorded owners and completion checkboxes are retained. A checked infrastructure task records setup work; it does not prove the proposed core, firmware or capture block works. The current checkout still has the template adder and smoke test.

1. Finish machine setup and take the UART TX through tests, lint and hardening: INF-05, REF-01, INF-07/08/10.
2. Write protocol budgets and compare PIO, then choose the feature and host scope: DOC-02, ISA-02, DEC-01/05/08. CAP-09 supplies the capture capacity calculation.
3. Develop the ISA, cycle contract, crossing review, host protocol and independent model together: ISA-03/10, ARC-02/07/08, VER-10/15. Freeze only after ISA-08 traces agree.
4. Build the core and verified host loader, then run firmware and capture regressions. New host/capture tasks are part of the baseline, not optional polish.
5. Keep hardening as integration proceeds. Final acceptance includes setup and hold, reviewed timing exceptions, functional/netlist tests and reports from the submitted revision.
6. Complete DEC-09 before treating the old dates or hour estimates as commitments. Review the changed proposal in DOC-12; extra contexts, replay and automatic shift transfers remain deferred.

For conflicting technical assumptions in older planning notes, use the revised guide and the workstream rows below until the team records a replacement decision.

## Original catch-up sprint: Wed Oct 28 to Sat Oct 31

These dates and owner assignments describe the original sprint plan, not confirmed completion or the current schedule. Technical examples below have been aligned with the revised guide; use the current priorities and DEC-09 to schedule unfinished work.

Nothing was done before Oct 28, so the work due by Oct 25 (weeks 0+1), Nov 1 (week 2) and Nov 2 (week 3) is pulled into these four days. **nassar** = Youssef, **rohan** = Rohan. Each task below says who, how long, the exact steps, and what "done" looks like. The bracketed IDs are the workstream tasks this closes; tick those below when merged.

**Priority:** **P0** = the Nov 1 milestone, must finish. **P1** = week 3, finish if at all possible. **P2** = pulled forward from week 4, first to cut.
**The bottleneck is CI.** A GDS run takes about 50 minutes, so the UART design must be merged to `main` by **Wed night**. Everything P0 hangs on that run.
**Budget:** about 16 h for nassar, 14 h for rohan. If either person has less, cut from the bottom of each day (P2 first, then P1), never the P0 tasks.
**Ground rules:** one task = one branch named after the ID = one reviewed PR into `main`. From the repository root, run `(cd test && make -B && python -m cocotb_tools.check_results results.xml) && bash tools/lint.sh` before an RTL push. Check the current PR-head results before merging. Full rules are in [docs/SETUP.md](docs/SETUP.md).

**Already in place (done by nassar, Oct 28):** template imported at 6x4 with the right module name; `test`, `lint`, `docs`, `gds` workflows; `tools/lint.sh`; PR template; `docs/info.md` and the first pin labels filled in; `docs/SETUP.md`. The first unmodified template GDS run passed `gds`, `precheck` and `gl_test`.

### Wednesday Oct 28

**S1. rohan: set up your machine** (about 1.5 h, P0) [INF-05]
1. Open [docs/SETUP.md](docs/SETUP.md) and do steps 1 to 7 in order. Each step has a **Check** line; do not move on until it passes.
2. Step 7 must end with `TESTS=1 PASS=1 FAIL=0` and `LINT OK`.
3. Do step 7b (Docker) now so Thursday's local harden is not blocked.
4. Step 9: your first PR adds your row to the table in `docs/SETUP.md`. Ask nassar to merge it.
**Done when:** your PR is merged and the `test`, `lint` and `docs` jobs on it are green.

**S2. nassar: confirm the workflows on `main`** (0.5 h, P0) [INF-06]
1. On GitHub, Actions tab: open the latest run on `main` and confirm `test`, `lint`, `docs` are green and `gds` is green or running.
2. If `docs` is red, open its log; it names the missing field (it should be green now that `docs/info.md` and the pinout are filled).
3. Write the working rules in your own words in the group chat: no direct pushes to `main`, one PR per task, the other person reviews.
(Record whether protection is enabled for this repository; the reviewed-PR agreement applies regardless.)
**Done when:** you both know where CI results are and the rules are agreed.

**S3. rohan: the UART transmitter** (2 h, P0) [REF-01]
Branch `REF-01-uart-tx`. Create `src/ref_uart_tx.v`:
1. Ports: `clk`, `rst_n`, `send` (1 bit), `data` (8 bit), `tx` (1 bit out), `busy` (1 bit out). Use a proposed `CLKS_PER_BIT` default of **434** for a 50 MHz example clock; test 520 at an example 60 MHz too. Calculate the actual baud/error for each; neither clock is a measured silicon limit.
2. States: IDLE (`tx`=1), START (`tx`=0), DATA (8 bits, **LSB first**), STOP (`tx`=1). A counter `clk_cnt` counts 0 to `CLKS_PER_BIT-1` per bit; a 3-bit `bit_idx` counts the data bits.
3. While `send` is high and the state is IDLE, load `data` into a shift register and go to START. After STOP, return to IDLE; if `send` is still high, start the next frame immediately.
4. Reset (`rst_n` low) puts it in IDLE with `tx`=1 and clears both counters. Use `always @(posedge clk)` and `<=`.
5. Draw the state diagram on paper first (the roadmap's rule), then write the `case`.
**Done when:** an independent monitor sees idle high, a start bit, eight LSB-first bits for 0x55 and a stop bit, each lasting the selected divisor count. Define and test the inter-frame send/busy behavior.

**S4. rohan: put the UART on the chip pins** (1 h, P0) [INF-07]
Same branch, after S3:
1. In `src/project.v` replace the adder with an instance of `ref_uart_tx`: `send = ui_in[0]`, `data = 8'h55`, `uo_out = {7'b0, tx}`, `uio_out = 8'b0`, `uio_oe = 8'b0`. Drive every output, using deliberate constants for unused pins. Investigate unexpectedly removed logic rather than inferring its cause from cell count alone. Keep the unused-input annotation.
2. Add `ref_uart_tx.v` to `source_files:` in `info.yaml` and to `PROJECT_SOURCES` in `test/Makefile`.
3. The template test in `test/test.py` checks the old adder and will fail now. In the same PR replace it with a minimal test: reset, then check `uo_out[0]` is 1 (idle) while `ui_in[0]` is 0. nassar's S6 replaces this with the real test.
4. Run the chained test/result/lint command in Ground rules, push the task branch, open the PR and request review.
**Done when:** the PR is merged into `main` and the `gds` job starts. **Wed night milestone: the GDS run is running.**

**S5. nassar: the four week-1 circuits** (3 h, P1) [week 0/1]
Keep these in `sandbox/` (local, not in the repo); you reuse them in the receiver on Friday. Each gets a small testbench and a GTKWave check:
1. `pulse_gen.v`: one-cycle pulse every N clocks (this is the baud tick).
2. `edge_detect.v`: for an asynchronous level, use two synchronization stages plus a history register and compare successive synchronized samples; test the minimum pulse-width assumption.
3. `shift_reg8.v`: 8-bit shift register, serial in, parallel out.
4. `tristate_demo.v`: `assign pin = oe ? 1'b0 : 1'bz;` driven low or released, simulated.
Reference snippet and run commands: the counter example in `docs/design-guide.tex`; `iverilog -o a.out x.v x_tb.v && vvp a.out && gtkwave x.vcd`.
**Done when:** you can show each waveform and say what it does.

**S6. nassar: the UART test and the protocol doc** (3 h, P0/P1) [VER-01, DOC-02]
Branch `VER-01-uart-test`, start after S4 merges (or work on it locally against rohan's branch):
1. In `docs/protocols.md`, describe 8N1 and calculate bit periods for the 50 MHz/434 and 60 MHz/520 examples. Derive receiver margin including start-detection latency, phase and both clock errors; do not assert a universal ±2% tolerance.
2. In `test/test.py` write a cocotb test that: starts a clock, resets, sets `ui_in[0]=1`, waits for `uo_out[0]` to fall, waits 1.5 bit periods, then samples one bit every `CLKS_PER_BIT` clocks, collects 8 bits LSB first, checks the stop bit is 1, and `assert`s the byte is `0x55`. (The cocotb calls you need are in `docs/design-guide.tex`, section on tests: `Clock(...)`, `await RisingEdge(...)`, `await ClockCycles(..., n)`, `assert`.)
3. Prove the test can fail: change the expected byte to 0x54 once and confirm it reports FAIL, then restore.
**Done when:** `make -B` shows `PASS` for the decode test and the PR is open.

**Wednesday night check:** rohan's S1 and S4 PRs merged, nassar's PR open, `test`, `lint`, `docs` green on `main`, and the `gds` run in progress (check the Actions tab; it finishes about 50 minutes after the merge).

### Thursday Oct 29

**S7. nassar: read the first area and timing reports** (1 h, P0) [INF-08]
1. Read the finished GDS reports and record mapped area, cell count, placed utilization, setup and hold slack, clock constraint and source revision.
2. Append a row to the existing `docs/area.md` using the actual run date and artifact links.
**Done when:** the area and timing evidence is recorded and reviewed.

**S8. nassar: optional report-debugging exercise** (0.5 h plus a wait) [INF-09]
1. Use a saved failing report or a scratch branch with deliberately tight timing/area constraints. A small UART may fit at 1x1, so failure is not guaranteed.
2. Explain the failing path or placement/routing condition and record the evidence in `docs/area.md`.
3. Keep experimental settings out of `main`.
**Done when:** the report and likely repair are understood; a clean result is also recorded honestly.

**S9. nassar: finish the UART test** (2 h, P1) [REF-03]
Extend S6's test at divisors 434 and 520; check consecutive frames and the documented inter-frame gap; drop `ui_in[0]` mid-frame and confirm completion. S9 covers the TX portion of REF-03; complete receiver/mismatch coverage after S15 before closing REF-03.
**Done when:** `test/test_uart.py` content is merged (or `test.py` holds all of it) and `test` is green in CI.

**S10. rohan: lint in CI, verify it catches bugs** (1.5 h, P1) [INF-12]
The `lint` workflow and `tools/lint.sh` already exist. Prove they work: on a scratch branch add an undriven output to `project.v`, push, confirm the `lint` job goes red with a clear message; then delete the branch. Write the one-line "what lint catches" note in `docs/SETUP.md` troubleshooting.
**Done when:** you have seen `lint` fail on a seeded bug and pass on `main`.

**S11. rohan: harden locally** (3 h, P0) [INF-10]
1. Follow [docs/SETUP.md](docs/SETUP.md) step 7b and the [Tiny Tapeout local hardening guide](https://tinytapeout.com/guides/local-hardening/).
2. Harden the merged UART design once. **Time the run** and write the wall-clock time in `docs/area.md`.
3. Write the exact commands that worked in a new section of `docs/SETUP.md` ("Local hardening") so nassar can repeat them.
**Done when:** a local GDS exists and the commands are written down for nassar.

**S12. nassar + rohan: docs job green** (0.5 h, P0) [DOC-01, DOC-09]
`docs/info.md` and the pinout labels are already filled. Confirm the `docs` job is green on `main`; fix whatever it names if not.

### Friday Oct 30

**S13. rohan: gate-level simulation** (2 h, P1) [INF-14]
1. Confirm `gl_test` passed for the same source revision and UART image being reviewed.
2. Locally: download the `gds` run's artifact that contains `gate_level_netlist.v` into `test/`, then `cd test && make -B GATES=yes`.
**Done when:** the UART test passes at gate level both in CI and on your machine.

**S14. nassar: UART area and timing** (1 h, P1) [REF-04]
From the GDS reports (or the local run) record the UART design's cell count and critical path in `docs/area.md`. Compare against the template's near-empty design: the difference is the cost of one UART.

**S15. nassar: the UART receiver** (3 h, P2) [REF-02]
Branch `REF-02-uart-rx`. Synchronize RX, validate the start bit, sample data with an explicit phase budget, and report a low stop bit as a framing error. Reuse the S5 exercises where appropriate. Test all bytes with an independently timed peer, including phase/clock mismatch, false starts and reset; add TX/RX loopback as a supplementary check.
**Done when:** the receiver passes the independent tests within a documented timing envelope.

**S16. rohan: FPGA board decision** (2 h, P2) [FPG-01]
1. Look at the template's `.github/workflows/fpga.yaml` (iCE40UP5K, manual trigger). Run it once from the Actions tab (workflow_dispatch) and confirm the bitstream builds.
2. If you own a different board, note which and write the list of `ui_in/uo_out/uio` pins it can map in `docs/hardware.md`.
**Done when:** `docs/hardware.md` states the board and whether we use the template flow or a custom wrapper.

**S17. nassar + rohan: the cut-line** (0.5 h, P1) [DEC-07]
Write in `docs/design-rationale.md`: if behind again, cut in this order: fixed-function SPI/I2C RTL, stretch protocols, novelty extras; **never** verification or the weekly harden.

### Saturday Oct 31

**S18. rohan: one command for the weekly ritual** (1.5 h, P2) [INF-11]
`tools/weekly.sh` runs RTL tests, checks their fresh results, runs lint, then invokes the local harden from S11. Stop on failure and collect mapped area, utilization, setup/hold and revision/tool metadata for `docs/area.md`.

**S19. nassar: progress log** (0.5 h, P1) [DOC-10]
README: add "Progress log" with one line per day this week.

**S20. nassar + rohan: integrate and tag** (1 h, P0)
1. Merge only reviewed PRs whose required current checks pass. Verify the milestone revision on `test`, `lint`, `docs`, `gds`, `precheck` and `gl_test`.
2. `git tag v0.1-first-gds && git push origin v0.1-first-gds`.
3. Tick only workstream tasks whose acceptance criteria and review are actually complete. A milestone tag does not automatically close receiver, documentation or physical-debugging tasks.

**S21. nassar + rohan: plan Monday Nov 2** (0.5 h, P1)
Decide owners for the next block and write them in the Owner column: `ISA-02` (read the RP2040 PIO chapter) and `REF-05`/`REF-06` (SPI master and its test model).

**Sprint exit criteria (Saturday night):**
1. A GDS built from our own RTL, with area, setup/hold and revision evidence in `docs/area.md`.
2. The UART cocotb test and the gate-level test pass (week 3).
3. Local hardening works on at least one machine, with the commands written down (week 3).
4. `main` is green on every workflow and tagged `v0.1-first-gds`.
Use the actual results and remaining capacity to revise the next target in DEC-09.

## Original milestone targets, pending DEC-09 review

| Date       | Milestone                                                                  | Unlocked by                 |
| ---------- | -------------------------------------------------------------------------- | --------------------------- |
| Oct 25     | Template green in CI; team set up                                          | INF-01…INF-06               |
| Nov 1      | GDS from our own RTL with area and setup/hold reports                      | INF-07, INF-08, INF-10       |
| Nov 15     | UART verified; **novelty angle chosen**                                    | REF-01…REF-04, DEC-01       |
| Nov 22     | UART reference, independent protocol peers and timing/operations budgets; fixed SPI/I2C RTL optional | REF-01…REF-04, REF-06, REF-10, DOC-02, ISA-01 |
| Dec 6      | ISA/cycle/host contract reviewed against model traces, with area and crossing budgets | ISA-09, ARC-04, ARC-07, ARC-08, DOC-12 |
| Dec 20     | UART firmware loaded and verified through the host port runs on the core  | COR-10, LDR-02, FW-01        |
| Dec 27     | All three protocols from firmware                                          | FW-02…FW-04                 |
| Jan 3      | Bounded capture demo with decoded records, known limits and overflow test | CAP-08, VER-17               |
| Jan 10     | Final revision passes functional/netlist checks and physical acceptance   | PD-13, VER-14, SUB-02        |
| **Jan 11** | **Submit (target).** Hard deadline Jan 18                                  | SUB-*                       |

## Critical path

`INF-07/10 (own RTL to GDS) → DEC scope + ISA/ARC/VER draft contracts → ISA-09 → COR/LDR → FW/CAP → VER + PD-05/08 → clean rebuild + PD-13 → SUB-05`

Harden incrementally from the first core commit. PD-05 is final integrated acceptance; it does not delay earlier PD-02 runs. PD-06/07 diagnosis can begin on any failing run, so they do not require PD-05 to have passed. Deferred replay, target roles and concurrency do not block the baseline release.

---

## DEC — Decisions (gates)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| DEC-01 🚪 | Choose the novelty scope: dedicated timestamped capture, protected open-drain control and bounded WAIT are the guide proposal; identical endpoint/sniffer firmware is not assumed | Decision in `docs/design-rationale.md` names a measurable benefit, comparison workload and unsupported features | ISA-02, REF-04 | 2 |  | [ ] |
| DEC-02 🚪 | Choose instruction storage using mapped CMOS5L area, access latency and available macro geometry; start with 64 x 18 flops as a proposal | Variant measurements and chosen depth/width in `docs/area.md`; no generic bits-per-tile fit claim | ISA-03, INF-10 | 2 |  | [ ] |
| DEC-03 🚪 | Choose an initial system-clock constraint and protocol budgets; the existing 20 ns setting is a 50 MHz target, not a measured limit | Initial target and assumptions recorded; final supported clock requires PD-05 setup/hold evidence | INF-08, ARC-03 | 1 |  | [ ] |
| DEC-04 🚪 | Keep 6x4 unless an official competition update and supported template permit 8x4 | Decision cites the rules/template revision; changing size requires another hardening run | PD-03 | 1 |  | [ ] |
| DEC-05 🚪 | Choose the framed host port; guide proposal reserves select, serial clock and data inputs plus a readback output, sampled on the system clock | Decision records pins, timing approach and required operations; packet details are ARC-08 | ISA-02 | 2 |  | [ ] |
| DEC-06 🚪 | Stretch protocol scope: low-speed USB and/or 10 Mbit Ethernet, yes or no | Written yes/no. Default: no until all three base protocols run from firmware | FW-04 | 1 | | [ ] |
| DEC-07 🚪 | Cut-line: list of what is dropped first if behind (default order: fixed-function SPI/I2C RTL, stretch protocols, novelty extras, never verification) | Section in `docs/design-rationale.md` | | 1 | | [ ] |
| DEC-08 🚪 | Choose capture width, depth, trigger and overflow policy after a capacity calculation; guide proposal is 32-bit system-clock timestamps and 64 x 40-bit records | Document session-duration bound, event budget, stop-on-overflow behavior, host readout and area experiment; streaming/replay remain deferred | DEC-01, CAP-09 | 2 | | [ ] |
| DEC-09 🚪 | Rebaseline remaining work against actual weekly availability and the Jan 11 target; split tasks above 4 h before assignment | Both owners agree on capacity, next milestone and a minimum submission scope; past targets are recorded as achieved or missed with evidence |  | 1 | | [ ] |

## INF — Repo, flow, CI

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| INF-01 | Fork/import the [cmos5l template](https://github.com/TinyTapeout/ttihp-verilog-template/tree/cmos5l) into this repo without breaking its paths (`info.yaml`, `src/`, `test/`, `.github/`, `docs/info.md`) | Template files present; CI workflows present | | 1 | | [x] |
| INF-02 | Set `tiles: "6x4"`, title, author(s), description, rename top module to `tt_um_prmtvnassar_protocol_emulator` in `src/project.v` and `info.yaml` | Names match exactly | INF-01 | 0.5 | | [x] |
| INF-03 | Push with unchanged logic, watch the GDS action pass (use the latest action; the CMOS5L install bug was fixed) | Green CI run linked in README | INF-02 | 1 | | [x] |
| INF-04 | Download the GDS artifact, open the render, confirm it looks sane | Screenshot in `docs/images/` | INF-03 | 0.5 | | [x] |
| INF-05 | Install OSS CAD Suite (WSL on Windows) for every team member; verify `iverilog`, `yosys`, `verilator`, `gtkwave`, `sby` | Everyone can run `make -B` in `test/` | | 1 each | nassar done, rohan pending (S1) | [ ] |
| INF-06 | Agree on reviewed PRs into main, task-ID branches and collaborator access; enable repository protection if available | Second person has completed a reviewed PR; enforcement settings or team agreement are recorded |  | 0.5 | nassar: rohan added; branch protection needs public repo or Pro | [ ] |
| INF-07 | Replace template logic with a fixed-divisor UART TX (0x55 repeating, 115200); drive every declared output | GDS action green | INF-03, REF-01 | 2 | | [ ] |
| INF-08 | Record mapped area, cell count, placed utilization, setup and hold slack, constraints and source revision | A report-linked row in `docs/area.md` identifies the exact design and clock | INF-07 | 1 |  | [ ] |
| INF-09 | Optional failure-reading exercise on a scratch branch using a saved failure or deliberately tight area/timing constraints; 1x1 need not fail | Explain one placement/routing/timing failure and its report; scratch settings never enter main | INF-07 | 1 |  | [ ] |
| INF-10 | Install LibreLane locally and harden locally ([guide](https://tinytapeout.com/guides/local-hardening/)). Needed because the 6-hour Actions limit can hit a full design | `make`-style one-command local harden documented in README; run time recorded | INF-07 | 3 | | [ ] |
| INF-11 | Script RTL tests, fresh result checking, lint and local hardening; collect area, setup/hold and tool/PDK revisions | `tools/weekly.sh` stops on failure and produces evidence tied to the tested commit | INF-10 | 2 |  | [ ] |
| INF-12 | Add RTL lint (verilator `--lint-only`) to CI so undriven outputs and latches fail fast | CI job fails on a seeded bug | INF-03 | 1.5 | nassar | [x] |
| INF-13 | Run the existing RTL cocotb workflow on pushed task branches and inspect the PR head results | Workflow is present; each merge checks its current head rather than a stale run | INF-03, VER-01 | 1.5 | nassar | [x] |
| INF-14 | Add gate-level sim job (`make -B GATES=yes`) to CI | Job runs after harden | INF-13 | 2 | nassar | [x] |
| INF-15 | Confirm the submission flow: what the form wants, when it opens (organisers add it closer to Jan 18). Watch email and blog | Note in `docs/submission.md` | | 0.5 | nassar | [x] |
| INF-16 | Verify that each regression module, assembler test and formal job is actually selected by its runner | Deliberately failing checks in each suite produce a failed local/CI result; job artifacts identify the tested revision | ASM-07, VER-03, FRM-01 | 2 | | [ ] |

## REF — Fixed-function protocol RTL (golden models and area calibration)

Use the UART reference for learning and area calibration. Fixed-function SPI/I2C RTL can be cut under DEC-07; independent protocol peers, timing specifications and monitors remain required. They can support firmware development without waiting for optional fixed-function implementations.

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| REF-01 | `src/ref_uart_tx.v`: baud-tick generator and 8N1 FSM with parameterized divisor, idle high and defined send/busy timing | At example 50 MHz/divisor 434 and 60 MHz/520, every bit lasts the chosen cycle count; actual baud error recorded |  | 2 |  | [ ] |
| REF-02 | `src/ref_uart_rx.v`: start validation, mid-bit sampling and framing-error flag with a synchronization latency budget | Independent UART stimulus covers phase/mismatch, false starts and low stop; loopback is supplementary | REF-01 | 3 |  | [ ] |
| REF-03 | UART pin monitor and receiver tests: boundary rates, both clock-error signs, all bytes, back-to-back frames and reset | Tests record the supported mismatch/rate envelope and fail on seeded timing or data errors | REF-02, VER-01 | 3 |  | [ ] |
| REF-04 | Measure the fixed UART TX area and a setup/hold path at 6x4; add RX numbers later if implemented | Clock, source revision, mapped area and timing reports in `docs/area.md` | INF-07, INF-10 | 1 |  | [ ] |
| REF-05 | `src/ref_spi_master.v`: modes 0–3, configurable divisor, MSB/LSB first, 8-bit | Mode/edge table written in `docs/protocols.md` first | | 4 | | [ ] |
| REF-06 | `test/models/spi_slave.py` behavioural slave for all 4 modes | Model passes its own self-test | | 2 | | [ ] |
| REF-07 | cocotb SPI test: all 4 modes, back-to-back bytes, loopback | `test/test_spi.py` green | REF-05, REF-06 | 3 | | [ ] |
| REF-08 | `src/ref_i2c_master.v`: START/STOP/repeated START, 7-bit address, ACK/NACK, open-drain via `uio_oe` (drive low or release, never drive high) | Waveform reviewed against NXP UM10204 | | 6 | | [ ] |
| REF-09 | Handle I2C stretching at each release of SCL, including ACK and STOP; define timeout cleanup | Stretch tests include STOP, stuck-low SCL and timeout; the monitor checks SCL high before STOP setup | REF-08 | 3 |  | [ ] |
| REF-10 | `test/models/i2c_slave.py` with ACK/NACK, clock stretching, configurable address | Model passes self-test | | 3 | | [ ] |
| REF-11 | I2C write/read, repeated START, NACK and stretch tests against pin-level timing minima | Record high/low, START/STOP and bus-free intervals for supported Standard/Fast-mode settings; no unverified exact 400 kHz claim | REF-08, REF-09, REF-10 | 4 |  | [ ] |
| REF-12 | Measure SPI and I2C cell counts; compare with the estimated core cost | Rows in `docs/area.md` | REF-07, REF-11 | 1 | | [ ] |

## ISA — Instruction set design

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| ISA-01 | List protocol primitives and timing requirements using protocol specifications, reference models and the UART experiment | `docs/operations.md` covers drive/release, sampling, waits, shifts and branch overhead; optional fixed-function SPI/I2C RTL is not a prerequisite | REF-01, DOC-02 | 3 |  | [ ] |
| ISA-02 | Read the RP2040 PIO chapter and compare shared instruction memory, stalls and the five bits shared by delay and side-set | `docs/pio-notes.md` separates supported PIO behavior from proposed improvements |  | 3 |  | [ ] |
| ISA-03 | Choose word width, opcode list, field layout (opcode, operand, delay, side-set) | Encoding table in `docs/isa.md` | ISA-01, ISA-02, DEC-01 | 4 | | [ ] |
| ISA-04 | Specify LOW/HIGH/REL/OUT and side-set through input-only/open-drain protection masks | Encoding, pin collision priority, synchronized readback and every protected-pin outcome documented | ISA-03 | 2 |  | [ ] |
| ISA-05 | Specify capture ARM/SNIFF/STOP/FLUSH, trigger edge encoding and coherent timestamp reads | Complete CAP operand packing, reserved values and invalid-operation behavior; replay remains reserved | ISA-03, DEC-08 | 3 |  | [ ] |
| ISA-06 | Define WAIT timeout count/units, zero-disable, condition-versus-timeout priority, trap vector/cause and bus release | Cycle examples cover K=1, K=max and success on the deadline; PULL/PUSH and arbitrary loops have an explicit host recovery policy | ISA-03 | 2 |  | [ ] |
| ISA-07 | Choose instruction count and fill behavior for unused addresses; cost storage and read/write logic | Measured/estimated area clearly separated; proposed 64 x 18 memory and PC wrap policy documented | ISA-03, DEC-02 | 2 |  | [ ] |
| ISA-08 | Run UART TX, SPI mode 0 and an I2C byte/ACK/STOP program on the draft reference model and compare hand-calculated pin ticks | Include UART idle initialization, branch cycles, I2C ACK high/STOP setup and stretching; images fit the proposed memory | ISA-04, ISA-05, ISA-06, ISA-07, ISA-10, ARC-02, ARC-03, DEC-03, VER-10 | 4 |  | [ ] |
| ISA-09 🚪 | Freeze ISA version, instruction timing, host packing and configuration semantics after model exercises and review | Both owners approve the references and trace results, then tag `isa-v1`; later semantic changes require a version update | ISA-08, ARC-04, ARC-07, ARC-08, VER-15, DOC-12 | 1 |  | [ ] |
| ISA-10 | Define illegal opcodes, reserved operand bits and invalid configuration before the ISA freeze | Reject/trap rules suppress ordinary and side-set effects; trap loops and host recovery are documented without a universal no-hang claim | ISA-03, ISA-06 | 1 |  | [ ] |

## ARC — Microarchitecture

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| ARC-01 | Draft the block diagram before freeze: execution, memory, pin protection, synchronization, capture and host port | Draft `docs/architecture.md` identifies interfaces and proposals; ISA-09 includes the later reconciliation | ISA-03, DEC-05 | 3 |  | [ ] |
| ARC-02 | Define one eligible instruction completion per tick, divider phase, delay/stall behavior, shifts, PC wrap and event priorities | Cycle contract and hand traces cover DLY=0/max, JNZD=0, stalled side-set, trap/HALT/reset and simultaneous host transfers | ISA-03, ISA-06 | 3 |  | [ ] |
| ARC-03 | Budget candidate internal and I/O timing paths, separating common latency, skew, uncertainty and external-device delay | Setup and hold equations plus UART/SPI/I2C latency budgets; no subtraction of generic 10 ns insertion delay from every clock period | ARC-02, ARC-07, DOC-02 | 2 |  | [ ] |
| ARC-04 | Build a per-block storage and mapped-area budget for the selected CMOS5L floorplan | Include capture, shadows/header, protection, host parser and muxes; compare depth variants without treating 24K cells or 320 DFF/tile as hard area limits | ARC-01, DEC-02, DEC-08, INF-10 | 3 |  | [ ] |
| ARC-05 | Assign protocol/host/status pins and directions during reset, load, run, passive capture and faults | Table in `docs/architecture.md` fits the fixed TT ports and reserves host readback; `info.yaml` follows implemented assignments | DEC-05 | 2 |  | [ ] |
| ARC-06 | Decide optional concurrent contexts and target roles after response-latency and area budgets | Concurrency means overlapping operation; SPI target has a maximum SCK/minimum phase budget; deferred features are listed | ISA-09, ARC-03, ARC-04 | 2 |  | [ ] |
| ARC-07 | Review reset and every asynchronous crossing, including host select/clock/data and protocol pins | Crossing table specifies receiver structure, minimum stable/pulse widths, latency/uncertainty, reset release and timing exceptions | ARC-05 | 3 | | [ ] |
| ARC-08 | Specify the versioned host protocol, configuration/status map, image packing and TX/RX handshakes | Independent host implementation is possible: framing, checksum/readback, timing, abort/retry, status clear, RUN validity and rejected writes are defined | ISA-03, DEC-05, ARC-05 | 4 | | [ ] |

## ASM — Assembler and toolchain (required deliverable)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| ASM-01 | `tools/asm.py`: tokenizer and parser for the assembly syntax | Parses a sample file into an AST | ISA-03 | 3 | | [ ] |
| ASM-02 | Labels, forward references, `.define` constants | Test file with forward jump assembles | ASM-01 | 2 | | [ ] |
| ASM-03 | Encode all frozen opcodes, delay and side-set fields with range/reserved-bit checks | Independent hand-encoded vectors pass; a round trip alone is insufficient | ASM-01, ISA-09 | 4 |  | [ ] |
| ASM-04 | Emit simulation hex and the agreed host byte/bit packing, including padding and ISA/image identity | Loader and simulator consume identical instructions; byte order, padding and checksum are tested | ASM-03, ARC-08 | 2 |  | [ ] |
| ASM-05 | Good error messages with line numbers; `--listing` output | Bad input gives a usable error | ASM-03 | 2 | | [ ] |
| ASM-06 | Disassembler `tools/disasm.py` (also useful for waveform decode) | asm → disasm round trip | ASM-03 | 2 | | [ ] |
| ASM-07 | Assembler tests in CI: known encodings, labels, range errors, reserved fields and oversized images | Test runner includes the suite and rejects a seeded bad encoding | ASM-03, ASM-05, ASM-06, INF-13 | 2 |  | [ ] |
| ASM-08 | Decode VCD and versioned capture records into UART/SPI/I2C transactions | Known event vectors decode correctly; truncated/overflowed/ambiguous captures are labelled incomplete, with timestamp-wrap policy enforced | DOC-02, DEC-08, ARC-08 | 4 |  | [ ] |

## COR — Core RTL

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| COR-01 | `src/pc.v`: PC increment/wrap, conditional branch, delay/stall hold and trap priority | Unit traces match the frozen contract including JNZD zero and address 63 | ISA-09, ARC-02 | 2 |  | [ ] |
| COR-02 | `src/imem.v`: selected memory and halted host writes with image-valid gating | Readback, uninitialized-address and partial-load tests; memory is inaccessible until initialized | ISA-09, DEC-02, ARC-01 | 3 |  | [ ] |
| COR-03 | `src/decoder.v`: combinational decode of the frozen ISA incl. illegal opcodes | Decode test for every opcode | ISA-09, ISA-10 | 3 | | [ ] |
| COR-04 | `src/regfile.v`: byte X/Y/ISR/OSR, explicit PUSH/PULL, shift directions and saturating shift counts | Zero/eight/excess shifts and MOV count reset tested; automatic transfers are deferred | ISA-09 | 3 |  | [ ] |
| COR-05 | `src/delay_ctr.v`: DLY ticks suppress re-execution after instruction completion | Exact delay boundary tests under continuous ticks; reset/halt assumptions stated | COR-01 | 2 |  | [ ] |
| COR-06 | `src/pinctl.v`: requested value/enable, side-set arbitration and final input-only/open-drain/passive/reset protection | Pin tests exercise every writer, collision and mask; passive and halted outputs are released | ISA-09, ARC-05, COR-07 | 4 |  | [ ] |
| COR-07 | Implement synchronizers and history registers from ARC-07, preserving the intended structure in synthesis | Phase-sweep tests meet minimum pulse/level assumptions; no claim that lint proves metastability safety | ARC-07 | 3 |  | [ ] |
| COR-08 | Wire the TT top with driven outputs, synchronized inputs and defined host/status interfaces | Lint and port-level integration tests pass for the selected configuration | COR-01, COR-02, COR-03, COR-04, COR-05, COR-06, COR-09, COR-12, COR-13 | 3 |  | [ ] |
| COR-09 | Implement WAIT timeout and trap state/cause, clear pending delay and release protocol outputs on trap | Deadline success priority, zero-disable, illegal encoding and host recovery tests pass | COR-03, ISA-06 | 3 |  | [ ] |
| COR-10 | Run a loaded image that toggles a pin using output, delay and jump instructions | Public-port trace agrees with ISS and hand timing; waveform and image saved | COR-08, LDR-04, ASM-04 | 2 |  | [ ] |
| COR-11 | Reset control/valid state and define inaccessible uninitialized memories; do not require every storage bit to be reset | Reset/unknown-state tests show released pins and no stale image, RX or capture use | COR-08 | 2 |  | [ ] |
| COR-12 | Implement one-entry TX/RX buffers and halt-only configuration writes with frozen simultaneous-transfer semantics | Empty/full, read/write collision, refused writes and host HALT tests agree with ARC-02/08 | ISA-09, COR-04, ARC-08 | 3 | | [ ] |
| COR-13 | Implement the system-clock tick enable and divider phase without introducing a separate execution clock | Values 1 and 255, rejected zero, first tick after RUN and halt/restart behavior match ARC-02; capture/synchronizers continue independently | ISA-09, ARC-02 | 2 | | [ ] |

## LDR — Program loading (state is lost on deselect)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| LDR-01 | Implement selected host parser on the system clock: select/clock/data input and readback output; load only while halted | Framed commands obey timing and abort behavior; global reset is separate from core halt; no partial image can RUN | DEC-05, COR-02, COR-07, COR-12, ARC-08 | 4 |  | [ ] |
| LDR-02 | Implement the host script with framing, identity, image verification and flow control | `tools/host/` loads and reads back an image, checks errors and starts execution only after verification | LDR-04, ASM-04 | 4 |  | [ ] |
| LDR-03 | Exercise reset/reselect and interruption at every load word/bit boundary and during execution | Reload recovers; corrupted/partial state cannot execute; simulation models loss of validity, not analog power behavior | LDR-04, COR-11 | 3 |  | [ ] |
| LDR-04 | Implement checksum/readback validation and the image-valid/RUN interlock | Corrupt, truncated, out-of-range and incompatible images are rejected with visible status | LDR-01 | 2 |  | [ ] |
| LDR-05 | Document board selection, clock/reset, load, verification, RUN, readback and recovery | `docs/loading.md` includes exact commands, host timing limits, packet overhead and measured load time | LDR-02, LDR-03 | 2 |  | [ ] |
| LDR-06 | Test host timing phases, malformed frames and abort/retry semantics across configuration, TX/RX and capture reads | Independent host model sweeps clock phase and permitted timing extremes; command acceptance is deterministic | LDR-01, COR-12 | 3 | | [ ] |

## CAP — Novelty feature (default: timestamped capture and trigger)

DEC-01 and DEC-08 must adopt or replace the guide's capture proposal before implementation. CAP-09 supplies the capacity calculation first. CAP-07 replay is deferred; endpoint and passive-capture programs share tools and pin definitions but need not be identical.

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| CAP-01 | Implement the selected timestamp width/timebase and coherent CPU/host snapshots; guide proposal is 32-bit system-clock counting | Wrap, byte-boundary reads and continued counting during execution stalls match DEC-08 | DEC-08, ISA-09 | 2 |  | [ ] |
| CAP-02 | Detect changes of synchronized watched pins, coalescing same-cycle changes into one record | History, minimum pulse width and timestamp-latency tests match the crossing budget | COR-07, DEC-08 | 2 |  | [ ] |
| CAP-03 | Implement ARM/SNIFF using the selected pin-edge trigger; an SDA fall is only a START candidate | False-trigger classification and pre-event state header tested; atomic pattern trigger requires a separate approved extension | CAP-01, CAP-02, ISA-05 | 3 |  | [ ] |
| CAP-04 | Implement the selected capture buffer and stop-on-overflow policy; proposal is 64 x 40-bit records | Empty/full/count, same-cycle changes and overflow preserve a known prefix; no invented dropped count after stopping | DEC-08, ARC-04, CAP-01, CAP-02 | 3 |  | [ ] |
| CAP-05 | Implement stopped-buffer readout through the framed host port with latched count/status and retryable whole-record reads | Aborted reads do not lose records; empty read and FLUSH-while-active behavior match the specification | CAP-04, LDR-01, ARC-08 | 3 |  | [ ] |
| CAP-06 | Write separate endpoint and passive-capture programs sharing pin definitions and host tools | `firmware/capture_demo.asm` arms, records and stops; passive mode hardware releases outputs; no identical-firmware claim | CAP-03, CAP-05, ASM-03, COR-06 | 3 |  | [ ] |
| CAP-07 | Deferred stretch: replay a captured transaction only after a new scope/ISA review | Explicit approval and timing/overflow specification precede implementation; replay encoding remains reserved in baseline | CAP-08, ISA-09 | 4 |  | [ ] |
| CAP-08 | Capture and decode a short I2C transaction whose measured event count fits the chosen buffer | Save expected/actual records, duration, timestamp uncertainty, image and waveform; deliberate overflow is visibly incomplete | CAP-06, ASM-08, VER-17 | 2 |  | [ ] |
| CAP-09 | Calculate capture depth and host bandwidth for the intended demo before allocating storage | Count SCL/SDA events, burst/average rate, readout traffic and wrap interval; a 16-record buffer is not accepted for a complete I2C byte plus ACK | DEC-01, DOC-02 | 2 | | [ ] |

## FW — Firmware (programs in assembly)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| FW-01 | UART TX firmware with idle-high initialization, explicit PULL and complete bit-cycle accounting | Independent monitor decodes 0x00/0x55/0xFF and checks all bit periods and backpressure between frames | COR-10, ASM-04, VER-02 | 3 |  | [ ] |
| FW-02 | UART RX firmware with start validation, bounded waiting policy and explicit stop-bit/framing-error handling | Independent stimulus covers phase, clock mismatch, false start and low stop; reception envelope recorded | FW-01, COR-09 | 3 |  | [ ] |
| FW-03 | SPI controller firmware for modes 0 through 3, including CS/first/last edges and synchronized MISO latency | Independent model and pin monitor verify edge schedules and supported rate | FW-01, REF-06, ARC-03 | 3 |  | [ ] |
| FW-04 | I2C firmware for address/data read/write, repeated START, ACK/NACK cleanup and stretching through STOP | Monitor checks selected mode minima and timeout cleanup; arbitration/multi-controller support is excluded unless separately implemented | FW-01, REF-10, COR-09, ARC-03 | 5 |  | [ ] |
| FW-05 | Optional target role selected by ARC-06, with a response-latency budget and supported external clock limits | At least the selected role passes independent peer and phase/rate tests; no assumption that WAIT alone suffices | FW-03, FW-04, ARC-06 | 5 |  | [ ] |
| FW-06 | Runtime reload between UART, SPI and I2C without rebuilding RTL | Host halts, loads/verifies and runs all three images; recorded as sequential reprogramming, not concurrency | LDR-03, LDR-02, FW-02, FW-03, FW-04 | 2 |  | [ ] |
| FW-07 | Publish tested protocol rates and tolerance budgets including divider/branch overhead, sync latency and external timing | `docs/protocols.md` separates targets from measured limits; Standard/Fast-mode I2C minima pass even when rate is below nominal 400 kHz | FW-02, FW-03, FW-04, VER-06 | 2 |  | [ ] |
| FW-08 | Example programs README: one per protocol with expected waveform | `firmware/README.md` | FW-04 | 2 | | [ ] |
| FW-09 | Demonstrate post-freeze flexibility using a selected additional protocol such as 1-Wire or WS2812 | A new firmware/configuration image works on unchanged RTL; electrical/timing limits and any hardware change are reported | FW-04, ISA-09 | 4 |  | [ ] |

## VER — Verification (judged explicitly)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| VER-01 | cocotb scaffold in `test/`: Makefile, clock, reset helper, VCD on | `make -B` runs a trivial test | INF-03 | 2 | nassar | [x] |
| VER-02 | Helper library: pin sampler, bit-period decoder, assertion helpers | `test/helpers.py` | VER-01 | 3 | | [ ] |
| VER-03 | Core unit tests for PC, decoder, shifts, delay/divider, pin protection and host buffers | All unit suites are selected by the runner and check the frozen boundary/priority rules | COR-01, COR-03, COR-04, COR-05, COR-06, COR-12, COR-13 | 4 |  | [ ] |
| VER-04 | Exercise every opcode and reserved field, delay/divider extremes and simultaneous/stalled effects | Functional requirements/coverage matrix records reachable cases and justified exclusions | VER-03, VER-15 | 4 |  | [ ] |
| VER-05 | Protocol tests running firmware on the core against the slave models (UART, SPI, I2C) | Green | FW-02…FW-04 | 4 | | [ ] |
| VER-06 | Protocol boundary/fault tests: phase sweeps, rate extremes, back-to-back frames, NACK, stretch through STOP and stuck bus | Independent pad-level monitors report valid timing/error behavior for the advertised envelope | VER-05, VER-16 | 4 |  | [ ] |
| VER-07 | Reset and power-loss: reset mid-transfer, random init, reload | Green | LDR-03 | 2 | | [ ] |
| VER-08 | Illegal opcode/reserved operand and trap-loop tests | Ordinary/side-set effects are suppressed and status/HALT/reset work; no guarantee of firmware termination | COR-03, COR-09, COR-12 | 2 |  | [ ] |
| VER-09 | Generate reproducible bounded random programs and asynchronous/host stimuli; compare against the independent ISS | Record seeds, images and schedules; compare completion state, per-cycle pins, trap causes and host/capture outputs | ISA-09, ASM-03, VER-10, VER-04 | 6 |  | [ ] |
| VER-10 | Build the draft independent ISA model before freeze, using system-cycle time and separate instruction completion | Manually derived traces agree for arithmetic, delays, waits, side-set and transfers; then freeze model with ISA-09 | ISA-03, ISA-10, ARC-02 | 4 |  | [ ] |
| VER-11 | Collect code and functional coverage with configuration, denominator and exclusions | `docs/verification.md` maps uncovered requirements and boundary crosses to follow-up work | VER-05, VER-15 | 3 |  | [ ] |
| VER-12 | Run port-level functional tests on the exact hardened netlist selected for submission | Suite/report lists source and artifact revisions; no dependence on optimized internal signal names | INF-14, PD-05, VER-05, VER-07, VER-17 | 3 |  | [ ] |
| VER-13 | Evaluate delay-annotated GL tests where supported and document sampled capture latency/uncertainty | State library/SDF scope and limits; functional GL is not timing sign-off or metastability proof | VER-12, PD-11, VER-16 | 2 |  | [ ] |
| VER-14 | Write the verification report with requirement results, seeds, proof scope/assumptions, timing limits and exclusions | Report links exact-revision results and distinguishes simulation, formal, FPGA and physical checks | VER-04, VER-06, VER-07, VER-08, VER-09, VER-11, VER-12, VER-13, VER-17, FRM-08 | 3 |  | [ ] |
| VER-15 | Create the requirement-to-evidence matrix before freeze and keep it current | Stable IDs cover execution timing, host validity, pin safety, reset, capture integrity and supported protocol limits | ISA-03, ARC-02, ARC-07, ARC-08, DEC-08 | 2 | | [ ] |
| VER-16 | Review testbench scheduling and crossing stimulus independently of the DUT | Read-only observation avoids races; external phase/pulse tests and I2C resolved-bus model expose seeded errors | VER-02, ARC-07 | 3 | | [ ] |
| VER-17 | Capture integrity tests with a known event stream, timestamp wrap, trigger boundary and overflow | Exact recorded prefix/header/status and retryable readout verified; passive mode never drives | CAP-03, CAP-04, CAP-05, COR-06 | 3 | | [ ] |

## FRM — Formal proofs (SymbiYosys)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| FRM-01 | `formal/verify.sby` scaffold, runs in CI | `sby` exits 0 on a trivial property | INF-05 | 2 | | [ ] |
| FRM-02 | Assert final open-drain protection across every pin writer and side-set | Proof covers selected configurations; report BMC-only results as bounded checks, with assumptions and reachability covers | COR-06, FRM-01 | 3 |  | [ ] |
| FRM-03 | Bound active-delay completion and valid-divider tick progress under stated clock/reset/halt assumptions | Exact bound proved or bounded check labelled; does not claim every instruction/program terminates | COR-05, COR-13, FRM-01 | 2 |  | [ ] |
| FRM-04 | Assert input-only and passive-mode output-enable protection across all writers | Proof result and assumptions recorded, with covers reaching attempted writes | COR-06, FRM-01 | 2 |  | [ ] |
| FRM-05 | Bound enabled WAIT timeout; separately analyze completion/trap for a specific firmware image with host/stretch assumptions | K=1/max and deadline-success priority covered; arbitrary JMP loops, disabled timeout and stalled PULL are excluded from general progress claims | COR-09, FRM-01, FW-04 | 4 |  | [ ] |
| FRM-06 | Assert specified PC range/wrap and illegal-instruction state transition | Result includes reserved fields, side-set suppression and valid/invalid trap destinations | COR-01, COR-03, COR-09, FRM-01 | 2 |  | [ ] |
| FRM-07 | Review assumptions and add covers for antecedents, execution, timeouts and buffer boundaries | Cover traces plus manual assumption review; reaching covers alone is not a non-vacuity guarantee | FRM-02, FRM-03, FRM-04, FRM-05, FRM-06, FRM-09 | 2 |  | [ ] |
| FRM-08 | Record proof/check mode, depth, engine, parameters, runtime and assumptions | `docs/verification.md` distinguishes unbounded proofs, bounded passes, covers and unresolved results | FRM-07 | 1 |  | [ ] |
| FRM-09 | Assert capture occupancy bounds/prefix preservation and image-valid gating of RUN | Small-parameter proofs and boundary covers, with scope stated for the full configuration | CAP-04, LDR-04, FRM-01 | 3 | | [ ] |

## FPG — FPGA prototype (Jane Street suggests this; rohan's strength)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| FPG-01 | Pick the board and toolchain; wrapper that maps the TT ports to board pins | Wrapper in `fpga/` | | 2 | | [ ] |
| FPG-02 | Run the core on the FPGA with a logic analyzer and a real UART adapter | Real PC receives the UART text | COR-10, FW-01 | 4 | | [ ] |
| FPG-03 | Real SPI device (flash or ADC) and real I2C device (EEPROM or sensor) talk to the core | Reads a device ID | FW-03, FW-04 | 4 | | [ ] |
| FPG-04 | Run the capture/sniff feature on a live bus | Screenshot | CAP-06 | 3 | | [ ] |
| FPG-05 | Flip-flop and LUT numbers as an early area sanity check | Row in `docs/area.md` | FPG-02 | 1 | | [ ] |

## PD — Physical design

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| PD-01 | Learn report interpretation: mapped area, utilization, congestion, setup, hold, constraints, DRC and LVS | `docs/pd-notes.md` explains one setup path and one hold path with launch/capture timing separated | INF-10 | 3 |  | [ ] |
| PD-02 | Weekly harden of whatever is merged (INF-11); append to `docs/area.md` | One row per week | INF-11 | 0.5/wk | | [ ] |
| PD-03 | Check official area rules and template revision before considering 8x4 | Dated source link; stay at 6x4 when approval or support is absent | INF-03 | 1 |  | [ ] |
| PD-04 | If a macro is selected, validate its simulation/timing/LEF/GDS views and supported power integration before core integration | Compatible macro wrapper hardens with connectivity, timing and precheck evidence; split the integration work before assignment | DEC-02, PD-01 | 6 |  | [ ] |
| PD-05 | Harden the integrated baseline at the chosen size/clock; archive its resolved configuration and exact source revision | Required setup/hold corners, routing, electrical/antenna, DRC and LVS checks pass; exceptions/waivers are reviewed and retained | COR-08, COR-11, LDR-04, CAP-05, DEC-03, DEC-04, ARC-04, PD-11, PD-12 | 3 |  | [ ] |
| PD-06 | If routing fails, investigate congestion and compare memory/readout/placement variants before cutting features | Before/after mapped/placed area and route reports explain the change; acceptance is re-run | ARC-04, PD-01 | 4 |  | [ ] |
| PD-07 | If timing fails, classify setup versus hold; choose a targeted fix and review any architectural timing change | Both setup and hold pass after repair; slowing the clock is not a generic hold fix | ARC-03, PD-01, PD-12 | 3 |  | [ ] |
| PD-08 | Run Tiny Tapeout precheck; fix findings | Precheck passes | PD-05 | 2 | | [ ] |
| PD-09 | Reset-state check: no logic relies on flops starting at 0 | Review checklist done | COR-11 | 1 | | [ ] |
| PD-10 | Fallback: record the exact local-harden command and run for a build that exceeds the 6 h Actions limit | Verified once | INF-10 | 2 | | [ ] |
| PD-11 | Validate CMOS5L pad/library assumptions and derive external I/O timing from peer/board requirements | Versioned I/O budget and unknowns documented; generic Sky130 66 MHz/10 ns numbers are not used as CMOS5L limits | ARC-03, ARC-07, PD-01 | 2 |  | [ ] |
| PD-12 | Review generated clocks, corners, uncertainty, reset/CDC exceptions and all unconstrained paths | Every exception has a reason and owner; synchronous I/O minimum/maximum delays and synchronizer settling paths remain checked | ARC-03, ARC-07, PD-01 | 3 | | [ ] |
| PD-13 | Archive and verify the final physical acceptance package for the submitted revision | PDK/tool/template versions, config, GDS identity, setup/hold, DRC/LVS/antenna and precheck reports are reproducible from a clean checkout | PD-05, PD-08, SUB-02 | 2 | | [ ] |

## DEM — Demo and board

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| DEM-01 | List external parts needed (pull-ups for I2C, level shifting, USB/Ethernet PHY if stretch) on a Pmod per [TT Pmods](https://tinytapeout.com/specs/pinouts/) | `docs/hardware.md` | ARC-05 | 2 | | [ ] |
| DEM-02 | Check actual pad/peer voltage, sink-current and pull-up/rise-time limits and reset/load/fault pin directions | Calculations and board measurements recorded; a protocol name is not evidence of electrical compatibility | DEM-01, PD-11 | 2 |  | [ ] |
| DEM-03 | Screen capture of all three protocols plus the novelty feature (simulation or FPGA) | Video or GIF in `docs/` | FW-04, CAP-08 | 3 | | [ ] |
| DEM-04 | Host demo resets, loads/verifies and runs versioned protocol/capture images with recorded wiring and expected bytes | `tools/host/demo.py` and instructions are repeatable; artifacts are labelled simulation, FPGA or silicon | LDR-02, LDR-05, FW-06, CAP-08 | 3 |  | [ ] |
| DEM-05 | Compare the selected feature with a PIO implementation using a stated workload and host assumptions | Report measured rate, program size, depth, timestamp uncertainty or timeout cost as applicable; no unsupported impossibility claims | CAP-08, FW-07, ISA-02 | 3 | | [ ] |

## DOC — Documentation (judged; write as you go)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| DOC-01 | `docs/info.md`: what the chip does (this is the published datasheet) | Draft, then final in DOC-08 | INF-03 | 1 | | [ ] |
| DOC-02 | Write protocol timing tables and budgets from peer specifications, including divider overhead, synchronization, tolerance and I2C minima | `docs/protocols.md` distinguishes arithmetic examples, target rates and verified operating limits |  | 3 |  | [ ] |
| DOC-03 | Maintain the ISA/host reference alongside the draft and reconcile it at freeze | A reviewer can encode an instruction, predict its tick effects and implement host framing without oral clarification | ISA-09, ARC-08 | 4 |  | [ ] |
| DOC-04 | `docs/architecture.md` | Done with ARC-01 | ARC-01 | 2 | | [ ] |
| DOC-05 | Maintain area/setup/hold records with commit, clock and tool/PDK versions | Weekly rows link reports; estimated storage is separate from mapped/placed area | INF-08 | 0.5/wk |  | [ ] |
| DOC-06 | Record proposed/adopted choices, tradeoffs, measured evidence and deferred features | Each DEC decision has owners and a rationale; proposals are not marked implemented | DEC-01 | 3 |  | [ ] |
| DOC-07 | `docs/ai-use.md`: how AI tools were used (organisers require it) | Kept current | | 1 | nassar | [x] |
| DOC-08 | Finalize README with actual capability, waveforms, measured limits, build/load steps and comparison scope | An independent reader can distinguish implemented, verified and deferred features | CAP-08, FW-07, DEM-04, DOC-03, DOC-04 | 3 |  | [ ] |
| DOC-09 | Pin-by-pin description in `info.yaml` | Matches `docs/architecture.md` | ARC-05 | 1 | | [ ] |
| DOC-10 | Progress log in README: one line per week | Updated weekly | | 0.2/wk | | [ ] |
| DOC-11 | Review pass: a teammate follows the docs from a clean clone | List of fixes closed | DOC-08 | 2 | | [ ] |
| DOC-12 | Team review of design-guide v0.2 and this task alignment before adopting new architecture choices | Review resolves CAP packing, host framing, clock/area assumptions and changed scope; updates guide/ISA/tasks together | DEC-01, DEC-05, DEC-08, ARC-02, ARC-08 | 2 | | [ ] |

## SUB — Submission

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| SUB-01 | Tag `v0.9-feature-complete` after baseline integration and regressions | Tag identifies the firmware/host-capable design and its test/physical artifacts | PD-05, VER-05, VER-07, VER-17, FW-06 | 0.2 |  | [ ] |
| SUB-02 | Rebuild the candidate from a clean checkout with pinned tools/PDK: RTL tests, lint, assembler, hardening and GL | Commands and artifact identities recorded; no untracked local input is needed | SUB-01, VER-12, ASM-07, INF-16 | 2 |  | [ ] |
| SUB-03 | Licence present (Apache-2.0 already in `LICENSE`); `info.yaml` complete: tiles, module name, authors, description, pin labels | Reviewed | | 0.5 | | [ ] |
| SUB-04 | Make the repo public; confirm the GDS action and precheck pass on the public repo | Green run link | PD-08 | 1 | | [ ] |
| SUB-05 | Recheck final organiser instructions and the full evidence package at the chosen public revision | Architecture/ISA/host docs, firmware, verification/formal scope, AI note and exact-revision physical results are linked | DOC-11, DOC-12, DOC-07, VER-14, PD-13, SUB-03, SUB-04, DEM-04 | 1 |  | [ ] |
| SUB-06 | Tag `v1.0`, release notes | Release published | SUB-05 | 0.5 | | [ ] |
| SUB-07 | Submit via the form (opens before Jan 18); keep the confirmation | Confirmation saved | SUB-06, INF-15 | 0.5 | | [ ] |
| SUB-08 | Email asic-competition@janestreet.com for anything ambiguous, early; they do not review designs but answer specific questions | Questions sent by Dec 15 | | 0.5 | | [ ] |
| SUB-09 | After the deadline: only small non-functional fixes (re-harden on a newer flow). Keep someone on call in February | Owner named | | | | [ ] |

---

## Suggested first split (edit freely)

**nassar:** candidate work is setup/UART, protocol notes and toolchain tasks. The earlier ~3 h/week availability cannot be assumed to cover every listed task; DEC-09 must select a realistic subset and recruit or cut scope as needed.

**rohan (FPGA):** REF-05…REF-12 (SPI, I2C), then COR-*, LDR-01, FPG-*. Hardware design and prototyping are the highest-risk work and where FPGA experience pays.

**Together:** DEC decisions, ISA/host/cycle-contract review, crossing assumptions, physical acceptance and submission. Freeze the ISA after model traces and review, not in a single planning session.

**Open for additional members:** VER-09/VER-10 (random testing and reference model), FRM-* (formal), FW-05…FW-09, PD-04 (SRAM macro), DEM-*.

## Grouping for parallel work

| Group | Tasks | Can start | Skill |
| --- | --- | --- | --- |
| Flow | INF-*, PD-* | now | Linux, CI, EDA reports |
| Protocol RTL | REF-* | now | Digital design |
| Test infrastructure | VER-01, VER-02, REF-06, REF-10 (slave models) | now | Python, cocotb |
| ISA and toolchain | ISA-*, ASM-*, VER-10/15 | draft after UART/operations/timing notes; model before freeze | Python, language design |
| Core | COR-*, LDR-01 | after ISA-09 | RTL |
| Firmware | FW-* | after COR-10 and ASM-03 | Assembly, protocol knowledge |
| Capture | CAP-* | capacity study after DEC-01; implementation after DEC-08 and required dependencies | RTL |
| Formal | FRM-* | scaffolding now; properties after COR-* | SystemVerilog assertions |
| FPGA | FPG-* | after COR-10 | FPGA board work |
| Docs | DOC-*, DEM-*, SUB-* | now (DOC-02) | Writing |

## Risks to watch

| Risk | Early warning | Response |
| --- | --- | --- |
| Routing/congestion failure | Congestion or mapped/placed area grows across PD-02 runs | Inspect the failing region and compare variants; use 8x4 only if officially permitted |
| Program lost on deselect | LDR-03 fails | Fast loader, reload in the demo script |
| ISA changes late | Opcode change after ISA-09 | Both owners must agree; budget a rewrite |
| Scope creep on stretch protocols | DEC-06 revisited early | Default no until FW-04 is green |
| Verification squeezed at the end | VER tasks all unstarted by Dec 20 | Start VER-01/02 now; VER is a judged axis |
| Capture too short or host too slow | CAP-09 event count or stream bandwidth exceeds budget | Choose a shorter bounded demo, deeper storage or an explicitly costed streaming extension |
| Unsafe crossings or misleading clock limit | No minimum input pulse/phase specification; generic pad numbers used | Complete ARC-07 and PD-11/12 before advertising an operating rate |
| Verification evidence belongs to another revision | Reports or images lack commit/config identity | Rebuild and archive the exact candidate in SUB-02 and PD-13 |
| Timeline exceeds available hours | DEC-09 finds more remaining work than the owners can cover | Split oversized tasks, reassign work and apply the agreed DEC-07 scope cuts |
