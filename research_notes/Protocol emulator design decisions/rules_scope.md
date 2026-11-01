# Competition rules, comparable projects and scope decisions

Research checked 1 November 2026. These are research notes and recommendations, not accepted design decisions. No project tasks were marked complete. Primary-source README statements below are author claims; I have not run the competitors' tests or independently certified their layouts.

## What constraints and evidence should guide DEC-04 and the competition strategy?

### Takeaway

Keep 6x4 as the authorized allocation. There is now evidence of 8x4 in the flow's size table, but the public contest rule still says 6x4; technical support and contest permission are different questions. Favor a programmable, demonstrably useful and well-verified entry over an unsupported claim of having the most features.

### Cited Findings

- The public competition requires an open-source general-purpose protocol emulator, reprogrammable after fabrication. It names UART, SPI and I2C as starting protocols; USB low speed and 10 Mbit Ethernet are stretch suggestions. It values novel functionality, architecture and verification, and specifically points to RP2040 PIO and TI PRU as references. The process is IHP CMOS5L; current maximum allocation is 6x4, with 8x4 described as prospective. Deadline: 18 January 2027. The final submission form is not yet linked. No numerical judging weights appear. Early synthesis and full place-and-route/timing checks are encouraged. [Official competition announcement](https://blog.janestreet.com/protocol-emulator-asic-competition/)
- The current CMOS5L template builds through `TinyTapeout/tt-gds-action@ihp-cmos5l` with `pdk: ihp-sg13cmos5l` and separate precheck and gate-level jobs. [Template GDS workflow](https://raw.githubusercontent.com/TinyTapeout/ttihp-verilog-template/cmos5l/.github/workflows/gds.yaml)
- The action defaults to the `ihp-sg13cmos5l` support-tools branch. [GDS action](https://raw.githubusercontent.com/TinyTapeout/tt-gds-action/ihp-cmos5l/action.yml)
- That branch's size table currently includes `6x4: 0 0 1289.28 710.64` and `8x4: 0 0 1724.16 710.64`. Thus 8x4 is present in a configuration table even while public contest authorization has not changed. These are floorplan bounds, not standard-cell usable area. [Process-specific size table](https://raw.githubusercontent.com/TinyTapeout/tt-support-tools/ihp-sg13cmos5l/tech/ihp-sg13cmos5l/tile_sizes.yaml)
- The generator reads the process-specific size table to choose DIE_AREA and constructs a matching DEF path; a size comment alone is not the validator. [Support-tools project generator](https://raw.githubusercontent.com/TinyTapeout/tt-support-tools/ihp-sg13cmos5l/project.py)
- The template's `info.yaml` comment still gives a 167x108 micrometre tile and enumerates sizes only through 8x2, omitting even the organizer-required 6x4. Treat this comment as stale rather than as authority. [Template metadata](https://raw.githubusercontent.com/TinyTapeout/ttihp-verilog-template/cmos5l/info.yaml)
- The generic Tiny Tapeout clock page's approximately 66 MHz limit explicitly derives from a SKY130 pad macro. It is not a characterized CMOS5L pad limit. [Clock specification](https://tinytapeout.com/specs/clock/)
- Local evidence: `info.yaml` selects 6x4; `.github/workflows/gds.yaml` uses the correct CMOS5L flow; `TASKS.md` marks unchanged-template GDS completion. `src/project.v` is still the template sum of two input buses, not an implemented UART/core. `docs/area.md` has no measured rows. Consequently this research cannot claim that the proposed core fits or meets timing. [Local metadata](/D:/protocol-emulator-asic/info.yaml), [current RTL](/D:/protocol-emulator-asic/src/project.v), [area record](/D:/protocol-emulator-asic/docs/area.md)
- Local `Roadmap.md` records an October 9 organizer-email FAQ, including detailed role/rate recommendations, submission artifacts, AI-use disclosure and a judging order. That is a local record of private correspondence, not independently verified public wording. Its strong assertions that novelty is the sole/main prize criterion and formal verification is rare/cheap are interpretations. [Local roadmap](/D:/protocol-emulator-asic/Roadmap.md)

### Inferences

- DEC-04 recommendation: retain 6x4. Save the supported template/support-tools revisions and a fresh passing build as implementation evidence. Consider 8x4 only if the organizer authorizes it and the exact revised flow passes precheck and timing. Do not delay development waiting for it.
- Public rules do not establish a clock target, required pin-level speeds, mandatory controller+target support, or weighted judging formula. State proposed rates and roles as our engineering targets; preserve the local email summary as separately labeled organizer guidance.
- A defensible submission should have four explicit evidence levels: specification intent; passing RTL/model tests; exact-revision routed implementation and timing; board/silicon measurements if available. FPGA success cannot establish ASIC electrical performance.
- The winning strategy is a recommendation under uncertainty: maximize the chance of finishing a credible, useful differentiator with repeatable evidence. There is no defensible numerical win probability or guarantee that one architecture wins.
- Do not use rough cells/tile, a nominal geometric area, or another project's utilization as proof that our design fits. Report mapped area, final utilization, setup/hold, electrical checks, routing and precheck for our exact revision.

### Gaps

- Public 8x4 contest authorization remains unresolved despite the technical table entry. No 8x4 build was performed here; presence in the table does not prove all matching template views work.
- No independent raw organizer email was available. Public page and the repository's email summary must remain distinct evidence classes.
- Actual future contributor hours and hardware availability are unknown. The local roadmap's older three-hours-per-week estimate must be reconfirmed, not silently treated as current capacity.

## Which similar projects provide a useful frame of reference for DEC-01 and DEC-06?

### Takeaway

There are already small PIO implementations and ambitious contest entries with capture, deadline scheduling and formal verification claims. Choose a narrow measurable improvement; claiming that capture or verification alone is unprecedented would be unsupported.

### Cited Findings

| Primary source | What the source says | Evidence status observed | Transferable lesson and limit |
| --- | --- | --- | --- |
| [Kraken mini, Tiny Tapeout IHP26b](https://www.tinytapeout.com/chips/ttihp26b/tt_um_mini_kraken) and [author repository](https://github.com/matztron/tto_mini_kraken_IHP26b) | Two tiles; one PIO-compatible state machine; eight instruction words; two GPIO; depth-two TX/RX FIFOs; pin programming interface; runtime divider | Published Tiny Tapeout project documentation and repository; silicon functioning was not established by this review | Small programmable engines are concrete precedents. Its restricted pins/program capacity do not prove a complete UART/SPI/I2C engine plus our capture/host logic fits in the same area. |
| [nanoPIO, Tiny Tapeout IHP26b](https://www.tinytapeout.com/chips/ttihp26b/tt_um_catalinlazar_nanopio) | Sixteen 13-bit instructions; three-bit delay field; JMP/WAIT/IN/OUT/SET; listed clock 10 MHz | Published project documentation; no independently checked silicon measurements | A compact encoding and per-instruction delay are useful reference points. A small advertised protocol engine does not establish that every standard corner case or target role works. |
| [mcranny protocol emulator](https://github.com/mcranny/protocol-emulator-asic) | Author describes two 25 MHz engines, each 64x24 instruction storage, 16-byte TX and 16-record RX queues, plus 32-record passive triggered capture. It advertises UART, SPI and I2C controller/target examples. README explicitly disclaims FPGA/silicon operation and links a local physical checkpoint after hosted hardening hit six hours. | README and linked evidence inventory inspected; underlying tests and layout were not independently rerun | Direct comparator for capture, SPI host control and recovery/evidence presentation. This already occupies much of the proposed feature space; use identical workloads and accounting, not a vague feature novelty claim. |
| [mrnathanhumphrey-droid protocol emulator](https://github.com/mrnathanhumphrey-droid/protocol-emulator-asic) | Author describes five lanes sharing an earliest-deadline-first engine, analyzed response bounds, and mutation-tested checks. Reports FPGA UART/I2C/1-Wire, local 50 MHz hardening, and outstanding full gate-level regression/official CI harden evidence. | README claims with openly listed remaining gates; no independent reproduction | Useful example of making timing and verification part of the product. Multiple lanes introduce scheduling and interference proof work; copying the feature count would expand our critical path. |
| [smprather protocol emulator](https://github.com/smprather/janestreet-blog-serial-protocol-emulator) | Author describes programmable CPU plus shared serialization/line-coding hardware and a broad protocol set. README explicitly calls results simulation-only, with no silicon measured. It details host status/load/readback and single-step/breakpoint support. | README and repository layout inspected; listed tests not rerun | A host recovery and introspection path matters as much as waveform generation. Broad protocol claims and many passing tests are not equivalent to verified physical compatibility. |

- Search also returned [BitLoom](https://github.com/sheehanmunim/bitloom) describing deadlines and timestamps, but direct repository and raw README retrieval returned 404. Exclude it as an established reference; it is only a search lead, and the accessible capture comparator above suffices.

### Inferences

- DEC-01 proposed baseline: one programmable context; UART TX and RX programs, initially one role at a time unless measured concurrency is affordable; SPI controller modes 0–3; I2C single-controller reads/writes with repeated START, ACK/NACK, clock stretching and defined timeout recovery. Distinguish UART duplex/concurrency from simply having both TX and RX examples. Choose the concrete rates with DEC-03.
- The baseline also requires a usable host path: reset, load, validate/read back, run, stop/abort, status/fault and transfer data. A waveform generator that cannot reliably be programmed and recovered is an incomplete emulator product.
- Recommended differentiator candidate: bounded observation and recovery during an intentionally faulty transaction. Demonstrate a peripheral holding SCL low, a documented timeout, safe pin release, a reported fault, and optional bounded timestamp capture that explains the failure. Compare program size, state-machine resources, recovery latency and retained diagnostic information against an honest PIO software implementation. Do not assume PIO cannot implement timeouts or diagnostics with firmware/resources.
- Capture should be conditional on area and implementation evidence. A useful demo could be a complete short I2C transaction plus one induced fault. If only a few timestamp records fit, call it an event/fault trace rather than a general logic analyzer. The capture specialist must compute actual required events, storage, wrap and overflow policy before accepting DEC-08.
- Scope exclusions to write explicitly: USB/Ethernet/CAN stacks and PHY work; multiple simultaneous engines; SPI/I2C target roles; I2C multi-controller arbitration and 10-bit addressing; unbounded continuous streaming capture; arbitrary replay; complex triggers; compatibility with every RP2040 PIO opcode. These are recommended exclusions, not prohibited features.
- DEC-06: after required protocols and their failure cases pass on unchanged RTL and a routed baseline exists, consider one additional firmware-only example that exercises a distinct primitive. JTAG is a useful candidate for changing output while sampling input and walking a state machine; a pulse-coded LED example is visually clear but less compelling for hardware debugging. Choose based on available peers, independent verification and remaining hours. Do not buy hardware just to manufacture another checkbox.
- An extra protocol is accepted only if it needs no frozen-ISA change, fits measured program/data capacity, has an independent peer/specification, passes timing and faults, and leaves the submission reserve intact. Otherwise defer. Target roles are a separate decision because externally supplied clocks constrain reaction latency.

### Gaps

- No contest entry has been designated a winner, and this is not an exhaustive competitor census. Do not interpret the sample as market share or predicted ranking.
- No competitor test or physical result was independently reproduced. README feature lists are architecture references, not benchmark data.
- The most valuable comparison against PIO still requires us to implement and measure the same workload under stated clocks, buffers and host service assumptions.

## How should DEC-07 and DEC-09 turn the research into executable decisions?

### Takeaway

Decide scope and measurement gates before choosing detailed widths and frequencies. Protect verification, hardening and submission time by cutting optional work at explicit dates, not by promising that it will be quick.

### Cited Findings

- Current `TASKS.md` schedules scope/host decisions by November 8; memory/clock/capture by November 15; ISA freeze by November 22; extra-feature acceptance by December 20; integrated baseline by December 27; candidate checks January 3–10; submission target January 11; January 12–17 reserve. DEC-07 and DEC-09 are due today, November 1. [Task plan](/D:/protocol-emulator-asic/TASKS.md)
- The checked-out implementation remains the template combinational example and the area ledger is empty. An early custom hardening measurement is therefore a prerequisite for detailed capacity claims, not a final paperwork step. [RTL](/D:/protocol-emulator-asic/src/project.v), [area ledger](/D:/protocol-emulator-asic/docs/area.md)

### Inferences

Recommended decision order and dependencies:

1. **DEC-09 + DEC-07 now:** write actual person-hours, ownership, unavailable dates, fallback scope and cut order. Reserve final verification/submission time explicitly.
2. **DEC-04 by November 3:** freeze 6x4 as authorized allocation; record exact flow identity and known template build. Keep authorization questions separate from implementation tasks.
3. **DEC-01 + DEC-05 by November 8:** select workloads, roles, host usability and one differentiator hypothesis. Produce one-page capability/exclusion table and rough pin map. This defines what memory and timing must support.
4. **DEC-02 + DEC-03 + DEC-08 by November 15:** compare memory/clock/capture candidates with actual programs, area estimates and measured synthesis/routing where available. Dependencies are coupled: wider instructions consume storage but may save cycles; capture consumes storage and host bandwidth; synchronizers consume response time.
5. **November 22 freeze:** accept the ISA only after all baseline programs fit and the cycle model reproduces hand-derived traces. If evidence is missing, reduce the promise before freezing an unsupported architecture.
6. **DEC-06 December 20:** permit additional protocols only through the acceptance gate above.

Recommended optional-work cut order (adjust for actual measured costs): first USB/Ethernet/CAN and protocol-specific new hardware; then extra contexts and target roles; then replay/complex triggers/deep continuous capture; then optional dedicated SPI/I2C reference RTL (retain independent peer models); then nonessential UI/presentation polish. If the selected differentiator itself cannot pass its November feasibility gate, switch to a smaller bounded fault/recovery demonstration early. Never protect a novelty claim by cutting basic correctness, host recovery or submission checks.

Weekly Sunday review should take 15–20 minutes and produce a compact record: remaining realistic hours per person; last known passing source revision; next deadline and owner; unresolved decisions; highest technical blocker; latest exact-revision area/setup/hold and test evidence; what gets dropped if the next gate fails. A task is complete only when its named artifact/test exists. Reports should include tool/PDK revisions and distinguish RTL pass from final-netlist pass.

Suggested release gates:

- November 8: custom RTL reaches pins, tests run, custom hardening record exists, selected workload and exclusions written.
- November 22: independent model and hand timing agree, programs fit, memory integration evidence exists, host contract and safe pin behavior defined.
- December 20: three baseline protocols plus chosen differentiator pass independently checked tests; firmware-only stretch decisions close.
- December 27: feature-complete baseline passes integration and full physical flow; no new architectural work enters afterward.
- January 3–10: exact-candidate gate-level tests, relevant formal checks, clean-clone build, precheck, submission artifacts and review close. January 11: submit and retain confirmation. January 12–17: unexpected fixes only.

Example decision rationale format: “We chose [option] for [specific workload]. [Primary reference] establishes the relevant mechanism/constraint. Our [revision and test/report] measured [result]. Compared with [alternative], this meets [timing/area/usability target] at [known tradeoff]. We exclude [cases]. We will revisit only if [measurable trigger].” This separates borrowed engineering precedent from our evidence and our judgment.

### Gaps

- Weekly capacity and ownership need the user's actual availability. No task-count-based schedule can establish feasibility without it.
- The proposed gates are planning recommendations, not published contest requirements. If the current schedule is already impossible at the real available hours, shrink scope immediately rather than shifting the protected final week.
