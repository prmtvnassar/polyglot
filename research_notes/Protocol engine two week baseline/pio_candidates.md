# Existing PIO RTL candidates for the two-week UART and I2C baseline

Research date: 2026-11-07. Scope: actual source inspection of lawrie/fpga_pio, its rouming IRQ branch, and Bunnie/CrossBar's corrected PIO. Mini-Kraken and AstraPIO are reviewed separately. No project RTL or task list changed.

## Which existing implementation is a usable starting point today?

### Takeaway

Do **not** treat the earlier recommendation of unmodified lawrie/fpga_pio as a ready UART-plus-I2C template. **Select the corrected Bunnie/CrossBar Cramium PIO as the strongest experimental baseline among these candidates: import its complete four-context APB wrapper first and enable only SM0.** Gate adoption on a one-day frontend/build plus UART/open-drain check. This chooses verified-behavior potential over repairing known broken primitives; it does not claim a turnkey or independently validated Tang Mega build.

### Cited Findings

- **lawrie/fpga_pio**, pinned `f38be97cdfa86d4551c96bb98599e3443000628b`, is BSD-2-Clause. Its own README calls both the implementation and bundled assembler incomplete; advertised board examples are Blackice MX and ULX3S, and a physical SPI host interface is described as something that could be added. [Pinned README](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/README.md), [license](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/LICENSE)
- Main has 32x16 writable instruction memory, four default contexts, four-entry 32-bit TX/RX FIFOs per context, and a custom action/configuration interface. NUM_MACHINES is parameterized, but some interfaces remain four bits wide. [PIO RTL](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/src/pio.v), [FIFO RTL](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/src/fifo.v)
- **rouming/fpga_pio**, branch `irq-implementation`, pinned `13b05853897b20281ccc257de37ee7ab871c99d1`, retains the BSD license and adds IRQ handling, GPIO synchronization, immediate-instruction fixes and a Tang Nano 20K build. This is a different FPGA from the user's Mega 138K. The corresponding PR remains open and has no reviews shown; its author explicitly asks for testing. [PR 10](https://github.com/lawrie/fpga_pio/pull/10), [pinned source](https://github.com/rouming/fpga_pio/tree/13b05853897b20281ccc257de37ee7ab871c99d1)
- The requested `free-pdk/fpga-pio` and underscore spelling both returned 404. No public source or test evidence was available under those exact names. [Requested URL](https://github.com/free-pdk/fpga-pio)
- **Bunnie/CrossBar PIO**, in `buncram/cram-soc`, pinned `8a08e7e14c064331d7bffa5dfe61d1072ab606fe`, has corrected RTL under `candidate/pio/rtl`. The top fixes NUM_MACHINES to four and uses APB and GPIO SystemVerilog interfaces and external interface definitions. Individual files carry CrossBar CERN-OHL-W-2.0 notices plus inherited Lawrie BSD-2-Clause notices; do not silently relicense the derivative as BSD-only. [Pinned source tree](https://github.com/buncram/cram-soc/tree/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl), [top](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl/rp_pio.sv), [license](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/LICENSE)
- Bunnie's primary account describes regression testing and fixes toward RP2040 compatibility, and reports expensive logic and timing for the fully flexible implementation. Those FPGA figures are for his Xilinx build and must not be reused as Tang utilization or IHP area predictions. [Author's technical account](https://www.bunniestudios.com/blog/2026/bio-the-bao-i-o-coprocessor/)

### Inferences

- The best behavior-first choice is the Cramium implementation. Keeping its complete four-context wrapper initially can be faster than extracting one context or repairing the rouming fork. Only enable SM0; report full implemented block utilization honestly until synthesis and validated pruning establish a smaller design.
- Cramium has stronger behavioral evidence but greater integration scope. Do not rewrite its bus/ISA/memory before obtaining the baseline. The coordinator reports a separate researcher's standalone Verilator elaboration pass; see that researcher's notes for the command and evidence. This agent did not run that check and it is not a protocol or Gowin synthesis result.

### Gaps

- No Tang Mega 138K build, protocol correctness result, or physical measurement was reproduced for any candidate.
- No current IHP mapped-area or timing result for these exact revisions was found or generated.
- No portable ready-made single-context extraction of the CrossBar implementation was verified.

## What source defects and protocol gaps affect UART and I2C?

### Takeaway

The original main branch has functional and synthesis hazards specifically relevant to receiving pins and open-drain I2C. The rouming branch fixes some integration hazards but leaves several central I2C requirements incomplete. Merely loading Raspberry Pi's official I2C assembly is insufficient.

### Cited Findings

- Original main writes `gpio_out`, `gpio_dir`, and previous-output registers from separate clocked processes; `machine.v` similarly resets and updates output registers in different clocked processes. A synthesis audit must resolve ownership before measuring area or timing. [PIO source](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/src/pio.v#L89), [machine source](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/src/machine.v#L279)
- In both inspected Lawrie-family branches, `side_pindir` is configured in top-level registers but never connected to the machine, whose side-set writes pin data rather than pin direction. `JMP PIN` assigns the pin-index register to the branch condition instead of reading the selected input; input mapping shifts left rather than rotating/right-selecting the base pin. These are direct source observations, not inferred from README claims. [Main machine](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/src/machine.v), [rouming machine](https://github.com/rouming/fpga_pio/blob/13b05853897b20281ccc257de37ee7ab871c99d1/src/machine.v), [rouming top](https://github.com/rouming/fpga_pio/blob/13b05853897b20281ccc257de37ee7ab871c99d1/src/pio.v)
- Original main wires machine IRQ inputs to zero and declares external IRQ outputs without driving them. The rouming branch adds IRQ plumbing, but its IRQ1 status expression uses IRQ0 enable/force registers. [Main top](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/src/pio.v), [rouming top](https://github.com/rouming/fpga_pio/blob/13b05853897b20281ccc257de37ee7ab871c99d1/src/pio.v#L116)
- In the rouming branch instruction memory is reset in one clocked block and written in another. Control strobes/use_divider are not all reset; exec1 has a declaration initialization but is not cleared in its reset branch. FPGA initialization is not a substitute for ASIC reset behavior. [rouming top](https://github.com/rouming/fpga_pio/blob/13b05853897b20281ccc257de37ee7ab871c99d1/src/pio.v), [rouming machine](https://github.com/rouming/fpga_pio/blob/13b05853897b20281ccc257de37ee7ab871c99d1/src/machine.v#L295)
- The source tree contains UART TX/RX and SPI simulations but no I2C implementation/test. The UART RX simulation generates a short waveform and reads a result, with no self-checking receive assertions found. Main's README suggests inspecting VCD output. Rouming does add self-checking IRQ testbenches. [Main simulations](https://github.com/lawrie/fpga_pio/tree/f38be97cdfa86d4551c96bb98599e3443000628b/sim), [UART RX test](https://github.com/lawrie/fpga_pio/blob/f38be97cdfa86d4551c96bb98599e3443000628b/sim/uart_rx.v), [IRQ tests](https://github.com/rouming/fpga_pio/tree/13b05853897b20281ccc257de37ee7ab871c99d1/sim)
- CrossBar's machine implements actual selected-pin branching, rotated input mapping, and side-set directions. Its cross-validation README says its behavioral test expectations were checked on actual RP2040 hardware; this is stronger than waveform-only example simulation, though not a result reproduced here. [machine](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl/pio_machine.v), [cross-validation](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/cross-validation/README.md)

### Inferences

- UART TX is insufficient as the import gate. Before adopting a base, independently test input-pin branch selection, input mapping, SET/OUT PINDIRS, side-set directions if used, WAIT stalls, forced host stop, reset during execution, FIFO boundaries and initial unknown state.
- An I2C port needs explicit drive-low/release semantics with external pull-ups, observed SCL before proceeding, ACK/NACK branches, repeated START/STOP, host error reporting and bounded recovery. Generic WAIT can implement stretching but does not by itself impose a timeout.
- A single context can run UART TX, UART RX or I2C at different times. Concurrent UART full duplex requires either a proven combined program or extra contexts; do not make full-duplex a hidden minimum.

### Gaps

- No physical I2C result, independent target model, NACK test or stretch timeout was verified in these two Lawrie-family repos.
- No claim is made that the complete CrossBar core is bug-free; its source itself lists pending corner-case and integration work.

## What was checked locally, and what should happen next?

### Takeaway

Two bounded synthesis checks were actually executed. They support rejecting the untouched original as a clean baseline, but they are not protocol simulations or FPGA timing results. Start the sprint with a one-day import gate and a hard pivot if core repair consumes the day.

### Cited Findings

- Tool: WSL Ubuntu Yosys 0.52, git `fee39a3284c90249e1d9684cf6944ffbbcbb8f90`. Commands: `read_verilog -sv -I src src/*.v; hierarchy -top pio; proc; check`, run independently in each pinned clone with default four contexts. Main reported **418 problems**, including multiple output-register drivers and undriven IRQ wires; rouming reported **2 problems**, including constant/driver conflicts. Counts are raw pre-optimization check diagnostics, not counts of independent functional bugs. [Main log](./lawrie_check.log), [rouming log](./rouming_check.log)
- No Icarus executable was found in Windows PATH or this Ubuntu PATH; no protocol simulation was run. The successful direct Yosys calls exited normally even though `check` reported problems; a CI gate should use `check -assert` after appropriate lowering/optimization. [Main log](./lawrie_check.log), [rouming log](./rouming_check.log)
- Local source snapshots are in this directory: `lawrie_fpga_pio`, `rouming_fpga_pio`, and `cram_soc`. The Cramium checkout is sparse, branch `cram`, at the full SHA given above, with `candidate/pio/rtl` and `deps/pio` checked out. Its source manifest is `soc_oss/pio_adapter.py:add_sources`: dependencies include `soc_oss/rtl/common/template.sv`, `amba_interface_def_v0.2.sv`, `io_interface_def_v0.1.sv`, `soc_oss/rtl/amba/apb_sfr_v0.1.sv`, and `sim_support/cdc_blinded.v`. The wire-facing entry point is module `pio_ahb` despite its filename `pio_apb.sv`. [Source manifest](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/soc_oss/pio_adapter.py), [wrapper](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl/pio_apb.sv)
- Cramium tests are Rust `xous_pio::pio_tests` from external `xous-core/libs/xous-pio`, referenced by boot Cargo configuration. The RP2040 cross-validation Cargo configuration still points to a sibling `xous-cramium` path. The existing SoC simulation manifest uses Vivado `xvlog`; this is not a standalone ready-made Tang test script. [Boot dependency](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/boot/betrusted-boot/Cargo.toml), [cross-validation dependency](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/cross-validation/Cargo.toml), [simulation manifest](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/sim_support/sim_bench.py)

### Inferences

- With Cramium selected, import the complete pinned wrapper and dependencies, tie bus and engine clocks to the same clock initially, disable DMA integration, and drive APB from a simple testbench loader. Then test UART TX/RX separately on SM0 and a two-pin low/release program with external pull-ups before building I2C. Add a physical host bridge only after APB programming works; isolate Tang pads from portable RTL. Detailed CDC mode configuration must follow the source's integration notes and be explicitly tested.
- For a fair ASIC baseline, record instruction memory and FIFO cost mapped to flip-flops/available cells. FPGA block RAM use is a separate result and cannot be treated as the ASIC cost.
- Proposed import gate: selected core compiles/lints without unintended latches/multiple drivers, reset leaves pins released, a program can be loaded/read back, SET/DELAY/JMP yields exact edges, and host abort works during WAIT. Then implement protocol programs with independent pin-level peers before optimizing widths or removing hardware.
- The two-week goal should prioritize 115200-baud UART TX/RX in separately loaded modes and 100 kHz I2C controller read/write with ACK/NACK/repeated START/stretching and bounded abort; 1 Mbaud UART and 400 kHz I2C are stretch targets until the actual core's cycle budget and board rise times are measured. Precise final targets are set by the protocol/measurement researcher.

### Gaps

- No timing, area, power, transistor minimum or globally optimal architecture can be established from this read-only review.
- CrossBar's full integration/test environment was not built; only source and supplied cross-validation material were inspected.
