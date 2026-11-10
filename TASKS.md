# Tasks

## Last recorded implementation progress: 2026-11-05

- REF-01: implemented and simulation-verified. The [UART walkthrough](docs/uart-tx-walkthrough.md)
  explains the design and the [area comparison](docs/area.md) records measured tradeoffs.
- INF-07: UART is on the chip pins; RTL tests and lint pass. GDS/precheck and
  ASIC gate-level checks remain required before this task can be checked off.
- Tang Mega 138K Dock selected. The [board guide](fpga/tang_mega_138k/README.md)
  includes B/C Gowin projects and a built C-only open-source demo. Confirm the
  actual device revision and save a successful physical serial test.
- Remaining EOD priorities: launch/inspect the custom GDS run; resolve any
  blockers in the board test; keep the two additional protocols as feasibility
  work until the baseline is established. Existing deadlines are unchanged.
- Ownership redistributed across the two remaining contributors, five inherited
  tasks each. Open rows remain open until their stated evidence exists.

## Today: engine viability, 2026-11-07

Budget: **2 hours per person, 4 combined person-hours**. Work in parallel and
reserve the last 15 minutes for a joint review. This is the first four hours of
the agreed 40-hour sprint, not extra work. The [detailed day-one guide](docs/engine-day-one.md)
contains the steps, commands, expected traces, and intuitive design explanation.
The [two-week baseline report](reports/Protocol%20engine%20two%20week%20baseline.md)
records the source audit and later performance targets.

Today's decision is whether the pinned Cramium PIO is viable for our tools and
basic operations. Keep its existing four-machine implementation, enable only
SM0, and preserve registered instruction fetch. These are experimental starting
conditions; memory sizing, a one-machine ASIC implementation, and the final ISA
are not frozen. Check a task only when its stated evidence is saved.

Two agents performed the implementation and independent verification on
2026-11-07. Program loading, timing, open-drain, WAIT and reset smoke tests
passed. **The adoption gate failed under the interface-only limit:** unmodified
Gowin mapping failed on incompatible register startup and reset values. A
separate, successful FPGA experiment changed internal startup values and
requires external reset; that change exceeds today's permitted adaptation.
See the [results and evidence](docs/engine-day-one-results.md). The FPGA revision
is not yet known and no physical board test has been performed.

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| DAY-01 | Agree the smoke-test interface, source pin, evidence locations and stop conditions; 10 minutes each. | 2026-11-07 | Nassar + Rohan | [x] |
| DAY-02 | Prepare a reproducible source manifest and record tool/device identity; 20 minutes. | 2026-11-07 | Nassar | [x] |
| DAY-03 | Build a bounded APB simulation driver and verify configuration/program-memory readback; 25 minutes. | 2026-11-07 | Rohan | [x] |
| DAY-04 | Reproduce elaboration, review warnings and try the intended synthesis frontend; save commands, exit codes and blockers; 30 minutes. | 2026-11-07 | Nassar | [x] |
| DAY-05 | Load and execute a two-instruction pin-toggle program on SM0; assert wrap and delay timing and save a trace; 30 minutes. | 2026-11-07 | Rohan | [x] |
| DAY-06 | Prove synthesis viability with one clock and a documented integration boundary; attempt only a bounded interface adaptation if needed; 45 minutes. | 2026-11-07 | Nassar | [ ] |
| DAY-07 | Test drive-low/release, externally held-low input, WAIT, host control while stalled and reset; save expected/actual results; 40 minutes. | 2026-11-07 | Rohan | [x] |
| DAY-08 | Cross-review logs and traces; record PASS, FAIL or NOT RUN for each acceptance item and choose the next step; 15 minutes each. | 2026-11-07 | Nassar + Rohan | [x] |

