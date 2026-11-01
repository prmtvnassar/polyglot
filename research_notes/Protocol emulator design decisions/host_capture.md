# Host interface and bounded capture

Research date: 2026-11-01. Recommendations below are design hypotheses, not accepted DEC decisions or measured silicon results. Local context: `src/config.json` requests 20 ns (50 MHz); `docs/area.md` has no populated measurement rows. `docs/design-guide.tex` proposes a three-input/one-output serial host and 64 x 40-bit capture. These are proposals, not implemented capabilities.

## DEC-05: Which host interface and command set should we choose?

### Takeaway

Tentatively choose a deliberately slow, system-clock-sampled SPI mode-0 host using three input-only pins and one output-only pin. This preserves all eight bidirectional pins for protocols, supplies an explicit frame boundary, and lets the board microcontroller control transfers. UART is a credible lower-effort alternative if the reference UART RX/TX is already verified; neither option has an established area advantage until synthesized. The host must remain able to stop a stuck program independently of the programmable engine.

### Cited Findings

- Tiny Tapeout recommends common pinouts but permits deviations. Its board can bridge a chip UART to USB, with suggested mappings `ui_in[3]/uo_out[4]` or `ui_in[1]/uo_out[0]`. Its conventional SPI Pmod mapping uses four `uio` pins. [Tiny Tapeout pinouts](https://tinytapeout.com/specs/pinouts/)
- Bus Pirate separates interactive terminal access from a binary interface used by software. Its command interface includes identity, configuration, protocol selection and reset, and startup uses high-impedance outputs. This supports a usable host-tool workflow; it does not establish the cost of those features on a tiny ASIC. [Bus Pirate command reference](https://docs.buspirate.com/docs/command-reference/commands/), [binary interfaces](https://docs.buspirate.com/docs/binmode-reference/binmode/)
- SUMP illustrates that a small command protocol can support identification, reset, arm, trigger configuration and capture retrieval. Its legacy format needs repeated reset bytes to recover when framing is unknown. Its pretrigger data are only valid if acquisition ran sufficiently long before the trigger. [SUMP protocol reproduced by Bus Pirate](https://docs.buspirate.com/docs/binmode-reference/protocol-sump/)
- The competing BitLoom project advertises a four-wire SPI host, versioned register documentation and host-visible debug state. Its README specifies a clock-rate bound for its own implementation. This is precedent for SPI, not a timing guarantee for our implementation, and its claims have not been independently reproduced here. [BitLoom repository](https://github.com/sheehanmunim/bitloom)

### Inferences

**Options and variables:**

| Candidate | Benefit | Work/risk to account for | Choose when |
| --- | --- | --- | --- |
| Dedicated UART RX/TX | Two pins; existing reference RTL can be reused; familiar PC serial workflow | Baud divisor/error, RX sampling, byte framing, packet resynchronization, backpressure | Verified RX/TX exists and host throughput comfortably covers workload |
| Slow sampled SPI mode 0 | Four simple signals; host paces each transfer; chip-select provides frame abort boundary | Synchronizer latency, first response-bit setup, sampled data/clock relationship, required high/low times | Board microcontroller is host and preserving independent control matters |
| SCK-clocked SPI with CDC FIFO | Higher potential throughput | A second clock domain, CDC/reset/constraint complexity, FIFO and clock integration | Measured demand proves sampled interface inadequate |
| Parallel host | High bandwidth | Pin consumption and more handshake signals | Serial interface is demonstrably the bottleneck; unlikely baseline |

**Proposed illustrative pin budget, not a final pin assignment:** `ui[0]=HOST_CS_N`, `ui[1]=HOST_SCK`, `ui[2]=HOST_MOSI`, `uo[0]=HOST_MISO`. This leaves 5 input-only, 7 output-only and all 8 bidirectional pins. Clock/reset use dedicated wrapper ports. `uio[0:7]` form the programmable/captured bus. Host MISO on an output-only pin cannot tri-state: use a dedicated connection to the microcontroller, not a shared MISO net. A shared SPI bus would instead need a bidirectional pin and explicit output-enable behavior. Existing UART reference pin labels would change only when this decision is accepted.

Keeping host and protocol pins separate avoids losing HALT/readback precisely when protocol firmware is broken. Keeping host logic in the system clock domain avoids a new clock domain, but does not eliminate metastability requirements: synchronize incoming host signals and derive edge events from synchronized SCK. A design must specify CS setup/hold, MOSI setup/hold, minimum SCK high/low duration, response latency and MISO sampling point. Independently synchronizing clock and data is not sufficient without a timing contract; adjacent asynchronous transitions can be observed on different system cycles. Start bench testing at, for example, 100 kbit/s, then sweep asynchronous phases and pulse widths. Do not copy another project's `f_sys/8` limit without deriving and testing this implementation.

**Minimum semantic operations (not frozen opcodes):**

1. `IDENTIFY/STATUS`: hardware/ISA version, capabilities, halted/running, image validity, fault cause, FIFO state, capture status where supported.
2. `HALT/ABORT`: bounded response regardless of instruction WAIT or FIFO stall, defined output release, host remains operational. HALT semantics must state whether capture keeps running; use separate capture STOP if preserving observation is desired.
3. `BEGIN_LOAD`, sequential program write, `READ_PROGRAM`, `COMMIT`: new load invalidates prior image; commit requires correct word count, compatible version and checksum; only complete legal words reach storage. Reset, interrupted load or bad checksum cannot yield runnable partial code. Sequential loading can reduce tracking state compared with arbitrary writes.
4. `READ/WRITE_CONFIG`: only legal in declared states; reject reserved fields, illegal addresses, incompatible timing settings and attempts to change protected pin modes during execution.
5. `RUN`: requires validated image and valid configuration; defines PC and divider phase.
6. `WRITE_TX/READ_RX`: explicit full/empty responses. Never overwrite unread data or return stale data as valid. State priority for simultaneous host/core access.
7. If capture is selected: `ARM`, `STOP`, `READ_CAPTURE(offset,count)`, `CLEAR` while stopped. Prefer indexed reads from frozen storage so an aborted read is naturally retryable; advancing a destructive read pointer requires a precise commit rule.

Specify byte order, bit order, instruction packing, length, checksum coverage, malformed-frame behavior, and response status before independently implementing host and RTL. For an illustrative 18-bit ISA, 3-byte words make 64 instructions 192 bytes: 1,536 payload wire bits, not 1,152. At 100 kbit/s SPI the write payload alone takes 15.36 ms; complete readback doubles this to 30.72 ms before commands. At 115,200-baud UART 8N1 it takes 16.67 ms one-way because each payload byte occupies 10 bits. These are arithmetic examples, not measured load times. Faster loading is unlikely to be the first reason to choose a more complex interface.

For non-idempotent TX enqueue / RX dequeue, a completed request with a lost response can make blind retry duplicate or lose a byte. Choose either sequence IDs with one remembered result, or an explicitly documented recovery behavior that aborts and restarts the transaction. Image writes to a specified address and indexed frozen capture reads are easier to retry. Do not add an elaborate reliable transport before the actual failure model is agreed, but do test truncated host frames and reset at every byte boundary.

Defensible decision wording: “We selected a dedicated sampled SPI host because the demo board can pace transfers, CS provides a recovery boundary, and using input/output-only pins preserves bidirectional protocol capacity. We accepted its tested rate limit because loading and stopped capture readout meet our latency budget. UART remains the fallback if reusing verified reference RTL reduces schedule risk.”

### Gaps

- No mapped area comparison of host UART versus sampled SPI exists locally.
- Board-specific GPIO accessibility, actual SCK/MISO constraints, reset/reselect behavior and final pin mapping require validation on the selected board revision.
- User/team time availability and current UART RX verification progress may change the lower-effort choice.
- No measured streaming service rate or FIFO stall budget exists. A loading interface adequate for program download may be inadequate for continuous protocol traffic.

## DEC-08: What capture format is useful and small enough?

### Takeaway

If capture survives DEC-01's scope gate, start with a bounded transaction recorder that stores synchronized pin changes, stops visibly on overflow and reads out after stopping. Compare 64 x 32-bit (24-bit session timestamp + 8-bit snapshot) with the existing guide's 64 x 40-bit (32+8) proposal. Choose depth from a concrete event trace, then select time span and area; neither “64 records” nor “32-bit timestamps” is inherently correct.

### Cited Findings

- Raspberry Pi's official logic-analyzer example already captures multiple GPIOs at a fixed rate, waits for a single-pin level trigger, and uses DMA to move samples into a memory buffer. PIO can therefore support triggering and logic capture; “PIO cannot capture” is false. [Official PIO logic-analyzer source](https://github.com/raspberrypi/pico-examples/blob/master/pio/logic_analyser/logic_analyser.c)
- Bus Pirate's follow-along analyzer automatically records activity associated with commands. Its documentation warns that earlier hardware observes outputs behind a buffer and can differ from actual external pin state; the later hardware has direct pin capture. The useful lesson is to document what is measured and correlate commands to external observations. [Bus Pirate follow-along analyzer](https://docs.buspirate.com/docs/logic-analyzer/pulseview-fala/)
- Glasgow exposes applet traffic through FIFO-like gateware/host interfaces. Its introduction describes an analyzer that could compress data and pause applets near overflow, but explicitly says that analyzer was removed pending architectural improvements. It is an architectural reference, not evidence of a currently available finished capture feature. [Glasgow introduction](https://glasgow-embedded.org/en/intro.html)
- NXP defines I2C data/clock, START/STOP and acknowledge behavior. A byte transaction includes a ninth acknowledge clock; a START is SDA falling while SCL is high. These semantics explain why counting bytes alone understates raw capture events. [NXP UM10204, sections 3.1.3–3.1.6](https://www.nxp.com/docs/en/user-guide/UM10204.pdf)
- sigrok supports VCD input/output. Exporting records to VCD is a practical interoperability target; a custom timestamp record stream is not automatically SUMP-compatible. [sigrok formats](https://sigrok.org/wiki/Input_output_formats)

### Inferences

**Define the captured quantity:** Compare the current synchronized bus snapshot with the previous synchronized snapshot, apply a watch mask, and append one `(timestamp, full 8-bit snapshot)` record whenever any watched bit changes. Several changes recognized in the same sample produce one record. Record actual `uio_in` values, not just intended `uio_out`, so an externally stretched SCL or held-low SDA is visible. The timestamp belongs to the synchronized observation, not the exact analog pin transition. Synchronizers, sampling quantization and optional filters add latency/uncertainty. A sample period of 20 ns does not establish 20 ns external edge accuracy.

Keep the preceding snapshot and time in a session header so the first event is interpretable. Store trigger index/time separately instead of consuming an extra event slot. Equal-time changes cannot be ordered within the sampling interval. A pulse entirely between observation samples may disappear; independent bit synchronizers may separate nearly simultaneous changes. Define a minimum input high/low duration and event spacing from the implemented sampler, phase-sweep it in simulation, and qualify hardware limits with pad timing. No fixed safe pulse width is established by this research.

**Format alternatives:**

| Record model | Good use | Cost/limitation |
| --- | --- | --- |
| Fixed-rate raw 8-bit samples | Dense activity; simple capture | Idle consumes storage; 64 samples at 50 MHz last 1.28 microseconds |
| Absolute timestamp + 8-bit snapshot | Sparse transitions, long idle/stretch intervals, easy host decoding | More bits per event; bounded timestamp wrap/session |
| Delta timestamp + snapshot | Often fewer timestamp bits for closely spaced edges | Long-idle extension records, reserved tags, overflow and decode complexity |
| Protocol-decoded bytes | Many transactions in little memory | Loses raw timing/fault evidence and adds protocol-specific hardware |

**Storage arithmetic (payload only):**

| Candidate | Payload bits | Bytes | Relevant tradeoff |
| --- | ---: | ---: | --- |
| 32 records x (24+8) | 1,024 | 128 | Fits selected short traces; may not fit one I2C address+data exchange |
| 64 records x (24+8) | 2,048 | 256 | Candidate bounded-transaction baseline |
| 64 records x (32+8) | 2,560 | 320 | Existing guide proposal, more timestamp range |
| 128 records x (32+8) | 5,120 | 640 | Substantial storage cost before logic/read muxes |

The 64 x 40 payload alone is 2.22 times the 64 x 18 = 1,152-bit proposed instruction store. At 64 x 32 it is still 1.78 times. This is why capture must compete with program memory in the same area experiment. Headers, counters, validity bits, readout muxes and write logic add cost. Flop counts do not substitute for mapped area or routability.

**Concrete event-count examples, hand-derived for explicitly controlled waveforms:**

- SPI mode 0, one MOSI byte `0xAA`, idle MOSI low, watching CS/SCK/MOSI: 2 CS edges + 16 SCK edges + 8 MOSI changes = 26 events if changes are separated in sampled time. This fits 32 event slots. Watching MISO as well can add up to 8 additional distinct changes for a chosen peer that changes once per bit, yielding 34; therefore 32 is not a general full-duplex guarantee. Merge only events actually observed in the same sample.
- I2C one address byte `0xA0`, ACK, one data byte `0x5A`, ACK, then STOP; idle SCL/SDA high. Use a controller that lowers SCL after START, then raises and lowers it once for every one of the 18 bits, then raises it once to prepare STOP. This has 38 SCL edges. Setting SDA only once during each low bit interval gives 10 data/ACK-related SDA changes for this chosen sequence, plus START and STOP = 12 SDA edges. Total: 50 separate event records. A conservative same-waveform-family bound allows 18 data/ACK changes + START/STOP + 38 SCL = 58, so 64 slots leave margin. A separately stored initial snapshot and trigger marker do not consume those event slots. If stored inline, include their slots too.
- These bounds assume no glitches, no extra low-phase SDA activity, and specified START/STOP generation; they are not bounds for arbitrary I2C buses. Third bytes, repeated STARTs, multi-controller activity and noise can exceed the budget. At 400 kHz, 18 clock periods alone occupy 45 microseconds; at 100 kHz, 180 microseconds, plus START/STOP and any stretch intervals. Clock stretching adds elapsed time without necessarily adding event records.

**Timestamp arithmetic at an assumed 50 MHz (20 ns/sample):** 16-bit wrap is 65,536/50e6 = 1.31072 ms; 24-bit wrap = 335.54432 ms; 32-bit wrap = 85.89934592 s. Sixteen bits fit the nominal short transaction but can wrap during a modest stretch or host pause. A 24-bit saturating session counter that starts on the accepted trigger and stops capture with a visible duration-limit status before rollover is a possible simpler bounded-session contract. A 32-bit free-running counter is easier for long captures but costs 512 more payload bits across 64 records. If using modulo timestamps, the true interval must be shorter than a wrap period; a sticky wrap flag does not reconstruct an arbitrary number of missed wraps. Decide the span required by the actual demo first.

**Trigger and overflow proposal:** Start with software arm plus one selected edge/level trigger, no circular pretrigger history. For the I2C demo, arm while bus idle and treat SDA-fall as a candidate; the decoder confirms SCL high. A more selective hardware predicate can require SDA falling with SCL high in both previous/current synchronized snapshots, but still needs a timing contract. Include the trigger event itself and an initial snapshot. A single-pin edge trigger can fire on ordinary data, so do not market it as an unrestricted protocol-aware START detector.

Keep a valid count. Filling the last slot sets FULL; an additional accepted event sets sticky OVERFLOW, stops recording and preserves the prefix. Never invent a total dropped-event count after recording stops. A manual STOP before another event can preserve a complete exactly-full session, but completeness still requires a known transaction terminator and stop interval. The host decoder labels overflow/duration-limit captures incomplete. Circular overwrite keeps the latest context, useful for fault-trigger analysis, but requires write-pointer chronology/pretrigger semantics; defer it until it proves valuable. Passive mode must force all protocol output enables low independently of firmware, and faults/reset must preserve that guarantee. A stopped full recorder must not pause an external bus; pausing the engine is only permissible when the chosen generated protocol permits it.

**Bandwidth check:** Approximate active two-wire I2C event rate under once-per-bit SDA changes is up to 3 x bit clock: at 400 kHz, about 1.2 million records/s, ignoring boundary effects. At 40 bits/record that is 48 Mbit/s; at 32 bits, 38.4 Mbit/s. A 100 kbit/s host cannot stream this. Stopped readout of 64 x 40 bits takes at least 25.6 ms over such SPI; 32-bit records take 20.48 ms. UART 115,200 8N1 takes at least 27.78 ms for 320 bytes. Header/commands add overhead. Burst safety requires `events_accepted(t) - records_drained(t) <= depth`, not only a favorable average. A finite buffer cannot make an indefinitely slower host lossless.

**Recommendation and acceptance experiment:** Implement/synthesize capture candidates in isolation with identical process and clock constraints, measure sequential/combinational area and longest readout/write paths, then harden the integrated baseline. Try 32 x 32, 64 x 32 and 64 x 40. Prefer 64 slots if a complete raw I2C address+data transaction is the demo; prefer 24-bit bounded-session timestamps if sub-335 ms sessions satisfy requirements. Keep 32-bit timestamps if long stretches/session duration genuinely matter and fit. Accept capture only after the 50-event reference trace, simultaneous changes, overflow, timeout, reset, aborted host read and passive drive-safety cases pass. Deferring capture entirely is better than advertising unverified evidence.

Defensible rationale: “We used event records because the diagnostic workload contains sparse edges and long waits. The chosen depth covers our specified transaction; stop-on-overflow preserves an exact prefix and makes missing evidence explicit. We trade continuous capture and pretrigger history for bounded storage and testable behavior.”

### Gaps

- No synthesis or routed area result yet establishes a capture candidate fits alongside the core and host.
- The final supported duration and minimum externally observable pulse width are not chosen/measured.
- Real bus edges can violate the tidy waveform-family event bounds; independent peer traces must determine supported cases.
- Board/ASIC pad readback semantics and external signal integrity must be verified; digital pin capture cannot establish analog rise-time compliance alone.

## Which similar projects should support our reasoning and differentiation?

### Takeaway

Use mature tools as evidence for useful workflows and public RTL projects as architecture references. Do not claim capture or timestamping is unique. A stronger competition proposition is a small, reprogrammable engine whose bounded observation, timeout recovery and bus-release guarantees are demonstrated with reproducible tests and area/timing evidence.

### Cited Findings

- Bus Pirate provides accessible multi-protocol interaction and follow-along capture. [Bus Pirate documentation](https://docs.buspirate.com/docs/command-reference/), [follow-along capture](https://docs.buspirate.com/docs/logic-analyzer/pulseview-fala/)
- Glasgow is a reconfigurable FPGA interface tool with host/app-layer communication abstractions; its former analyzer's removal is an explicit limitation in current documentation. [Glasgow](https://glasgow-embedded.org/en/intro.html)
- Raspberry Pi provides an official PIO+DMA triggered analyzer example. [PIO example](https://github.com/raspberrypi/pico-examples/blob/master/pio/logic_analyser/logic_analyser.c)
- BitLoom advertises deadline scheduling, timestamp capture, SPI control and debug readback in a competing protocol-emulator design. Its README comparisons should not be adopted uncritically. [BitLoom](https://github.com/sheehanmunim/bitloom)
- Tempo advertises a programmable protocol emulator and a verified 6x4 CMOS5L GDS result. That is an author claim to inspect, not a result reproduced during this research. [Tempo](https://github.com/satyaammu93/jane-street-asic-2026)

### Inferences

For a fair PIO comparison, run the same I2C/SPI transaction, at the same specified external rate, through both systems. Include a controlled stretch/stuck-low fault. Report event completeness, timestamp resolution/uncertainty, stop/overflow behavior, bytes transferred to host, recovery latency, firmware length and measured ASIC overhead. Separate (a) engine-level resource/timing properties from (b) full-system PIO + DMA + RP2040 RAM/CPU behavior. Full-system PIO is the relevant capability baseline; omitting DMA/RAM while retaining our dedicated recorder would manufacture an advantage. Conversely, its large MCU memory does not tell us our buffer fits Tiny Tapeout. FPGA LUT/BRAM numbers cannot be translated directly into ASIC cells or micrometres.

Useful borrowing: Bus Pirate's safe startup and command workflow, SUMP's explicit arm/read model, Glasgow's separation of host transport from protocol logic, and PIO's independent sampling/DMA workflow. Avoid importing their USB stacks, large capture buffers, display/terminal features or complete trigger engines into the tiny ASIC baseline. A VCD exporter and a reproducible Python host script provide online ecosystem support at much lower hardware cost than trying to make the silicon implement every external tool's wire protocol.

### Gaps

- No evidence supports a numerical probability of winning or a guarantee judges favor capture over another differentiator.
- Competitor build/verification claims require exact-revision inspection and reproduction before quantitative ranking.
- Scope/novelty decisions should be finalized with the separate competition-rules findings and measured team capacity.
