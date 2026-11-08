# Small ASIC-friendly engine candidates

Audit date: 2026-11-07. This is source inspection, not a claim that UART RX or I2C has been demonstrated. Public repositories were cloned into the adjacent `upstream/` directory for inspection. No project RTL or task list was changed.

## Is mini-Kraken a usable UART/I2C starting point?

### Takeaway
The **core modules** are a plausible compact starting point, with real output-enable logic and a portable instruction-memory implementation. The **complete Tiny Tapeout design and its I2C example are not a working bidirectional I2C controller**. Reusing its small core still requires a new wrapper/host path, input synchronization, larger instruction storage, instruction-semantic fixes, and protocol tests.

### Cited Findings
- Inspected pinned revision `abb5d50b245549c532b729bea224e22681eaf678` (2026-09-21; commit title reports blink on Tiny Tapeout FPGA). License is Apache-2.0. Its README explicitly discloses heavy AI use; treat this as provenance, not a correctness assessment. [Commit](https://github.com/matztron/tto_mini_kraken_IHP26b/commit/abb5d50b245549c532b729bea224e22681eaf678), [license](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/LICENSE), [README](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/README.md).
- Configuration is one machine, eight 16-bit instructions, 8-bit scratch/shift registers, two GPIO, two-entry TX/RX FIFOs, and four IRQ flags. Operand zero means the local DATA_W, not RP2040's 32 bits. Therefore instruction encodings resemble PIO but unrestricted binary/program compatibility is false. [Package](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/kraken_pkg.sv).
- The core contains SET PINDIRS, OUT PINDIRS, side-set PINDIRS, IN, WAIT GPIO/PIN, TX and RX paths. GPIO output and OE each have one sequential writer in the pin mapper. Wrapper enables RX despite core default ENABLE_RX=0. [Pin mapper](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/kraken_pins.sv), [core](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/kraken_sm.sv), [wrapper](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/tt_um_kraken_mini.sv).
- The wrapper discards core gpio_oe, drives uio_oe=0, maps GPIO output to dedicated output pins, maps input from host ui[1:0] without a two-flop synchronizer, and replaces the entire output byte with RX readback while rx_hold_valid. These are wrong integration choices for an autonomous I2C bus sharing SDA/SCL input and output. [Wrapper](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/tt_um_kraken_mini.sv).
- The named I2C example only executes `out pins,2 [7]` in a loop, streaming precomputed states from the host. The encoder explicitly says it drives high and low, not true open drain. It does not sample ACK/NACK, receive data, or wait for actual SCL; therefore no clock stretching. The encoder's packing also appears inconsistent with its pin-0=SDA documentation (SDA is shifted into bit 1 of each pair). Do not connect this unchanged as a real I2C controller. [Program](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/sdk/examples/i2c_bitstream/i2c_bitstream.pio), [encoder](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/sdk/examples/i2c_bitstream/i2c_encode.py).
- Tests include a single UART TX value 0x55, blink, instruction-address loading, FIFO behavior, and RX shift/autopush. The RX test is generic pin capture, not framed UART RX. No I2C transaction test was found in this tree. [Tests](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/test/test_kraken.py), [RX program](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/test/pio/rx_shift.pio).
- Host forced execution is available at the core's 16-bit input but tied off in the wrapper. OUT EXEC/MOV EXEC inside the machine instead cast an 8-bit value to 16 bits; all upper opcode bits become zero. This cannot execute arbitrary 16-bit instructions fed through an 8-bit OSR. [Core](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/kraken_sm.sv), [wrapper](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/tt_um_kraken_mini.sv).
- Changing IMEM_DEPTH to 32 is not a standalone parameter change for the full design: wrap bottom/top are packed into four-bit fields; the pin loader's five-bit address slice would overlap uio[6], its instruction/config selector. A new host register map/loader is needed. [Config](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/kraken_tt_cfg.sv), [loader](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/kraken_tt_loader.sv).
- The instruction store is generic asynchronous-read flip-flop memory with asynchronous reset on every bit, not IHP-specific cells. It uses SystemVerilog packages, typedefs, casts, structs, and always_ff. [Memory](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/kraken_imem.sv), [package](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/kraken_pkg.sv).

### Inferences
- Reasonable extraction boundary: package, decode, register file, FIFO, pin mapper, state machine, and generic instruction memory. Replace the TT pin-loader/config wrapper and omit the decorative macros; retain attribution. Portability of the core is better than portability of the entire project.
- For easiest RP2040 program adaptation, start DATA_W=32 and IMEM_DEPTH=32; a later 16-bit or byte datapath is an optimization experiment. Relative to width8/depth8, instruction payload rises by 384 bits, four X/Y/ISR/OSR registers by 96 bits, and two 2-entry FIFOs by 96 bits, before any host register/control overhead. These are RTL state-bit differences, not transistor or area estimates.
- Byte-wide custom programs can avoid the EXEC limitation, but then I2C microcode, control tokens, ACK handling and memory size become new design tasks; this is not a shortcut to stock pico-examples compatibility.
- Two semantic audit flags from the RTL: `JMP_NOT_OSRE` directly uses `osr_empty`, apparently reversing the intended not-empty branch; X/Y decrement only when nonzero, whereas full PIO compatibility needs checking against unconditional post-decrement semantics. Fix and test any instruction used by our programs rather than claiming full compatibility.
- Single-engine UART TX and RX can be selected sequentially by loading separate programs. Simultaneous independent full-duplex UART is outside this evidence and should not be a two-week requirement.

### Gaps
- I ran **Verilator 5.032 lint-only** on the unmodified core/wrapper under WSL Ubuntu: exit 0 with `--Wno-fatal`, approximately 21 width expansion/truncation warnings. This is only parser/elaboration evidence; no functional simulation, Gowin build, or silicon test was performed. Cocotb was absent from the inspected WSL Python environment.
- No proved I2C read, repeated START, stretch, ACK/NACK, timeout, or recovery program. No framed UART RX peer test. No quantified mapped CMOS5L area/timing for an expanded configuration.

## Is AstraPIO a better small template?

### Takeaway
AstraPIO has a cleaner complete host-controlled system and real bidirectional I/O, but is not a drop-in FPGA template: its memory is tied directly to SG13G2 cells, its compact ISA differs from PIO, and it adds an unrelated autonomous pulse engine. It is useful as a host-control and compact-ISA reference, not the strongest route to adapting existing UART/I2C PIO programs within two weeks.

### Cited Findings
- Inspected revision `2e645a4f09558da2fa8fa8e98d559f40019ba5ce` (2026-09-23), Apache-2.0 license. [Commit](https://github.com/fvannel/AstraPIO/commit/2e645a4f09558da2fa8fa8e98d559f40019ba5ce), [license](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/LICENSE).
- Core has 16 ten-bit instructions, 8-bit accumulator, 4-bit counter, two-byte TX/RX FIFOs, two-stage input synchronization, separate output/OE registers, hardware host stop/restart, faults, and one instruction slot per four clocks. It includes WAIT pin and shift/input instructions. [Core RTL](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/src/pio_single_core.v).
- Program memory directly instantiates `sg13g2_lgcp_1` clock gates and `sg13g2_dlhq_1` transparent latches. It cannot be synthesized unchanged for Gowin or a different cell library such as CMOS5L. [Memory RTL](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/src/pio_program.v).
- Host SPI, portable C driver, and custom Python assembler exist. The top also instantiates a separate timed pulse engine, with pin-ownership arbitration unrelated to the minimum UART/I2C objective. [Top](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/src/project.v), [assembler](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/tools/pioasm.py), [host driver](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/firmware/pio_host.c).
- UART TX example uses 14 of 16 instruction words, 108 slots/bit at 50 MHz, giving calculated 115740.7 baud. A test decodes TX frames. Documentation says the example has no receive path or flow control. [Program](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/examples/compact/uart_tx.pio), [tests](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/test/test_single.py), [reference](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/docs/reference.md).

### Inferences
- Its real OE and WAIT permit open-drain I2C in principle by writing zero to the output register and switching OE. But DIR consumes accumulator content, also used for shift data, and the 16-word limit leaves little room for a complete flexible I2C transaction program. Program size and ISA adequacy must be demonstrated before choosing it.
- An FPGA adaptation needs equivalent generic RAM/register storage preserving write-busy semantics, removal/isolation of the timed engine, GPIO constraints, host port validation, and new UART RX/I2C programs and tests. This is substantial adaptation for two novice/intermediate teammates.

### Gaps
- No I2C program or peer test was found. No framed UART RX example was found. No functional tests were run in this audit. No direct Gowin synthesis evidence.

## Which alternative should be selected today?

### Takeaway
Neither audited tiny design qualifies as a proven two-protocol template. If the parent audit finds the corrected lawrie/rouming PIO family synthesizeable with working OE, prioritize it for familiar programs; use mini-Kraken as the small-core fallback and AstraPIO as a host-system reference. The selection must include a one-day proof gate: compile, load a pin-toggle program, demonstrate true OE/WAIT, then execute UART TX and an I2C ACK/stretch test in simulation.

### Cited Findings
- Original lawrie project explicitly calls itself incomplete, lists UART TX/RX and SPI examples, and does not include a ready external SPI host bus. [Upstream README](https://github.com/lawrie/fpga_pio).
- Mini-Kraken provides portable primitive modules but its delivered wrapper prevents bidirectional operation, while AstraPIO's delivered memory targets SG13G2 explicitly. [Mini wrapper](https://github.com/matztron/tto_mini_kraken_IHP26b/blob/abb5d50b245549c532b729bea224e22681eaf678/src/tt_um_kraken_mini.sv), [Astra memory](https://github.com/fvannel/AstraPIO/blob/2e645a4f09558da2fa8fa8e98d559f40019ba5ce/src/pio_program.v).

### Inferences
- Do not choose the smallest advertised tile count as the winner: these projects use different constraints, process/library choices and feature omissions. Cost to reach verified two-protocol behavior is the primary two-week criterion.
- Hardware acceptance should require one unchanged FPGA bitstream loading at least three programs: UART TX, UART RX, and I2C controller. Roles may execute sequentially. A scripted GPIO bitstream lacking reads/ACK/stretching must not be counted as I2C completion.
- For the approximately 40–60 combined teammate hours, protocol tests and host integration are likely the critical path. Avoid adding the unrelated pulse engine, full RP2040 compatibility, multiple contexts, or optimizing datapath width before getting real transaction evidence.

### Gaps
- Parent researcher is auditing the rouming fork and original lawrie code; this note does not make an unverified winning claim about that fork.