At 60 elapsed minutes, require reproducible elaboration and a concrete synthesis
frontend result. At 120 elapsed minutes, require a synthesis result and the
functional smoke evidence, or record a failed adoption gate and its blocker.
Do not use a lint-only pass to claim the functional or synthesis tasks complete.
Full UART/I2C programs, host SPI transport, physical programming, watchdog
implementation and optimization follow this gate; they are not today's required
deliverables.

## Decisions

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| DEC-01 | Choose the minimum feature set and a measurable differentiator; record what is excluded. | 2026-11-08 | Rohan | [ ] |
| DEC-02 | Choose instruction-memory type, depth and width using area and latency measurements. | 2026-11-15 | TBD | [ ] |
| DEC-03 | Choose the clock target and protocol timing budgets. | 2026-11-15 | TBD | [ ] |
| DEC-04 | Confirm the supported tile allocation against the rules and template. | 2026-11-03 | Nassar | [ ] |
| DEC-05 | Choose the host interface, required commands and pin budget. | 2026-11-08 | Rohan | [ ] |
| DEC-06 | After baseline protocols pass, accept or defer each of two additional protocols. | 2026-12-20 | TBD | [ ] |
| DEC-07 | Agree which optional work to drop first; protect verification and submission time. | 2026-11-01 | Nassar | [ ] |
| DEC-08 | If capture is selected, choose its timebase, record format, depth, trigger and overflow policy. | 2026-11-15 | TBD | [ ] |
| DEC-09 | Review availability, blockers and next week's deadlines every Sunday; keep January 12–17 available for unexpected fixes. | 2026-11-01; weekly through 2027-01-10 | Nassar | [ ] |

## Repository and tools

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| INF-01 | Import the process-compatible template and preserve its required structure. | 2026-11-01 | TBD | [x] |
| INF-02 | Set initial project metadata and matching top-module names. | 2026-11-01 | TBD | [x] |
| INF-03 | Confirm the unchanged template passes the GDS flow. | 2026-11-01 | TBD | [x] |
| INF-04 | Download and inspect the template GDS artifact. | 2026-11-01 | TBD | [x] |
| INF-05 | Verify local simulation, lint, synthesis and formal tools for every contributor. | 2026-11-03 | Rohan | [ ] |
| INF-06 | Confirm repository access, task branches, reviewed PRs and checks before merging. | 2026-11-01 | Nassar | [ ] |
| INF-07 | Put the reference UART TX on the chip pins; drive every output and pass RTL, lint and GDS checks. | 2026-11-05 | Nassar | [ ] |
| INF-08 | Record area, utilization, setup/hold slack, constraints and source revision for the first custom build. | 2026-11-08 | Nassar | [ ] |
| INF-09 | Optional: investigate a saved or deliberately induced build failure on a scratch branch. | 2026-11-15 | TBD | [ ] |
| INF-10 | Run local hardening once and document the exact command. | 2026-11-08 | Nassar | [ ] |
| INF-11 | Script tests, fresh-result checking, lint and hardening; stop on failure and archive reports. | 2026-11-15 | TBD | [ ] |
| INF-12 | Add RTL lint to CI. | 2026-11-01 | TBD | [x] |
| INF-13 | Add RTL tests to CI for task branches. | 2026-11-01 | TBD | [x] |
| INF-14 | Add gate-level tests after hardening. | 2026-11-01 | TBD | [x] |
| INF-15 | Record the known submission process and required deliverables. | 2026-11-01 | TBD | [x] |
| INF-16 | Confirm every test suite and formal job actually runs; verify seeded failures are reported. | 2026-12-06 | TBD | [ ] |

## Additional protocol groundwork

These are short feasibility studies toward two protocols beyond UART, SPI and I2C. Name the candidates in the task results; implementation remains conditional on the baseline and DEC-06.

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| EXP-01 | Nominate the first additional protocol; document its pin, timing, instruction and independent-test needs. | 2026-11-08 | Nassar | [ ] |
| EXP-02 | Nominate a different second additional protocol; document its pin, timing, instruction and independent-test needs. | 2026-11-08 | Rohan | [ ] |

