# Engine day one: tasks and reasoning

Date: **November 7, 2026**. Budget: **Nassar 120 minutes + Rohan 120 minutes =
four person-hours**. With parallel work this is a two-hour session, including
25 minutes together. It consumes the import allocation in the
[40-hour sprint](../reports/Protocol%20engine%20two%20week%20baseline.md).

**Today's objective:** establish whether the pinned Cramium PIO can be loaded,
controlled, simulated and synthesized with our tools. UART and I2C depend on
these primitives; implementing their complete protocols is the next stage.

The day-one agents have now run the source, simulation and FPGA synthesis
checks. See the [results](engine-day-one-results.md) and the current checkboxes
in [TASKS.md](../TASKS.md). The original interface-only synthesis gate failed;
an experimental internal startup adjustment mapped successfully but is not an
interface-only change. No physical engine board test or complete UART/I2C program
has been established.

## Understand the choice before starting

### A programmable sequencer made from familiar logic

Our [existing UART transmitter](../src/uart_tx.v) uses registers, a timer and
gates to produce one particular sequence. A programmable engine makes the
sequence changeable by storing instructions in memory.

| Familiar concept | Engine hardware | What it remembers or decides |
| --- | --- | --- |
| Array of steps | Instruction memory | The operations the host loaded |
| Index into that array | Program counter | Which instruction to execute |
| Choose an action from a binary number | Decoder and multiplexers | Which registers/pins to update |
| Variables that survive the next step | Flip-flops and shift registers | Data, counters and input bits |
| Repeat a loop | Branch logic | Next instruction address |
| Wait a known duration | Timer / execution enable | When the next action may happen |
| Connect or disconnect a driver | Pin output enable | Whether we drive the external wire |

The circuit advances with the clock. An instruction's delay holds an action
for a specified number of execution ticks. A WAIT instruction holds progress
until an input condition is observed. The host has a separate register-control
path, so it can still control the block while the program waits.

UART becomes a sequence such as `start low -> shift a bit -> hold -> repeat ->
stop high`. I2C becomes `drive low -> release -> observe the actual line ->
sample -> branch`. They reuse the same hardware but require different programs.
Changing those programs is the feature we must demonstrate on an unchanged
FPGA bitstream.

### Why Cramium is our first experiment

We selected its corrected PIO because the inspected source brings together
input synchronizers, pin direction, WAIT, FIFOs, instruction injection and
matching registered-fetch logic. The upstream author also describes instruction
cross-validation against RP2040 hardware; we have not reproduced it, and the
inspected entry point does not run UART/I2C tests. See the
[audit and exact source manifest](../research_notes/Protocol%20engine%20two%20week%20baseline/cramium_validation.md).

The alternatives have concrete starting costs: original FPGA PIO has driver and
functional issues; mini-Kraken's delivered I2C example streams push-pull levels
and its tiny configuration restricts instruction reuse; AstraPIO needs its
process-specific memory adapted and lacks the protocol examples we need. Those
findings are recorded in the [comparison](../reports/Protocol%20engine%20two%20week%20baseline.md).

This is a choice about spending our limited development hours well. It is not
evidence that Cramium is the smallest or fastest possible ASIC.

We preserve four machines initially because editing the register map, output
arbitration and instruction pipeline at the same time as porting would introduce
more behavior to debug. Only SM0 runs. **Disabled hardware still costs area.**
After protocols pass, we can remove unused machines and measure the saving.

We preserve registered instruction fetch because the program counter and
execution logic depend on that timing. Replacing it with a different memory
read style can change which instruction is executed after a branch or stall.

The host interface is a separate control panel. APB is the internal register
interface; our simulation can operate it directly. The eventual Pi SPI bridge
will translate external commands to those same register operations. Building
that bridge is a later sprint task, so it cannot obscure today's core test.

## Session timetable

Times are elapsed minutes from whenever you start; they are not clock times.

| Time | Nassar | Rohan |
| --- | --- | --- |
| 00-10 | DAY-01: joint setup | DAY-01: joint setup |
| 10-30 | DAY-02: source/tool identity | DAY-03: APB test driver, until minute 35 |
| 30-60 | DAY-04: elaboration/frontend | DAY-05: toggle test, minute 35-65 |
| 60-105 | DAY-06: synthesis/integration | DAY-07: OE/WAIT/control/reset, minute 65-105 |
| 105-120 | DAY-08: joint evidence review | DAY-08: joint evidence review |

