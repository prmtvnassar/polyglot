# Protocol emulator design decisions

Research checked **1 November 2026**. These are recommendations and experiments to discuss, not accepted decisions or measured performance claims.

The strongest starting strategy is **one small programmable engine, a usable host interface, thoroughly demonstrated UART/SPI/I²C, and one measurable improvement in diagnosing or recovering from faults**. Public projects already cover compact PIO implementations, triggered capture, and sophisticated scheduling, so a large feature list will be difficult to defend as original. We can make a stronger case by choosing a specific workload, explaining the tradeoffs, and showing reproducible results. My preferred differentiator hypothesis is a bounded fault-and-recovery demonstration, with timestamped capture added only if it fits and provides useful evidence. The exact memory size, clock, and capture depth need our own measurements. None can be settled by a competitor's README or the fact that our unchanged template built successfully.

The public contest asks for a general-purpose protocol emulator programmable after fabrication, identifies UART/SPI/I²C as starting protocols, and values functionality, architecture, and verification. It sets a January 18, 2027 deadline and currently permits 6×4 tiles; it does not publish numerical judging weights. The strategy here is an engineering judgment about producing a credible entry, not a prediction of winning. ([Official competition announcement](https://blog.janestreet.com/protocol-emulator-asic-competition/))

| Decision | Recommended starting position | Evidence needed before accepting it |
|---|---|---|
| DEC-01: minimum features | One execution context; UART TX/RX, SPI controller modes 0–3, I²C controller; bounded recovery as differentiator candidate | Representative programs, fault demonstration, explicit exclusions |
| DEC-02: instruction memory | Experiment with writable register storage, initially 64×16; compare smaller/larger and alternative widths | Actual program sizes, fetch latency, integrated area and routed timing |
| DEC-03: clock and rates | Explore 20 MHz core; initially 115,200-baud UART, 1 MHz SPI, 100 kHz I²C, then 400 kHz | Cycle traces, external timing budgets, phase tests, physical timing closure |
| DEC-04: tiles | Keep 6×4 | Exact supported flow and passing build; organizer authorization before any increase |
| DEC-05: host | Tentatively dedicated slow SPI; UART remains a credible reuse option | Board wiring, host timing tests, implementation effort and area |
| DEC-06: extra protocols | Defer until baseline passes; allow one firmware-only addition | No ISA change, independent peer tests, measured capacity and remaining time |
| DEC-07: cuts | Drop breadth and complex capture before verification or submission work | Written cut order and feasibility gates |
| DEC-08: capture | Conditional bounded event recorder; compare 64×32 and 64×40 payload bits | Complete target trace, area, timestamp range, explicit loss behavior |
| DEC-09: weekly review | Review actual hours, blockers, passing revision and next evidence every Sunday | Named owners, realistic capacity, protected January reserve |

## Existing projects show what to borrow and what to prove

An **execution context**, or state machine, is an independently progressing program with its own program counter and working state. More contexts help concurrent protocols but multiply storage, control, arbitration, and verification. An **ISA** is the instruction set: the operations software can ask that engine to perform. The useful comparison is what each design spends to make those operations predictable and usable.

| Reference | Relevant design or workflow | What it teaches us | Evidence limit |
|---|---|---|---|
| [RP2040 PIO datasheet](https://datasheets.raspberrypi.com/rp2040/rp2040-datasheet.pdf) | Each PIO block has four state machines sharing 32 instruction words; 16-bit instructions combine operations with delay/side-set | Compact timed instructions can do substantial work; distinguish shared program capacity from context count | A complete microcontroller has resources our tiny ASIC will not inherit |
| [Kraken mini](https://tinytapeout.com/chips/ttihp26b/tt_um_mini_kraken) and [RTL repository](https://github.com/matztron/tto_mini_kraken_IHP26b) | Describes one PIO-compatible machine, eight instruction words, two GPIO, depth-two TX/RX FIFOs | A small programmable ASIC is a concrete precedent; memory and buffering can be deliberately restricted | Project documentation; this review did not establish working silicon or full required-protocol coverage |
| [AstraPIO](https://github.com/fvannel/AstraPIO) | Describes 16 ten-bit words, four ASIC clocks per instruction, SPI host and a separate timed pulse engine | Multi-cycle execution and specialized timing are legitimate alternatives to single-cycle execution | Explicitly pre-silicon documentation; its performance does not establish ours |
| [mcranny protocol emulator](https://github.com/mcranny/protocol-emulator-asic) | Describes dual engines, 64×24 instruction stores, host control and 32-record passive capture | Direct architectural comparator for buffering, trace and recovery | Author explicitly disclaims FPGA/silicon operation; tests/layout were not independently reproduced here |
| [Five-lane protocol emulator](https://github.com/mrnathanhumphrey-droid/protocol-emulator-asic) | Describes shared deadline scheduling, response bounds and mutation-tested verification | Timing guarantees and evidence can themselves be a compelling part of the design | Author lists remaining gate-level/official-flow work; reported results remain author claims |
| [Bus Pirate follow-along analyzer](https://docs.buspirate.com/docs/logic-analyzer/pulseview-fala/) | Correlates protocol commands with recorded activity | The useful experience is “perform a transaction and explain what happened” | Its hardware resources and observation paths differ from ours |
| [Glasgow introduction](https://glasgow-embedded.org/en/intro.html) | Reconfigurable interfaces and host/gateware separation | Keep transport, protocol logic and host interpretation modular | Its earlier analyzer is explicitly described as removed pending redesign |

Raspberry Pi's official examples make several comparison traps clear. Its UART transmitter uses four instructions and eight execution cycles per bit; code size depends strongly on delay and pin-operation semantics. Its I²C example already implements stretching and unexpected-NACK handling. Its logic-analyzer example combines PIO sampling, a trigger and DMA into RAM. Therefore “PIO cannot handle faults” and “PIO cannot capture” are unsuitable claims. ([UART example](https://github.com/raspberrypi/pico-examples/blob/master/pio/uart_tx/uart_tx.pio), [I²C example](https://github.com/raspberrypi/pico-examples/blob/master/pio/i2c/i2c.pio), [logic-analyzer example](https://github.com/raspberrypi/pico-examples/blob/master/pio/logic_analyser/logic_analyser.c))

Use these sources for mechanisms and test ideas. A README establishes what an author describes; passing our independent model establishes behavior under tested assumptions; routed timing establishes an implementation under specified constraints; board measurements establish another, different level of evidence. None should silently substitute for another.

## Scope and permitted area should anchor the architecture

### DEC-01: choose a demonstrable improvement and explicit exclusions

Three plausible directions are broad protocol coverage, higher throughput, or better fault observation and recovery. Breadth consumes firmware and test time. Throughput needs tighter external timing and risks physical-design iterations. Observation and recovery connect directly to the emulator's purpose: helping someone understand and exercise another device. I recommend the third as the initial hypothesis because it supports a short, understandable demonstration and a precise comparison.

The proposed baseline is one programmable context, UART TX and RX programs, SPI controller modes 0–3, and I²C single-controller reads/writes with ACK/NACK, repeated START, stretching, and a defined timeout policy. Initially, UART TX and RX can be separate operating roles; that does **not** promise simultaneous full duplex. The host must load, validate, run, stop and recover the engine. These are proposed role choices, not a claim that the public rules mandate every listed corner case.

The differentiator demonstration should run a normal I²C transaction, inject a finite stretch or stuck-low SCL, report the cause, and show bounded safe recovery. If capture fits, retain enough timestamped input observations to explain the failure. A controller releasing its output cannot force an externally stuck line high: distinguish **bounded release of our pins** from restoration of a functioning bus.

Exclude extra contexts, SPI/I²C target roles, I²C multi-controller arbitration and 10-bit addressing, USB/Ethernet/CAN, arbitrary replay, continuous lossless capture, elaborate triggers, and full PIO binary compatibility from the first promise. These exclusions reduce different costs: target roles add externally imposed response deadlines; extra contexts add interference cases; large capture adds storage and readout demands.

The acceptance gate is a model-level transaction and fault trace, a program-size estimate, and a plausible integrated storage budget. If the proposed recovery feature does not improve a meaningful measurement against PIO, revise the claim before implementing more hardware. It can still be valuable as a rigorously characterized implementation without being unprecedented.

Defensible reasoning: “We chose a bounded fault workload because it exercises programmability, external timing and recovery in one repeatable demonstration. We excluded concurrency and advanced protocol roles to make those guarantees testable within the available implementation time.”

### DEC-04: keep contest permission separate from tool support

**6×4 remains the planning allocation.** The current CMOS5L support-tools table now lists both 6×4 and 8×4. That is useful technical progress, but it does not override the public competition's present limit. The template metadata comment is stale enough to omit supported sizes, so the comment is also insufficient evidence. ([Process-specific size table](https://raw.githubusercontent.com/TinyTapeout/tt-support-tools/ihp-sg13cmos5l/tech/ihp-sg13cmos5l/tile_sizes.yaml), [template metadata](https://raw.githubusercontent.com/TinyTapeout/ttihp-verilog-template/cmos5l/info.yaml))

Record the exact template, action, support-tools and PDK revisions used for the accepted build. Floorplan dimensions are not usable standard-cell area: routing space, power distribution, placement and timing matter. Accept an allocation only with its matching implementation flow, precheck and physical reports. Consider 8×4 later only with explicit contest authorization and a validated build; development should not depend on it.

The repository currently selects 6×4, but its area ledger has no measured implementation rows and its RTL remains a template example. The existing design guide's numerical proposals should therefore be treated as hypotheses. In particular, the current 20 ns configuration is a **requested 50 MHz constraint**, not proof that a future integrated engine runs at 50 MHz. ([Local metadata](../info.yaml), [area ledger](../docs/area.md), [current RTL](../src/project.v), [flow configuration](../src/config.json))

## Memory, timing and host control must be selected together

### DEC-02: choose memory from real programs and measured implementation

**Depth** is the number of instructions stored; **width** is the bits in each instruction. A 64×16 store contains 1,024 payload bits. A 32×16 store halves that; 128×16 doubles it; 64×24 contains 1,536 bits. These are arithmetic storage counts, not cell-area estimates. Address decoding, read multiplexers, validity tracking, control and routing also consume resources.

| Storage choice | Benefit | Main cost or risk |
|---|---|---|
| Writable flip-flop/register array | Straightforward small-memory simulation and integration | Flops and read multiplexers can become large or slow |
| Hard SRAM macro | Dense storage at supported sizes | Fixed geometry, access latency, ports, power/routing integration and required physical/timing views |
| Latch-based memory | Potential area reduction | Extra mapping, timing and verification work |
| ROM | Useful fixed boot/test sequences | Cannot be the sole post-fabrication-programmable protocol store |
| Host-fed instructions | Less local storage | Host bandwidth and timing can determine execution behavior |

Writing a Verilog array does not create an ASIC SRAM. The target flow must map it to available primitives; otherwise it can become flip-flops and multiplexers. The generic Tiny Tapeout memory page discusses several alternatives, but its IHP SRAM table names SG13G2, so it is not sufficient confirmation of a particular CMOS5L macro. ([Yosys memory documentation](https://yosyshq.readthedocs.io/projects/yosys/en/latest/using_yosys/synthesis/memory.html), [Tiny Tapeout memory guidance](https://tinytapeout.com/specs/memory/))

Start with a **64×16 register-array experiment**, retaining 32×16 and 128×16 comparisons. This is not an instruction encoding decision. If the existing 18-bit proposal or a 24-bit format fits delay, branch and simultaneous pin operations better, compare total program bits and cycles rather than declaring 16 bits inherently superior. A wider instruction can save several narrower instructions. Loading one protocol at a time also needs less storage than keeping all programs resident.

Memory access latency affects visible pin timing. A combinational read might support one-cycle execution if timing closes. A synchronous macro requires a fetch stage or pipeline, with explicit branch and stall behavior. Doubling clock frequency while doubling clocks per useful operation creates no throughput improvement. A macro is worth evaluating only after its exact wrapper, simulation model, timing library, physical views and power integration work. PRISM's documented CMOS5L macro-routing difficulties are a useful warning about the engineering involved, not proof that macros should be rejected. ([PRISM repository](https://github.com/kdp1965/ihp-um-janestreet-prism))

Before freeze, model the baseline programs and record their sizes and cycles. Synthesize candidates with the same core, host and memory semantics; harden the best feasible alternatives under identical constraints. Record mapped area, utilization, routed setup/hold slack and physical checks at an exact source revision. Select the smallest candidate that accommodates real workloads and declared growth room while leaving space for required buffers. Reset control and image validity; do not rely on uninitialized program contents. Execution should remain blocked until a complete valid image is loaded.

Defensible reasoning: “The largest supported program needs N words. This memory meets its fetch contract and the integrated design passes timing with measured area A. The alternative's additional capacity did not justify its measured cost.” N and A remain blank until measured.

### DEC-03: derive protocol rates from the complete pin schedule

Separate the physical core clock, divided execution tick, clocks per instruction, and resulting serial rate. A fast core does not imply a fast protocol when each bit requires many instructions. Prefer one physical clock with execution enables initially. Synchronizers and fault timeouts should keep running when firmware waits or slows down; otherwise a stalled program can also stall the mechanism meant to observe it.

Use **20 MHz as an initial experiment**, not a promised maximum or an automatic replacement for the current 50 MHz constraint. At 20 MHz, one cycle is 50 ns. The commonly quoted Tiny Tapeout 66 MHz limit is derived from a SKY130 pad macro; it is not a verified CMOS5L limit. Final selection requires the relevant pad, board and peer assumptions as well as routed setup/hold closure. ([Tiny Tapeout clock page](https://tinytapeout.com/specs/clock/))

For UART at 115,200 baud, allocating 174 core cycles per bit gives approximately 114,943 baud, or −0.224% error. An eight-tick-per-bit program with an integer divide-by-22 instead takes 176 cycles and produces approximately 113,636 baud, or −1.357%. This arithmetic shows why instruction scheduling and divider choice belong in the same decision. A fractional divider improves average accuracy but can introduce interval jitter. Receiver tolerance must account for both endpoints, start-detection uncertainty and accumulated sampling drift; no universal percentage substitutes for testing the chosen receiver. ([Microchip baud-tolerance guidance](https://onlinedocs.microchip.com/oxy/GUID-AE49E526-B7D4-4303-9402-2DE31CF372AD-en-US-2/GUID-ABC554FB-E5C5-4A66-8C64-695243B76E3B.html))

For SPI, a hypothetical four-core-cycle bit schedule at 20 MHz gives a logical 5 MHz ceiling; eight cycles gives 2.5 MHz. Neither proves off-chip operation. A 1 MHz starting target leaves twenty core cycles per period. Budget output delay, board travel, peer clock-to-data delay, input synchronization, and sampling setup time. Use an actual peer datasheet. Test phase modes, first/last bits, chip-select timing and consecutive transfers. Raspberry Pi's SPI example itself makes implementation-specific timing choices, including synchronizer bypass, which must accompany comparisons. ([Official PIO SPI example](https://github.com/raspberrypi/pico-examples/blob/master/pio/spi/spi.pio))

For I²C, NXP specifies Standard-mode up to 100 kHz and Fast-mode up to 400 kHz. Fast-mode low/high minima are 1.3/0.6 µs: at our assumed 20 MHz those are 26/12 cycles. Their sum is only 38 cycles, so using those minima alone would exceed 400 kHz; a 400 kHz period needs at least 50 cycles before considering real edge behavior. Released SCL must actually be observed high before its high-hold interval begins. Rise time, data setup, START/STOP and bus-free requirements also apply. ([NXP I²C specification](https://www.nxp.com/docs/en/user-guide/UM10204.pdf))

The acceptance gate combines hand-derived timing traces, an independent peer with phase/error sweeps, and routed internal timing. Synchronizers reduce metastability propagation but add latency and cannot capture arbitrarily short pulses. Publish tested minimum pulse widths and external assumptions. Choose the lowest practical clock that meets the agreed rates with margin; increase it for a measured need rather than a headline.

### DEC-05: preserve control when the program is broken

The host is the external computer or microcontroller that programs and controls the chip. Its most important property is being able to stop and inspect an engine stuck in WAIT, stalled on data, or executing bad software.

UART uses two pins and may reuse verified reference logic, but needs baud tolerance, packet boundaries and recovery. Slow sampled SPI uses four signals, lets the host pace transfers, and uses chip-select as a frame boundary. Faster SCK-clocked SPI adds another clock domain and crossing/reset complexity. Choose that complexity only if measured throughput requires it. Tiny Tapeout documents UART bridge mappings and conventional SPI pins, but a custom mapping requires checking the actual board wiring. ([Tiny Tapeout pinouts](https://tinytapeout.com/specs/pinouts/))

My tentative choice is dedicated sampled SPI mode 0: `ui[0]=CS_N`, `ui[1]=SCK`, `ui[2]=MOSI`, `uo[0]=MISO`. This leaves five input-only, seven output-only and all eight bidirectional pins for other functions; clock/reset have dedicated wrapper ports. Output-only MISO cannot tri-state, so this mapping requires a dedicated host connection. A shared SPI bus would need a bidirectional MISO pin and output-enable handling. UART wins instead if already-verified RX/TX and available demo hardware materially reduce work.

Minimum command semantics should cover identity/status, halt/abort, begin-load/write/readback/commit, configuration, run, TX/RX transfer, and optional capture arm/stop/indexed read. New loading invalidates the executable image; commit checks length, compatibility and checksum; RUN rejects invalid images. Define packing, byte order, full/empty behavior and reset at every stage. Indexed reads of stopped capture are easy to retry. Enqueue/dequeue commands need explicit retry semantics because a lost response can otherwise duplicate or lose data. Bus Pirate and SUMP offer useful command-workflow precedents without requiring their entire wire protocols. ([Bus Pirate command reference](https://docs.buspirate.com/docs/command-reference/commands/), [SUMP command protocol](https://docs.buspirate.com/docs/binmode-reference/protocol-sump/))

Sampled SPI still needs a timing contract: synchronizing SCK and MOSI independently does not guarantee their original relationship. Test chip-select setup, SCK high/low durations, input phases and MISO response timing. Begin with a slow experimental rate such as 100 kbit/s; establish the supported limit from tests. A 64-word, 18-bit image packed as three bytes per word needs 1,536 wire bits, or 15.36 ms at that SPI rate before overhead. Program loading alone is unlikely to justify a complicated high-speed interface. Continuous traffic is a separate bandwidth requirement.

## Capture should earn its storage through a specific diagnostic workload

### DEC-08: record a bounded transaction and make missing data visible

Capture competes directly with instruction memory and data queues. Fixed-rate samples are simple but consume space during idle periods. Event records store only changes and suit sparse traffic or stretching. Delta timestamps can save bits but need long-idle extensions. Protocol-decoded bytes save more space but lose raw fault evidence and add specialized hardware. For the proposed diagnostic workload, start with **absolute session timestamps plus an eight-bit input snapshot**.

| Candidate event buffer | Payload bits | Meaning |
|---|---:|---|
| 32 × (24-bit time + 8-bit pins) | 1,024 | Small trace; not enough for every short I²C exchange |
| 64 × (24 + 8) | 2,048 | Main bounded-transaction candidate |
| 64 × (32 + 8) | 2,560 | Longer time range; existing guide proposal |
| 128 × (32 + 8) | 5,120 | Consider only after measured need and available area |

These exclude headers, counters, validity and read/write logic. Even 64×32 is twice the payload of a 64×16 program store. Accepting capture before measuring that competition would be premature.

Depth should follow a known trace. One deliberately specified I²C write—address `0xA0`, ACK, data `0x5A`, ACK, STOP—can produce **50 separate edge records**: 38 SCL edges and 12 SDA edges. This count assumes the controller lowers SCL after START, generates eighteen bit clocks, raises it for STOP, and makes SDA changes separately during low phases. Allowing any once-per-bit SDA changes in that same waveform family gives up to 58 events, making 64 slots meaningful. This is a hand-derived design example, not a bound for arbitrary buses: glitches, extra bytes and repeated STARTs change the requirement. Store the initial snapshot and trigger metadata separately, or count their slots too.

Choose timestamp range from the longest meaningful diagnostic session. At the illustrative 20 MHz core rate, 16 bits wrap after 3.2768 ms, 24 bits after 838.8608 ms, and 32 bits after about 214.75 seconds. At 50 MHz, those ranges shrink to 1.31072 ms, 335.54432 ms and 85.90 seconds. A 24-bit bounded-session counter is attractive if subsecond fault observation is sufficient. Stop with a visible duration-limit status before rollover, or specify a rigorously decodable wrap scheme. A sticky wrap flag cannot reconstruct arbitrarily many wraps.

Record synchronized **actual inputs**, not merely the outputs software intended to drive. The timestamp then represents a synchronized observation, with sampling and synchronizer uncertainty; it is not the exact analog edge time. Define a watch mask and merge changes observed in the same sample into one snapshot. Short pulses can disappear between samples. Passive mode must independently force all protocol output enables off, regardless of firmware.

Start with software arm and a simple selected edge/level trigger, with no circular pretrigger history. An SDA falling-edge trigger alone is not a general I²C START detector; the decoder must also confirm SCL state. Preserve a valid record count. Filling the last slot sets FULL; a subsequent accepted event sets sticky OVERFLOW, stops recording and preserves the prefix. Decoding must mark overflow or duration-limited records incomplete. This policy makes lost evidence explicit without silently overwriting earlier context.

Read out after stopping. Under a deliberately aggressive once-per-bit SDA-change assumption, 400 kHz I²C can approach 1.2 million edge records/s: approximately 38.4 Mbit/s for 32-bit records. A 100 kbit/s host cannot stream that indefinitely. A 64×32 buffer takes at least 20.48 ms to drain at that rate, excluding headers. Finite buffering absorbs bursts; it cannot fix permanently insufficient throughput. Exporting to VCD is a practical way to reuse existing waveform tools. ([sigrok format support](https://sigrok.org/wiki/Input_output_formats))

Accept capture only after integrated area/timing checks and tests of the complete reference trace, simultaneous changes, overflow, duration limit, passive safety, reset and aborted readout. If it cannot retain the evidence needed for the chosen demonstration, reduce the claim to a fault-event log or defer it.

### Compare with PIO using the same task and honest resource accounting

Use the same transaction, external rate, pin sequence and injected faults. Measure program words, execution contexts, host intervention, normal throughput, worst-case pin-release latency, retained diagnostic information and loss reporting. For capture, add timestamp resolution/uncertainty and minimum observable pulse width. Give the PIO baseline its normal CPU, DMA and RAM resources; omitting them while retaining our dedicated recorder would manufacture an advantage. Separately compare engine-level mechanisms. ASIC area comparisons require both designs mapped through the same process and constraints; FPGA LUT or RAM counts are not interchangeable with ASIC area.

The resulting claim should be specific: for example, “This implementation bounds release latency without host intervention under these faults and retains this complete trace within this measured area.” If the benchmark supports only a narrower claim, use that narrower claim.

## Schedule decisions should protect the evidence that makes the design credible

### DEC-06: require an extra protocol to demonstrate reuse

After the baseline protocols and faults pass on unchanged RTL and a routed baseline exists, consider one additional firmware-only example. JTAG could exercise output sequencing, sampling and state transitions; a pulse-coded LED example could provide a visible demonstration. Choose based on available hardware and an independent specification/peer, not a desire to add names. Neither is accepted by this report.

The gate is no ISA change, fit within measured program/data capacity, independent timing and fault tests, and enough remaining hours without consuming submission reserve. SPI/I²C target modes are separate architecture decisions because an external clock imposes response deadlines. Reopen the architecture only for a compelling measured requirement, not to rescue an optional example.

### DEC-07: agree on cuts before they become urgent

Drop USB/Ethernet/CAN and new protocol-specific hardware first, followed by extra contexts and target roles, then replay, complex triggers and deep/continuous capture. Optional dedicated SPI/I²C reference RTL can go while preserving independent peer models. Reduce nonessential UI polish next. If the differentiator fails its November feasibility gate, switch early to a smaller bounded recovery or fault-log demonstration.

Protect independent protocol tests, safe outputs, host recovery, exact-candidate gate-level checks, physical signoff/precheck and reproducible submission artifacts. A broad feature description without trustworthy evidence is a weak trade for a smaller, demonstrated design. The precise order can change with measured costs; the principle is to remove promises before removing the checks that support them.

### DEC-09: make weekly progress about evidence and available hours

Every Sunday, record realistic hours per person, owners, the last passing source revision, next deadline, biggest blocker, current area/timing/test evidence and the feature to drop if the next gate fails. A task becomes complete when its named artifact or result exists. Actual team availability and demo hardware remain unknown, so this report cannot establish that the full proposed schedule is feasible.

| Gate | Required outcome |
|---|---|
| November 3 | Authorized allocation and exact flow identity recorded |
| November 8 | Custom RTL at pins; tests and custom build evidence; workload, exclusions and host choice drafted |
| November 15 | Memory, timing and capture experiments support a feasible architecture |
| November 22 | Model agrees with hand traces; programs fit; ISA/host/timing contracts can freeze |
| December 20 | Baseline protocols and selected differentiator pass; extra-protocol decision closes |
| December 27 | Feature-complete integration and full physical flow pass |
| January 3–10 | Exact-candidate regressions, relevant formal checks, clean build, precheck and reviewer instructions close |
| January 11 | Team submission target; retain confirmation |
| January 12–17 | Reserve for unexpected fixes |

These are project planning gates, not additional contest rules. The local roadmap records organizer-email guidance that was not independently verified against raw correspondence in this review; keep that separate from public rules. Recheck final organizer requirements before submission. ([Local roadmap](../Roadmap.md))

For the first week, turn this research into three concrete artifacts: a capability/exclusion table with a pin sketch; hand-derived normal and faulty transaction traces; and the first custom area/timing record. In parallel with basic RTL progress, sketch programs for the proposed ISA and count words/cycles. By November 15, compare storage candidates and the smallest useful capture configuration. These experiments answer more than another round of speculative architecture debate.

A reusable decision record can stay short:

> **Decision and status:** DEC-XX, proposed/accepted, date and owner. **Workload:** the exact case we must support. **Alternatives:** the realistic choices and their costs. **Reference:** the primary source establishing the mechanism or constraint. **Our evidence:** source revision, test/report, measured result. **Reason:** why that result favors the selected choice. **Limits:** excluded cases and remaining assumptions. **Revisit trigger:** the measurable condition that would change the decision.

The most useful next discussion is DEC-01: agree on the transaction and failure we want the judges to see, then let that workload determine memory, timing, host and capture requirements. This gives every subsequent choice a traceable reason and an experiment that can prove it.