## Protocol references

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| REF-01 | Build UART TX with a configurable baud divisor and defined reset, send and busy behavior. | 2026-11-04 | Nassar | [x] |
| REF-02 | Build UART RX with synchronized input, start validation and framing-error detection. | 2026-11-08 | Rohan | [ ] |
| REF-03 | Test UART bytes, consecutive frames, reset, phase offsets and clock mismatch with an independent peer. | 2026-11-15 | TBD | [x] |
| REF-04 | Measure UART TX area and setup/hold timing; add RX measurements if implemented. | 2026-11-08 | Nassar | [ ] |
| REF-05 | Optional: build reference SPI controller RTL for modes 0–3. | 2026-11-15 | TBD | [ ] |
| REF-06 | Build and self-test an independent SPI peer model for modes 0–3. | 2026-11-08 | Rohan | [ ] |
| REF-07 | If reference SPI RTL is built, test every mode, bit order and consecutive transfer. | 2026-11-22 | TBD | [ ] |
| REF-08 | Optional: build reference I2C controller RTL with open-drain START, STOP, addressing and ACK/NACK. | 2026-11-15 | TBD | [ ] |
| REF-09 | If reference I2C RTL is built, handle stretching through STOP and define timeout recovery. | 2026-11-22 | TBD | [ ] |
| REF-10 | Build and self-test an independent I2C peer model with ACK/NACK and clock stretching. | 2026-11-08 | Rohan | [ ] |
| REF-11 | If reference I2C RTL is built, test reads, writes, repeated START, faults and timing minima. | 2026-11-22 | TBD | [ ] |
| REF-12 | If reference SPI/I2C RTL is built, measure its area and compare it with the programmable core. | 2026-11-22 | TBD | [ ] |

## Instruction set

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| ISA-01 | List the operations and timing needed for the required protocols. | 2026-11-15 | TBD | [ ] |
| ISA-02 | Study RP2040 PIO and identify a defensible improvement to compare. | 2026-11-08 | Rohan | [ ] |
| ISA-03 | Draft instruction width, operations, operands and field encodings. | 2026-11-15 | TBD | [ ] |
| ISA-04 | Define pin operations, output safety and any side-set behavior. | 2026-11-15 | TBD | [ ] |
| ISA-05 | If capture is selected, define its commands, triggers, reads and invalid operations. | 2026-11-15 | TBD | [ ] |
| ISA-06 | Define wait limits, stalls, fault priorities and host recovery. | 2026-11-15 | TBD | [ ] |
| ISA-07 | Define program capacity, address wrap and unused-memory behavior; check storage cost. | 2026-11-15 | TBD | [ ] |
| ISA-08 | Run UART, SPI and I2C examples on the draft model; compare against hand-calculated pin timing. | 2026-11-22 | TBD | [ ] |
| ISA-09 | Review and freeze the ISA, cycle contract and host format after model tests and area checks pass. | 2026-11-22 | TBD | [ ] |
| ISA-10 | Define illegal instructions, reserved fields and invalid configurations. | 2026-11-15 | TBD | [ ] |

## Architecture

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| ARC-01 | Draw the proposed blocks and their interfaces. | 2026-11-15 | TBD | [ ] |
| ARC-02 | Specify execution timing, delays, stalls, shifts, branches and simultaneous-event priorities. | 2026-11-15 | TBD | [ ] |
| ARC-03 | Calculate internal and external timing budgets, including synchronization and clock error. | 2026-11-15 | TBD | [ ] |
| ARC-04 | Budget storage and mapped area for every selected block. | 2026-11-22 | TBD | [ ] |
| ARC-05 | Assign pins and define their directions during reset, loading, execution and faults. | 2026-11-15 | TBD | [ ] |
| ARC-06 | Accept or defer extra execution contexts and target roles using measured area and latency budgets. | 2026-12-20 | TBD | [ ] |
| ARC-07 | Specify reset release and every asynchronous crossing, minimum pulse width and sampling latency. | 2026-11-15 | TBD | [ ] |
| ARC-08 | Specify host framing, configuration/status, image packing, handshakes and abort/retry behavior. | 2026-11-15 | TBD | [ ] |