Nassar: `10 + 20 + 30 + 45 + 15 = 120 minutes`.
Rohan: `10 + 25 + 30 + 40 + 15 = 120 minutes`.
If a prerequisite fails, report the blocker; the allocated time is a cap, not an
instruction to claim dependent work passed.

## DAY-01: agree the test boundary

**Owners:** both. **Budget:** 10 minutes each.

1. Use upstream commit `8a08e7e14c064331d7bffa5dfe61d1072ab606fe`.
2. Use the wire-facing `pio_ahb` wrapper in `deps/pio/pio_apb.sv`. Its name is
   misleading: its external control signals are APB, not AHB.
3. Use one 50 MHz simulation clock: `clk = pclk`, period 20 ns. Retain the
   internal input synchronizers, leave their bypass disabled, and enable only
   SM0. Hold test/manufacturing inputs inactive and initialize bus controls.
4. Use **virtual GPIO numbers** for smoke tests. Do not infer physical Dock
   header positions from those numbers. Board pin assignments require the
   existing [board guide](../fpga/tang_mega_138k/README.md) and exact schematic.
5. Agree the same source manifest and register constants on both machines.
   Keep production source changes on task branches/worktrees; do not replace
   the known-good UART demo merely to test an import.
6. Save evidence under a proposed `test/output/pio_day_one/` directory. Save
   reusable test code separately, for example a new `test/pio_smoke_tb.sv`.

**Done when:** both can state the source pin, top module, clock, test interface,
output location and four-hour stop condition.

## DAY-02: make the source reproducible

**Owner:** Nassar. **Budget:** 20 minutes.

1. Check the audited checkout's HEAD and record it. From the project root:

   ```powershell
   git -C "research_notes/Protocol engine two week baseline/cram_soc" rev-parse HEAD
   ```

2. Record the 14 compilation units and two include dependencies from the
   [validation manifest](../research_notes/Protocol%20engine%20two%20week%20baseline/cramium_validation.md).
   If copying them to an isolated import, preserve directory relationships,
   file-level notices and the relevant upstream license files. Record changes.
3. Record simulator and synthesis-tool versions and their availability on both
   machines. If either person cannot reproduce the environment, record which
   person can run which job and how the other will supply their test changes.
4. Identify the physical FPGA's B/C silicon revision if accessible. Unknown is
   a valid recorded blocker; do not select a C-only bitstream from the board
   name or speed suffix.

**Done when:** a short manifest gives the exact upstream revision, sources,
includes, tools and known device revision. A copied folder alone is insufficient.

**Why:** otherwise a later performance difference could come from different
source or tools rather than our optimization.

## DAY-03: build a small APB test driver

**Owner:** Rohan. **Budget:** 25 minutes.

1. Instantiate the agreed core in a standalone testbench. Assert reset for
   several clocks, release on a safe testbench edge, and allow synchronization
   to settle. Initially disable all machines.
2. Write APB read/write helpers. Set up address/data with `PSEL=1, PENABLE=0`,
   then enter the access phase with `PENABLE=1`. Keep signals stable until a
   clock samples `PREADY=1`. Check `PSLVERR`, then finish the transfer. Give
   each helper a finite timeout, for example 20 bus clocks.
3. Drive inputs away from their sampling edge and sample after outputs settle.
   A simulator scheduling race must not become a fake hardware failure.
4. Read configuration identity; write/read ordinary configuration; write/read
   two instruction words with machines disabled. Restore intended test values.
   Derive addresses from the pinned source, not an assumed RP2040 base address.

Useful **byte offsets at this wrapper's register boundary**, checked in the
pinned `rp_pio.sv`:

| Offset | Register | Today's use |
| --- | --- | --- |
| `0x00` | Control | Enable SM0 / disable machines |
| `0x38` | Synchronizer bypass | Keep zero |
| `0x3C`, `0x40` | Output / OE debug | Observe core driver state |
| `0x44` | Configuration identity | Expect `0x00200404` from this source |
| `0x48 + 4*n` | Instruction word n | Load/read back words 0 and 1 |
| `0xC8` | SM0 divider | Divider-one initial smoke configuration |
| `0xCC` | SM0 execution control | Program wrap range |
| `0xD4` | SM0 program counter | Observe execution / waiting |
| `0xD8` | SM0 instruction | Forced instruction and restart jump |
| `0xDC` | SM0 pin configuration | Select SET pin and count |

