# Task list

Working document for splitting and grouping work. Dates come from the milestone table in [Roadmap.md](Roadmap.md) (the Monday session of each week; two people can finish earlier).

**How to use it**
- Take a task: write your name in **Owner**, make a branch named after the ID. Tick **✓** when merged.
- **Needs** lists task IDs that must be done first. Tasks with no dependency can start now.
- **h** is a rough estimate in hours. Anything over 4 h should be split before you start.
- **Gate** tasks (marked 🚪) are decisions. Nothing downstream of a gate starts until it is written down in `docs/design-rationale.md`.
- Owner suggestion, not a rule: **nassar** (learning, ~3 h/week) and **rohan** (FPGA) are equals. Extra members can take any open workstream.

**Hard constraints** (details in Roadmap.md): ≤66 MHz clock (aim 40–60 and close timing), 24 digital pins (8 in, 8 out, 8 bidir with per-pin output enable) plus clock and reset, 6x4 tiles (~24K cells, ~320 DFFs per tile), 3.3 V I/O on the demo board, program memory is lost on power-down, must be reprogrammable after fabrication, Tiny Tapeout flow only.

## Catch-up sprint: Wed Oct 28 to Sat Oct 31

Nothing was done before Oct 28, so the work due by Oct 25 (weeks 0+1), Nov 1 (week 2) and Nov 2 (week 3) is pulled into these four days. **nassar** = Youssef, **rohan** = Rohan. Each task below says who, how long, the exact steps, and what "done" looks like. The bracketed IDs are the workstream tasks this closes; tick those below when merged.

**Priority:** **P0** = the Nov 1 milestone, must finish. **P1** = week 3, finish if at all possible. **P2** = pulled forward from week 4, first to cut.
**The bottleneck is CI.** A GDS run takes about 50 minutes, so the UART design must be merged to `main` by **Wed night**. Everything P0 hangs on that run.
**Budget:** about 16 h for nassar, 14 h for rohan. If either person has less, cut from the bottom of each day (P2 first, then P1), never the P0 tasks.
**Ground rules:** one task = one branch named after the ID = one pull request into `main`; both of you review each other; run `cd test && make -B` and `bash tools/lint.sh` before every push. Full rules in [docs/SETUP.md](docs/SETUP.md).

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
(GitHub branch protection is not available on a private free repo, so this is an agreement, not a setting.)
**Done when:** you both know where CI results are and the rules are agreed.