## Assembler and tools

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| ASM-01 | Implement the assembly tokenizer and parser. | 2026-11-22 | TBD | [ ] |
| ASM-02 | Add labels, forward references and constants. | 2026-11-22 | TBD | [ ] |
| ASM-03 | Encode the frozen ISA; reject out-of-range and reserved fields. | 2026-11-29 | TBD | [ ] |
| ASM-04 | Emit matching simulation and host images with version and packing information. | 2026-11-29 | TBD | [ ] |
| ASM-05 | Add line-numbered errors and an assembly listing. | 2026-11-29 | TBD | [ ] |
| ASM-06 | Implement a disassembler and round-trip checks. | 2026-11-29 | TBD | [ ] |
| ASM-07 | Run assembler tests in CI using independent known encodings and invalid inputs. | 2026-12-06 | TBD | [ ] |
| ASM-08 | Decode waveforms and, if selected, capture records into protocol transactions; flag incomplete data. | 2026-12-13 | TBD | [ ] |

## Core RTL

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| COR-01 | Implement program sequencing, branches, wrap, stalls and fault priorities. | 2026-11-29 | TBD | [ ] |
| COR-02 | Implement selected instruction storage and safe host writes. | 2026-11-29 | TBD | [ ] |
| COR-03 | Implement instruction decoding and illegal-instruction handling. | 2026-11-29 | TBD | [ ] |
| COR-04 | Implement the selected registers, shifts and data-transfer operations. | 2026-11-29 | TBD | [ ] |
| COR-05 | Implement delays without repeating completed instruction effects. | 2026-11-29 | TBD | [ ] |
| COR-06 | Implement pin control, writer priorities and reset/input-only/open-drain protections. | 2026-11-29 | TBD | [ ] |
| COR-07 | Implement and verify the agreed synchronizers and input-history logic. | 2026-11-22 | TBD | [ ] |
| COR-08 | Integrate the top level; drive every output and pass port-level tests and lint. | 2026-12-06 | TBD | [ ] |
| COR-09 | Implement the agreed wait limits, fault reporting and safe output release. | 2026-11-29 | TBD | [ ] |
| COR-10 | Load and run a pin-toggle program; compare its waveform with the model. | 2026-12-06 | TBD | [ ] |
| COR-11 | Verify reset, validity flags and safe handling of uninitialized storage. | 2026-12-06 | TBD | [ ] |
| COR-12 | Implement selected host data buffers, configuration access and transfer priorities. | 2026-11-29 | TBD | [ ] |
| COR-13 | Implement the chosen execution tick/divider and halt/restart phase. | 2026-11-29 | TBD | [ ] |

## Loading and host control

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| LDR-01 | Implement the selected host interface and legal load/run/configuration states. | 2026-12-06 | TBD | [ ] |
| LDR-02 | Build the host loader with image identity, verification, flow control and recovery. | 2026-12-06 | TBD | [ ] |
| LDR-03 | Test interrupted loads, reset/reselect and recovery during execution. | 2026-12-13 | TBD | [ ] |
| LDR-04 | Reject corrupt, partial or incompatible images; prevent execution until validation passes. | 2026-12-06 | TBD | [ ] |
| LDR-05 | Document wiring, clock/reset, loading, readback, execution and recovery commands. | 2026-12-20 | TBD | [ ] |
| LDR-06 | Test host timing limits, malformed commands, abort/retry and simultaneous transfers. | 2026-12-13 | TBD | [ ] |

