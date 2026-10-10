# Jane Street ASIC Competition: 13-Week Winning Roadmap

**Deadline:** January 18, 2027 · **Budget:** 3 hrs/week × 17 weeks ≈ 51 hours · **Revised:** October 9, 2026 (organiser FAQ folded in; schedule re-dated, see *Status*)

This plan was revised after reading the [Tiny Tapeout docs](https://tinytapeout.com/specs/). The first version had the wrong clock ceiling, the wrong memory budget, and the wrong toolchain. Corrected numbers are in *Hard constraints* below.

---

## Status — Oct 9, 2026

**Done:** WSL + OSS CAD Suite installed, `and_gate.v` written. **Behind plan by ~2.5 weeks** (the plan had week 3 starting Oct 5). Weeks are re-dated below: weeks 0+1 merged, 8+9 merged, 14+15 merged, 16+17 merged. Hard stop is **Jan 18, 2027**; the personal target is **Jan 11**. Jan 4 and Jan 11 are overloaded, so if you slip again cut the fixed-function RTL in weeks 5–6 (firmware on your own core replaces it anyway) before cutting verification.

## Organiser update and FAQ (email, Oct 9, 2026)

**Changes to the plan**

- **8x4 template** (CMOS5L): Tiny Tapeout expects it ~mid-October. Design to **6x4** and treat 8x4 as an upgrade. Organisers will email when it is out.
- **SRAM walkthrough** by Ken Pettit: [IHP SRAM macro on a CMOS5L tile](https://kdp1965.github.io/ihp-um-janestreet-prism/ihp_sram_macro.html) (RTL, LibreLane config, Metal4 power, sign-off). Multiple macros allowed if they fit and pass precheck.
- **Prize:** winners get the latest Tiny Tapeout ETR demo board with their chip mounted ([board spec](https://tinytapeout.com/specs/pcb-etr/)).
- **GDS action:** the CMOS5L install bug is fixed. Rerun with the latest action if you hit it.
- **I/O:** no silicon back yet, so no characterised pad numbers. Tiny Tapeout is checking SG13G2 numbers. Do not rely on 66 MHz I/O being validated.
- **Submission form** will be added closer to Jan 18. The blog gets updated in the coming weeks.

**Rules and judging**

- **Teams:** solo or team, any size, one entry per team. Students and professionals welcome. The sign-up form is only for updates; no confirmation email is normal.
- **No design review** before the deadline; specific questions by email are fine.
- **Pins:** 24 digital (8 in, 8 out, 8 bidir) plus clock and reset. No analog pads, but internal analog/mixed-signal (e.g. PLL) is allowed if it passes precheck. Demo board I/O is **3.3 V**; pull-ups, transceivers and level shifters go on a [Pmod](https://tinytapeout.com/specs/pinouts/). Document any external parts.
- **Clock:** no target. Pick one that closes timing after P&R and meets your protocols.
- **Architecture:** a CPU is not required (eFPGA, multi-engine pipeline, etc. all fine), but the chip must be **reprogrammable after fabrication**, and you must ship the software side: assembler/toolchain (or bitstream flow) plus example programs.
- **Protocols:** UART, SPI, I2C first. Stretch: low-speed USB, 10 Mbit Ethernet (more line coding / CRC / clock recovery in hardware scores better). Targets: common baud rates, SPI modes 0–3, I2C 100 and 400 kHz. Concurrency and controller+target roles are a plus.
- **Program loading** is your design. The demo-board microcontroller is the natural host.
- **Reset and power:** flops start random, so use `rst_n`. A deselected design is powered down and **loses state, so the program must be reloaded after reselect**. See [FPGA vs ASIC](https://tinytapeout.com/hdl/fpga_vs_asic/).
- **Judging:** no fixed weighting. Flexibility first (can it run protocols it was not designed for?), then protocols demonstrated, unique architecture, design and verification. Fewer protocols with strong architecture and verification can win.
- **AI tools allowed:** describe how you used them in the write-up.
- **Other shuttles:** allowed, provided the entry is its own open-source CMOS5L submission by Jan 18.
- **Flow:** use the Tiny Tapeout flow. GitHub Actions has a 6-hour limit that a nearly full design can hit; then run the [local hardening flow](https://tinytapeout.com/guides/local-hardening/).
- **Repo** can stay private until submission.

**Submission checklist:** public repo link with RTL, tests, and a **passing GDS/precheck**; architecture + ISA docs; assembler/toolchain with example programs; verification write-up; AI-use description. Video optional.

**Timeline:** submissions close **Jan 18, 2027**. Selection announced early Feb, ahead of the **March 2027** CMOS5L shuttle. About 4 designs taped out (may change). After the deadline only small non-functional fixes (e.g. re-hardening on a newer flow) are allowed. Teammates: Tiny Tapeout Discord, competitions channel.

## Overview: Your Path to Victory

The prize goes to the **most novel** designs, not the most protocols. At 51 solo hours you cannot out-feature a team, so the plan below spends its weeks on one sharp architectural idea, hardened early and verified hard.

Start with week 0, a one-week crash course from Logisim to Verilog. Then: get a trivial design all the way to GDS (weeks 1–3), build and prove the protocol primitives (4–6), design the ISA around your novelty angle (7–9), implement and harden (10–14), verify and write it up (15–17). Every week below has a task list; tick them off as you go.

## Hard constraints

Every number below comes from the Tiny Tapeout docs, not estimation. Design against these from day one.

| Constraint | Value | Why it matters |
| --- | --- | --- |
| Max clock | \~66 MHz ([clock spec](https://tinytapeout.com/specs/clock/)) | Set by the IO pad's 66 MHz input limit. The RP2040 on the demo board generates it, 1 Hz–66.5 MHz. One cycle = 15 ns, so a 115200-baud bit is \~1000 cycles. |
| Clock insertion delay | up to 10 ns | Arrives via `mprj_io[6]`. Budget for it in timing. |
| Area | 6×4 = 24 tiles (8×4 planned max; template ~mid-Oct), \~160×100 µm each | Jane Street's own guidance: budget \~1K logic cells per tile, so \~24K cells total. |
| Flip-flops | \~320 DFFs per tile ([memory spec](https://tinytapeout.com/specs/memory/)) | State is the area killer. 24 tiles of pure flops is only \~7,680 bits. |
| Latch memory | \~512 bits per tile | Denser than DFFs if you can live with latches. |
| IHP SRAM macro | \~5,390 bits/tile at best (1024×8) | Allowed; more than one macro is OK if it passes precheck (see [Ken Pettit's walkthrough](https://kdp1965.github.io/ihp-um-janestreet-prism/ihp_sram_macro.html)). A 256-instruction × 16-bit ROM is 4,096 bits — about one tile. |
| IO | 8 in, 8 out, 8 bidirectional | Fixed, plus clock and reset. 3.3 V on the demo board; CMOS5L pad numbers uncharacterised. `ui_in`, `uo_out`, `uio_in`/`uio_out`/`uio_oe`. The 8 bidirectional pins with per-pin output-enable are what make open-drain protocols possible. |
| Module name | `tt_um_<github-user>_<project>` | Deviating from the exact port signature fails the build. |

Two corrections worth stating plainly, because the first version of this plan got them wrong. **There is no gigahertz clock** — 130 nm through these IO pads tops out near 66 MHz. And **a 4K × 16-bit instruction memory is impossible**: that is 65,536 bits, roughly 12 tiles of the densest available SRAM, half your whole budget. Plan for 32–256 instructions, which is the range the RP2040's PIO lives in (32 per state machine).

Two failure modes that kill real designs, per the [Tiny Tapeout FAQ](https://tinytapeout.com/faq/) and [a1k0n's TT writeup](https://www.a1k0n.net/2025/12/19/tiny-tapeout-demo.html): synthesis silently deletes any logic whose output you never drive to a pin, and **detailed routing, not cell count, is what actually fails** — a design that fits after synthesis can still fail to route, sometimes after hours of CI.

## Where the novelty is

Jane Street named the reference designs themselves: the RP2040's PIO and TI's PRU cores, and asked what you would do differently. PRU is a 200 MHz 32-bit core with 8 KB of instruction RAM — far outside 24 tiles. **PIO is the real benchmark**, and it is the design almost every competitor will re-derive. So read it closely, then attack a specific weakness.

### What PIO does, and the one trick that makes it work

Each PIO state machine has 32 shared instructions, 9 opcodes (JMP, WAIT, IN, OUT, PUSH, PULL, MOV, IRQ, SET), two scratch registers (X, Y), an input and output shift register with configurable direction and threshold, and a fractional clock divider.

The trick worth stealing: **every instruction carries a 5-bit delay field and a side-set field in the same 16-bit word**. Timing costs zero extra instructions, and you can toggle a clock pin *simultaneously* with another operation. That single encoding decision is why 32 instructions are enough for UART, SPI, I2C, WS2812 and DPI video. A naive ISA that spends instructions on `WAIT N` loops — like the one sketched in the earlier version of this plan — burns both instruction memory and cycles for nothing.

### Five gaps in PIO, ranked by how well they fit this competition

1. **Capture and timestamping.** Jane Street said the chip is for "hardware debugging and reverse engineering, which is a good part of what we do." PIO can sample pins but has no timestamped edge capture and no trigger matching. An engine that runs the *same* program either as an emulator or as a sniffer — arm on a START condition, capture N timestamped edges — is directly aligned with their stated motive and is not something a PIO clone gives you. **Strongest angle: it answers the "why" in their own post.**
2. **First-class open-drain and bus arbitration.** I2C on PIO is a hack: you fake open-drain by flipping pin directions. TT hands you 8 bidirectional pins with a real per-pin output-enable. An ISA where drive-low / release-high is a native operation, with readback of what the bus actually did, gets you I2C, SWD, 1-Wire and CAN naturally — and gives you contention detection for free.
3. **Timeouts and exceptions.** PIO has no error concept. A slave that NACKs or clock-stretches forever just hangs the state machine. A hardware timeout counter plus a trap vector (jump to a handler on timeout, NACK, or unexpected bus state) is genuinely absent from this class of device, and is exactly what a debugging tool needs.
4. **Deadline-based timing instead of delay counting.** Rather than hand-computing delay cycles, specify *when* an edge should land relative to a frame timebase and let hardware schedule it. This kills accumulated jitter and makes protocol programs declarative. Higher risk, highest novelty if it lands.
5. **Formal conformance proofs.** They wrote that "verification will be an extremely important aspect." Proving invariants with SVA and [SymbiYosys](https://symbiyosys.readthedocs.io/) — *the engine never drives SDA high*, *every started frame terminates or traps* — is cheap if you design for it and almost nobody will do it. This is a multiplier on whichever angle you pick, not an angle by itself.

### How to choose

Pick **one** of angles 1–4 by week 4 and add angle 5 to it. Judges are comparing designs that all do UART, SPI and I2C; the differentiator is the sentence that starts "unlike PIO, this design can…". Write that sentence before you write the ISA. If you cannot finish it, you do not have an angle yet.

One structural note: Jane Street **recommends teams** (any size, one entry per team), and 51 solo hours is genuinely tight for RTL plus hardening plus verification plus documentation. Recruiting one or two people from your EE program roughly doubles throughput and is explicitly encouraged by the rules. Worth doing in week 1, not week 10.

---

## Week 0 — The prep week

You know combinational and sequential logic from Logisim. That is more than it feels like: you already understand gates, flip-flops, registers, and state machines. What you are missing is **notation, not concepts**. This week converts what you know into Verilog. Budget 8–10 hours across seven days, more than your usual 3 — front-loading here buys back weeks later.

### The one idea that makes Verilog click

**Verilog is not a programming language. It is a way of writing down a circuit you could have drawn in Logisim.** The synthesiser reads your text and builds gates and flip-flops from it. It does not "run" line by line.

Carry this translation table in your head:

| In Logisim you drew | In Verilog you write | What the synthesiser builds |
| --- | --- | --- |
| A labelled sub-circuit with input and output pins | `module foo(input a, output b);` | A block you can instantiate |
| A wire between two components | `wire x;` / `assign x = a & b;` | Actual wire and gates |
| A gate | `&` `\|` `^` `~` | That gate |
| A multiplexer | `assign y = sel ? a : b;` | A mux |
| A D flip-flop with a clock | `always @(posedge clk) q <= d;` | A D flip-flop |
| A register built from flip-flops | `reg [7:0] count;` inside an `always @(posedge clk)` | 8 flip-flops |
| A counter | `always @(posedge clk) count <= count + 1;` | Adder + 8 flip-flops |
| An FSM's state register + next-state logic | one `always @(posedge clk)` + a `case` | Flip-flops + combinational logic |

**The rule that trips up every beginner:** inside `always @(posedge clk)`, use `<=` (non-blocking). Everywhere else, in `assign` and in combinational `always @(*)`, use `=`. Mixing them produces circuits that simulate one way and synthesise another. Learn this on day 3 and never break it.

**The sanity check you will use all semester:** if you cannot sketch the circuit your Verilog describes, the synthesiser probably cannot build it either. Loops, division, and floating point do not become hardware.

### Day by day

**Day 1 — Get the tools running (1.5 h)**

- [x] Open PowerShell as admin, run `wsl --install -d Ubuntu-22.04`, restart
- [x] In Ubuntu: `sudo apt update && sudo apt install -y build-essential git gtkwave python3-pip`
- [x] Download the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build/releases) Linux x64 tarball, extract to `~/oss-cad-suite`
- [x] Add to `~/.bashrc`: `source ~/oss-cad-suite/environment`, then `source ~/.bashrc`
- [x] Verify all four: `iverilog -V`, `yosys -V`, `verilator --version`, `gtkwave --version`
- [x] Install VS Code on Windows, add the **WSL** extension, and the **Verilog-HDL** extension

*Stuck?* If `wsl --install` fails, enable Virtualization in BIOS. If OSS CAD Suite binaries will not run, you extracted to a Windows path — keep everything under `~/` inside Linux, never `/mnt/c/`.

**Day 2 — Combinational Verilog (1.5 h)**

Everything here you have already built in Logisim. You are only learning how to write it.

- [x] Read [Nandland: What is Verilog](https://nandland.com/introduction-to-verilog/) — 20 minutes, no more
- [x] Write `and_gate.v`: two inputs, one output, using `assign`
- [ ] Write `mux2.v`: a 2-to-1 multiplexer using `assign y = sel ? a : b;`
- [ ] Write `adder4.v`: a 4-bit adder with carry out. Note that `assign {cout, sum} = a + b;` builds the same ripple-carry you drew by hand
- [ ] Write `decoder3to8.v` using a `case` inside `always @(*)`
- [ ] For each one, sketch on paper what gates you expect, then run `yosys -p "read_verilog mux2.v; synth; stat"` and compare the cell count to your sketch

**Day 3 — Sequential Verilog (1.5 h)**

- [ ] Read [Nandland: Blocking vs Non-Blocking](https://nandland.com/blocking-vs-nonblocking-in-verilog/) — this is the single most important page this week
- [ ] Write `dff.v`: one D flip-flop, `always @(posedge clk) q <= d;`
- [ ] Write `reg8.v`: an 8-bit register with synchronous reset and a load enable
- [ ] Write `counter8.v`: an 8-bit up counter with reset and enable
- [ ] Write `clkdiv.v`: divide a clock by N using a counter. **You will use this in week 4 for baud rates** — it is the same circuit
- [ ] Deliberately break one: change `<=` to `=` in the counter, simulate, and see what differs

**Day 4 — Testbenches and waveforms (1.5 h)**

A testbench is not a circuit. It is a simulation script that pokes your circuit and records what happens.

- [ ] Read [Nandland: Testbenches](https://nandland.com/how-to-write-a-testbench/)
- [ ] Write `counter8_tb.v`: generate a clock with `always #5 clk = ~clk;`, assert reset, release it, enable, run 200 ns, `$finish`
- [ ] Add `$dumpfile("out.vcd"); $dumpvars(0, counter8_tb);` so you get a waveform
- [ ] Run it: `iverilog -o sim counter8.v counter8_tb.v && ./sim && gtkwave out.vcd`
- [ ] In GTKWave: drag signals in, zoom to fit, confirm the counter increments once per rising edge
- [ ] Add a self-check: `if (count !== 8'd5) $display("FAIL at time %0t", $time);`

*By the end of today you can write a circuit, test it, and see it work.* That is the whole loop you will repeat for seventeen weeks.

**Day 5 — State machines (1.5 h)**

FSMs are the bridge from Logisim to protocols. Every protocol in this project is an FSM.

- [ ] Read [Nandland: State Machines](https://nandland.com/state-machine/)
- [ ] Write a sequence detector that pulses `found` when it sees `1011` on a serial input
- [ ] Structure it the standard way: `localparam` for state names, one `always @(posedge clk)` for the state register, one `always @(*)` for next-state logic
- [ ] Draw the state diagram on paper first, then write the `case`. Always this order
- [ ] Test it with a testbench that shifts in `0010110`

**Day 7 — Python and cocotb (1 h)**

Tiny Tapeout tests in Python, not Verilog. You only need enough Python to write test scripts.

- [ ] `pip3 install cocotb pytest cocotb-bus`
- [ ] Read the [cocotb quickstart](https://docs.cocotb.org/en/stable/quickstart.html)
- [ ] Rewrite your day-4 counter testbench as a cocotb test: `async def test_counter(dut):` with `await RisingEdge(dut.clk)` and `assert dut.count.value == 5`
- [ ] Get it passing with `make`

### You are ready for week 1 when

- [ ] You can write a small module, write a testbench, simulate it, and read the waveform — without looking anything up
- [ ] You can explain why `<=` goes inside clocked blocks and `=` does not
- [ ] You have pushed code to GitHub from WSL
- [ ] One cocotb test passes on your machine

If you are not there after a week, spend one more week here. **Do not start week 1 shaky on simulation** — everything downstream depends on being able to test quickly.

## The 17-week plan

The biggest change from the first draft: **hardening moves to the front**. Routing failure is the thing that kills Tiny Tapeout designs, and finding out in January that your design will not route is fatal. Get a trivial design through RTL → GDS in week 2, then keep it routable every week after.

### Weeks 1–3 — Toolchain and a round trip to GDS

#### Week 1 — Finish week 0, simple circuits, and the template untouched (Oct 12; merged with week 0, you are behind)

Deliberately easy. The goal is confidence and a working repo, not progress on the chip.

*Build four circuits (1.5 h)* — each one is a piece you will reuse later:

- [ ] `shift_reg8.v` — 8-bit shift register, serial in, parallel out. This is the heart of every serial protocol
- [ ] `pulse_gen.v` — emit a one-cycle pulse every N clocks. This becomes your baud-rate tick
- [ ] `edge_detect.v` — output a pulse when an input goes 0→1. Two flip-flops and an AND gate
- [ ] `tristate_demo.v` — drive a pin low or release it to high-Z using an output-enable. Write `assign pin = oe ? 1'b0 : 1'bz;` and simulate it. **This is the exact mechanism I2C needs**
- [ ] Testbench each one; commit each with its own message

*Set up the real repo (1 h):*

- [ ] Fork the [cmos5l template](https://github.com/TinyTapeout/ttihp-verilog-template/tree/cmos5l), clone it into `~/projects/`
- [ ] In `info.yaml`: set `tiles: "6x4"`, fill in title, author, and a one-line description
- [ ] Rename the top module to `tt_um_<yourgithub>_protocol_emulator` in both `src/project.v` and `info.yaml`. **The name must match exactly or the build fails**
- [ ] Push without changing any logic. Watch the GDS action run in the Actions tab
- [ ] Download the artifact it produces and look at the GDS render

*Recruit (0.5 h):*

- [ ] Ask two people from your ECE cohort or a hardware club. Show them the Jane Street post — "fabricated chip on a dev board" recruits well

**Done when:** the unmodified template builds green in CI and you have four working circuits in git.

#### Week 2 — Your own RTL to GDS (Oct 19)

The most important week in the plan. You are proving the whole pipeline works before you have anything to lose.

- [ ] Replace the template's logic with a fixed-divisor UART transmitter: no CPU, no configurability, just "send 0x55 repeatedly at 115200 baud"
- [ ] Wire it to the real ports: `uo_out[0]` is your TX pin, `ui_in[0]` is a start trigger, and **drive every output you declare** or synthesis deletes your logic
- [ ] Simulate it first. Confirm the bit period is 573 cycles at 66 MHz (66,000,000 / 115,200 = 572.9)
- [ ] Push and let the GDS action run
- [ ] Open the run log and find three numbers: **total cell count**, **utilisation percentage**, and **worst-case slack**. Write them in your README
- [ ] Re-run with `tiles: "1x1"` just to see it fail routing, then set it back to 6x4. Seeing failure now means recognising it in December

**Done when:** a GDS built from your own RTL exists, and you know its three numbers.

#### Week 3 — cocotb and local hardening (Oct 26)

- [ ] Port your UART testbench from Verilog to cocotb in `test/test.py`
- [ ] Learn the four calls you will use constantly: `cocotb.start_soon(Clock(dut.clk, 15, units="ns").start())`, `await RisingEdge(dut.clk)`, `await ClockCycles(dut.clk, 573)`, and `assert dut.uo_out.value == expected`
- [ ] Write a test that decodes a full UART frame from the pin and checks it equals 0x55
- [ ] Run gate-level simulation: `make -B GATES=yes`. This uses the synthesised netlist and catches bugs RTL simulation hides
- [ ] Install LibreLane locally so you can harden without waiting on CI — follow the [Tiny Tapeout local hardening guide](https://tinytapeout.com/hdl/)
- [ ] Time one local harden run. Knowing whether it takes 5 or 40 minutes shapes how you work for the next three months
- [ ] Write `docs/info.md` — a paragraph on what the chip will do
- [ ] If CI later hits the 6-hour limit, the fallback is the [local hardening guide](https://tinytapeout.com/guides/local-hardening/)

**Done when:** GL simulation passes and you can harden locally.

By the end of week 3 you have proven you can complete the entire flow. Everything after this is content, not risk.

### Weeks 4–6 — Protocol primitives and choosing your angle

Write these as fixed-function RTL first. You are not building the final chip yet; you are learning exactly what operations each protocol needs so your ISA is informed rather than guessed.

#### Week 4 — UART both directions, and your angle (Nov 2)

- [ ] Make the transmitter configurable: load a byte from `ui_in`, send it on a trigger, raise a `busy` flag
- [ ] Write the receiver. The technique is **16× oversampling**: run a counter at 16 times the baud rate, detect the START falling edge, wait 8 ticks to land mid-bit, then sample every 16 ticks
- [ ] Add a two-flop synchroniser on the RX input. An asynchronous signal sampled directly causes metastability — two flip-flops in series fixes it, and you will need this on every input pin
- [ ] Loop TX to RX in cocotb, send 0x00, 0xFF, 0xA5, 0x01, confirm each returns intact
- [ ] Test at 9600 and 115200 baud by changing only the divisor
- [ ] **Choose your novelty angle.** Re-read *Where the novelty is* above, pick one of the five, and write the "unlike PIO, this design can \_\_\_" sentence at the top of your README
- [ ] Sketch what hardware that angle needs — a timestamp counter? a trap vector? — and roughly how many cells

**Done when:** loopback passes at two baud rates, and your angle is written down in the repo.

#### Week 5 — SPI (Nov 9)

SPI is the easiest of the three because the clock is explicit. Use it to find the operations shared with UART.

- [ ] Build an SPI master in mode 0: generate SCLK, assert CS low, shift MOSI out on the falling edge, sample MISO on the rising edge
- [ ] Make CPOL and CPHA parameters, then verify all four modes
- [ ] Write a mock SPI slave in cocotb that returns the bitwise inverse of whatever it receives, so you can check both directions at once
- [ ] Transfer 8 bytes back to back and confirm CS stays low across the burst
- [ ] **Keep an operations log.** Start a file `docs/operations.md` and list every primitive each protocol needs: *drive pin*, *sample pin*, *wait N cycles*, *shift left*, *decrement and branch*. This list becomes your instruction set in week 7

**Done when:** 8-byte transfer verified, and `operations.md` has UART and SPI entries.

#### Week 6 — I2C, the hard one (Nov 16)

I2C is where open-drain becomes real, and where most competing entries will be incomplete.

- [ ] Understand the electrical model first: **nobody ever drives the line high.** Devices either pull it low or release it, and an external pull-up resistor makes it high. In Verilog: `assign sda = sda_oe ? 1'b0 : 1'bz;`
- [ ] Map this onto the TT ports: use `uio_out[n] = 0` with `uio_oe[n]` as your drive-low control, and read the actual bus state back through `uio_in[n]`
- [ ] Build the FSM: IDLE → START → ADDR+RW → ACK → DATA → ACK → STOP
- [ ] START is SDA falling while SCL is high; STOP is SDA rising while SCL is high. Both are illegal during normal data, which is what makes them unambiguous
- [ ] Handle ACK: release SDA on the 9th clock and read what the slave did. Low means ACK, high means NACK
- [ ] Add **clock stretching**: after releasing SCL, read it back. If the slave is still holding it low, wait. Most entries skip this — do not
- [ ] Write a cocotb mock slave that ACKs its address, NACKs a wrong one, and stretches the clock for 3 cycles on one transfer
- [ ] Finish `operations.md` with the I2C entries. Note which are genuinely new versus shared with UART and SPI

**Done when:** address + byte write with ACK passes, a NACK is detected correctly, and a stretched clock does not break the transfer.

### Weeks 7–9 — ISA and microarchitecture

#### Week 7 — Instruction encoding (Nov 23)

This is the week that decides whether you win. Everything you built in weeks 4–6 was research for this.

- [ ] Read the PIO chapter of the [RP2040 datasheet](https://datasheets.raspberrypi.com/rp2040/rp2040-datasheet.pdf) properly — the instruction encoding section, not the summary. 90 minutes well spent
- [ ] Open `operations.md` and group the primitives. You will find most protocols need the same six or seven things
- [ ] Draft your 16-bit instruction layout. A reasonable starting point, which you should then improve on:

```
[15:13] opcode     (8 operations)
[12:8]  delay      (0-31 extra cycles after this instruction)
[7:0]   operand    (pin mask, immediate, or branch target)
```

- [ ] **Steal the delay field.** Packing delay into every instruction is why PIO fits protocols in 32 instructions. Without it you burn an instruction and a loop on every bit period
- [ ] Decide your instruction count. 32 is PIO's number and fits comfortably; 64–128 gives room for several protocols resident at once. Check the cost: 64 × 16 bits = 1,024 bits, about 3 tiles of flip-flops or under one tile of SRAM
- [ ] Hand-assemble UART TX in your own ISA. Write it out instruction by instruction on paper, with cycle counts in the margin
- [ ] Count the cycles. If the total is not exactly 573 per bit, your encoding cannot hit baud rates and needs a fix now
- [ ] Write `docs/isa.md`: one table of opcodes, the bit layout, and the worked UART example

**Done when:** a two-page ISA spec exists and UART TX is written in it.

#### Week 8 — Stress the ISA (Nov 30, merged with week 9: do both in two sittings)

- [ ] Hand-assemble SPI in your ISA. Note every place it feels awkward
- [ ] Hand-assemble I2C, including the ACK read and the clock-stretch wait. This is the hardest and will expose the most gaps
- [ ] **Fix the ISA now.** Changing an opcode this week costs an hour; changing it in week 12 costs a rewrite. Common fixes: a conditional-branch-on-pin-state, a side-set field so you can toggle a clock while doing something else, an auto-decrementing loop counter
- [ ] Write the firmware for your novelty feature too — if it cannot be expressed, the ISA is not done
- [ ] Build the area budget in `docs/area.md`. Allocate cells against the \~24K total:

| Block | Estimated cells | Notes |
| --- | --- | --- |
| Instruction memory |  | Decide DFF vs latch vs SRAM macro |
| Decoder |  | Grows with opcode count |
| Register file |  | Each 8-bit register is 8 DFFs |
| Delay counter |  |  |
| Pin mux + tristate control |  |  |
| Novelty feature |  |  |
| Slack for routing |  | Leave 30% — routing is what fails |

- [ ] Sanity-check against week 2's measured cell count for a fixed UART. If your whole CPU estimate is less than that, the estimate is wrong

**Done when:** all three protocols plus your novelty feature are expressible, and the area budget is written down.

#### Week 9 — Microarchitecture (Nov 30, merged with week 8)

- [ ] Draw the block diagram: program counter, instruction memory, decoder, register file, delay counter, pin mux, tristate control, plus whatever your angle needs
- [ ] Decide the execution model. Simplest that works: one instruction per cycle, with the delay field freezing the PC for N extra cycles. Avoid pipelining — it costs flip-flops and buys speed you do not need at 66 MHz
- [ ] Choose instruction memory storage. Flip-flops are simplest and cost \~320 bits per tile; latches roughly 512; an [IHP SRAM macro](https://tinytapeout.com/specs/memory/) is far denser but adds integration work. **Pick flip-flops unless your budget says otherwise** — simplicity wins at this scale
- [ ] Decide how firmware gets loaded. A shift-register chain clocked in through two pins is the cheapest mechanism and costs almost no logic. **The program is lost whenever the design is deselected or reset, so the loader must be fast and re-runnable from the demo-board RP2040**
- [ ] Identify the critical path on paper: instruction memory read → decode → pin mux → output. At 66 MHz you have 15 ns minus 10 ns of clock insertion delay, so keep it short
- [ ] Write `docs/architecture.md` with the diagram and a paragraph per block

**Done when:** the block diagram and per-block cell estimates are in the repo.

### Weeks 10–14 — Implementation, hardened continuously

Harden every single week from here. A design that routed last week and does not this week has one week of changes to bisect, not five.

#### Week 10 — Core datapath (Dec 7)

- [ ] `pc.v` — program counter with reset, increment, load-on-branch, and a freeze input for the delay field
- [ ] `imem.v` — instruction memory with the shift-in load path
- [ ] `decoder.v` — pure combinational, instruction word in, control signals out
- [ ] `regfile.v` — your handful of 8-bit registers
- [ ] `delay_ctr.v` — loads the delay field, counts down, freezes the PC until zero
- [ ] Wire them together in the top module. Drive every output pin or synthesis will delete the lot
- [ ] cocotb test: load a 4-instruction program that toggles a pin, confirm it runs and loops
- [ ] **Harden it.** Record cell count and utilisation in `docs/area.md` beside your estimate and see how wrong you were

**Done when:** the core routes at 6x4 and you know its real cell count.

#### Week 11 — Pin I/O and the first real protocol (Dec 14)

- [ ] `pinctl.v` — maps instruction operands onto `uo_out`, `uio_out`, `uio_oe`, and samples `ui_in`/`uio_in` through synchronisers
- [ ] Implement branches: unconditional jump, and branch-on-pin-state. The second is what lets firmware react to a bus
- [ ] Write an assembler. Fifty lines of Python that turns `docs/isa.md` mnemonics into a hex file beats hand-assembling for the rest of the project. Put it in `tools/asm.py`
- [ ] Assemble your week-7 UART TX firmware with it
- [ ] Run it in cocotb, capture `uo_out[0]`, decode the waveform, and confirm you get the right byte at 115200 baud
- [ ] Harden. Compare against last week's numbers

**Done when:** a UART frame comes out of firmware running on your core, and the waveform proves it.

#### Week 12 — SPI and I2C firmware (Dec 21, holidays — plan light)

- [ ] Write SPI firmware. It should be shorter than UART — if it is not, your ISA is missing something
- [ ] Write I2C firmware, including ACK reading and the clock-stretch wait loop
- [ ] Fix whatever gaps show up, but **only if cheap**. From here on, protect the schedule over the feature list
- [ ] Verify all three against the cocotb mock devices you wrote in weeks 4–6 — same tests, now driven by firmware instead of fixed RTL. That comparison is itself a strong verification argument
- [ ] Measure and record: instructions used per protocol, cycles per byte, cells consumed
- [ ] Harden

**Done when:** all three protocols run from firmware and pass the tests the fixed-function versions passed.

#### Week 13 — The novelty feature (Dec 28)

This is what you are actually being judged on. Everything before was table stakes.

- [ ] Implement it. Concretely, by angle:
  - *Capture + timestamping:* a free-running counter, an edge detector per watched pin, and a small FIFO of (timestamp, pin-state) pairs that firmware can read back
  - *Open-drain arbitration:* compare intended drive against what you read back; raise a flag on mismatch
  - *Timeouts and traps:* a counter armed by an instruction; on expiry force the PC to a handler address
  - *Deadline timing:* a frame-relative target register the PC waits on, instead of counting relative delays
- [ ] Write a demo firmware that shows it doing something the fixed-function versions cannot
- [ ] Capture the waveform — this screenshot goes in your README and is the thing a judge looks at first
- [ ] Harden. If it does not fit, cut scope *here* rather than degrading the three core protocols

**Done when:** the feature works in simulation and you have a waveform that demonstrates it.

#### Week 14 — Timing closure and area (Jan 4, merged with week 15)

- [ ] Full design hardened at 6x4. Read the timing report and confirm positive slack at your target clock
- [ ] If slack is negative: find the critical path in the report, add a pipeline register there, or lower the target clock. 40 MHz that works beats 66 MHz that does not
- [ ] If routing fails: reduce instruction memory first, it is the biggest block. Then drop a register. Then cut the least valuable opcode
- [ ] Check `tiles: "8x4"` — the template is expected ~mid-October and organisers will email. If it is out and you need it, take it (it needs its own re-harden)
- [ ] Tag this as `v0.9-feature-complete` in git. This is your fallback if later changes break something

**Done when:** the complete design hardens cleanly and is tagged.

### Weeks 15–17 — Verification and submission

#### Week 15 — Verification push (Jan 4, merged with week 14)

- [ ] Edge cases per protocol: back-to-back frames with no gap, the slowest and fastest baud rates you support, a NACK mid-transfer, clock stretching at the worst moment, switching protocol firmware at runtime
- [ ] Reset behaviour: assert reset mid-transfer and confirm the design recovers to a clean idle. Flops power up random, so also test from random initial state and test program reload after reset
- [ ] Illegal input: feed the decoder an undefined opcode and confirm it does something defined rather than latching up
- [ ] Run everything at gate level, not just RTL
- [ ] Turn on coverage if you can, and write down what fraction of your RTL the tests actually exercise
- [ ] Write `docs/verification.md`: what you tested, how, and what you deliberately did not test

**Done when:** the full suite passes at gate level and the coverage story is written.

#### Week 16 — Formal proofs and documentation (Jan 11, merged with week 17)

Jane Street named verification methodology as a judging axis. This week is disproportionately valuable.

- [ ] Write 3–5 SystemVerilog assertions and prove them with [SymbiYosys](https://symbiyosys.readthedocs.io/). Good candidates:
  - The engine never drives SDA or SCL high (the I2C open-drain invariant — a real safety property)
  - Every started frame either completes or traps; it never hangs
  - The delay counter always reaches zero, so no instruction stalls forever
  - `uio_oe` is never asserted on a pin configured as input
- [ ] Write the README properly. Open with the "unlike PIO…" sentence, then the waveform screenshot, then the specs table, then how to build it
- [ ] Finish `docs/isa.md` as a reference a stranger could program against
- [ ] Write `docs/design-rationale.md` — the tradeoffs you made and why. **This is the document that wins the novelty argument.** Cover the instruction count choice, the memory type choice, what you cut and why
- [ ] Update `docs/info.md` — this is what Tiny Tapeout publishes as your datasheet. Document any external Pmod/parts (3.3 V I/O)
- [ ] Write a short "How I used AI tools" section in the README (organisers ask for it)
- [ ] Document the assembler/toolchain and ship example programs for each protocol

**Done when:** properties are proven and the documentation would let a stranger use the chip.

#### Week 17 — Submit (Jan 11 target, hard deadline Jan 18)

- [ ] Final harden from a clean clone. If it only builds on your machine, it does not build
- [ ] Make the repo public and confirm the GDS action and Tiny Tapeout precheck pass
- [ ] Verify `info.yaml` is complete and correct: tiles 6x4 (or 8x4), module name, author, description, pin labels
- [ ] Check the licence file is present — open source is required
- [ ] Record a short screen capture of the waveforms showing all three protocols plus your novelty feature
- [ ] Tag `v1.0`, write release notes
- [ ] Submit via the form (organisers add it closer to Jan 18; watch email and the blog)
- [ ] Email asic-competition@janestreet.com if anything is ambiguous

**Done when:** submitted, with a week of slack before the January 18 deadline. After the deadline only small non-functional fixes (re-hardening on a newer flow) are allowed.

## Repository structure

Start from the Tiny Tapeout template and add to it — do not reorganise what the template provides, because the CI workflow depends on those paths. Everything below marked *(template)* must keep its name and location.

```
protocol-emulator-asic/
├── README.md              ← opens with "unlike PIO, this design can ___"
├── LICENSE                ← (template) Apache 2.0, required
├── info.yaml              ← (template) tiles: "6x4", module name, pin labels
│
├── src/                   ← (template) synthesised RTL lives here
│   ├── project.v          ← (template) top module tt_um_<you>_protocol_emulator
│   ├── pc.v                  program counter + delay freeze
│   ├── imem.v                instruction memory + shift-in loader
│   ├── decoder.v             instruction word → control signals
│   ├── regfile.v             general-purpose registers
│   ├── delay_ctr.v           the packed-delay counter
│   ├── pinctl.v              pin mux, tristate control, input synchronisers
│   └── capture.v             your novelty block (name it for what it does)
│
├── test/                  ← (template) cocotb tests, CI runs these
│   ├── Makefile           ← (template) list your src files here
│   ├── test.py            ← (template) entry point CI calls
│   ├── test_uart.py          protocol-level tests
│   ├── test_spi.py
│   ├── test_i2c.py
│   ├── test_core.py          ISA-level tests: does each opcode do what it says
│   └── models/               cocotb mock devices you drive your chip against
│       ├── i2c_slave.py
│       └── spi_slave.py
│
├── firmware/                 protocol programs for your ISA
│   ├── uart_tx.asm
│   ├── uart_rx.asm
│   ├── spi_master.asm
│   ├── i2c_master.asm
│   └── capture_demo.asm      the one that shows off your angle
│
├── tools/
│   ├── asm.py                assembler: .asm → hex (write this in week 11)
│   └── decode_waveform.py    VCD → decoded protocol bytes, for checking output
│
├── formal/
│   ├── properties.sv         SVA assertions
│   └── verify.sby            SymbiYosys config
│
├── docs/
│   ├── info.md            ← (template) published as your datasheet
│   ├── isa.md                instruction set reference
│   ├── architecture.md       block diagram + per-block description
│   ├── design-rationale.md   tradeoffs and why — the novelty argument
│   ├── operations.md         the primitives log from weeks 4-6
│   ├── area.md               cell budget: estimated vs actual, tracked weekly
│   ├── verification.md       what was tested and how
│   └── images/               waveform screenshots, block diagrams, GDS renders
│
├── scratch/                  week-0 learning circuits, kept for the record
└── .github/workflows/     ← (template) do not edit unless you know why
```

### Conventions worth adopting now

- **One commit per task checkbox**, with the week in the message: `week 6: i2c clock stretching`. By January your git log is a narrative of the project, which is itself evidence of disciplined work
- **Tag milestones**: `v0.1-first-gds`, `v0.5-protocols-working`, `v0.9-feature-complete`, `v1.0-submission`. Tags give you safe points to fall back to
- **Track area every week** in `docs/area.md`. A table of date, cell count, utilisation, and slack takes two minutes to update and tells you immediately when something regressed
- **Branch for risky work** (`feature/capture-fifo`), merge when it hardens. Keep `main` always buildable
- **Put waveform screenshots in `docs/images/` as you go.** Retroactively recreating them in week 16 is miserable, and they are what judges look at
- **Build in public from week 1.** The rules explicitly allow it. A repo with steady weekly commits since September reads very differently from one that appears in January

---

## Milestones

| By end of | Milestone |
| --- | --- |
| Week 0+1 (Oct 18) | Can write, simulate and waveform-debug a small module unaided; unmodified template green in CI |
| Week 2 (Oct 25) | A GDS generated from your own RTL |
| Week 3 (Nov 1) | UART testbench in cocotb, gate-level sim passes, local hardening works |
| Week 4 (Nov 8) | UART verified in cocotb; novelty angle chosen and written down |
| Week 6 (Nov 22) | UART, SPI, I2C all working as fixed-function RTL |
| Week 8+9 (Dec 6) | ISA expresses all three protocols; area budget allocated; block diagram written |
| Week 11 (Dec 20) | A UART frame emitted by firmware running on your own core |
| Week 12 (Dec 27) | All three protocols running from firmware |
| Week 13 (Jan 3) | Novelty feature demonstrated, with a waveform |
| Week 14+15 (Jan 10) | Full design closes timing and routes at 6x4; verification suite passes at gate level |
| Week 16+17 (Jan 11–17) | Submitted (target Jan 11, hard deadline Jan 18) |

---

## Toolchain

Correcting the earlier version of this section: Yosys and OpenROAD are the right tools, but **you do not drive them directly**. Tiny Tapeout wraps them in OpenLane/LibreLane, configured for this process, and the template runs the whole flow in GitHub Actions. Editing `config.tcl` by hand is explicitly discouraged. Likewise, testing is **cocotb in Python**, not hand-written Verilog testbenches — that is what the template ships and what CI runs.

| Layer | Tool | How you touch it |
| --- | --- | --- |
| Install | [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) | One download; includes Yosys, iverilog, Verilator, GTKWave, SymbiYosys |
| Simulate | iverilog or Verilator, driven by cocotb | `make -B` in `test/`; write tests in Python |
| Synthesise + place & route | OpenLane/LibreLane (wraps Yosys + OpenROAD) | Push to GitHub, the GDS action runs it; also run locally to avoid CI waits |
| Waveforms | GTKWave | Open the `.vcd` cocotb writes |
| Formal | SymbiYosys | Optional, and your best differentiator |
| Prototype | Any FPGA you can borrow | Jane Street suggests it; check your EE department |

### Reading, in priority order

1. [Tiny Tapeout HDL docs](https://tinytapeout.com/hdl/) — start here, especially the *important notes* page on the exact module signature and synthesis gotchas
2. [RP2040 datasheet, PIO chapter](https://datasheets.raspberrypi.com/rp2040/rp2040-datasheet.pdf) — the benchmark design; read the instruction encoding closely
3. [NXP I2C spec UM10204](https://www.nxp.com/docs/en/user-manual/UM10204.pdf) — the only protocol here with real subtlety
4. [Tiny Tapeout memory spec](https://tinytapeout.com/specs/memory/) — before you decide how to store instructions
5. [a1k0n's TT writeup](https://www.a1k0n.net/2025/12/19/tiny-tapeout-demo.html) — honest account of what actually goes wrong
6. Nandland's Verilog and FSM tutorials — if you need the HDL fundamentals first

---

## What separates a winning entry

The prize criterion is novelty, and the secondary criterion they named is verification methodology. Both are cheaper to win than a feature race.

- **One clear idea, stated in one sentence.** "Unlike PIO, this design can timestamp and replay a bus transaction." If your README opens with that, a judge knows in ten seconds why you are different.
- **Verification as the headline, not the appendix.** They said it will be extremely important. Formal proofs of protocol invariants are rare and cheap to add.
- **Evidence you understood the constraints.** Showing your area budget per block, and the tradeoff you made between instruction count and memory type, demonstrates hardware judgment better than any feature.
- **Documentation a stranger can build on.** Open source is required; a clean ISA reference means someone actually uses your chip.

### Pitfalls, corrected

- **Do not design for a fast clock.** 66 MHz is the ceiling. A 115200-baud bit is \~573 cycles; you have plenty of timing resolution and no need for speed.
- **Do not budget a large instruction memory.** 4K instructions is roughly half the die. Think 32–256.
- **Flip-flops, not gates, are what run you out of room.** \~320 DFFs per tile. Minimise state aggressively.
- **Routing fails before cell count does.** Harden weekly so you learn early.
- **Synthesis deletes logic you never drive to an output pin.** A design that collapses to 8 cells means unconnected IO, not a small design.
- **Do not skip clock stretching in I2C.** It is where most entries will be incomplete.

---

## The weekly ritual

Each week has its own task list above. Wrap every session with these five, which take about ten minutes and keep small problems from becoming December problems.

- [ ] Tick the boxes you completed; move anything unfinished into next week explicitly rather than letting it drift
- [ ] Commit and push, with the week number in the message
- [ ] Run the full cocotb suite — not just the test for what you touched
- [ ] From week 10 on, harden and add a row to `docs/area.md`: date, cells, utilisation, slack
- [ ] Write one line in the README's progress log about what changed. In January this is the raw material for your design rationale

If you miss a week, do not try to make it up by doubling the next one. Cut scope from the novelty feature instead — three solid protocols and a clean hardening flow matter more than any single feature.

---

## Contact & Support

- **Jane Street:** asic-competition@janestreet.com (questions)
- **Tiny Tapeout:** https://www.tinytapeout.com/ (technical help)
- **Your university:** EE lab, advisor (FPGA testing, tools help)

---

**Next action (Oct 9):** finish week 0 (Verilog basics through the FSM day), then fork the cmos5l template, set tiles to 6x4, and get the unmodified build passing in CI. Then start recruiting a teammate.