**S3. rohan: the UART transmitter** (2 h, P0) [REF-01]
Branch `REF-01-uart-tx`. Create `src/ref_uart_tx.v`:
1. Ports: `clk`, `rst_n`, `send` (1 bit), `data` (8 bit), `tx` (1 bit out), `busy` (1 bit out). Parameter `CLKS_PER_BIT` default **573** (66 MHz, 115200 baud); the test also runs 520 (60 MHz).
2. States: IDLE (`tx`=1), START (`tx`=0), DATA (8 bits, **LSB first**), STOP (`tx`=1). A counter `clk_cnt` counts 0 to `CLKS_PER_BIT-1` per bit; a 3-bit `bit_idx` counts the data bits.
3. While `send` is high and the state is IDLE, load `data` into a shift register and go to START. After STOP, return to IDLE; if `send` is still high, start the next frame immediately.
4. Reset (`rst_n` low) puts it in IDLE with `tx`=1 and clears both counters. Use `always @(posedge clk)` and `<=`.
5. Draw the state diagram on paper first (the roadmap's rule), then write the `case`.
**Done when:** `iverilog` plus a throwaway testbench, or the cocotb test from S6, shows a start bit, eight bits `1,0,1,0,1,0,1,0` for 0x55, and a stop bit, each lasting exactly 573 clocks.

**S4. rohan: put the UART on the chip pins** (1 h, P0) [INF-07]
Same branch, after S3:
1. In `src/project.v` replace the adder with an instance of `ref_uart_tx`: `send = ui_in[0]`, `data = 8'h55`, `uo_out = {7'b0, tx}`, `uio_out = 8'b0`, `uio_oe = 8'b0`. **Every declared output must be driven** or synthesis deletes the logic. Keep the `_unused` line for inputs you ignore.
2. Add `ref_uart_tx.v` to `source_files:` in `info.yaml` and to `PROJECT_SOURCES` in `test/Makefile`.
3. The template test in `test/test.py` checks the old adder and will fail now. In the same PR replace it with a minimal test: reset, then check `uo_out[0]` is 1 (idle) while `ui_in[0]` is 0. nassar's S6 replaces this with the real test.
4. Run `cd test && make -B`, `bash tools/lint.sh`, push, open the PR, ask nassar to review.
**Done when:** the PR is merged into `main` and the `gds` job starts. **Wed night milestone: the GDS run is running.**

**S5. nassar: the four week-1 circuits** (3 h, P1) [week 0/1]
Keep these in `sandbox/` (local, not in the repo); you reuse them in the receiver on Friday. Each gets a small testbench and a GTKWave check:
1. `pulse_gen.v`: one-cycle pulse every N clocks (this is the baud tick).
2. `edge_detect.v`: pulse when an input goes 0 to 1 (two flip-flops and an AND).
3. `shift_reg8.v`: 8-bit shift register, serial in, parallel out.
4. `tristate_demo.v`: `assign pin = oe ? 1'b0 : 1'bz;` driven low or released, simulated.
Reference snippet and run commands: the counter example in `docs/design-guide.tex`; `iverilog -o a.out x.v x_tb.v && vvp a.out && gtkwave x.vcd`.
**Done when:** you can show each waveform and say what it does.

**S6. nassar: the UART test and the protocol doc** (3 h, P0/P1) [VER-01, DOC-02]
Branch `VER-01-uart-test`, start after S4 merges (or work on it locally against rohan's branch):
1. `docs/protocols.md`: one UART section: the frame (start, 8 data LSB first, stop), bit period at 66 MHz (573 clocks) and 60 MHz (520), and that a ±2 % baud error is tolerable. Write this first.
2. In `test/test.py` write a cocotb test that: starts a clock, resets, sets `ui_in[0]=1`, waits for `uo_out[0]` to fall, waits 1.5 bit periods, then samples one bit every `CLKS_PER_BIT` clocks, collects 8 bits LSB first, checks the stop bit is 1, and `assert`s the byte is `0x55`. (The cocotb calls you need are in `docs/design-guide.tex`, section on tests: `Clock(...)`, `await RisingEdge(...)`, `await ClockCycles(..., n)`, `assert`.)
3. Prove the test can fail: change the expected byte to 0x54 once and confirm it reports FAIL, then restore.
**Done when:** `make -B` shows `PASS` for the decode test and the PR is open.

**Wednesday night check:** rohan's S1 and S4 PRs merged, nassar's PR open, `test`, `lint`, `docs` green on `main`, and the `gds` run in progress (check the Actions tab; it finishes about 50 minutes after the merge).

### Thursday Oct 29

**S7. nassar: read the first GDS numbers** (0.5 h, P0) [INF-08]
1. Actions, the finished `gds` run, open the log of the "Build GDS" step and search for the final report. Write down: **total cell count**, **core utilisation %**, and **worst setup slack (ns)**. (If the log is hard to read, the `GDS_logs` artifact has the reports.)
2. Create `docs/area.md` with a table: date, design, cells, utilisation, slack. Add the row `2026-10-29 | fixed UART TX | ... | ... | ...`.
**Done when:** the three numbers are in `docs/area.md`, merged via a PR.

**S8. nassar: watch a routing failure on purpose** (0.5 h plus a wait, P0) [INF-09]
1. `git checkout -b scratch-1x1`, set `tiles: "1x1"` in `info.yaml`, push the branch (do not open a PR).
2. Watch the `gds` run on that branch fail routing or placement; note the error text in `docs/area.md` ("what failure looks like").
3. Delete the branch: `git push origin --delete scratch-1x1`. Confirm `main` still says `6x4`.
**Done when:** you have seen the failure and `main` is untouched.

**S9. nassar: finish the UART test** (2 h, P1) [REF-03]
Extend S6's test: run it at `CLKS_PER_BIT` 573 and 520; two frames back to back with no gap; drop `ui_in[0]` mid-frame and confirm the frame still completes cleanly. Merge the PR.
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
1. Confirm the `gl_test` job passed on the last `gds` run.
2. Locally: download the `gds` run's artifact that contains `gate_level_netlist.v` into `test/`, then `cd test && make -B GATES=yes`.
**Done when:** the UART test passes at gate level both in CI and on your machine.

**S14. nassar: UART area and timing** (1 h, P1) [REF-04]
From the GDS reports (or the local run) record the UART design's cell count and critical path in `docs/area.md`. Compare against the template's near-empty design: the difference is the cost of one UART.

**S15. nassar: the UART receiver** (3 h, P2) [REF-02]
Branch `REF-02-uart-rx`. `src/ref_uart_rx.v`: synchronise the `rx` input with two flip-flops; detect the falling edge of the start bit; wait half a bit to land mid-bit; sample every `CLKS_PER_BIT` clocks; output `data[7:0]`, `valid`, and `frame_error` if the stop bit is 0. Reuse your S5 `edge_detect`, `pulse_gen`, `shift_reg8`. Test: loopback, wire `ref_uart_tx.tx` to `ref_uart_rx.rx` in a cocotb test and check 256 byte values.
**Done when:** the loopback test passes for all 256 bytes.

**S16. rohan: FPGA board decision** (2 h, P2) [FPG-01]
1. Look at the template's `.github/workflows/fpga.yaml` (iCE40UP5K, manual trigger). Run it once from the Actions tab (workflow_dispatch) and confirm the bitstream builds.
2. If you own a different board, note which and write the list of `ui_in/uo_out/uio` pins it can map in `docs/hardware.md`.
**Done when:** `docs/hardware.md` states the board and whether we use the template flow or a custom wrapper.

**S17. nassar + rohan: the cut-line** (0.5 h, P1) [DEC-07]
Write in `docs/design-rationale.md`: if behind again, cut in this order: fixed-function SPI/I2C RTL, stretch protocols, novelty extras; **never** verification or the weekly harden.

### Saturday Oct 31

**S18. rohan: one command for the weekly ritual** (1.5 h, P2) [INF-11]
`tools/weekly.sh`: runs `cd test && make -B`, `bash tools/lint.sh`, then the local harden from S11 and prints the cell count, utilisation and slack so they can be pasted into `docs/area.md`.

**S19. nassar: progress log** (0.5 h, P1) [DOC-10]
README: add "Progress log" with one line per day this week.

**S20. nassar + rohan: integrate and tag** (1 h, P0)
1. Merge every open PR. `main` must be green on `test`, `lint`, `docs`, `gds`, `precheck`, `gl_test`.
2. `git tag v0.1-first-gds && git push origin v0.1-first-gds`.
3. Tick the workstream tasks above this section (INF-05..10, INF-12, INF-14, REF-01..04, VER-01, DOC-01/02/09).

**S21. nassar + rohan: plan Monday Nov 2** (0.5 h, P1)
Decide owners for the next block and write them in the Owner column: `ISA-02` (read the RP2040 PIO chapter) and `REF-05`/`REF-06` (SPI master and its test model).

**Sprint exit criteria (Saturday night):**
1. A GDS built from our own RTL, with the three numbers in `docs/area.md` (Oct 25 and Nov 1 milestones).
2. The UART cocotb test and the gate-level test pass (week 3).
3. Local hardening works on at least one machine, with the commands written down (week 3).
4. `main` is green on every workflow and tagged `v0.1-first-gds`.
That puts the schedule back on the Nov 9 week (UART done, novelty angle chosen).

## Milestones and gates

| Date       | Milestone                                                                  | Unlocked by                 |
| ---------- | -------------------------------------------------------------------------- | --------------------------- |
| Oct 25     | Template green in CI; team set up                                          | INF-01…INF-06               |
| Nov 1      | GDS from our own RTL, three numbers recorded                               | INF-07…INF-10               |
| Nov 15     | UART verified; **novelty angle chosen**                                    | REF-01…REF-04, DEC-01       |
| Nov 22     | UART, SPI, I2C working as fixed-function RTL (calibration + golden models) | REF-*                       |
| Dec 6      | ISA frozen, area budget, block diagram                                     | ISA-*, DEC-02…DEC-05, ARC-* |
| Dec 20     | A UART frame emitted by firmware on our own core                           | COR-*, ASM-*, FW-01         |
| Dec 27     | All three protocols from firmware                                          | FW-02…FW-04                 |
| Jan 3      | Novelty feature demonstrated with a waveform                               | CAP-*                       |
| Jan 10     | Full design closes timing and routes; suite passes at gate level           | PD-*, VER-*                 |
| **Jan 11** | **Submit (target).** Hard deadline Jan 18                                  | SUB-*                       |

## Critical path

`INF-01 → INF-07 (own RTL to GDS) → DEC-01 (angle) → ISA-* → COR-* → FW-* → PD-05 (full-chip harden) → SUB-*`

Physical design is the thing that kills entries (see the routing failures another team reported on the SRAM macro). **Harden every week from the first core commit.** Do not leave PD-05 for January.

---

## DEC — Decisions (gates)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| DEC-01 🚪 | Choose the novelty angle (Roadmap "Where the novelty is": capture/timestamp, open-drain/arbitration, timeouts/traps, deadline timing). Default: capture + timestamp, plus formal proofs | One paragraph in `docs/design-rationale.md` starting "Unlike PIO, this design can…" | REF-04 | 2 | | [ ] |
| DEC-02 🚪 | Instruction memory storage: flip-flops vs latches vs IHP SRAM macro, with cell/tile arithmetic | Decision plus numbers in `docs/area.md`. Default: flip-flops unless budget says otherwise | ISA-02 | 2 | | [ ] |
| DEC-03 🚪 | Target clock frequency | A number plus the critical-path reasoning. 40 MHz that closes beats 66 that does not | COR-10 | 1 | | [ ] |
| DEC-04 🚪 | Stay 6x4 or move to 8x4 (template due ~mid-Oct, check the organiser email/blog) | Decision recorded; `info.yaml` updated if 8x4 | PD-03 | 1 | | [ ] |
| DEC-05 🚪 | Program-load mechanism (see LDR). Default: 2-pin shift-in chain driven by the demo-board RP2040 | Pin assignment table in `docs/architecture.md` | ISA-02 | 1 | | [ ] |
| DEC-06 🚪 | Stretch protocol scope: low-speed USB and/or 10 Mbit Ethernet, yes or no | Written yes/no. Default: no until all three base protocols run from firmware | FW-04 | 1 | | [ ] |
| DEC-07 🚪 | Cut-line: list of what is dropped first if behind (default order: fixed-function SPI/I2C RTL, stretch protocols, novelty extras, never verification) | Section in `docs/design-rationale.md` | | 1 | | [ ] |

## INF — Repo, flow, CI

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| INF-01 | Fork/import the [cmos5l template](https://github.com/TinyTapeout/ttihp-verilog-template/tree/cmos5l) into this repo without breaking its paths (`info.yaml`, `src/`, `test/`, `.github/`, `docs/info.md`) | Template files present; CI workflows present | | 1 | | [x] |
| INF-02 | Set `tiles: "6x4"`, title, author(s), description, rename top module to `tt_um_prmtvnassar_protocol_emulator` in `src/project.v` and `info.yaml` | Names match exactly | INF-01 | 0.5 | | [x] |
| INF-03 | Push with unchanged logic, watch the GDS action pass (use the latest action; the CMOS5L install bug was fixed) | Green CI run linked in README | INF-02 | 1 | | [x] |
| INF-04 | Download the GDS artifact, open the render, confirm it looks sane | Screenshot in `docs/images/` | INF-03 | 0.5 | | [x] |
| INF-05 | Install OSS CAD Suite (WSL on Windows) for every team member; verify `iverilog`, `yosys`, `verilator`, `gtkwave`, `sby` | Everyone can run `make -B` in `test/` | | 1 each | nassar done, rohan pending (S1) | [ ] |
| INF-06 | Set up branch protection on `main`, PR template (task ID, how tested), add teammate(s) as collaborators | Second person has push access and has merged a PR | | 0.5 | nassar: rohan added; branch protection needs public repo or Pro | [ ] |
| INF-07 | Replace template logic with a fixed-divisor UART TX (0x55 repeating, 115200); drive every declared output | GDS action green | INF-03, REF-01 | 2 | | [ ] |
| INF-08 | Record the three numbers (cell count, utilisation, worst slack) | In `docs/area.md` | INF-07 | 0.5 | | [ ] |
| INF-09 | Deliberately re-run at `tiles: "1x1"` to see a routing failure, then revert | Failure log saved; reverted | INF-07 | 1 | | [ ] |
| INF-10 | Install LibreLane locally and harden locally ([guide](https://tinytapeout.com/guides/local-hardening/)). Needed because the 6-hour Actions limit can hit a full design | `make`-style one-command local harden documented in README; run time recorded | INF-07 | 3 | | [ ] |
| INF-11 | Script the weekly ritual: run all cocotb tests, harden, append a row to `docs/area.md` (date, cells, utilisation, slack) | `tools/weekly.sh` works | INF-10 | 2 | | [ ] |
| INF-12 | Add RTL lint (verilator `--lint-only`) to CI so undriven outputs and latches fail fast | CI job fails on a seeded bug | INF-03 | 1.5 | nassar | [x] |
| INF-13 | Add the cocotb run (RTL) to CI on every PR | CI job green | INF-03, VER-01 | 1.5 | nassar | [x] |
| INF-14 | Add gate-level sim job (`make -B GATES=yes`) to CI | Job runs after harden | INF-13 | 2 | nassar | [x] |
| INF-15 | Confirm the submission flow: what the form wants, when it opens (organisers add it closer to Jan 18). Watch email and blog | Note in `docs/submission.md` | | 0.5 | nassar | [x] |

## REF — Fixed-function protocol RTL (golden models and area calibration)

Purpose: prove we understand each protocol, give the core something to be compared against, and measure realistic cell counts. These are what we cut first if behind (DEC-07) but UART is required for INF-07.

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| REF-01 | `src/ref_uart_tx.v`: baud-tick generator plus frame FSM (start, 8 data LSB first, stop), parameterised divisor | Bit period 573 cycles at 66 MHz / 115200 verified in sim | | 2 | | [ ] |
| REF-02 | `src/ref_uart_rx.v`: mid-bit sampling, framing-error flag | Receives TX output back-to-back | REF-01 | 3 | | [ ] |
| REF-03 | cocotb UART test: decode frame from the pin, loopback, several bauds, back-to-back frames | `test/test_uart.py` green | REF-02, VER-01 | 3 | | [ ] |
| REF-04 | Measure UART cell count and critical path at 6x4 | Numbers in `docs/area.md` | REF-02, INF-10 | 1 | | [ ] |
| REF-05 | `src/ref_spi_master.v`: modes 0–3, configurable divisor, MSB/LSB first, 8-bit | Mode/edge table written in `docs/protocols.md` first | | 4 | | [ ] |
| REF-06 | `test/models/spi_slave.py` behavioural slave for all 4 modes | Model passes its own self-test | | 2 | | [ ] |
| REF-07 | cocotb SPI test: all 4 modes, back-to-back bytes, loopback | `test/test_spi.py` green | REF-05, REF-06 | 3 | | [ ] |
| REF-08 | `src/ref_i2c_master.v`: START/STOP/repeated START, 7-bit address, ACK/NACK, open-drain via `uio_oe` (drive low or release, never drive high) | Waveform reviewed against NXP UM10204 | | 6 | | [ ] |
| REF-09 | I2C clock stretching in the master (sample SCL after release; wait until high) | Test with stretching slave | REF-08 | 3 | | [ ] |
| REF-10 | `test/models/i2c_slave.py` with ACK/NACK, clock stretching, configurable address | Model passes self-test | | 3 | | [ ] |
| REF-11 | cocotb I2C test: write, read, NACK mid-transfer, stretch at worst moment, 100 and 400 kHz timing | `test/test_i2c.py` green | REF-08, REF-09, REF-10 | 4 | | [ ] |
| REF-12 | Measure SPI and I2C cell counts; compare with the estimated core cost | Rows in `docs/area.md` | REF-07, REF-11 | 1 | | [ ] |

## ISA — Instruction set design

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| ISA-01 | Operations log: list every primitive each protocol needs (drive pin, release pin, sample pin, wait N, shift, branch on pin, decrement-and-branch, counter loads) | `docs/operations.md` | REF-01, REF-05, REF-08 | 3 | | [ ] |
| ISA-02 | Read the RP2040 PIO chapter. Write a one-page comparison: what to copy (delay + side-set in every word), what to change | `docs/pio-notes.md` | | 3 | | [ ] |
| ISA-03 | Choose word width, opcode list, field layout (opcode, operand, delay, side-set) | Encoding table in `docs/isa.md` | ISA-01, ISA-02, DEC-01 | 4 | | [ ] |
| ISA-04 | Add first-class open-drain instructions (drive-low / release) with readback of what the pin actually did | Encoded and documented | ISA-03 | 2 | | [ ] |
| ISA-05 | Add novelty-feature instructions (arm trigger, capture N edges, read timestamp) per DEC-01 | Encoded and documented | ISA-03, DEC-01 | 3 | | [ ] |
| ISA-06 | Add timeout/trap behaviour (counter, trap vector, status register) | Encoded and documented | ISA-03 | 2 | | [ ] |
| ISA-07 | Decide instruction count (32/64/128) and cost it: bits, cells, tiles | Row in `docs/area.md` | ISA-03, DEC-02 | 2 | | [ ] |
| ISA-08 | Write UART TX, SPI mode 0 and I2C START/write-byte as pseudo-code in the ISA; count instructions and cycles | Programs fit; pseudo-code in `docs/isa.md` | ISA-03 | 3 | | [ ] |
| ISA-09 🚪 | Freeze the ISA. After this an opcode change needs both owners' agreement | Tag `isa-v1` | ISA-04…ISA-08 | 1 | | [ ] |
| ISA-10 | Define illegal-opcode behaviour (defined, safe, never latch-up) | Section in `docs/isa.md` | ISA-09 | 1 | | [ ] |

## ARC — Microarchitecture

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| ARC-01 | Block diagram: PC, imem, decoder, regfile, delay counter, pin mux, tristate control, capture block, loader | `docs/architecture.md` with figure | ISA-09 | 3 | | [ ] |
| ARC-02 | Execution model: one instruction per cycle, delay field freezes PC. No pipeline unless justified | One paragraph per block | ARC-01 | 1 | | [ ] |
| ARC-03 | Critical-path estimate on paper (imem read → decode → pin mux → output), accounting for up to 10 ns clock insertion delay | Table in `docs/architecture.md` | ARC-02 | 2 | | [ ] |
| ARC-04 | Per-block cell/flop budget summing to < 24K cells and < ~7.6K flops | `docs/area.md` budget table | ARC-01, REF-12 | 2 | | [ ] |
| ARC-05 | Pin map: assign `ui_in`, `uo_out`, `uio_*` to protocol pins, loader pins, debug/status pins | Table in `docs/architecture.md` and `info.yaml` labels | DEC-05 | 1 | | [ ] |
| ARC-06 | Decide concurrency story (single engine vs multiple contexts), controller and target roles | Written decision; stretch goal if cheap | ISA-09 | 2 | | [ ] |

## ASM — Assembler and toolchain (required deliverable)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| ASM-01 | `tools/asm.py`: tokenizer and parser for the assembly syntax | Parses a sample file into an AST | ISA-03 | 3 | | [ ] |
| ASM-02 | Labels, forward references, `.define` constants | Test file with forward jump assembles | ASM-01 | 2 | | [ ] |
| ASM-03 | Encoder for all opcodes, delay and side-set fields, range checks | Round-trip test against `docs/isa.md` table | ASM-01, ISA-09 | 4 | | [ ] |
| ASM-04 | Output formats: hex for `$readmemh` in sim, bit-stream for the loader | Both produced | ASM-03, DEC-05 | 2 | | [ ] |
| ASM-05 | Good error messages with line numbers; `--listing` output | Bad input gives a usable error | ASM-03 | 2 | | [ ] |
| ASM-06 | Disassembler `tools/disasm.py` (also useful for waveform decode) | asm → disasm round trip | ASM-03 | 2 | | [ ] |
| ASM-07 | Assembler unit tests in pytest, run in CI | `pytest tools/` green | ASM-03, INF-13 | 2 | | [ ] |
| ASM-08 | `tools/decode_waveform.py`: turn a VCD/capture dump into frames (UART bytes, SPI words, I2C transactions) | Decodes the demo waveforms | REF-03 | 4 | | [ ] |

## COR — Core RTL

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| COR-01 | `src/pc.v`: program counter, jump, stall for delay | Unit test in cocotb | ARC-02 | 2 | | [ ] |
| COR-02 | `src/imem.v`: storage per DEC-02, read port, write port for the loader | Write then read-back test | DEC-02, ARC-01 | 3 | | [ ] |
| COR-03 | `src/decoder.v`: combinational decode of the frozen ISA incl. illegal opcodes | Decode test for every opcode | ISA-09, ISA-10 | 3 | | [ ] |
| COR-04 | `src/regfile.v`: X/Y style scratch registers, shift registers with direction and threshold | Shift tests both directions | ISA-09 | 3 | | [ ] |
| COR-05 | `src/delay_ctr.v`: per-instruction delay, freezes PC, always reaches zero | Bounded-latency test | COR-01 | 2 | | [ ] |
| COR-06 | `src/pinctl.v`: output mux, per-pin output enable, side-set, open-drain drive/release, input synchronisers | Pin-level test incl. release to high-Z | ARC-05 | 4 | | [ ] |
| COR-07 | Input synchronisers (two-flop) on every async input, with a note on metastability | Lint clean; documented | COR-06 | 1 | | [ ] |
| COR-08 | `src/project.v`: top module wiring per the Tiny Tapeout port signature, all outputs driven | Template CI still green | COR-01…COR-06 | 3 | | [ ] |
| COR-09 | Timeout counter and trap vector (if ISA-06 kept) | Trap test | COR-03, ISA-06 | 3 | | [ ] |
| COR-10 | First end-to-end: program in imem runs `set pin / delay / jump` and toggles a pin | Waveform in `docs/images/` | COR-08 | 2 | | [ ] |
| COR-11 | Reset behaviour: everything defined after `rst_n`, no reliance on power-on zero | X-propagation test from random init | COR-08 | 2 | | [ ] |

## LDR — Program loading (state is lost on deselect)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| LDR-01 | Loader RTL: shift-register chain on two pins writes imem; load-done flag; engine held in reset while loading | Loads a program in sim | DEC-05, COR-02 | 4 | | [ ] |
| LDR-02 | Host side for the demo-board RP2040 (MicroPython or C): reads a hex/bitstream file and bit-bangs the loader | Script in `tools/host/` | LDR-01, ASM-04 | 4 | | [ ] |
| LDR-03 | Reload-after-power-loss test: assert reset mid-run, reload, program runs again | Test in cocotb | LDR-01, COR-11 | 2 | | [ ] |
| LDR-04 | Checksum or readback to detect a bad load | Corrupt load is detected | LDR-01 | 2 | | [ ] |
| LDR-05 | Document the load procedure end to end for a stranger | `docs/loading.md` | LDR-02 | 1 | | [ ] |

## CAP — Novelty feature (default: timestamped capture and trigger)

If DEC-01 picks a different angle, rename this workstream and rewrite the tasks. Keep the structure.

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| CAP-01 | Free-running timestamp counter (width chosen with area in mind) | Counter test | DEC-01 | 1 | | [ ] |
| CAP-02 | Edge detector per sampled pin set, with configurable edge polarity | Edge test | COR-07 | 2 | | [ ] |
| CAP-03 | Trigger match: arm on START condition or pin pattern | Trigger test | CAP-02 | 3 | | [ ] |
| CAP-04 | Capture buffer FIFO (depth from area budget), overflow flag | FIFO test incl. overflow | ARC-04 | 3 | | [ ] |
| CAP-05 | Read-out path to the host (pins or loader chain) | Host reads a capture | CAP-04, DEC-05 | 3 | | [ ] |
| CAP-06 | Same firmware runs as emulator or sniffer (mode bit) | Demo program, `firmware/capture_demo.asm` | CAP-03, ASM-03 | 3 | | [ ] |
| CAP-07 | Replay (stretch): re-emit a captured transaction | Waveform | CAP-05 | 4 | | [ ] |
| CAP-08 | Demo waveform: sniff an I2C transaction and decode it with `decode_waveform.py` | Screenshot in `docs/images/` | CAP-06, ASM-08 | 2 | | [ ] |

## FW — Firmware (programs in assembly)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| FW-01 | `firmware/uart_tx.asm`, configurable baud via divisor | A frame emitted by the core matches REF-01 on the waveform | COR-10, ASM-04 | 3 | | [ ] |
| FW-02 | `firmware/uart_rx.asm` with timeout/trap on missing stop bit | Receives frames from the cocotb model | FW-01 | 3 | | [ ] |
| FW-03 | `firmware/spi_master.asm` modes 0–3 | Passes the SPI slave model in all 4 modes | FW-01, REF-06 | 3 | | [ ] |
| FW-04 | `firmware/i2c_master.asm` incl. clock stretching, ACK/NACK, repeated START | Passes the I2C slave model incl. stretching | FW-01, REF-10 | 5 | | [ ] |
| FW-05 | Target (slave) roles: SPI slave, I2C slave, UART as passive | At least one target role demonstrated | FW-03, FW-04 | 5 | | [ ] |
| FW-06 | Runtime switch: load a different protocol without a rebuild | Test swapping UART → SPI → I2C | LDR-03 | 2 | | [ ] |
| FW-07 | Standard rates matrix: UART 9600…921600, SPI modes 0–3, I2C 100/400 kHz as `.define` parameters | Table of tested rates in `docs/protocols.md` | FW-02…FW-04 | 2 | | [ ] |
| FW-08 | Example programs README: one per protocol with expected waveform | `firmware/README.md` | FW-04 | 2 | | [ ] |
| FW-09 | Stretch: 1-Wire or WS2812 as a proof of "protocols it was not designed for" (flexibility is the main judging axis) | One extra protocol runs | FW-04 | 4 | | [ ] |

## VER — Verification (judged explicitly)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| VER-01 | cocotb scaffold in `test/`: Makefile, clock, reset helper, VCD on | `make -B` runs a trivial test | INF-03 | 2 | nassar | [x] |
| VER-02 | Helper library: pin sampler, bit-period decoder, assertion helpers | `test/helpers.py` | VER-01 | 3 | | [ ] |
| VER-03 | Core unit tests (PC, decoder, regfile, delay, pinctl) | `test/test_core.py` green | COR-01…COR-06 | 4 | | [ ] |
| VER-04 | Instruction-level tests: every opcode, every field extreme, delay 0 and max | Coverage list ticked | VER-03 | 4 | | [ ] |
| VER-05 | Protocol tests running firmware on the core against the slave models (UART, SPI, I2C) | Green | FW-02…FW-04 | 4 | | [ ] |
| VER-06 | Edge cases: back-to-back frames, slowest and fastest rates, NACK mid-transfer, clock stretch at the worst moment | Green | VER-05 | 4 | | [ ] |
| VER-07 | Reset and power-loss: reset mid-transfer, random init, reload | Green | LDR-03 | 2 | | [ ] |
| VER-08 | Illegal-opcode test | Defined behaviour, no hang | COR-03 | 1 | | [ ] |
| VER-09 | Constrained-random program generator vs a Python ISA reference model; compare state | Thousands of random programs match | ISA-09, ASM-03 | 6 | | [ ] |
| VER-10 | Python ISA reference model (`tools/iss.py`) | Matches COR-10 behaviour | ISA-09 | 4 | | [ ] |
| VER-11 | Code coverage (verilator `--coverage`) with the number recorded | Percentage in `docs/verification.md` | VER-05 | 3 | | [ ] |
| VER-12 | Gate-level run of the entire suite | Green on the hardened netlist | INF-14, PD-05 | 3 | | [ ] |
| VER-13 | Timing-aware GL check for the novelty path (capture vs clock insertion) | Documented | VER-12 | 2 | | [ ] |
| VER-14 | `docs/verification.md`: what was tested, how, what was deliberately not tested | Written | VER-11 | 3 | | [ ] |

## FRM — Formal proofs (SymbiYosys)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| FRM-01 | `formal/verify.sby` scaffold, runs in CI | `sby` exits 0 on a trivial property | INF-05 | 2 | | [ ] |
| FRM-02 | Property: engine never drives SDA/SCL high (open-drain invariant) | Proved (bounded or induction) | COR-06, FRM-01 | 3 | | [ ] |
| FRM-03 | Property: delay counter always reaches zero, no instruction stalls forever | Proved | COR-05 | 2 | | [ ] |
| FRM-04 | Property: `uio_oe` is never asserted on a pin configured as input | Proved | COR-06 | 2 | | [ ] |
| FRM-05 | Property: every started frame completes or traps (needs timeout) | Proved or bounded with stated depth | COR-09 | 4 | | [ ] |
| FRM-06 | Property: PC never leaves valid range; illegal opcode leads to a defined state | Proved | COR-03 | 2 | | [ ] |
| FRM-07 | Cover properties so assertions are not vacuous | `cover` hits for each | FRM-02…FRM-06 | 2 | | [ ] |
| FRM-08 | Record proof depth, engine and runtime in `docs/verification.md` | Table | FRM-07 | 1 | | [ ] |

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
| PD-01 | Learn to read the LibreLane reports: cell count, utilisation, congestion/overflow, slack, DRC | Notes in `docs/pd-notes.md` | INF-10 | 3 | | [ ] |
| PD-02 | Weekly harden of whatever is merged (INF-11); append to `docs/area.md` | One row per week | INF-11 | 0.5/wk | | [ ] |
| PD-03 | Check for the 8x4 template; test building at 8x4 as an alternative | Result noted | INF-03 | 1 | | [ ] |
| PD-04 | If using the IHP SRAM macro: follow the [Ken Pettit walkthrough](https://kdp1965.github.io/ihp-um-janestreet-prism/ihp_sram_macro.html); do not invent a custom power grid | Macro tile hardens alone | DEC-02 | 6 | | [ ] |
| PD-05 | Full-chip harden at the target size and clock | No DRC, no overflow, positive slack | COR-08 | 3 | | [ ] |
| PD-06 | If routing fails: reduce imem first, then registers, then least valuable opcodes (Roadmap order) | Documented before/after | PD-05 | 4 | | [ ] |
| PD-07 | If slack is negative: add a pipeline register on the critical path or lower the clock | Slack ≥ 0 | PD-05 | 3 | | [ ] |
| PD-08 | Run Tiny Tapeout precheck; fix findings | Precheck passes | PD-05 | 2 | | [ ] |
| PD-09 | Reset-state check: no logic relies on flops starting at 0 | Review checklist done | COR-11 | 1 | | [ ] |
| PD-10 | Fallback: record the exact local-harden command and run for a build that exceeds the 6 h Actions limit | Verified once | INF-10 | 2 | | [ ] |
| PD-11 | I/O timing note: CMOS5L pad numbers are not characterised yet; use conservative setup/hold margins and document the assumption | Section in `docs/architecture.md` | ARC-03 | 1 | | [ ] |

## DEM — Demo and board

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| DEM-01 | List external parts needed (pull-ups for I2C, level shifting, USB/Ethernet PHY if stretch) on a Pmod per [TT Pmods](https://tinytapeout.com/specs/pinouts/) | `docs/hardware.md` | ARC-05 | 2 | | [ ] |
| DEM-02 | Pull-up and 3.3 V compatibility check for the demo board | Checked and noted | DEM-01 | 1 | | [ ] |
| DEM-03 | Screen capture of all three protocols plus the novelty feature (simulation or FPGA) | Video or GIF in `docs/` | FW-04, CAP-08 | 3 | | [ ] |
| DEM-04 | Host-side demo script that loads a protocol and shows output | `tools/host/demo.py` | LDR-02 | 2 | | [ ] |

## DOC — Documentation (judged; write as you go)

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| DOC-01 | `docs/info.md`: what the chip does (this is the published datasheet) | Draft, then final in DOC-08 | INF-03 | 1 | | [ ] |
| DOC-02 | `docs/protocols.md`: timing tables for UART, SPI modes, I2C | Written before the RTL | | 3 | | [ ] |
| DOC-03 | `docs/isa.md`: reference a stranger could program against | Frozen with ISA-09 | ISA-09 | 4 | | [ ] |
| DOC-04 | `docs/architecture.md` | Done with ARC-01 | ARC-01 | 2 | | [ ] |
| DOC-05 | `docs/area.md`: weekly table of cells, utilisation, slack | Updated weekly (PD-02) | INF-08 | 0.5/wk | | [ ] |
| DOC-06 | `docs/design-rationale.md`: tradeoffs, what was cut and why. This wins the novelty argument | Grows with every DEC-* | DEC-01 | 3 | | [ ] |
| DOC-07 | `docs/ai-use.md`: how AI tools were used (organisers require it) | Kept current | | 1 | nassar | [x] |
| DOC-08 | Final README: opens with "unlike PIO…", waveform, specs table, build steps | Reviewed by someone who did not write it | CAP-08 | 3 | | [ ] |
| DOC-09 | Pin-by-pin description in `info.yaml` | Matches `docs/architecture.md` | ARC-05 | 1 | | [ ] |
| DOC-10 | Progress log in README: one line per week | Updated weekly | | 0.2/wk | | [ ] |
| DOC-11 | Review pass: a teammate follows the docs from a clean clone | List of fixes closed | DOC-08 | 2 | | [ ] |

## SUB — Submission

| ID | Task | Done when | Needs | h | Owner | ✓ |
| --- | --- | --- | --- | --- | --- | --- |
| SUB-01 | Tag `v0.9-feature-complete` (fallback point) | Tag pushed | PD-05, VER-05 | 0.2 | | [ ] |
| SUB-02 | Clean-clone build: fresh clone, harden, test, GL sim all pass | Logged | SUB-01 | 2 | | [ ] |
| SUB-03 | Licence present (Apache-2.0 already in `LICENSE`); `info.yaml` complete: tiles, module name, authors, description, pin labels | Reviewed | | 0.5 | | [ ] |
| SUB-04 | Make the repo public; confirm the GDS action and precheck pass on the public repo | Green run link | PD-08 | 1 | | [ ] |
| SUB-05 | Verify the submission checklist: RTL, tests, passing GDS/precheck, ISA and architecture docs, assembler and example programs, verification write-up, AI-use note | All boxes ticked | DOC-11, VER-14 | 1 | | [ ] |
| SUB-06 | Tag `v1.0`, release notes | Release published | SUB-05 | 0.5 | | [ ] |
| SUB-07 | Submit via the form (opens before Jan 18); keep the confirmation | Confirmation saved | SUB-06, INF-15 | 0.5 | | [ ] |
| SUB-08 | Email asic-competition@janestreet.com for anything ambiguous, early; they do not review designs but answer specific questions | Questions sent by Dec 15 | | 0.5 | | [ ] |
| SUB-09 | After the deadline: only small non-functional fixes (re-harden on a newer flow). Keep someone on call in February | Owner named | | | | [ ] |

---

## Suggested first split (edit freely)

**nassar (~3 h/week):** INF-01…INF-09, REF-01…REF-04 (UART), DOC-02, ISA-02, ASM-01…ASM-07, DOC-05/06/07/10. These are learnable, parallel to rohan, and build toward the toolchain deliverable.

**rohan (FPGA):** REF-05…REF-12 (SPI, I2C), then COR-*, LDR-01, FPG-*. Hardware design and prototyping are the highest-risk work and where FPGA experience pays.

**Together:** DEC-01, ISA-03…ISA-09 (the ISA is the project; decide it in one sitting), PD-*, VER-12, SUB-*.

**Open for additional members:** VER-09/VER-10 (random testing and reference model), FRM-* (formal), FW-05…FW-09, PD-04 (SRAM macro), DEM-*.

## Grouping for parallel work

| Group | Tasks | Can start | Skill |
| --- | --- | --- | --- |
| Flow | INF-*, PD-* | now | Linux, CI, EDA reports |
| Protocol RTL | REF-* | now | Digital design |
| Test infrastructure | VER-01, VER-02, REF-06, REF-10 (slave models) | now | Python, cocotb |
| ISA and toolchain | ISA-*, ASM-*, VER-10 | after REF-01/05/08 operations log | Python, language design |
| Core | COR-*, LDR-01 | after ISA-09 | RTL |
| Firmware | FW-* | after COR-10 and ASM-03 | Assembly, protocol knowledge |
| Novelty | CAP-* | after DEC-01 | RTL |
| Formal | FRM-* | scaffolding now; properties after COR-* | SystemVerilog assertions |
| FPGA | FPG-* | after COR-10 | FPGA board work |
| Docs | DOC-*, DEM-*, SUB-* | now (DOC-02) | Writing |

## Risks to watch

| Risk | Early warning | Response |
| --- | --- | --- |
| Routing/congestion failure (another team hit 2,768 overflows with an SRAM macro) | PD-02 weekly rows trending up | Harden weekly; cut imem first (PD-06); consider 8x4 |
| Program lost on deselect | LDR-03 fails | Fast loader, reload in the demo script |
| ISA changes late | Opcode change after ISA-09 | Both owners must agree; budget a rewrite |
| Scope creep on stretch protocols | DEC-06 revisited early | Default no until FW-04 is green |
| Verification squeezed at the end | VER tasks all unstarted by Dec 20 | Start VER-01/02 now; VER is a judged axis |
| Timeline (13 sessions from Oct 19) | Milestone slips > 1 week | Apply DEC-07 cut-line |