## Capture, if selected

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| CAP-01 | Implement the chosen timestamp timebase, width and coherent reads. | 2026-11-29 | TBD | [ ] |
| CAP-02 | Detect selected input events and define simultaneous-event handling. | 2026-11-29 | TBD | [ ] |
| CAP-03 | Implement the selected arm, trigger and stop behavior. | 2026-12-06 | TBD | [ ] |
| CAP-04 | Implement the chosen record buffer, count and overflow policy. | 2026-12-06 | TBD | [ ] |
| CAP-05 | Implement reliable readout, status and abort/retry handling. | 2026-12-13 | TBD | [ ] |
| CAP-06 | Write endpoint and passive-capture examples; verify passive operation never drives the bus. | 2026-12-13 | TBD | [ ] |
| CAP-07 | Optional: accept or defer capture replay; implement only with an agreed timing specification. | 2026-12-20 | TBD | [ ] |
| CAP-08 | Capture and decode a bounded transaction; save expected/actual records and overflow evidence. | 2026-12-20 | TBD | [ ] |
| CAP-09 | Calculate event count, storage, timestamp wrap and host bandwidth before choosing capacity. | 2026-11-15 | TBD | [ ] |

## Firmware

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| FW-01 | Implement and independently test UART TX firmware, including initialization and bit timing. | 2026-12-06 | TBD | [ ] |
| FW-02 | Implement and test UART RX firmware, including phase tolerance and framing errors. | 2026-12-13 | TBD | [ ] |
| FW-03 | Implement and test SPI controller firmware for the agreed modes and rates. | 2026-12-13 | TBD | [ ] |
| FW-04 | Implement and test I2C firmware, including repeated START, ACK/NACK, stretching and recovery. | 2026-12-13 | TBD | [ ] |
| FW-05 | If selected, implement target-role firmware and verify external-clock response limits. | 2026-12-20 | TBD | [ ] |
| FW-06 | Switch between UART, SPI and I2C by loading new programs on unchanged RTL. | 2026-12-20 | TBD | [ ] |
| FW-07 | Publish verified protocol rates, timing margins and unsupported cases. | 2026-12-27 | TBD | [ ] |
| FW-08 | Document each example program and its expected waveform. | 2026-12-20 | TBD | [ ] |
| FW-09 | Optional: demonstrate another protocol on unchanged RTL. | 2026-12-20 | TBD | [ ] |

## Verification

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| VER-01 | Set up cocotb simulation, reset helpers and waveform output. | 2026-11-01 | TBD | [x] |
| VER-02 | Build reusable pin monitors, decoders and assertion helpers. | 2026-11-08 | Rohan | [ ] |
| VER-03 | Test core blocks against the frozen specification. | 2026-12-06 | TBD | [ ] |
| VER-04 | Cover every instruction, reserved encoding, timing boundary and simultaneous/stalled effect. | 2026-12-06 | TBD | [ ] |
| VER-05 | Test firmware on the integrated core against independent UART, SPI and I2C peers. | 2026-12-20 | TBD | [ ] |
| VER-06 | Test protocol rate/phase limits, consecutive frames, NACK, stretching and stuck-bus recovery. | 2026-12-20 | TBD | [ ] |
| VER-07 | Test reset during transfers, unknown initial state and reload recovery. | 2026-12-13 | TBD | [ ] |
| VER-08 | Test illegal instructions, invalid configurations, fault loops and host recovery. | 2026-12-06 | TBD | [ ] |
| VER-09 | Compare reproducible random programs and asynchronous inputs against the independent model. | 2026-12-13 | TBD | [ ] |
| VER-10 | Build an independent cycle model before ISA freeze; validate it against hand-derived traces. | 2026-11-22 | TBD | [ ] |
| VER-11 | Collect functional/code coverage and close or justify uncovered requirements. | 2026-12-27 | TBD | [ ] |
| VER-12 | Run port-level regressions on the exact candidate gate-level netlist. | 2027-01-03 | TBD | [ ] |
| VER-13 | Evaluate delay-annotated simulation where supported; record timing and sampling limitations. | 2027-01-03 | TBD | [ ] |
| VER-14 | Finalize the verification report with exact-revision results, seeds, assumptions and exclusions. | 2027-01-08 | TBD | [ ] |
| VER-15 | Map every selected requirement to a planned test, assertion or measurement before freeze. | 2026-11-22 | TBD | [ ] |
| VER-16 | Check testbench scheduling, resolved buses and independent phase/pulse stimuli. | 2026-11-22 | TBD | [ ] |
| VER-17 | If capture is selected, test known records, wrap, triggers, overflow, read retries and passive pin safety. | 2026-12-20 | TBD | [ ] |