**Done when:** assertions verify identity and masked readback, and malformed or
unanswered transfers fail the test instead of hanging forever. Save the log.

**Why:** programming a protocol is impossible if we cannot reliably load and
configure the engine. This tests the control panel independently of pin timing.

## DAY-04: reproduce elaboration and test the frontend

**Owner:** Nassar. **Budget:** 30 minutes.

1. From PowerShell at the project root, reproduce the existing check:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "research_notes/Protocol engine two week baseline/check_cramium_lint.ps1"
   ```

   It requires the adjacent pinned checkout and WSL Ubuntu's Verilator. Copy
   its resulting log into today's evidence directory and record the exit code.
2. Separate missing-file/parser failures from warnings. The saved command
   suppresses width/timescale warnings and permits nonfatal warnings; exit 0
   does not mean warning-free hardware. Inspect the documented `UNOPTFLAT`
   output-shift dependency for simulation convergence and synthesis behavior.
3. Try the intended synthesis frontend using this exact manifest, with
   SystemVerilog support and required defines/includes. Record whether it
   accepts interfaces and the SFR wrappers. Our existing UART build script uses
   a Verilog reader; it cannot be assumed to accept this SystemVerilog import.

**60-minute joint checkpoint:** reproducible elaboration and a concrete frontend
result or blocker must exist. Tell Rohan immediately if a source adaptation
would change the agreed test interface.

**Done when:** logs show commands, versions, source revision and exit codes.
Label parser acceptance accurately; it is not synthesis completion.

## DAY-05: load and execute the smallest useful program

**Owner:** Rohan. **Budget:** 30 minutes.

Use a push-pull virtual test pin, with one SET pin and no side-set:

```text
.wrap_target
    set pins, 1 [3]
    set pins, 0 [3]
