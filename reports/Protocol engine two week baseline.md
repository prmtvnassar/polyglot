# Protocol engine two week baseline

**Start today with the corrected Cramium PIO from `buncram/cram-soc`, pinned to `8a08e7e14c064331d7bffa5dfe61d1072ab606fe`.** Import the complete four-state-machine block and APB wrapper; enable only SM0. This is the best-supported experimental baseline among the audited candidates for delivering loadable UART TX, UART RX and I²C-controller programs on Tang Mega 138K Dock by **November 21, 2026**. It is neither a globally optimal engine nor a verified Tang/CMOS5L implementation. The confirmed budget is **40 total person-hours: 20 each for Nassar and Rohan**, including meetings and eight hours of integration/debug reserve. Adoption must pass a four-person-hour import gate; a failed gate means reducing the milestone, not preserving an unsupported two-week promise. The primary system demonstration is changing protocol programs through the host while retaining the same FPGA bitstream. ([Pinned source](https://github.com/buncram/cram-soc/tree/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl), [local validation](../research_notes/Protocol%20engine%20two%20week%20baseline/cramium_validation.md))

## Corrected primitives outweigh smaller advertised cores

Cramium supplies the mechanisms this sprint needs together: selected-pin input branching, direction-based output control, synchronized inputs, WAIT, FIFOs, forced instructions and registered instruction fetch. Its four contexts share 32 instruction words and use 32-bit data paths. The fork author describes RP2040 hardware cross-validation; we inspected its harness but did not reproduce that comparison. The inspected entry point does **not** run UART/I²C tests. This reduces primitive-development risk without establishing our protocol correctness. Keep the matching machine, program-counter and fetch logic intact initially. ([Top](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/rp_pio.sv), [machine](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl/pio_machine.v), [cross-validation](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/cross-validation/src/main.rs))

| Audited alternative | Why it loses this sprint |
|---|---|
| Original Lawrie / rouming fork | Original synthesis checks expose driver problems; both inspected branches retain pin-direction/branch defects relevant to I²C. The fork improves IRQ and board integration but is not a demonstrated Mega 138K template. |
| mini-Kraken | Eight-word memory and eight-bit EXEC constrain reuse. Its delivered “I²C” example streams push-pull states without ACK sampling, reads or stretching; its wrapper discards core OE. |
| AstraPIO | Useful host-control reference, but program memory directly instantiates SG13G2 cells. Its custom ISA and missing framed UART RX/I²C examples add porting work. |

These are source-audit findings, not comparative performance benchmarks. They revise the provisional preference for a simpler Lawrie template: repairing known primitives is a worse 40-hour bet than testing Cramium's integration boundary. ([Lawrie audit and logs](../research_notes/Protocol%20engine%20two%20week%20baseline/pio_candidates.md), [mini-Kraken encoder](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/sdk/examples/i2c_bitstream/i2c_encode.py), [AstraPIO memory](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/src/pio_program.v), [small-core audit](../research_notes/Protocol%20engine%20two%20week%20baseline/small_cores.md))

Retain file-level attribution and modification records. The extraction mixes inherited BSD notices, CrossBar CERN-OHL-W-2.0 notices and common integration files; calling the complete import “BSD-only” is unsupported. This report identifies provenance, without providing a legal clearance guarantee. ([Candidate notices](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl/pio_machine.v), [root license](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/LICENSE))

## Spend four hours proving the import boundary

**The reproduced result is Verilator 5.032 parser/elaboration success, exit 0**, for the complete four-machine APB wrapper. It is not functional simulation, Gowin synthesis or ASIC verification. Width/timescale warnings were suppressed; `--Wno-fatal` was used; an `UNOPTFLAT` dependency remains through the output-shift logic. Review these before accepting synthesis or simulation convergence. Reproduce the exact command with [the saved lint script](../research_notes/Protocol%20engine%20two%20week%20baseline/check_cramium_lint.ps1) and compare [the recorded log](../research_notes/Protocol%20engine%20two%20week%20baseline/cramium_lint.log). The dependency/file manifest is in [the validation note](../research_notes/Protocol%20engine%20two%20week%20baseline/cramium_validation.md).

Spend the **first two total person-hours** reproducing elaboration and checking the available Gowin frontend. Within **four total person-hours**, require APB readback/program loading, pin/OE smoke behavior, WAIT/abort/reset checks and a synthesis-viability result. These four hours are the import allocation below, not additional work. If interfaces block the frontend, try one bounded flattening of the same bus/IO/SFR plumbing; preserve addresses, core behavior and registered fetch. If the gate still fails, replan reduced scope immediately.

Use the wire-facing module `pio_ahb` in `pio_apb.sv`, despite its name. Tie `clk=pclk`, synchronize reset release, retain input synchronization, omit DMA, and drive APB directly in simulation first. Import neither a CPU nor the complete SoC. For hardware, prefer a small external Raspberry Pi SPI-to-APB bridge starting at **100 kbit/s**, with separate protocol pins. That is host transport work, not this sprint's SPI-protocol implementation. Test asynchronous host timing and abort availability during engine stalls. The slow bridge supports loading; it cannot be assumed to sustain UART payload throughput. ([Wrapper](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/pio_apb.sv), [integration comments](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/rp_pio.sv))

## November 21 targets measure pins and recovery

The following are **engineering acceptance targets, not achieved results or contest mandates**. Run UART TX, UART RX and I²C sequentially on SM0; simultaneous full duplex is outside scope. Do not change engine hardware between roles.

| Deliverable | Acceptance target |
|---|---|
| Programmability | Host halt, load/readback, configure, run, status and abort; demonstrate UART/I²C switching with one unchanged bitstream. Reset/partial loading cannot execute an invalid image. |
| UART | 115200 baud, 8N1, LSB first; TX and RX separately. Generated baud error **<1%**; independently test peer mismatch **−2% to +2% relative to actual engine baud**, asynchronous phases, framing errors, break and overflow/recovery. |
| UART payload | **≥11,000 bytes/s** over a 4096-byte stream only with sufficient continuous host service/buffering; report service stalls separately. Exact nominal 8N1 ceiling is 11,520 bytes/s. |
| I²C controller | **100 kHz class**, single controller, ordinary 7-bit reads/writes, ACK/NACK, repeated START, final-read NACK and STOP. Report actual SCL; never drive SDA/SCL high. |
| I²C timing/throughput | Meet Standard-mode minima at resolved pins. Target a 32-byte simple read/write in **≤3.5 ms** without stretching/starvation under the stated fixture; report slower compliant operation explicitly rather than inventing a 95 kHz lower bound. |
| Fault policy | Test 10/100/900 µs stretches. A chosen **1 ms per-blocked-wait timeout** latches cause; release both protocol OEs within **two system clocks after expiry**. Accepted abort has the same release bound. Reset releases outputs. |
| Implementation evidence | Target **50 MHz Tang place-and-route**; archive timing/resources or report the achieved rate. Require first **CMOS5L mapped synthesis** with exact library/configuration and area; full ASIC hardening closure remains optional. |

For planning only, an eight-tick UART schedule at 50 MHz with divider 54 yields 115740.7 baud, **+0.469%**. The reference I²C 32-tick loop with divider 16 yields 97.656 kHz before observed-pin effects. Cramium's registered fetch and real program trace must confirm the schedule. Raspberry Pi's I²C example also relies on host-injected sequences and OE inversion; assembly alone is not a complete port. ([UART reference](https://github.com/raspberrypi/pico-examples/blob/master/pio/uart_rx/uart_rx.pio), [I²C reference](https://github.com/raspberrypi/pico-examples/blob/master/pio/i2c/i2c.pio))

Standard-mode includes low/high minima **4.7/4.0 µs**, START hold 4.0 µs, repeated-START setup 4.7 µs, STOP setup 4.0 µs, bus-free 4.7 µs, data setup 250 ns and maximum rise time 1000 ns. Observe released SCL high before counting its high hold. Keep the watchdog on the system clock independently of WAIT/FIFO stalls; at 50 MHz, 50,000 clocks represent 1 ms and two clocks 40 ns. Specify arming, expiry priority and synchronization latency. This timeout is our policy; releasing our pins cannot repair a line another device still holds low. ([NXP UM10204](https://www.nxp.com/docs/en/user-guide/UM10204.pdf))

Independent normal/fault simulation and **zero assertion failures** are mandatory. Harness goals are 10,240 UART frames per direction across bytes/mismatch/phases, 1,000 seeded I²C transactions and 100 alternating program loads. Directed cases come first: address/data NACK, repeated START, finite/excessive stretch, abort/reset in each phase and FIFO stalls. These are planned counts, not completed runs. Physical UART is the strong board target: 65,536 checked bytes per role. Physical I²C requires a compatible target or independent FPGA peer through **actual wires and pull-ups**; decide fixture viability by Day 2 within its allocated hours. A normal Pi I²C host is not automatically a target. If no fixture fits, independent resolved-bus simulation remains mandatory and physical I²C stays explicitly open. Digital exchange alone does not prove analog rise time. ([Detailed test/fixture plan](../research_notes/Protocol%20engine%20two%20week%20baseline/targets_and_plan.md))

## Forty person-hours leave eight for defects

Assignments assume equal ability and divide ownership for concurrency, not seniority. Meetings count for both attendees.

| Work and calendar gate | Nassar | Rohan |
|---|---:|---:|
| Import gate, Nov 7–9; first 2 h reproduce/frontend, first 4 h smoke/viability | 2 h | 2 h |
| Two shared 30-minute scope/review meetings | 1 h | 1 h |
| Tang wrapper, host bridge, loader/readback, Nov 9–12 | 3 h | 0 h |
| UART programs/independent tests, Nov 10–13; TX/board and RX respectively | 3 h | 3 h |
| I²C program/peer/normal-fault tests, Nov 11–16 | 1 h | 6 h |
| Safety, bounded fixture setup, first CMOS5L synthesis, Nov 14–18 | 3 h | 2 h |
| One measured optimization, results and cross-review, Nov 19–21 | 3 h | 2 h |
| Integration/debug reserve | 4 h | 4 h |
| **Total** | **20 h** | **20 h** |

By November 15, assembled programs must fit and the baseline must be reproducible. In week 2, rank measured bottlenecks and try **one** change, such as removing demonstrably unused hardware or reducing a real stall; retain it only if the measurement improves without regressions. Promise no percentage saving. If correctness is behind on November 17, spend remaining effort on the baseline and report optimization deferred. UART 921600, I²C 400 kHz, capture and completed hardening are optional after acceptance. Keep two additional protocols as firmware-capacity/primitive sketches for later expansion; implement neither during this sprint.

## The ASIC decision follows the measured baseline

Enabling only SM0 does not remove three contexts from the implementation. Report the complete imported hardware's cost until a validated reduction exists. Record source/program hashes, clock/ticks, cycles per bit, program words, host assumptions, measured timing/fault latency and exact tool/PDK identity. FPGA LUTs and RAM cannot establish CMOS5L area or timing. The first ASIC measurement determines whether pruning is necessary within the eventual **6×4** allocation; it cannot be replaced by a borrowed tile count or an invented area cap. This sprint's value is a reproducible, programmable engine and an honest cost baseline from which the November 22 architecture decision can be made. ([Competition scope](https://blog.janestreet.com/protocol-emulator-asic-competition/), [earlier design rationale](./Protocol%20emulator%20design%20decisions.md))