## Formal checks

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| FRM-01 | Set up the formal harness and CI runner. | 2026-11-08 | Rohan | [ ] |
| FRM-02 | Prove open-drain safety across all implemented pin writers. | 2026-12-06 | TBD | [ ] |
| FRM-03 | Check delay completion and divider progress under explicit reset/halt assumptions. | 2026-12-06 | TBD | [ ] |
| FRM-04 | Prove input-only and any passive-mode output protections. | 2026-12-06 | TBD | [ ] |
| FRM-05 | Check selected wait/timeout bounds and firmware progress under stated environmental assumptions. | 2026-12-20 | TBD | [ ] |
| FRM-06 | Check program-counter bounds and illegal-instruction behavior. | 2026-12-06 | TBD | [ ] |
| FRM-07 | Review assumptions and reachability covers for execution, faults and buffer boundaries. | 2026-12-20 | TBD | [ ] |
| FRM-08 | Record proof modes, bounds, tools, assumptions and unresolved results. | 2026-12-20 | TBD | [ ] |
| FRM-09 | Check image-valid execution gating and, if selected, capture-buffer integrity. | 2026-12-13 | TBD | [ ] |

## FPGA prototype

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| FPG-01 | Decide whether to use an FPGA; if selected, choose the board and verify its pin wrapper. | 2026-11-15 | TBD | [x] |
| FPG-02 | If selected, demonstrate UART with a real adapter and saved measurements. | 2026-12-13 | TBD | [ ] |
| FPG-03 | If selected, test SPI and I2C with real devices. | 2026-12-20 | TBD | [ ] |
| FPG-04 | If FPGA and capture are selected, demonstrate capture on a live bus. | 2026-12-20 | TBD | [ ] |
| FPG-05 | If selected, record FPGA resource use as a separate implementation measurement. | 2026-12-13 | TBD | [x] |

## Physical design

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| PD-01 | Review area, utilization, routing, setup/hold, constraints, DRC and LVS reports. | 2026-11-08 | Nassar | [ ] |
| PD-02 | Harden the integrated design every week; investigate regressions before the next milestone. | 2026-11-15; weekly through 2027-01-10 | TBD | [ ] |
| PD-03 | Verify current area rules and the supported template revision. | 2026-11-03 | Nassar | [ ] |
| PD-04 | If a memory macro is selected, validate its simulation, timing, layout and power integration before use. | 2026-11-22 | TBD | [ ] |
| PD-05 | Harden the integrated baseline; pass setup/hold, routing, electrical, antenna, DRC and LVS checks. | 2026-12-27 | TBD | [ ] |
| PD-06 | Fix routing/congestion failures as they appear; retain before/after evidence. | 2027-01-03 | TBD | [ ] |
| PD-07 | Fix setup or hold failures as they appear; rerun both checks after changes. | 2027-01-03 | TBD | [ ] |
| PD-08 | Pass Tiny Tapeout precheck on the candidate revision. | 2027-01-03 | TBD | [ ] |
| PD-09 | Review reset behavior and dependence on uninitialized storage. | 2026-12-06 | TBD | [ ] |
| PD-10 | Verify a documented local-build fallback for CI runtime or infrastructure failures. | 2026-11-08 | Nassar | [ ] |
| PD-11 | Validate process-pad, board and peer timing/electrical assumptions. | 2026-11-22 | TBD | [ ] |
| PD-12 | Review clock constraints, corners, uncertainty, timing exceptions and unconstrained paths. | 2026-11-22 | TBD | [ ] |
| PD-13 | Archive exact-source GDS, configuration, tool/PDK versions and final acceptance reports. | 2027-01-08 | TBD | [ ] |

