# Building our own protocol engine from scratch

Written 2026-11-07, after the Cramium PIO adoption gate failed. We are not
adopting any existing engine. Two things stay because the competition
requires them: the Tiny Tapeout template (`info.yaml`, the `tt_um_...` port
list in `src/project.v`, the `.github/workflows/*.yaml` jobs) and the
`test/Makefile` cocotb harness. Everything inside `tt_um_...` is ours.

Contents:

1. [The whole process, spec to silicon, with FPGA verification](#1-the-whole-process)
2. [Designing your own architecture when you have read DDCA up to Chapter 5](#2-designing-your-own-architecture)
3. [What to read before tomorrow, and tomorrow's agenda](#3-reading-plan-and-tomorrows-agenda)

The YAML and Make tutorials are separate: [tutorial-yaml.md](tutorial-yaml.md),
[tutorial-make.md](tutorial-make.md).

---

## 1. The whole process

An ASIC flow is a loop that ends once. Each stage hands the next one an
artifact, and each artifact has a check that has to pass before anyone builds
on it. After fabrication nothing can be fixed, so the checks are the actual
work.

```
 spec ──► architecture + ISA ──► ISA simulator + assembler ──► RTL ──► simulation
   ▲              ▲                                              │         │
   │              └──────── area/timing too big? ◄── synthesis ◄─┘         │
   │                                                                       ▼
   └──── real device disagrees? ◄──── FPGA prototype ◄──── formal checks ◄─┘
                                           │
                                           ▼
                     hardening (GDS) ──► gate-level sim ──► precheck ──► submit
```

### Stage 0: Specification (one page, before any Verilog)

Write down numbers, not wishes. Ours:

| Item | Value | Source |
| --- | --- | --- |
| Pins | 8 in (`ui_in`), 8 out (`uo_out`), 8 bidirectional (`uio_*`), `clk`, `rst_n` | TT template |
| Area | 6x4 tiles (8x4 if the template lands) | `info.yaml` |
| Clock | 50 MHz for now (`config.json` `CLOCK_PERIOD: 20`) | DEC-03 |
| Must run | UART, SPI modes 0-3, I2C at 100 and 400 kHz | competition brief |
| Must be | reprogrammable after fabrication, with our own assembler | competition brief |
| Program loading | from the demo board's microcontroller; reload after every power-up | brief, DEC-05 |
| I/O voltage | 3.3 V on the demo board; open-drain pull-ups go on a Pmod | organiser FAQ |

Turn the protocols into clock budgets right away. They set how fast and how
precise the engine has to be:

| Protocol | Bit time | Clocks per bit at 50 MHz | What it demands |
| --- | --- | --- | --- |
| UART 115200 | 8.68 us | 434 | long, fairly precise delays; RX must sample mid-bit |
| I2C 400 kHz | 2.5 us | 125 | open-drain, read the line back, wait while a peripheral stretches SCL |
| I2C 100 kHz | 10 us | 500 | same, slower |
| SPI | host-defined | clk/2 at most, if one instruction runs per clock edge | shifting one bit per edge, four clock modes |

The 434 tells you that a delay field inside the instruction cannot cover a
UART bit by itself (it would need 9 bits). That pushes you toward a clock
divider, a loop counter, or both. Doing this arithmetic is how a spec starts
shaping an architecture.

### Stage 1: Architecture and ISA (Part 2 covers this in detail)

Output: `docs/architecture.md` (block diagram, programmer-visible state) and
`docs/isa.md` (every instruction, its encoding, its exact cycle count).
Check: every protocol program in `firmware/` can be written by hand in this
ISA and fits in program memory.

### Stage 2: Executable model before RTL

Write two small Python programs before the Verilog:

- `tools/asm.py`, the **assembler**: text to 16-bit words (DDCA 6.5.4 describes
  the two-pass algorithm).
- An **ISA simulator**, about 100 lines of Python: a loop that fetches a word,
  decodes it and updates registers and pins, one iteration per clock. It
  prints a pin trace.

The simulator lets you try a program in seconds while the ISA can still
change. Later it is the **golden model**. The RTL and the simulator run the same
program, and their pin traces must match cycle for cycle. This is how
processor teams verify in practice.

### Stage 3: RTL

Verilog in `src/`, one module per block (PC, decoder, shift registers, pin
control, host loader). The `README.md` rules apply: every output driven,
everything reset by `rst_n`, no accidental latches. Run `tools/lint.sh`
(Verilator) on every save; CI runs it on every push.

### Stage 4: Simulation verification (most of the hours go here)

Three layers, all in cocotb (`test/`):

1. **Unit tests** for each block (does the shifter shift, does the PC wrap).
2. **Program tests**: assemble a `.asm` file, load it through the real host
   interface (not a backdoor), run it, and check the pins with an
   **independent protocol model**: a cocotb UART receiver, I2C peripheral or
   SPI peripheral written from the protocol spec, not from our RTL. If the
   checker is derived from the design it will share the design's bugs.
3. **Lockstep against the ISA simulator**: random or hand-written programs, with
   RTL and model traces compared. This finds bugs that no protocol test happens
   to reach.

Then make sure the tests can fail. Plant a bug on purpose (flip a condition,
shorten a delay) and confirm a test catches it. INF-16 requires this.

### Stage 5: Formal checks (SymbiYosys, `formal/`)

Simulation checks the cases you wrote. Formal proves a property for every
input sequence up to some depth. Good targets for us:

- An open-drain pin is never driven high (`uio_oe` set implies `uio_out` = 0 on that bit).
- After reset, the PC is 0 and no pin is driven.
- The PC never points outside program memory.
- Host writes to program memory cannot corrupt a running engine, or must stop it first.

### Stage 6: Synthesis early and often

Run Yosys after every meaningful RTL change and record cells, flip-flops and
area in `docs/area.md`. Synthesis output feeds back into the architecture: if
64 x 16 bits of program memory uses half the chip, the ISA has to change.
Waiting until December to learn this is a common way to fail.

### Stage 7: FPGA prototype (Tang Mega 138K Dock)

**Why bother if simulation passes?** Simulation runs microseconds of time
against models we wrote. An FPGA runs seconds to hours of real time against
real parts: a USB-UART adapter, an actual I2C sensor that stretches its clock,
an SPI flash with its own timing, and our host-loading software on a real
microcontroller. It catches wrong assumptions in our models, asynchronous-input
bugs, and host-protocol bugs.

**How:**

1. **Use the same RTL files, unchanged.** Add only an FPGA wrapper
   (`fpga/tang_mega_138k/`) that instantiates `tt_um_prmtvnassar_protocol_emulator`,
   connects the board's 50 MHz oscillator to `clk`, connects a button through a
   synchronizer to `rst_n`, ties `ena` to 1, and maps `ui_in`/`uo_out`/`uio_*`
   to header pins. Bidirectional pins become tristate buffers in the wrapper:
   `assign pad = uio_oe[i] ? uio_out[i] : 1'bz; assign uio_in[i] = pad;`
2. Pin constraints (`.cst`) and a clock constraint (`.sdc`, 20 ns) are
   already in the folder for the UART demo. Build with Gowin EDA or the open
   flow in `build_oss.sh` (Yosys + nextpnr).
3. **Act as the host.** The real chip will be loaded by the demo board's
   microcontroller. On the FPGA, use a Raspberry Pi Pico or a USB-SPI/UART
   adapter running the same loader script we will ship.
4. **Check with an independent instrument.** A cheap logic analyzer with
   sigrok/PulseView decodes UART, SPI and I2C. Do not use our own decoder as
   the only check.
5. Save evidence (logic analyzer captures, terminal logs) in the repo.

**What an FPGA does not tell you about the ASIC.** Day one ran into the first
of these:

| FPGA behaviour | ASIC reality | Consequence |
| --- | --- | --- |
| Flip-flops start at bitstream init values | Flip-flops power up random | Reset everything with `rst_n`; never rely on `initial` |
| Memories become block RAM | Memories become flip-flops, latches or an SRAM macro | Area and read timing differ; write memory RTL that maps to the ASIC target |
| FPGA timing closure | Says nothing about IHP 130 nm timing | Only the GDS flow's static timing analysis counts |
| Programmable I/O banks | Fixed TT pads, characterisation still pending | Do not advertise speeds the pads have not shown |

### Stage 8: Hardening (RTL to GDS)

Push to GitHub and the `gds` workflow runs the Tiny Tapeout flow (LibreLane /
OpenROAD) for IHP SG13CMOS5L. Internally it does:

1. **Synthesis**: Verilog to a netlist of IHP standard cells.
2. **Floorplan**: fix the 6x4-tile outline and the pin locations.
3. **Placement**: put every cell somewhere (`PL_TARGET_DENSITY_PCT`).
4. **Clock tree synthesis**: buffer `clk` so it arrives everywhere at nearly the same time (skew, DDCA 3.5.3).
5. **Routing**: draw the metal wires.
6. **Static timing analysis**: check setup and hold on every path at the slow and fast corners (DDCA 3.5.2). Negative slack is a failure.
7. **DRC/LVS**: the layout obeys the foundry's geometry rules and matches the netlist.
8. **GDS**: the layout file that the foundry manufactures.

Then:

- **Gate-level simulation** (`gl_test` job): the same cocotb tests rerun on the
  routed netlist (`make GATES=yes`). This catches simulation/synthesis
  mismatches and missing resets.
- **Precheck**: Tiny Tapeout's submission checks. It must pass.
- If the GitHub run takes longer than 6 hours, use local hardening (`docs/SETUP.md` step 7b).

Harden every week from the first working core onward, and record each run in
`docs/area.md`.

### Stage 9: Submission and after

Public repo, RTL, tests, passing GDS and precheck, `docs/isa.md`,
`docs/architecture.md`, assembler with example programs, verification
write-up, AI-use note. If selected, the chip arrives after the March 2027
shuttle. Bring-up then follows the FPGA procedure, with the demo board's
microcontroller as host. That is the reason to build the FPGA setup with the
real loader.

### How the stages map to the calendar

The dates are suggestions. `TASKS.md` and `Roadmap.md` stay the source of truth.

| Window | Stages | Exit evidence |
| --- | --- | --- |
| Nov 8 | 1 | ISA v0 table agreed; DEC-01 and DEC-05 recorded |
| Nov 8-15 | 2, 3, 4 | assembler + ISA sim; core runs `uart_tx.asm` in cocotb; first area number |
| Nov 15-22 | 3, 4, 6, 7 | SPI and I2C programs pass against models; host loader; UART on the FPGA |
| Nov 22-Dec 20 | 4-8 | weekly GDS; real I2C/SPI parts on the FPGA; formal; differentiator; DEC-06 |
| Dec 20-Jan 11 | 8, 9 | feature freeze, write-ups, final GDS and precheck |
| Jan 12-17 | | buffer for surprises (DEC-09) |

---

## 2. Designing your own architecture

This part assumes you know Chapters 1-5: gates, FSMs, Verilog, counters,
shift registers, memories, and the ALU. You already know everything needed
to build a processor. What follows is the reasoning that connects those pieces.

### 2.1 Architecture versus microarchitecture

DDCA uses two words that you should keep separate:

- **Architecture** (Chapter 6): what the programmer sees. The registers,
  the instructions, what each one does, how it is encoded as bits, and in our
  case how many clock cycles each instruction takes. `docs/isa.md` is our
  architecture.
- **Microarchitecture** (Chapter 7): the circuit that implements it. The
  datapath (registers, muxes, adders) and the control logic. `src/` is our
  microarchitecture.

One architecture can have many microarchitectures. Freeze the architecture
first, because the assembler, the programs and the tests all depend on it.

### 2.2 The key idea: a processor is an FSM whose next state comes from memory

Look at `src/uart_tx.v`. It is an FSM (control) plus a shift register and a
counter (datapath). The FSM's next-state and output logic is fixed wiring,
so it can only ever do UART TX.

Section 5.5.7, *Logic Using Memory Arrays*, shows that any combinational
function can be stored as a lookup table in memory. Apply that to the FSM:

1. Put the FSM's next-state and output logic in a ROM, addressed by the
   current state. Each ROM word says "drive these outputs, then go to that
   state." The FSM is now **microcoded**.
2. Make the ROM a **RAM** that the host can write. The FSM is now
   **reprogrammable**: write different words and the same hardware performs a
   different protocol.
3. Call the state register the **program counter (PC)**. Most words just go to
   PC+1, so let PC+1 be the default and encode jumps only where they are needed.
   Call each word an **instruction**.

That is a stored-program machine (DDCA 6.4.8, *The Power of the Stored
Program*). The rest of the design is deciding what an instruction can do in
one cycle.

### 2.3 The design space, and where we sit

| Option | What it is | Flexibility | Timing precision | Area | Judges' "unique architecture" |
| --- | --- | --- | --- | --- | --- |
| General CPU (e.g. RV32E subset, Ch. 7) | bit-bang pins in software | high | poor: pin timing depends on instruction mix | large (32 x 32-bit registers) | low, everyone has seen one |
| PIO-style engine | tiny ISA built around pins, shifters and delays | high for serial protocols | cycle-exact | small | medium, RP2040 PIO is well known |
| Microcoded FSM / wide-word (VLIW-like) | every field controls one piece of datapath per cycle | high | cycle-exact | grows with word width | medium-high |
| eFPGA / LUT fabric | configurable logic, a bitstream instead of programs | highest | cycle-exact | very large per function | high, but hard to fit and verify |

Protocol work is mostly "set a pin, wait an exact time, sample a pin, shift a
bit". A general CPU spends several instructions on each step and its timing
varies with the code path. A pin-centric engine where **every instruction
takes a known number of cycles** gives cycle-exact timing with little logic.
That is the class to aim for. What makes it ours is the choice of datapath
units and instructions (2.7).

### 2.4 Method: write the programs first, then derive the ISA

Do not start from an opcode list. Start from the protocols. Write each one in
made-up pseudo-assembly, one line per thing that has to happen on a clock
edge, then collect what the lines needed.

**UART TX** (idle high, start bit 0, 8 data bits LSB first, stop bit 1):

```
loop:   wait_host_byte -> shift_reg       ; block until the host gives a byte
        pin TX = 0 ; delay 1 bit          ; start bit
        count = 7
bits:   pin TX = shift_reg[0] ; shift right ; delay 1 bit
        if count-- != 0 goto bits
        pin TX = 1 ; delay 1 bit          ; stop bit
        goto loop
```

**I2C, one byte out, with clock stretching** (open-drain: "drive low" or
"release", never drive high):

```
        count = 7
bit:    SCL low ; SDA = shift_reg[7] (low or release) ; shift left ; delay quarter
        release SCL
        wait SCL == 1                     ; a peripheral may hold it low (stretching)
        delay half
        SCL low
        if count-- != 0 goto bit
        release SDA ; release SCL ; wait SCL == 1
        sample SDA -> ack                 ; 0 = ACK, 1 = NACK
```

**SPI mode 0, one byte both ways:**

```
        count = 7
bit:    MOSI = out_shift[7] ; SCK = 0 ; delay half
        SCK = 1 ; in_shift = in_shift<<1 | MISO ; delay half
        if count-- != 0 goto bit
```

Now list what was needed:

| Need | Seen in | Hardware it implies |
| --- | --- | --- |
| set / drive-low / release a pin | all | pin output and output-enable registers |
| drive a pin from a shift register bit | all | output shift register |
| sample a pin into a shift register | SPI RX, I2C ACK, UART RX | input shift register, input synchronizers |
| exact delays from a few cycles to hundreds | all | delay field + clock divider, or a counter |
| a loop counter with decrement-and-branch | all | one or two counter registers, a zero test |
| wait until a pin has a level | I2C stretching, UART RX start bit | a stall condition |
| exchange bytes with the host | all | FIFOs or handshake registers |
| doing two things in one cycle (move SCK *and* shift data) | SPI | let one instruction set a pin **and** do its main operation ("side-set") |

That table is the architecture's skeleton. Each row becomes an instruction or
a field in an instruction.

### 2.5 Encoding: the area cost of every choice

DDCA 6.4 shows how RISC-V packs instructions into 32 bits with fixed fields
and few formats (Design Principle 1: *regularity supports simplicity*). We
use the same approach with a much smaller budget, because **program memory is
the biggest block on the chip**:

```
memory bits = instruction width x number of instructions
64 x 16 = 1024 bits.  Generic TT guidance: about 320 flip-flops per tile.
That is roughly 3 tiles of flip-flops before any logic. Latches roughly halve it.
```

So every field costs bits times depth. The four design principles from
Chapter 6 still apply:

- *Regularity supports simplicity*: fixed width, opcode always in the same bits, so the decoder stays small.
- *Make the common case fast*: "drive a pin and wait" appears in every program, so it should be one instruction.
- *Smaller is faster*: few registers, short fields. A 2-bit register selector is enough when there are four registers.
- *Good design demands good compromises*: a 5-bit delay field (0-31 cycles) plus a clock divider is cheaper than a 9-bit field in every word.

**Example sketch, not a decision.** A 16-bit layout to argue about tomorrow:

```
 15   13 12        8 7                0
+-------+-----------+------------------+
|  op   | side/delay|     operand      |
+-------+-----------+------------------+
 3 bits   5 bits      8 bits
```

`op` gives 8 instructions (JMP-with-condition, WAIT, IN, OUT, SET, MOV,
host PUSH/PULL, and one spare for our differentiator). `side/delay` splits
between an optional pin side-set and a delay. `operand` holds a jump target
(6 bits for 64 words) plus a 2-bit condition, or a pin number plus a level, or
a bit count. Every bit has to justify itself against the 2.4 table.

### 2.6 Microarchitecture: single-cycle, with one caveat

Chapter 7 builds three RISC-V microarchitectures. For us:

- **Single-cycle (7.3)** is the model to copy. One instruction per clock, no
  hazards, so timing is exactly what `isa.md` says. A stall (WAIT, or a
  delay countdown) just holds the PC.
- **Pipelined (7.5)**: avoid it. Hazards and flushes make cycle counts
  depend on the instruction sequence, which is the property we are selling.
  Read 7.5.3 to see why.
- **The caveat:** single-cycle needs memory that can be read combinationally
  within the same cycle. Flip-flop or latch memory supports that. An SRAM
  macro reads synchronously: the address goes in on one edge and the data
  appears after the next one. Then you have a 2-stage fetch/execute (DDCA
  7.4's multicycle ideas). Branches need the next PC computed early, or they
  cost a fixed extra cycle. This is the DEC-02 decision. Pick
  flip-flop/latch memory for v0 so the first core is simple.

The datapath you will draw, in Chapter 7's style:

```
           host loader ──writes──► [ program RAM ] ◄── PC ◄── next-PC mux (PC+1 / jump target / hold)
                                         │                        ▲
                                     instruction                  │ condition true? stall?
                                         ▼                        │
                                    [ decoder ] ──controls──► datapath:
                                                    X/Y counters, delay counter, clock divider,
                                                    OSR/ISR shift registers, pin out/oe registers,
                                                    input synchronizers, host FIFOs
```

The decoder is combinational logic from opcode bits to control signals, the
same kind of truth table as Chapter 7's control unit.

### 2.7 Making it ours (DEC-01)

Judges rank flexibility first, then unique architecture. Candidate
differentiators, each a datapath unit plus one instruction:

- **Hardware CRC / line-coding unit** (the brief says doing more line coding or
  CRC in hardware scores better): an LFSR fed by the shift register. It helps
  USB, Ethernet, SD cards and Modbus.
- **Timestamped capture** (already in the project description): a free-running
  timer copied into a FIFO on pin edges, which makes the chip a logic
  analyzer.
- **Two engines sharing pins**, for concurrency and for controller and target
  roles at the same time.
- **Pattern-match WAIT**: stall until the last N sampled bits equal a pattern,
  which makes sync-word detection one instruction.

Choose one and measure its area. Record it in `docs/design-rationale.md`.

### 2.8 Checklist: an architecture is decided when

- [ ] Every programmer-visible register is listed with its width and reset value.
- [ ] Every instruction has an encoding, a one-line meaning, an exact cycle count and its stall behaviour.
- [ ] UART TX, UART RX, SPI mode 0 and an I2C byte write are hand-written in it, and each fits in the memory depth.
- [ ] Clock-per-bit budgets from Stage 0 are reachable (show the delay arithmetic for 115200 baud and 400 kHz).
- [ ] The host interface has a command list: write word, start, stop, read status, FIFO in/out.
- [ ] Rough area: memory bits x cost per bit + about 1000 cells of logic, compared with 24 tiles.

---

## 3. Reading plan and tomorrow's agenda

The DDCA PDF in `reads/` includes the online Chapter 9. Section numbers below
are from the RISC-V edition.

### 3.1 Must understand fully before the meeting (about 4-5 hours)

| Section | Pages | Why |
| --- | --- | --- |
| 6.1-6.2 Introduction, assembly, operands | 299-308 | what an ISA is: instructions, registers, immediates |
| 6.3.1-6.3.5 Program flow, branches, conditionals, loops | 308-317 | every protocol is a loop with branches; our JMP conditions come from here |
| 6.4 Machine language, all of it | 332-344 | **the core skill for tomorrow**: fields, formats, immediates, why the bits sit where they do |
| 6.5.1, 6.5.2, 6.5.4 Memory map, directives, assembling | 344-353 | how to write `tools/asm.py`: two passes, symbol table for labels |
| 7.1 Architectural state, design process | 393-397 | the method for going from ISA to circuit |
| 7.3 Single-cycle processor, all of it | 398-415 | our microarchitecture template: datapath, control, adding instructions |
| 7.6 HDL representation and testbench | 456-468 | how the book's processor is written in Verilog and tested; copy the structure |

### 3.2 Re-read from Chapters 3-5 (you read them; these must be solid)

| Section | Why |
| --- | --- |
| 3.4 FSMs, 4.6 FSMs in HDL | the engine is an FSM; the host loader is an FSM |
| 3.5.1-3.5.2 Dynamic discipline, system timing | setup/hold is how hardening passes or fails |
| 3.5.4-3.5.5 Metastability, synchronizers | every input pin and the host interface are asynchronous to `clk` |
| 4.4, 4.5.4 Registers, blocking vs non-blocking | the most common Verilog bug |
| 4.9 Testbenches | read before writing cocotb tests |
| 5.4 Counters, shift registers | they are most of our datapath |
| 5.5.5, 5.5.7, 5.5.8 Register files, logic using memory, memory HDL | program memory and section 2.2's key idea |

### 3.3 Read this week, not before tomorrow

| Section | Why |
| --- | --- |
| 7.4.1-7.4.2 Multicycle datapath and control | needed if DEC-02 picks a synchronous-read SRAM |
| 7.5 intro + 7.5.3 Hazards | to argue in the write-up why we did not pipeline |
| 9.2 Memory-mapped I/O | model for the host's register interface |
| 9.3.5 Serial I/O (SPI, UART) | the protocols from a software point of view; good test-case ideas |
| Appendix A.3-A.4 Programmable logic, ASICs | short; FPGA versus ASIC context for the write-up |
| Appendix B | RISC-V encoding tables as a formatting model for `docs/isa.md` |

### 3.4 Skip for this project

6.3.6-6.3.8 (arrays, function calls/stack, pseudoinstructions: skim 6.3.8
only if the assembler gets pseudo-ops), 6.6.3-6.6.5, 6.7, 6.8, 7.7, 7.8, all
of Chapter 8 (caches and virtual memory do not exist here), 9.3.7 onward.

### 3.5 Tomorrow (2026-11-08): decide, then start building

This covers DEC-01 (feature set and differentiator) and DEC-05 (host
interface), which are both due tomorrow.

**Homework before the meeting (each person, 30 min):** hand-write UART TX and
one I2C byte write in pseudo-assembly as in 2.4, plus one protocol nobody
asked for (e.g. WS2812 LED or 1-Wire). Bring your list of needed operations.

**Meeting (90 min):**

1. (15) Merge both "needs" tables. Anything only one program needs is a candidate for removal.
2. (20) Pick the architecture class (2.3) and the differentiator (2.7). Record in `docs/design-rationale.md`.
3. (30) Freeze **ISA v0**: register list, encoding diagram, opcode table with cycle counts, in `docs/isa.md`. v0 can change, but only through a PR that updates `isa.md`, the assembler and the tests together.
4. (15) Host interface v0: physical pins, command list, and how a program is loaded and started.
5. (10) Split the work and set the first exit evidence.

**First build session, suggested split:**

| Person A: RTL | Person B: toolchain |
| --- | --- |
| `src/` core: PC, program RAM (flip-flops), decoder, SET/JMP/delay only | `tools/asm.py`: two-pass assembler, `.asm` to `.hex`, errors with line numbers |
| cocotb test: hand-loaded words toggle a pin with the expected period | ISA simulator in Python printing a pin trace |
| add source files to `info.yaml` **and** `test/Makefile` (see [tutorial-yaml.md](tutorial-yaml.md)) | `firmware/uart_tx.asm` in ISA v0 |
| **Done when:** `make` in `test/` passes and `tools/lint.sh` is clean | **Done when:** the simulator's trace of `uart_tx.asm` decodes as a valid UART byte |

The two halves meet when Person A's core runs Person B's `.hex` and its trace
matches the simulator's. That is the first lockstep test from Stage 4.
