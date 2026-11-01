# Architecture references and decisions DEC-02 and DEC-03

Research date: 2026-11-01. Recommendations below are proposals, not accepted project decisions or measured ASIC results. Existing `docs/area.md` has only an empty measurement table. Sources are primary documentation and authors' repositories; project pages describe their own designs and are not independent silicon validation.

## Which existing engines provide useful architectural reference points?

### Takeaway

Use RP2040 PIO for instruction and waveform reference, tiny ASIC PIO projects for examples of deliberate simplification, and an actual CMOS5L macro integration project for physical-design lessons. The useful question is what each design pays for programmability, buffering, timing and recovery, rather than whether it has the most features.

### Cited Findings

- RP2040 has two PIO blocks; each block has four state machines sharing **32 instruction words**, not 32 dedicated words per state machine. Its instruction format is 16 bits, with delay and optional side-set sharing a five-bit field. Two-stage GPIO synchronizers add sampling latency. A fractional divider controls execution. These are different resources and must not be conflated. [RP2040 datasheet, chapter 3](https://datasheets.raspberrypi.com/rp2040/rp2040-datasheet.pdf)
- The official UART TX example is four instructions and spends eight execution cycles per serial bit. Delay fields and side-set combine useful work with timing. This is strong evidence that program size is determined by the ISA and firmware, not merely by counting protocol states. [Raspberry Pi UART TX example](https://github.com/raspberrypi/pico-examples/blob/master/pio/uart_tx/uart_tx.pio)
- The official PIO SPI examples use four execution cycles per full-duplex bit and separate CPHA programs. CPOL uses GPIO inversion; the example bypasses the MISO synchronizer. Those board assumptions must accompany any comparison. [Raspberry Pi SPI example](https://github.com/raspberrypi/pico-examples/blob/master/pio/spi/spi.pio)
- The official I2C PIO program already supports clock stretching and an unexpected-NACK halt/interrupt path. It uses output-enable manipulation and host-supplied instruction sequences for START/STOP/repeated START. Therefore statements such as “PIO cannot handle NACK” or “PIO cannot do open drain” are false. [Raspberry Pi I2C example](https://github.com/raspberrypi/pico-examples/blob/master/pio/i2c/i2c.pio)
- **Kraken mini** describes a two-tile implementation with one PIO-compatible state machine, an eight-word instruction store, two GPIO outputs, and depth-two TX/RX FIFOs. It has a pin loader and runtime clock divider. This is a concrete example of scaling down memory, GPIO and buffering while retaining familiar instructions. It is not evidence that all required protocol cases fit eight instructions. [Project datasheet](https://tinytapeout.com/chips/ttihp26b/tt_um_mini_kraken), [source repository](https://github.com/matztron/tto_mini_kraken_IHP26b)
- **AstraPIO** documents 16 ten-bit instructions, an eight-bit accumulator, a four-bit loop counter, two-byte TX/RX FIFOs, one instruction slot per four ASIC clocks, a host SPI interface, and a separate timed pulse engine. Its repository explicitly describes the documentation as pre-silicon. This demonstrates an alternative to a single-cycle, general-purpose instruction engine. [Project datasheet](https://tinytapeout.com/chips/ttihp26b/tt_um_fabien_pio), [source repository](https://github.com/fvannel/AstraPIO)
- **lawrie/fpga_pio** is a readable Verilog recreation of RP2040 PIO with simulation and FPGA demonstrations. Its README explicitly says the implementation and assembler are incomplete. Use it as a source of design questions and test ideas, not a specification or turnkey verified core. FPGA BRAM/resource results cannot establish ASIC area. [Author repository](https://github.com/lawrie/fpga_pio)
- **PRISM** has detailed CMOS5L physical integration notes, SRAM FIFOs and configuration-memory macros. Its current README describes routing barriers caused by macros and a custom 8x4 template fork. This is useful evidence that dense storage still requires real power/routing integration; its custom template is not proof of upstream supported allocation. The linked SRAM walkthrough could not be fetched, so these findings come from the repository README instead. [PRISM repository](https://github.com/kdp1965/ihp-um-janestreet-prism)

### Inferences

- A sensible initial architecture hypothesis is one programmable execution context with compact instructions, shifts, branch/wait, pin direction control and a clear timing contract. Add a second context only for a measured concurrency use case. “One engine” must state whether UART TX and RX are sequential or simultaneous: supporting both directions does not by itself promise full duplex.
- A defensible differentiator is **bounded, autonomous fault handling with safe pin release** or **bounded timestamped capture with precisely documented loss behavior**, measured against a competent PIO program. Do not claim the entire capability is impossible on PIO. Compare instruction footprint, execution contexts, host intervention, timing precision and behavior under fault.
- Suggested fair benchmark: same 100/400 kHz I2C transaction with normal ACK, unexpected NACK, finite stretch, and stuck-low SCL. Report normal throughput, bytes/instructions stored, state machines used, worst-case release latency, and host actions. Run a PIO baseline with explicit recovery logic; compare the complete solution, including CPU/DMA if used. ASIC area claims require both RTL designs mapped through the same library/constraints and are separate from the functional board comparison.
- A capture benchmark should use the same pins, input sequence, rate and record interpretation. Measure timestamp resolution/uncertainty, maximum accepted edge rate, records before overflow, lost-event reporting, and host bandwidth. No claim of uniqueness should rest on “PIO cannot sample pins.”

### Gaps

- None of these sources establishes the local design's area, timing closure, code sizes, or fault bounds. The template's successful GDS is not an implementation measurement for the proposed engine.
- Current instruction encoding, firmware size and simultaneous-role requirements remain undecided. Any “64 words is enough” statement is a hypothesis until the model and firmware exist.

## DEC-02: How should instruction storage type, depth and width be selected?

### Takeaway

Start by comparing a small writable register array against one exact compatible SRAM macro, with actual firmware sizes and memory latency in the comparison. A 64x16 register store is a useful first experiment, not a final answer. Keep 32x16 and 128x16 alternatives; test 24-bit instructions only if they reduce total program and execution cost enough to pay for wider storage.

### Cited Findings

- Yosys distinguishes inferred memories from their final implementation: FF RAM lowers to flip-flops and multiplexers. Memory mapping depends on the available target primitives and required port behavior. Writing a Verilog array or adding a `ram_style` attribute does not manufacture an ASIC SRAM. [Yosys memory handling](https://yosyshq.readthedocs.io/projects/yosys/en/latest/using_yosys/synthesis/memory.html)
- Tiny Tapeout describes register, latch, DFF-RAM and IHP SRAM alternatives. Its SRAM table is explicitly titled **IHP SG13G2**, gives discrete macro sizes, and cautions that integration is nontrivial and the guidance changes. The generic 320-DFFs-per-tile rule and an SRAM bits-per-tile density must not be used as exact CMOS5L capacity or floorplan guarantees. [Tiny Tapeout memory documentation](https://tinytapeout.com/specs/memory/)

### Inferences

Storage alternatives, explained in project terms:

| Option | Benefit | Cost / decision variable | Proposed disposition |
| --- | --- | --- | --- |
| Writable flip-flop array | Straightforward simulation, small-memory integration, flexible read timing | Storage flops plus read multiplexers, write decoding and routing; larger arrays may hurt timing | First baseline experiment |
| Latch memory | Potentially lower storage area | Additional clocking/timing discipline, verification and mapping work | Defer unless measured need and team familiarity justify it |
| Hard SRAM macro | Dense storage at supported fixed geometries | Minimum size, synchronous access/port behavior, wrapper, power grid, LEF/GDS/Liberty/model, placement and precheck | Evaluate exact CMOS5L-compatible artifact before selecting |
| ROM / constant table | Can simplify fixed boot/test logic | Fabricated contents cannot be changed; does not satisfy writable protocol program requirement on its own | Only auxiliary logic, not sole program store |
| External/host-fed instruction stream | Less local storage | Pin bandwidth, latency and jitter, host dependence; may undermine autonomous behavior | Avoid for baseline execution unless separately buffered and specified |

These are design inferences from synthesis and storage mechanisms, not reported measurements.

Raw bit counts (arithmetic, excluding all overhead):

| Candidate | Program bits | Program bytes | PC address bits |
| --- | ---: | ---: | ---: |
| 32 x 16 | 512 | 64 | 5 |
| 64 x 16 | 1,024 | 128 | 6 |
| 128 x 16 | 2,048 | 256 | 7 |
| 64 x 24 | 1,536 | 192 | 6 |

Width is a trade between storage and expressive power. A 24-bit word may hold a longer immediate/delay or richer simultaneous pin action, saving instructions; it also increases every stored word and possibly decode wiring. A deeper memory may require wider branch addresses. Account for all chosen fields before freezing width. Full PIO binary compatibility has a real engineering cost; do not imply a custom 16-bit ISA is compatible merely because its word width matches.

Memory latency is part of the ISA's observable behavior. An asynchronous register-array read might permit fetch/decode/execute in one clock if timing closes. A synchronous macro needs a defined fetch stage: simple two-phase fetch/execute is easier to reason about, while pipelining introduces branch, stall and prefetch rules. Faster clock frequency with twice as many clocks per operation can be slower at the pins.

Recommended bounded experiment before freeze:

1. Assemble/model UART TX/RX, SPI modes 0-3 and I2C with repeated START, NACK and stretching; record largest program and cycles per bit. Compare one-program-at-a-time capacity versus all programs resident.
2. Synthesize 32x16, 64x16 and 128x16 storage **with the same core and read/write semantics**, not only empty memories. Include host loader and proposed buffer costs.
3. Harden the best two feasible candidates under identical process, template, constraints and tool versions. Record source revision, mapped cell area, storage area, utilization, routed setup/hold slack, routing/DRC/LVS/precheck status and worst paths.
4. Only compare an SRAM option after a minimal read/write macro wrapper has passed simulation, timing-model integration and GDS/precheck. A byte-wide macro storing a 16-bit instruction can require two accesses or two banks; explicitly account for this.
5. Freeze the smallest implementation that fits real programs plus justified growth space, meets the timing contract, and preserves space for required buffers and the differentiator. Growth margin should be declared, not presented as a competition rule.

Safe initialization proposal: reset control, outputs and an image-valid flag; block execution until a complete validated image is loaded. Decide how unused addresses and partial loads behave. Resetting every storage bit may increase area or conflict with SRAM mapping; invalidating the image avoids relying on random power-up contents without requiring a resettable data array.

Reusable rationale: “We selected [depth] x [width] [implementation] because the largest supported program occupies [N] words, its fetch contract costs [C] clocks, and the integrated routed implementation uses [area] with [slack]. The alternative saved/cost [measurement] and failed/passed [specific requirement].” Leave the brackets unfilled until measurements exist.

### Gaps

- No measured storage comparison exists in `docs/area.md`.
- The exact permitted CMOS5L macro versions, available views and read timing still need validation in the selected template. The public SG13G2 table cannot settle this.
- No externally sourced numerical density should be used to conclude a particular instruction store is “impossible” or “about one tile” without a compatible macro and actual floorplan.

## DEC-03: How should clock and protocol timing budgets be chosen?

### Takeaway

Pick an initial moderate core-clock experiment, such as **20 MHz**, to make the calculations concrete, then select the lowest practical clock that meets agreed protocol rates with timing margin and closes the physical flow. This is a proposed experiment, not a confirmed achievable frequency. Distinguish core clock, execution tick, instruction latency and serial bit rate.

### Cited Findings

- The frequently cited Tiny Tapeout clock page derives its approximately 66 MHz limit from **sky130_ef_io_gpiov2_pad**. This does not establish an IHP SG13CMOS5L pad ceiling. The local Roadmap's unconditional 66 MHz claim needs correction/qualification. [Tiny Tapeout clock specification](https://tinytapeout.com/specs/clock/)
- UART tolerates only bounded transmitter/receiver baud mismatch; error comes from both ends. Device and receiver behavior matters. Avoid treating a popular percentage rule as a universal protocol guarantee. [Microchip baud-rate tolerance guide](https://onlinedocs.microchip.com/oxy/GUID-AE49E526-B7D4-4303-9402-2DE31CF372AD-en-US-2/GUID-ABC554FB-E5C5-4A66-8C64-695243B76E3B.html)
- NXP UM10204 rev. 7 specifies Standard-mode SCL up to 100 kHz, low/high minima 4.7/4.0 microseconds, and Fast-mode up to 400 kHz, low/high minima 1.3/0.6 microseconds. Rise-time maxima are 1,000/300 ns; data setup minima 250/100 ns. Timing uses actual voltage threshold crossings, not just RTL assignments. The specification describes open-drain operation, clock stretching and further START/STOP/bus-free and filtering requirements. [NXP specification, rev. 7, especially sections 3 and 6, tables 10-11](https://community.nxp.com/pwmxy87654/attachments/pwmxy87654/other/25158/1/UM10204%20Rev.7.pdf)

### Inferences

Define four rates explicitly:

- `f_core`: physical clock delivered to the design.
- `f_tick`: rate of execution enables after any divider.
- `C_instruction`: clocks or ticks used by each instruction, including fetch and branch rules.
- `f_protocol`: resulting baud/SCL/SCK, derived from the **actual instruction trace**.

Prefer a single physical clock with clock-enable pulses for the baseline. Keep input synchronization and fault/capture timebase running on the core clock when execution is slowed or stalled; otherwise the observation or timeout resolution silently changes with firmware speed. Define halt/restart divider phase.

**UART worked example, assumptions rather than measured results.** At 20 MHz a core period is 50 ns. A transmitter allocating one bit every 174 core cycles produces 114,942.53 baud, error -0.2235% relative to 115,200. If instead the program takes eight execution ticks/bit and the tick divider is integer 22, a bit takes 176 core clocks: 113,636.36 baud, error -1.3573%. Therefore divider granularity and firmware cycle count must be chosen together. Fractional division can improve average baud while introducing per-interval jitter; test both rather than equating average accuracy with edge precision.

For a simple 8N1 receiver the stop-bit center is 9.5 bit intervals after the start edge. A useful first-order bound is `start-detection uncertainty + 9.5 * relative bit-period mismatch + other jitter/setup uncertainty < half a bit`. Use times consistently or normalize all terms to bit periods. A design that detects start after a synchronizer must compensate the known latency and bound the residual phase uncertainty. This equation is a planning aid, not proof of a universal UART tolerance. Test every initial phase, baud-error sign, back-to-back frames, false starts, reset and framing errors with an independent transmitter.

**SPI worked example.** If the complete pin schedule needs four core cycles per SCK period, 20 MHz gives a logical 5 MHz ceiling; an eight-cycle schedule gives 2.5 MHz. Neither number proves external timing. At 1 MHz there are 20 core cycles/period and ten per half-cycle, a more forgiving starting experiment. For receive timing require a budget such as `half-period >= clock-output delay + board flight + peer clock-to-data delay + return flight + synchronization/sample latency + setup/uncertainty`. The exact phase alters where data is valid. All modes, chip-select setup/hold, first/last bits and consecutive transfers need testing. A synchronous ASIC timing report alone does not validate the off-chip round trip.

**I2C worked example.** At an assumed 20 MHz, Fast-mode's 1.3 microsecond low minimum is 26 core cycles and 0.6 microsecond high minimum is 12. Those minima sum to only 1.9 microseconds: using exactly them would exceed the 400 kHz ceiling in an ideal bus. A 400 kHz period requires at least 50 core cycles, before checking real rise/fall and observer delay. Plan a conservative total period and measure it at the bus thresholds. When SCL is released, wait for synchronized SCL-high before beginning the high-hold interval; a target can continue holding the line low. Account separately for timeout and safe abort. Do not claim timing compliance from a divider alone.

Asynchronous inputs need synchronizers, an explicit sampling-latency contract, and minimum high/low pulse durations. Two flip-flops reduce metastability propagation but do not guarantee capture of arbitrarily short pulses or eliminate a statistical metastability risk. Avoid describing an exact deterministic worst-case metastability resolution time. If synchronizer bypass is ever supported, require a documented external timing assumption and constrain it; baseline asynchronous pins should not bypass it for a speed headline.

Recommended starting protocol targets for measurement: UART 115,200 baud (then selected common rates), SPI controller 1 MHz modes 0-3, I2C controller 100 kHz then 400 kHz. These are engineering proposals, not claims that the competition requires these exact values. Final clock choice requires routed setup/hold closure plus external pad/board/peer budgets. Capture or target roles may impose a higher minimum clock than controller firmware.

Reusable rationale: “We chose [clock] because [protocol] is the tightest workload at [cycles/bit and rate], with [external timing margin]. At this constraint the routed design passes setup and hold at [corners]. Raising the clock adds [cost] without improving the selected demonstration; lowering it violates [specific bound].”

### Gaps

- CMOS5L pad delay/rate characterization and exact ETR host clock quality were not established by these sources. Report assumptions until organizer/PDK/board evidence is available.
- SPI has no single universal device timing budget: choose an actual peer datasheet for the demonstration and test it.
- The selected UART receiver algorithm, instruction-fetch latency, synchronizer pipeline and I2C filter implementation are not yet defined, so no final maximum protocol rate can be defended.
