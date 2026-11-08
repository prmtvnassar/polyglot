# Cramium PIO: final starting-template validation

Audit date: 2026-11-07. Pin: `buncram/cram-soc` branch `cram`, commit `8a08e7e14c064331d7bffa5dfe61d1072ab606fe`. Checkout: adjacent `cram_soc/`. No product RTL was written or changed.

## Is there a concrete starting template we can select today?

### Takeaway
**Select the Cramium PIO extraction as the first FPGA baseline**, preserve its four state machines and APB register interface initially, and run only SM0. This is a stronger starting bet than repairing the original Lawrie core or expanding mini-Kraken, because its core and integration already provide synchronized inputs, output enables, instruction injection, registered instruction fetch, FIFOs and established PIO configuration semantics. This recommendation is conditional on a tightly bounded Day-1 synthesis/smoke gate, not a claim of turnkey Tang support.

### Cited Findings
- Top `rp_pio` fixes NUM_MACHINES=4 and exposes GPIO through interfaces, two IRQ outputs and APB interfaces. It supplies 32 instruction words, full 32-bit data paths, two-stage GPIO input synchronization with bypass, per-machine output priority resolution, direction handling and host forced instructions. [Pinned top RTL](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/rp_pio.sv).
- The wire-facing wrapper is surprisingly named **`pio_ahb`**, in `deps/pio/pio_apb.sv`, but its ports are APB PADDR/PSEL/PENABLE/PWRITE/PSTRB/PWDATA/PRDATA/PREADY/PSLVERR plus separate 32-bit GPIO input/output/direction. This is the minimum external integration boundary; no CPU/SoC is required to drive these signals. [Wrapper](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/pio_apb.sv).
- Instruction storage is APB-written registers, with `curr_instr[i] <= instr[pc[i]]` on the PIO clock. It is **registered/synchronous instruction fetch**, not the asynchronous fetch used by original Lawrie. Preserve this timing and its matching machine/PC modules. [Top fetch and registers](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/rp_pio.sv).
- The copied candidate RTL includes the modified PIO machine/divider/PC/decoder/ISR/OSR/FIFO/scratch modules; FIFO storage is a generic 4x32 register array, not vendor RAM. The inspected standalone PIO logic does not require SG13G2 cells or Gowin-specific primitives. [Candidate directory](https://github.com/buncram/cram-soc/tree/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl), [FIFO](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl/pio_fifo.v).
- Integration comments explicitly describe CDC and DMA restrictions; initial use should keep clk=pclk from the same clock, omit DMA, and respect APB write/read side-effect timing. [Integration comments](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/rp_pio.sv).

### Inferences
- Keeping four SMs in the FPGA version avoids changing a hardwired register map and arbitration while establishing protocol behavior. Enabling only SM0 does not imply the other hardware has vanished. This baseline is for functional/rate measurements; optimizing to one physical SM for ASIC is a separate measured change.
- Initial glue consists of a small APB transaction source (simulation task first; SPI/serial command bridge later), a Tang clock/reset/pin wrapper, and Python host register operations. The large SoC, CPU, LiteX build, DMA, interrupt controller, and other peripherals should not be imported.
- Today's bounded sequence: (1) reproduce the saved lint script; (2) feed the exact extraction through Gowin with both clk and pclk tied to the existing board clock; (3) provide an external reset-release synchronizer appropriate to that clock and retain the internal resets; (4) simulate APB register readback/program loading and forced SET/PINDIRS; (5) synthesize the Tang wrapper and check that SDA/SCL drive zero or high impedance and actual pad levels feed the synchronized inputs. Keep the rest of the two-week work independent of the Day-1 frontend experiment.
- If the FPGA frontend cannot handle SystemVerilog interfaces, the fallback is **the same core extraction with flattened bus/IO interfaces**: replace only `pio_ahb`/ioif/apbif plumbing and generic SFR wrappers with ordinary wire ports/registers while preserving the four-machine core, its register addresses, and registered fetch. First try a supported translation frontend. Do not spend the 40-hour budget switching to another unaudited engine or redesigning the ISA.
- Do not rename this a fully RP2040-compatible or fully validated controller. Existing semantics/testing are a useful head start; our exact UART/I2C requirements still need independent peer tests.

### Gaps
- Not yet synthesized or routed by Gowin, not yet tested on the Tang, and no independent UART/I2C simulation was run in this targeted audit. No frequency/resource promises follow from source inspection.
- A 40-total-hour team budget requires a **2–4 combined engineering-hour Day-1 gate**, not an unbounded port. Required result: standalone synthesis and an APB read/load/toggle smoke simulation, with warnings reviewed. If it fails on interfaces/tool support, spend a bounded effort flattening just interfaces using a supported frontend; do not begin rewriting the state machine.

## What exactly is needed to compile it, and what was actually checked?

### Takeaway
The entire four-machine block and APB wrapper were successfully elaborated by installed Verilator 5.032, with a reproducible file list. This establishes a real extraction boundary and detects missing dependencies; it does not establish functional correctness or FPGA synthesis.

### Cited Findings
- Upstream source manifest is `PioAdapter.add_sources()`. It expects modified Lawrie modules under `deps/pio/upstream/src`; the complete copies available in `candidate/pio/rtl` were used for this audit. [Manifest](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/soc_oss/pio_adapter.py), [candidate sources](https://github.com/buncram/cram-soc/tree/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl).
- Isolated compilation also needs `apb_wire2ifm`, defined in `soc_oss/rtl/amba/amba_components_v0.2.sv`. This dependency is supplied elsewhere by the full SoC and is easy to miss when using the PIO-only manifest. [APB conversion](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/soc_oss/rtl/amba/amba_components_v0.2.sv).

### Inferences
Use this file list, in order, from repository root (include directory `soc_oss/rtl/common`; define `FPGA`; top `pio_ahb`):

```text
soc_oss/rtl/common/io_interface_def_v0.1.sv
soc_oss/rtl/amba/apb_sfr_v0.1.sv
soc_oss/rtl/amba/amba_components_v0.2.sv
deps/pio/pio_apb.sv
deps/pio/rp_pio.sv
candidate/pio/rtl/pio_decoder.v
candidate/pio/rtl/pio_divider.v
candidate/pio/rtl/pio_fifo.v
candidate/pio/rtl/pio_isr.v
candidate/pio/rtl/pio_machine.v
candidate/pio/rtl/pio_osr.v
candidate/pio/rtl/pio_pc.v
candidate/pio/rtl/pio_scratch.v
sim_support/cdc_blinded.v
```

The included `template.sv` and `amba_interface_def_v0.2.sv` must also be carried with that common directory. Do not import both the `deps` and `candidate` versions of rp_pio/pio_apb simultaneously.

### Gaps
- **Executed check:** `verilator --lint-only --Wno-fatal -Wno-TIMESCALEMOD -Wno-WIDTH --top-module pio_ahb -DFPGA -Isoc_oss/rtl/common <files above>`, under WSL Ubuntu, Verilator 5.032. Exit **0**. Log saved as adjacent `cramium_lint.log`.
- Reproduction script: [check_cramium_lint.ps1](./check_cramium_lint.ps1). Recorded output: [cramium_lint.log](./cramium_lint.log). The script expects the pinned checkout in adjacent `cram_soc/` and WSL Ubuntu's Verilator. This is a parser/elaboration check only.
- Width and timescale warnings were suppressed in that check after initial inspection, not corrected. One remaining **UNOPTFLAT** warning traces `do_out_shift -> pio_osr.dout -> out_shift -> combinational machine block -> do_out_shift`. This may be a block-level scheduling dependency rather than a physical logic cycle, but synthesis and simulation convergence must resolve it; do not claim warning-free RTL.
- Ubuntu Yosys has no installed `slang` plugin; attempted `yosys -m slang` failed. No `sv2v` executable found. Thus generic SystemVerilog-interface synthesis was **not verified**. Gowin frontend or a suitable interface-flattening frontend remains the Day-1 gate.

## How much protocol validation and license provenance can we rely on?

### Takeaway
There is substantially more verification context than in the tiny candidates, including real-RP2040 cross-checks of instruction behavior, but the bundled cross-validation program does not run UART or I2C. The complete extraction also has mixed license notices: preserve source-level notices and the root license rather than calling the whole extraction simply BSD.

### Cited Findings
- Cross-validation README says these tests were run on RP2040 to validate testbench assumptions. Actual `main.rs` calls FIFO-join, adder, restart/immediate, corner cases, instruction tests, register tests, and sticky-output tests. It **does not call UART/I2C tests**. [README](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/cross-validation/README.md), [main](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/cross-validation/src/main.rs).
- Cross-validation's Cargo manifest expects a separate sibling `xous-cramium/libs/xous-pio` path. It is not a self-contained simulation runner obtained by copying deps/pio. [Cargo manifest](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/cross-validation/Cargo.toml).
- The LiteX simulation adapter contains an I2C peer model with START detection, selected NACK address and readback data, plus wired-AND SDA. Its SCL test connection is merely inverse controller OE; it cannot inject target clock stretching. There is even a suspicious naming/drive assignment in its RESP_D branch, reinforcing the need for a separate peer model. [Adapter](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/soc_oss/pio_adapter.py).
- `deps/pio/rp_pio.sv` and `pio_apb.sv` declare BSD-2-Clause SPDX notices. Candidate copies prepend CERN-OHL-W-2.0 prose as well as retaining BSD notices. Root LICENSE is CERN-OHL-W-2.0; cross-validation firmware carries MIT/Apache-2.0 files. Common interface/SFR files do not show a separate SPDX license in the inspected headers. [Deps RTL](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/rp_pio.sv), [candidate machine](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/candidate/pio/rtl/pio_machine.v), [root license](https://github.com/buncram/cram-soc/blob/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/LICENSE), [firmware directory](https://github.com/buncram/cram-soc/tree/8a08e7e14c064331d7bffa5dfe61d1072ab606fe/deps/pio/cross-validation).

### Inferences
- For an open-source public hackathon project this is usable starting material, with file-level attribution/license retention and a manifest of modifications. Do not erase the mixed notices or assume the parent project's single license replaces them.
- Two-week acceptance still needs framed UART TX/RX, I2C controller read/write, ACK/NACK, repeated START, stretch injection, timeout/release/reload, and physical pin timing. A mature instruction implementation reduces starting risk; it does not replace those end-to-end tests.

### Gaps
- No claim that all upstream tests pass on this checkout. No claim of silicon qualification, total RP2040 compatibility, or portability of reported ASIC area to our CMOS5L allocation.