## Demo

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| DEM-01 | List demo hardware, wiring, pull-ups and any required interface components. | 2026-11-22 | TBD | [ ] |
| DEM-02 | Verify voltage, sink current, rise time and pin directions for the selected hardware. | 2026-12-06 | TBD | [ ] |
| DEM-03 | Record the verified baseline protocols and selected differentiator in a short demo. | 2026-12-27 | TBD | [ ] |
| DEM-04 | Automate a repeatable reset, load, verify, run and readback demonstration. | 2026-12-27 | TBD | [ ] |
| DEM-05 | Compare the selected differentiator with PIO using the same stated workload. | 2026-12-27 | TBD | [ ] |

## Documentation

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| DOC-01 | Draft the public project description in docs/info.md. | 2026-11-08 | Rohan | [x] |
| DOC-02 | Document protocol timing requirements and tolerance budgets from primary specifications. | 2026-11-08 | Rohan | [ ] |
| DOC-03 | Complete the reviewed ISA and host-interface reference at freeze. | 2026-11-22 | TBD | [ ] |
| DOC-04 | Document the reviewed architecture and block interfaces. | 2026-11-22 | TBD | [ ] |
| DOC-05 | Update area/setup/hold records with report links and exact revisions. | 2026-11-08; weekly through 2027-01-10 | Nassar | [ ] |
| DOC-06 | Record accepted decisions, reasons, evidence and deferred work as choices are made. | 2026-11-08; ongoing | Rohan | [ ] |
| DOC-07 | Record AI assistance in docs/ai-use.md. | 2026-11-01 | TBD | [x] |
| DOC-08 | Finalize capabilities, measured limits, waveforms and build/load instructions. | 2027-01-03 | TBD | [ ] |
| DOC-09 | Update info.yaml pin descriptions to match the agreed implementation. | 2026-11-22 | TBD | [x] |
| DOC-10 | Update the short progress log and current blockers. | 2026-11-08; weekly through 2027-01-10 | Rohan | [ ] |
| DOC-11 | Have an unassigned reviewer follow the final instructions from a clean clone; close the findings. | 2027-01-08 | TBD | [ ] |
| DOC-12 | Review architecture proposals against timing, area and model evidence before adoption. | 2026-11-22 | TBD | [ ] |

## Submission

| ID | Task | Due | Owner | Done |
| --- | --- | --- | --- | --- |
| SUB-01 | Tag the feature-complete baseline after integration regressions and hardening pass. | 2026-12-27 | TBD | [ ] |
| SUB-02 | Rebuild the candidate from a clean checkout; rerun RTL, lint, assembler, formal, GDS and gate-level checks. | 2027-01-06 | TBD | [ ] |
| SUB-03 | Review licence, project metadata, module names, pin labels and contributor credits. | 2027-01-03 | TBD | [ ] |
| SUB-04 | Confirm the submission repository is public and its candidate GDS/precheck results pass. | 2027-01-03 | TBD | [ ] |
| SUB-05 | Check final organizer requirements and all exact-revision deliverables. | 2027-01-10 | TBD | [ ] |
| SUB-06 | Tag the accepted release and publish its notes. | 2027-01-10 | TBD | [ ] |
| SUB-07 | Submit and save confirmation; hard deadline: 2027-01-18. | 2027-01-11 | TBD | [ ] |
| SUB-08 | Resolve any unclear requirements with the organizers early. | 2026-11-08 | Rohan | [ ] |
| SUB-09 | Monitor organizer follow-up through February; review any post-submission nonfunctional fixes. | 2027-02-28 | TBD | [ ] |
