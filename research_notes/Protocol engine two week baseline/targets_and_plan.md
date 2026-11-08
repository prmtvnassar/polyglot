# Two-week UART and I2C performance and acceptance plan

## What should be demonstrably working by November 21, 2026?

### Takeaway

Use the confirmed 40 total person-hours (20 per person) to target one engine running separately loaded UART TX, UART RX, and I2C-controller programs by November 21. Mandatory evidence is independent simulation, program reload, first CMOS5L synthesis, and a buildable Tang wrapper; physical UART is the primary board milestone, while physical I2C depends on an available fixture within the allocated setup time. Prioritize correct pins and bounded fault release; faster rates, area optimization and completed ASIC hardening are stretch work.

### Cited Findings

- The actual project has a tested dedicated UART transmitter and a revision-C Tang image targeting 50 MHz. Its measurements are 30 LUT4, 22 DFF, 10 carry/ALU, no BRAM/DSP. These are the old fixed-UART demonstration, not measurements of an engine. Physical reception remains pending in the local record. [Area record](../../docs/area.md), [board guide](../../fpga/tang_mega_138k/README.md).
- Current ASIC configuration requests 20 ns, equivalent to 50 MHz, with 60% placement target. No completed custom GDS/setup/hold result is recorded in the area ledger. Configured frequency is a request, not a verified maximum. [Configuration](../../src/config.json), [area record](../../docs/area.md).
- Local files for I2C firmware, I2C peer, I2C tests, UART RX firmware and the dedicated UART test placeholder are zero bytes at inspection. The implemented transmitter tests are elsewhere. Do not describe these placeholder filenames as delivered protocols. [I2C firmware](../../firmware/i2c_master.asm), [peer](../../test/models/i2c_slave.py), [I2C tests](../../test/test_i2c.py), [UART RX](../../firmware/uart_rx.asm), [existing UART tests](../../test/test.py).
- Raspberry Pi's PIO UART RX reference spends eight engine execution cycles per received bit and includes a fuller framing-error/break-handling variant. [Official UART RX program](https://github.com/raspberrypi/pico-examples/blob/master/pio/uart_rx/uart_rx.pio).
- Its PIO I2C reference uses 32 execution cycles per nominal data-bit period, host-streamed commands for START/STOP/repeated START, and GPIO output-enable inversion outside the assembly. Porting assembly alone is insufficient. [Official I2C program](https://github.com/raspberrypi/pico-examples/blob/master/pio/i2c/i2c.pio).
- UART needs an explicit relative clock-error budget because independent endpoint clocks can corrupt reception. Microchip recommends instrument measurement; its note does not establish our implementation's tolerance. [Manufacturer explanation](https://onlinedocs.microchip.com/oxy/GUID-AE49E526-B7D4-4303-9402-2DE31CF372AD-en-US-2/GUID-ABC554FB-E5C5-4A66-8C64-695243B76E3B.html).

### Inferences

The following are proposed engineering targets, not published contest requirements or already measured results:

| Item | November 21 acceptance target |
| --- | --- |
| Hardware identity | One engine context; UART TX, UART RX, I2C are separate loaded programs, not simultaneous full-duplex operation; same core RTL for all programs. Demonstrate reload in simulation and target the same FPGA bitstream for board switching. If hardware transport is unfinished, explicitly report that gap rather than claiming a complete programmable board demo. |
| System clock | Target 50 MHz on Tang. Archive actual place/route timing constraints and results. Use synchronous clock enables for slower engine ticks. |
| UART | 115200 baud nominal, 8N1, least significant bit first. Generated baud error less than 1% versus nominal. TX and RX both demonstrated in separate runs, with stop-bit error reporting and documented overflow behavior. |
| UART throughput | Theoretical ceiling is 11520 payload bytes/s at exact nominal baud. Target at least 11000 payload bytes/s for a 4096-byte pre-fed/continuously serviced stream, excluding initial setup, with host service assumptions stated. Account separately for USB/host stalls. |
| I2C | Single controller, 7-bit ordinary addressing, reads/writes, ACK/NACK, repeated START, final read NACK, STOP. Nominal 100 kHz class, actually 95–100 kHz without target stretching; obey every Standard-mode timing minimum. |
| I2C throughput | A 32-byte simple read or write, address included and no target stretch or host starvation, completes from START to STOP within 3.5 ms. Publish payload bytes/time and complete transaction time separately. At exact 100 kHz the ideal 33-byte/ACK sequence alone consumes 2.97 ms. |
| Stretch/fault behavior | Supported test stretches 10 us, 100 us, 900 us. Default per-blocked-wait timeout 1 ms, defined from synchronized wait-arm condition. On expiry latch a cause and release both engine output enables within two system cycles. Independently accepted STOP/ABORT also releases within two cycles. A 50 MHz clock makes this cleanup bound 40 ns. |
| Timeout accounting | A 50000-system-cycle timer is a simple 1 ms baseline. Specify off-by-one and simultaneous-success/expiry priority. For pin-level tests allow up to five extra system cycles for synchronization, arm and release, i.e. 1.0001 ms from the relevant external event only where that event is explicitly defined. Timer must continue while engine waits or FIFO stalls. |
| Reload | Halt safely, load/read back program and configuration, run, read status, abort and recover. Mandatory simulation sequence includes UART/I2C alternating program loads with no stale state; 100 automated repetitions is a target once the harness works. Physical host transport is time-boxed within the plan; no FPGA-reload claim without actual hardware evidence. |
| Area/timing record | Required: first CMOS5L synthesis with mapped area, source/library identity and configuration, plus core/wrapper FPGA resources where available. Launch a hardening attempt only if integration and the allocated time allow, and report actual outputs or failure. Full ASIC setup/hold closure is not a mandatory day-14 deliverable; retain the 50 MHz and 6x4 goals without claiming they pass. |
| Optimization | Required: preserve a reproducible baseline and rank measured bottlenecks. A controlled area/cycle improvement is optional after correctness; no arbitrary 10%/20% improvement is required within 40 hours. |

Rate arithmetic matters:

- For an eight-tick UART program at 50 MHz, integer tick divider 54 gives 50,000,000/(8×54) = 115740.741 baud, +0.469%: suitable for the proposed less-than-1% generation budget.
- At 921600, divider 7 gives 892857.143 baud, -3.1198%; divider 6 gives 1041666.667, +13.03%. Thus 921600 is not automatically available just because the FPGA clock is fast: it needs a fractional divider or revised instruction schedule. Lower-risk optional rate 230400 uses divisor 27 and the same +0.469%.
- For the reference 32-tick I2C data loop, divider 16 gives 97.65625 kHz. Divider 4 gives 390.625 kHz, making the 400 kHz class arithmetically plausible. But START/STOP/ACK overhead, pin rise/fall, input synchronization, tLOW/tHIGH and data setup must be measured before claiming Fast-mode.
- System cycles, enabled execution ticks, and bus bits are three separate quantities. Report all three. FPGA timing Fmax is a tool estimate and ASIC timing is separate. Neither is a measured maximum physical bus rate.
- The chosen 1 ms timeout deliberately restricts accepted devices/transactions; I2C itself does not require this project-specific timeout. Release of our outputs cannot force high a bus another device is still holding low. A subsequent successful transfer is required only after the external fault is removed and the host explicitly clears/restarts.

### Gaps

- The user confirmed 20 combined hours per week: 40 total person-hours over two weeks, divided equally into 20 hours each. Meetings count once for each attendee. The plan includes eight person-hours of integration/debug reserve and does not assume hidden extra work.
- Actual FPGA revision and physical proof of the existing UART demo are not yet recorded.
- A single shared USB serial connection may be needed for both the host adapter and UART-under-test. Use a documented mode switch or a separate DUT pin/peer; do not silently claim simultaneous independent host and UART links.
- Absolute minimum engine area, fastest achievable baud and final memory depth are not established before the selected candidate is synthesized and its programs are assembled.

## What evidence proves these targets?

### Takeaway

Test logical protocol correctness against an independent peer first, and distinguish simulation, tool timing, physical digital exchange, and analog electrical measurements. Current hardware permits useful validation, but an ordinary Raspberry Pi I2C controller is not automatically an I2C target.

### Cited Findings

- NXP specifies Standard-mode up to 100 kHz and Fast-mode up to 400 kHz. Standard/Fast minimum low times are 4.7/1.3 us; high times 4.0/0.6 us; START hold 4.0/0.6 us; repeated-START setup 4.7/0.6 us; STOP setup 4.0/0.6 us; bus-free time 4.7/1.3 us; data setup 250/100 ns. Maximum rise times are 1000/300 ns. [UM10204 Table 11](https://www.nxp.com/docs/en/user-guide/UM10204.pdf).
- SDA/SCL use pull-ups and open-drain signaling. Stretching holds SCL low. NXP's bus-clear advice distinguishes SDA stuck-low (nine pulses) from SCL stuck-low (device reset/power-cycle may be needed). [UM10204 sections 3.1.1, 3.1.9, 3.1.16](https://www.nxp.com/docs/en/user-guide/UM10204.pdf).
- Raspberry Pi GPIO uses 3.3 V logic; older boards can have 26-pin headers, and model identification matters. Documented GPIO2/3 have fixed pull-ups on the described boards. Check the exact model before relying on a pinout or existing resistors. [Official hardware guide](https://www.raspberrypi.com/documentation/computers/raspberry-pi.html).
- The current local board guide documents onboard USB/UART, one TX pin only, and a no-package PowerShell hardware checker for repeated 0x55. It does not already contain an engine loader or arbitrary UART RX checker. [Board guide](../../fpga/tang_mega_138k/README.md), [checker](../../tools/check_uart.ps1).
- Existing project transmitter tests cover all 256 bytes across several integer divisors. The cocotb peer uses independent receiver periods of nominal ×0.98/1/1.02 with two phases. This is evidence for the fixed transmitter only. [Exhaustive test](../../test/uart_tx_tb.sv), [peer test](../../test/test.py).

### Inferences

Proposed finite, reproducible acceptance suite. Correct normal/fault behavior and independent checking are mandatory; the exact repetition counts below are automated-run targets, not reasons to overrun the 40-hour human budget. Prioritize directed cases before broad sweeps. Fixture and testbench implementation time is included in the work allocation.

1. UART simulation: all 256 bytes × five peer-baud offsets (-2%, -1%, 0, +1%, +2%) × eight initial phases across one engine tick = 10240 frames per direction. Define offset relative to the engine's actual configured bit rate, not ambiguously as both endpoints independently ±2%. Add sub-system-clock asynchronous phase offset so stimuli do not all align to core edges. Require zero payload/framing failures on valid traffic.
2. UART error cases: low stop bit, prolonged break, short false-start pulses, reset during start/data/stop, RX buffer full and TX starvation. Correct flag/drop/halt behavior must match the documented contract. Then valid traffic must resume after the specified recovery.
3. UART hardware: 65536 known pseudorandom bytes in each role in separate runs, zero mismatches; record seed, received count, dropped bytes, elapsed time and bitstream hash. USB timestamps alone do not prove bit-edge accuracy or maximum baud; use an analyzer/oscilloscope if available, otherwise state this measurement gap.
4. I2C deterministic tests: addresses 0x08, 0x50 and 0x77; lengths 1, 2, 16 and 32; both read and write; payloads collectively cover all 256 byte values. At least one combined register-write/repeated-START/read case at each length. Independently assert timing at resolved bus pins, not just internal output intent.
5. I2C fault cases: NACK address; NACK each data position; stretches at data, ACK and STOP/repeated-START transitions; stretches of 10/100/900 us; stuck-low past 1 ms; reset/abort during each phase; FIFO starvation while SCL high/low. Assert never drive high, release on fault, latched cause, and successful restart after peer releases bus. Do not promise that detection of SDA stuck-low mid-data is always possible without extra policy.
6. I2C randomized tests: 1000 seeded transactions, lengths 1–32, read/write mix, controlled ACK/NACK/stretch injections with the seed and expected disposition recorded. Retain compact directed waveforms plus any failures; avoid saving every long-run cycle.
7. Conditional I2C board target: 1024 known-data successful transactions and one deliberately induced finite stretch plus timeout/restart demonstration, only if a fixture can be established within the allocated setup time. Prefer an existing compatible target. An independently implemented FPGA target in a test-only wrapper on separate GPIO with physical SDA/SCL loopback and appropriate pull-ups is a valid labelled fallback, but writing it is additional work and must fit that allocation. If neither is available, deliver independent resolved-bus simulation and explicitly leave physical I2C validation open.
8. Standard Raspberry Pi Linux I2C use is controller-side. It should not be assumed to answer the FPGA controller's requests as a target; enabling a target role is a separate driver/hardware project. Pi can serve as host/loader, UART peer, or test controller for the test-only FPGA target. User-space GPIO bit banging under Linux is not an adequate precise 100 kHz target reference by assumption.
9. Physical I2C needs jumper connections and pull-ups to the selected GPIO bank's compatible supply; existing peripheral pull-ups may suffice. Choose resistance using actual capacitance/rise time and sink capability rather than blindly adding a fixed resistor. Identify the bank voltage and exact header mapping first. No new board is inherently required to begin simulation and loopback development today.
10. Shared-clock FPGA loopback does not validate independent oscillator error; asynchronous simulation covers that logically. Digital captures do not establish analog rise-time or voltage thresholds.

Record per benchmark: source SHA, upstream SHA, program/config image hashes, FPGA build/tool/seed, PDK/library/corner identity, clock and tick divider, instruction count, program words, storage bits, cycles/bit, measured bit rate, throughput, timing extrema, fault latency and host-service assumptions.

### Gaps

- No existing external I2C target, logic analyzer, oscilloscope, pull-up resistors or jumper inventory was established. Do not claim physical I2C validation until the actual fixture exists.
- Normal Raspberry Pi controller operation versus target support requires exact model/software confirmation before a target-mode setup can be prescribed.
- Four-state wired-bus simulation and pull-up RC approximations do not replace pin electrical validation. Do not call all UM10204 electrical requirements signed off from behavioral tests.

## How should two people execute this without losing the original timeline?

### Takeaway

Allocate exactly 20 hours each, including meetings and four hours of integration/debug reserve per person. Finish baseline correctness first; defer optional speed/area work and full hardening if either protocol is still failing on November 17.

### Cited Findings

- Existing schedule has scope/host decisions November 8; memory/clock/ISA draft November 15; model and ISA freeze November 22. Full firmware/core tasks currently extend into December. A November 21 two-protocol prototype accelerates a subset, not every final product requirement. [Task plan](../../TASKS.md).
- The public contest asks for an open-source reprogrammable protocol emulator, values novelty in functionality/design/verification, and specifies the CMOS5L template and 6x4 allocation. It does not supply the above numerical UART/I2C targets. [Official announcement](https://blog.janestreet.com/protocol-emulator-asic-competition/).
- No explicit general permission/prohibition on copying an entire competing engine, or special attribution rule for reused core RTL, was located on the public announcement inspected. Preserve upstream license/copyright obligations and document reuse; do not invent organizer approval requirements. [Official announcement](https://blog.janestreet.com/protocol-emulator-asic-competition/).

### Inferences

Confirmed capacity: 20 combined hours/week x two weeks = 40 person-hours. The allocation below is exactly 20 hours each; it contains eight total person-hours of reserve. One meeting with both people for 30 minutes consumes one person-hour, not 30 minutes.

| Work package | Nassar | Rohan | Calendar target and evidence |
| --- | --- | --- | --- |
| Two shared scope/review meetings (30 min each) | 1 h | 1 h | Nov 7 and Nov 15; scope, exclusions, interface, next blocker recorded. Total attendance cost 2 person-hours. |
| Baseline reproduction and instruction feasibility | 1 h | 1 h | Nov 7–9; Nassar reproduces known program, Rohan checks pin-direction/WAIT/shift requirements. Two-person-hour stop-loss gate before investing further. |
| Tang wrapper, existing transport adaptation, loader/readback and pin-toggle | 4 h | 0 h | Nov 9–12; time-box host transport. Simulation loader required; preserve clear hardware gap if physical transport needs more work. |
| UART TX/RX programs and independent checks | 3 h | 3 h | Nov 10–13; Nassar TX and board path, Rohan RX/framing and mismatch/phase checks. |
| I2C program, independent peer and directed normal/fault tests | 1 h | 6 h | Nov 11–16; Nassar interface integration, Rohan read/write/repeated-START/ACK/stretch test path. Adapt a suitable independent peer rather than a full unrelated framework. |
| Safety/watchdog, minimal board fixture, and first CMOS5L synthesis | 3 h | 2 h | Nov 14–18; Nassar watchdog/synthesis, Rohan fault tests and bounded fixture setup. Physical I2C conditional on fixture readiness within this budget. |
| Results, reproducible commands, cross-review | 3 h | 3 h | Nov 19–21; simulation results, actual board status, first mapped-area record, no unsupported claims. |
| Explicit integration/debug reserve | 4 h | 4 h | Unassigned until real defects emerge; not pre-spent on stretch features. |
| Total | 20 h | 20 h | 40 person-hours including 8 reserve and all meetings. |

Use an explicit two-person-hour stop-loss gate at the start: if the candidate cannot reproduce a known program or inspection reveals broad required opcode/pin-direction repairs, stop and choose a working reference or reduce the promised milestone. Do not spend several evenings repairing a supposedly reusable template. By Nov 15, memory capacity must be shown with assembled programs. By Nov 17, cut faster rates, capture, extra contexts, optimization and completed hardening if baseline is behind. Preserve normal/fault tests and honest reporting.

Today, within the first two-person-hour gate: pin the source/license, reproduce one known simulation, and confirm the exact pin-direction/WAIT/shift/branch features needed for UART and I2C. Toggle/loader integration and first synthesis follow in their allocated work packages. Keep the dedicated UART reference for comparison. Separate the temporary FPGA host adapter from portable engine RTL; changing programs in a testbench alone does not prove that physical host loading works.

SPI and the two later extra protocols remain later gates. This sprint should preserve general pin/shift/wait instructions so later protocols can be added as firmware; it should not grow fixed UART/I2C blocks inside the engine and call that programmability.

### Gaps

- These allocations depend on a reusable engine whose main functionality actually passes. Significant inherited defects can consume the 40-hour budget, hence the two-person-hour stop-loss gate and eight-hour reserve. Normal/fault simulation plus first synthesis are the protected deliverables; physical I2C and completed hardening remain conditional.
- Instruction set freeze on Nov 22 should remain conditional on representative SPI feasibility and area/cycle evidence, even though this sprint implements only UART and I2C.
- A two-protocol FPGA demonstration is a milestone, not a complete ASIC competition submission or proof of novel functionality.