.wrap
```

1. Disable SM0, configure its SET mapping to virtual pin 0, and configure wrap
   bottom 0/top 1. Load and read back the two instructions. With side-set
   disabled the words are `0xE301` and `0xE300`; annotate how opcode, delay,
   destination and immediate produce them. This is a tiny known encoding
   check, not a replacement for the assembler.
2. Set pin 0 to output through a forced PINDIRS instruction, establish PC 0,
   and enable only SM0. Use divider one for this smoke test.
3. Verify at least 16 steady-state periods. Each instruction should act once
   and then consume its three delay ticks: four enabled ticks per level, eight
   per period. Confirm this from the actual registered-fetch trace and allow
   startup pipeline latency; do not hide an extra steady-state cycle by changing
   the expected result to whatever the implementation produces.
4. Log PC, enable/tick, delay, instruction, output and OE. Disable SM0 and check
   that program execution stops. Reload different delays while disabled and
   verify the interval changes without changing hardware.

**Done when:** expected and observed tick intervals match, wrap works, and a
saved trace covers startup, repeated execution, disable and program reload.

**Why:** UART needs a pin level held for exactly one bit period. This tiny test
isolates the engine's timing machinery before data/FIFOs complicate the trace.

## DAY-06: prove the synthesis boundary

**Owner:** Nassar. **Budget:** 45 minutes.

1. Synthesize the same extraction and minimal clock/reset/control adapter for
   the intended Tang device. Tie the PIO and APB clocks to the same real clock;
   use a 20 ns target. Handle external reset release explicitly.
2. Preserve the four machines and their fetch logic. Expose meaningful dynamic
   control/input paths and observed outputs so optimization does not delete
   the entire engine. Check the inferred hardware/resource report.
3. Save the source list, exact top/defines/constraints, command or project
   configuration, exit status, warning summary and synthesis report. A device
   package/revision choice must be recorded. Physical programming is not needed
   for this synthesis-only gate.
4. If interfaces block the frontend, spend at most 15 minutes of this allocation
   on one interface-only translation/flattening attempt. Preserve register
   addresses and sequential behavior. Do not simultaneously rewrite the ISA,
   instruction memory or state machines. A missing supported frontend is a
   valid gate failure, not a successful synthesis result.

**Done when:** synthesis finishes with no unresolved modules or unexplained
multiple-driver/latch/loop failures, and logs show real engine hardware remains.
This establishes synthesis viability, not 50 MHz timing closure or ASIC fit.

**Why:** a simulator accepting code does not prove that our FPGA tools can turn
it into hardware. Find that out before spending days on protocol programs.

## DAY-07: prove the foundations I2C cannot do without

**Owner:** Rohan. **Budget:** 40 minutes.

1. **Drive low versus release.** Hold a virtual bus output value at zero; vary
   only its output enable. Model a pull-up and a separate peer that can also
   pull the line low. Check all four cases:

   | Our low driver | Peer low driver | Expected resolved bus |
   | --- | --- | --- |
   | Off | Off | High from pull-up |
   | On | Off | Low |
   | Off | On | Low |
   | On | On | Low |

   Observe the resolved bus through `gpio_in`; do not substitute our output
   value for the actual line. Assert that our driver never actively drives high
   in this open-drain test. This is an ideal digital model, not an analog
   rise-time measurement.
2. **WAIT.** Load a program that waits for virtual SCL to become high and then
   sets a separate completion marker. Hold the peer's SCL driver low for 20
   system clocks. Verify no completion. Release it and verify progress within
   a bounded interval, for example 16 clocks with divider one, including input
   synchronization/fetch latency. Explain the observed latency from the trace.
3. **Control during a stall.** While WAIT is blocked, read status and disable
   SM0 through APB. Verify bus operations still complete. **Disabling execution
   does not necessarily release outputs**: inspect OE explicitly. Test a forced
   PINDIRS release while disabled, or use reset as the documented fallback;
   record exactly what worked and how many clocks it took.
4. **Reset.** Reset during WAIT and while driving low. Verify outputs release
   after the documented reset propagation/clock behavior, machines are disabled,
   and reloading the smoke program permits a repeatable restart. Check relevant
   outputs for unknown values after reset settles.

**Done when:** all named cases have assertions and expected/actual traces, or
specific failures are saved. Do not call this a complete I2C implementation.
The one-millisecond watchdog and two-clock safe-abort override are future
implementation targets; today's native disable/reset experiment does not
establish those guarantees.

**Why:** in I2C, our circuit cannot force a released wire high while another
device holds it low. A stretching target must be observed, not ignored. UART's
timed output alone cannot test this essential distinction.

## DAY-08: make an evidence-based adoption decision

**Owners:** both. **Budget:** 15 minutes each.

Each person reviews the other's evidence. Record a short receipt with:

| Item | Record |
| --- | --- |
| Upstream and local source revision | Exact hashes / modifications |
| Tools and target | Versions, package/revision, top and clock |
| Elaboration | PASS / FAIL / NOT RUN; log path |
| Synthesis | PASS / FAIL / NOT RUN; report or first error |
| APB identity/config/program readback | PASS / FAIL / NOT RUN; assertion log |
| Toggle/wrap/delay/reload | PASS / FAIL / NOT RUN; expected/actual ticks |
| Open-drain resolved bus | PASS / FAIL / NOT RUN; trace |
| WAIT / host control / reset | PASS / FAIL / NOT RUN; behavior and latency |
| Highest blocker | One concrete failure and next bounded action |
| Next session owner | Named deliverable and time allocation |

**Adopt for the next sprint tasks only if** synthesis is viable and the named
functional smoke tests pass without unexplained behavior. Otherwise record the
failed gate and revisit the remaining scope/tool path. Time spent and lint exit
0 do not establish adoption.

With a passing gate, the next work is host loading, framed UART TX/RX at 115200,
and an independent I2C peer plus 100 kHz controller program. Preserve one
unchanged FPGA implementation while changing programs. Add the hardware safety
override/watchdog before claiming bounded fault recovery. Keep capture, higher
rates and the two extra protocols as later work.

The detailed two-week [targets and allocation](../reports/Protocol%20engine%20two%20week%20baseline.md)
remain the reference. Check today's entries in [TASKS.md](../TASKS.md) only after
their own evidence exists; do not close the broader architecture/verification
tasks from these smoke tests alone.
